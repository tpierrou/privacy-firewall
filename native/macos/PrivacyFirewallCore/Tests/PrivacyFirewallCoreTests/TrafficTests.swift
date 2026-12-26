import XCTest

@testable import PrivacyFirewallCore

final class TrafficTests: XCTestCase {
  private func socket(_ id: String = "s", source: String = "networkExtension") -> ObservedConnection
  {
    ObservedConnection(
      id: id, source: source, appName: "Example", appIdentifier: "org.example",
      remoteAddress: "192.0.2.1", remotePort: 443, transport: "tcp",
      state: "Connection observed", timestamp: 60)
  }

  func testReportsAreCumulativeScopedAndCannotRecreateRecords() throws {
    let buffer = PerUserObservationBuffer()
    buffer.register(uid: 501)
    buffer.append(socket(), uid: 501)
    func report(_ uid: UInt32, _ count: Int, closed: Bool = false) {
      buffer.report(uid: uid, id: "s", received: count, sent: count * 2, closed: closed, now: 70)
    }
    func latest() -> ObservedConnection? { buffer.snapshot(uid: 501, now: 80).connections.first }
    report(502, 123)
    XCTAssertNil(latest()?.bytesIn)
    report(501, 10)
    report(501, 10)
    report(501, 5)
    XCTAssertEqual(latest()?.bytesIn, 10)
    report(501, 20, closed: true)
    report(501, 40)
    XCTAssertEqual(latest()?.state, "Connection closed")
    XCTAssertEqual(latest()?.bytesOut, 40)
    buffer.clear(uid: 501)
    report(501, 99)
    XCTAssertNil(latest())
    buffer.unregister(uid: 501)
    report(501, 90)
    XCTAssertNil(latest())
  }

  func testIPWindowExcludesTrafficBeforeStartAndDetectsReusedSockets() {
    var window = IPSampleWindow()
    var row = socket(source: "nettopSnapshot")
    row.bytesIn = 200
    row.bytesOut = 50
    let first = window.measure([row])[0]
    XCTAssertEqual(first.bytesIn, 0)
    row.bytesIn = 350
    let second = window.measure([row])[0]
    XCTAssertEqual(second.id, first.id)
    XCTAssertEqual(second.bytesIn, 150)
    row.bytesIn = 5
    let replacement = window.measure([row])[0]
    XCTAssertNotEqual(replacement.id, first.id)
    XCTAssertEqual(replacement.bytesIn, 5)
    window = IPSampleWindow()
    XCTAssertEqual(window.measure([row])[0].bytesIn, 0)
  }

  func testMinuteTotalsAndExpiry() {
    var history = TrafficHistory()
    var row = socket()
    row.bytesIn = 900
    row.bytesOut = 50
    var dns = socket("dns", source: "dnsProxy")
    dns.bytesIn = 40
    dns.bytesOut = 30
    history.ingest([row, dns], now: 60)
    history.ingest([row, dns], now: 90)
    row.bytesIn = 1000
    history.ingest([row, row], now: 120)
    XCTAssertEqual(
      history.snapshot(now: 130, retention: 120),
      [
        ["time": 60, "received": 900, "sent": 50],
        ["time": 120, "received": 100, "sent": 0],
      ])
    XCTAssertTrue(history.snapshot(now: 300, retention: 60).isEmpty)
  }

  func testSamplerUsesColumnNamesAndRebasesOnRestart() throws {
    var history = TrafficHistory()
    let csv =
      ",bytes_out,state,bytes_in,\nApp.5,,,,\ntcp4 127.0.0.1:1<->192.0.2.1:2,2,Established,100,\n"
    var row = try XCTUnwrap(NettopSampler.parse(csv).first)
    XCTAssertEqual(row.bytesIn, 100)
    XCTAssertEqual(row.bytesOut, 2)
    history.ingest([row], now: 60)
    row.bytesOut = 10
    history.ingest([row], now: 75)
    history.endSession()
    row.bytesIn = 9999
    history.ingest([row], now: 135)
    XCTAssertEqual(
      history.snapshot(now: 160, retention: 120),
      [["time": 60, "received": 0, "sent": 8]])
  }

  func testAppBlocksAreExactPersistedAndRemovable() throws {
    let rule = try AppBlock(app: "org.example", destination: "SHOP.example.")
    let ip = try AppBlock(app: "org.example", destination: "2001:0db8::1")
    let blocks = try AppBlocks([rule, ip])
    XCTAssertTrue(blocks.blocks(app: "org.example", host: "shop.example"))
    XCTAssertTrue(blocks.blocks(app: "org.example", host: nil, address: "2001:db8::1"))
    XCTAssertFalse(blocks.blocks(app: "org.example.helper", host: "shop.example"))
    XCTAssertFalse(blocks.blocks(app: nil, host: "shop.example"))
    XCTAssertFalse(blocks.blocks(app: "org.example", host: "cdn.shop.example"))
    XCTAssertThrowsError(try AppBlock(app: "", destination: "shop.example"))
    XCTAssertThrowsError(try AppBlock(app: "org.example", destination: "example.com"))
    XCTAssertThrowsError(try AppBlocks([rule, rule]))
    XCTAssertThrowsError(try AppBlocks(data: Data("invalid".utf8)))
    let name = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: name))
    defer { prefs.removePersistentDomain(forName: name) }
    let monitor = try ConnectionMonitor(preferences: prefs)
    var settings = ListSettings()
    settings.allow = ["safe.example"]
    try monitor.saveLists(JSONEncoder().encode(settings), brokers: nil)
    XCTAssertThrowsError(
      try monitor.setAppBlock(app: rule.app, destination: "www.safe.example", enabled: true))
    try monitor.setAppBlock(app: rule.app, destination: rule.destination, enabled: true)
    let reopened = try ConnectionMonitor(preferences: prefs)
    XCTAssertEqual(
      try reopened.snapshot()["appBlocks"] as? [[String: String]],
      [["app": rule.app, "destination": rule.destination]])
    try reopened.setAppBlock(app: rule.app, destination: rule.destination, enabled: false)
    XCTAssertEqual(try reopened.snapshot()["appBlocks"] as? [[String: String]], [])
  }
}
