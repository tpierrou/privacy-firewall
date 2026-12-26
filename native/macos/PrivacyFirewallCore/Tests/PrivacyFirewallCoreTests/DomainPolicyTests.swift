import CryptoKit
import XCTest

@testable import PrivacyFirewallCore

final class DomainPolicyTests: XCTestCase {
  private let signer = Curve25519.Signing.PrivateKey()
  private var key: Data { signer.publicKey.rawRepresentation }
  private func release(_ version: Int) throws -> Data {
    let payload = Data(
      """
      PF1 \(version)
      1 pro.example
      2 ads.example
      4 pixel.example
      16 allowed.ads.example
      3 both.example
      8 misc.example
      """.utf8)
    return try signer.signature(for: payload) + payload
  }

  func testStrictCustomAndLabelBoundaries() throws {
    let index = try DomainIndex(signed: release(1), key: key)
    var settings = ListSettings()
    settings.pro = false
    settings.analytics = false
    let strict = DomainPolicy(index: index, settings: settings)
    XCTAssertTrue(strict.decision("test.pro.example").blocks)
    XCTAssertTrue(strict.decision("www.google-analytics.com").blocks)
    XCTAssertFalse(strict.decision("notads.example").blocks)
    XCTAssertFalse(strict.decision("ads.example.evil").blocks)
    XCTAssertFalse(strict.decision("test.allowed.ads.example").blocks)
    XCTAssertEqual(strict.evidence(for: "pixel.example")?.category, "Tracking")
    XCTAssertEqual(strict.evidence(for: "ads.example")?.category, "Advertising")
    settings.custom = true
    settings.allow = ["Safe.Ads.Example."]
    settings.block = ["personal.example"]
    let custom = try DomainPolicy(index: index, settings: settings.validated())
    XCTAssertFalse(custom.decision("pro.example").blocks)
    XCTAssertFalse(custom.decision("www.google-analytics.com").blocks)
    XCTAssertTrue(custom.decision("both.example").blocks)
    XCTAssertEqual(custom.decision("test.safe.ads.example"), .allow)
    XCTAssertTrue(custom.decision("app.personal.example").blocks)
    let chain = ["cdn.example", "ads.example", "shared.example"]
    XCTAssertEqual(custom.blockedAlias(for: "news.example", targets: chain), "ads.example")
    XCTAssertNil(custom.blockedAlias(for: "safe.ads.example", targets: chain))
    for invalid in ["https://url.example", "*.example", "example.com", "127.0.0.1"] {
      settings.block = [invalid]
      XCTAssertThrowsError(try settings.validated())
    }
  }

  func testUnreadablePreferencesRequireReviewAndSavePersists() throws {
    let name = UUID().uuidString
    let preferences = try XCTUnwrap(UserDefaults(suiteName: name))
    defer { preferences.removePersistentDomain(forName: name) }
    preferences.set(Data("broken".utf8), forKey: "privacyFirewall.listSettings.v1")
    func snapshot(_ monitor: ConnectionMonitor) throws -> [String: Any] {
      try XCTUnwrap(monitor.snapshot()["lists"] as? [String: Any])
    }
    let monitor = try ConnectionMonitor(preferences: preferences)
    monitor.setListStatus("No update")
    XCTAssertEqual(try snapshot(monitor)["needsReview"] as? Bool, true)
    var settings = ListSettings()
    settings.custom = true
    settings.allow = ["Safe.Example."]
    try monitor.saveLists(
      JSONEncoder().encode(settings), brokers: BrokerRegistry(names: ["site.example": "Site"]))
    let reloaded = try snapshot(ConnectionMonitor(preferences: preferences))
    XCTAssertEqual(reloaded["needsReview"] as? Bool, false)
    XCTAssertEqual(reloaded["brokerCount"] as? Int, 1)
    let options = try XCTUnwrap(reloaded["settings"] as? [String: Any])
    XCTAssertEqual(options["allow"] as? [String], ["safe.example"])
    XCTAssertEqual(options["custom"] as? Bool, true)
  }

  func testRejectsTamperingRollbackAndBrokenCache() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: tmp) }
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    try key.write(to: tmp.appendingPathComponent("public.key"))
    try release(1).write(to: tmp.appendingPathComponent("rules.pfl"))
    func load() throws -> ListStore { try ListStore(resources: tmp, directory: tmp) }
    var store = try load()
    let incomplete = Data("PF1 2\n1 pro.example\n2 ads.example\n".utf8)
    let truncated = try signer.signature(for: incomplete) + incomplete
    XCTAssertThrowsError(try store.install(truncated))
    try truncated.write(to: tmp.appendingPathComponent("active.pfl"))
    XCTAssertEqual(try load().current.version, 1)
    XCTAssertTrue(try store.install(release(2)))
    XCTAssertTrue(try store.install(release(3)))
    var bad = try release(4)
    bad[100] ^= 1
    XCTAssertThrowsError(try store.install(bad))
    XCTAssertEqual(try load().current.version, 3)
    XCTAssertFalse(try store.install(release(1)))
    try store.rollBack()
    XCTAssertEqual(try load().current.version, 2)
    XCTAssertFalse(try store.install(release(3)))
    try bad.write(to: tmp.appendingPathComponent("active.pfl"))
    XCTAssertEqual(try load().current.version, 2)
    try bad.write(to: tmp.appendingPathComponent("previous.pfl"))
    XCTAssertEqual(try load().current.version, 1)
  }

  func testBrokerWebsiteIsExactAndDoesNotBlock() throws {
    let registry = try BrokerRegistry(
      csv: Data(
        """
        Broker ID,Data broker name:,Data broker primary website:
        1,"Broker, Inc",https://www.broker.example/privacy
        2,First,shared.example
        3,Second,shared.example
        """.utf8))
    XCTAssertEqual(registry.names, ["www.broker.example": "Broker, Inc"])
    XCTAssertNil(registry.evidence(for: "api.broker.example"))
    XCTAssertFalse(DomainPolicy().decision("www.broker.example").blocks)
    XCTAssertThrowsError(try BrokerRegistry(csv: Data("bad,header\na,b".utf8)))
    var history = ObservationHistory()
    history.configure(policy: DomainPolicy(), registry: registry, rules: [])
    let record = ObservedConnection(
      id: "1", source: "dnsProxy", appName: "Test", remoteAddress: "",
      remotePort: 53, hostname: "www.broker.example", transport: "udp",
      state: "Forwarding attempted", timestamp: 5)
    let rows = history.ingest([record], rules: [], now: 5)
    XCTAssertEqual(rows.first?.flags.first?.category, "Data broker")
    history.configure(policy: DomainPolicy(), registry: BrokerRegistry(), rules: [])
    XCTAssertTrue(history.values.first!.flags.isEmpty)
  }

  func testBoundedAliasChainAndCorrelation() throws {
    var query = Data([0, 5, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0, 3])
    query += Data("www".utf8) + Data([7]) + Data("example".utf8) + Data([0, 0, 1, 0, 1])
    let question = try XCTUnwrap(DNSQuestion(query))
    var reply = query
    reply[2] = 0x81
    reply[7] = 2
    let targetOffset = UInt8(reply.count + 12)
    reply += Data([192, 12, 0, 5, 0, 1, 0, 0, 0, 1, 0, 6, 3]) + Data("cdn".utf8) + Data([192, 16])
    reply +=
      Data([192, targetOffset, 0, 5, 0, 1, 0, 0, 0, 1, 0, 6, 3]) + Data("ads".utf8)
      + Data([192, 16])
    var aliases = DNSAliases()
    func lookup(_ bytes: Data, resolver: String = "A", now: Double = 2) -> [String]? {
      aliases.sent(question, resolver: "A", recordID: "ID", now: 1)
      return aliases.received(bytes, resolver: resolver, now: now)?.targets
    }
    XCTAssertEqual(lookup(reply), ["cdn.example", "ads.example"])
    XCTAssertNil(lookup(reply, resolver: "B"))
    XCTAssertNil(lookup(reply, now: 20))
    for end in 0..<reply.count { XCTAssertNil(lookup(reply.prefix(end))) }
    var unrelated = reply
    unrelated[13] = 120
    XCTAssertNil(lookup(unrelated))
    reply[reply.count - 1] = 255
    XCTAssertNil(lookup(reply))
  }

  func testLocalReleaseSmoke() throws {
    guard let path = ProcessInfo.processInfo.environment["PF_TEST_LISTS"] else {
      throw XCTSkip("Set PF_TEST_LISTS to test the signed release.")
    }
    let folder = URL(fileURLWithPath: path)
    let start = Date()
    let store = try ListStore(resources: folder, directory: folder)
    print("Verified", store.current.count, "entries in", Date().timeIntervalSince(start), "seconds")
    let policy = DomainPolicy(index: store.current)
    XCTAssertGreaterThan(store.current.count, 100000)
    XCTAssertTrue(policy.decision("ad.doubleclick.net").blocks)
    XCTAssertFalse(policy.decision("example.com").blocks)
    if let csv = ProcessInfo.processInfo.environment["PF_TEST_REGISTRY"] {
      let registry = try BrokerRegistry(csv: Data(contentsOf: URL(fileURLWithPath: csv)))
      print("Unique registry hosts", registry.names.count)
      XCTAssertGreaterThan(registry.names.count, 300)
    }
  }
}
