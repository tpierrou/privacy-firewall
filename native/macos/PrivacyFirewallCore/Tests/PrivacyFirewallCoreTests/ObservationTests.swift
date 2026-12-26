import Foundation
import XCTest

@testable import PrivacyFirewallCore

final class ObservationTests: XCTestCase {
  func testCSVHandlesProcessNamesIPv4IPv6QUICAndListeners() throws {
    let csv = """
      ,state,bytes_in,bytes_out,
      "Browser, Helper.42",,0,0,
      tcp4 192.0.2.1:5000<->198.51.100.2:443,Established,2,3,
      tcp6 ::1.5001<->2001:db8::1.443,Established,1,2,
      quic6 ::1.5002<->2001:db8::2.443,,1,2,
      tcp4 *:8000<->*:*,Listen,,,
      udp4 *:5003<->*:*,0,0,
      malformed header
      tcp4 192.0.2.1:5000<->198.51.100.3:443,Established,2,3,
      """
    let rows = try NettopSampler.parse(csv, timestamp: 100)
    XCTAssertEqual(rows.count, 3)
    XCTAssertTrue(rows.allSatisfy { $0.pid == 42 && $0.appName == "Browser, Helper" })
    XCTAssertEqual(rows[0].remoteAddress, "198.51.100.2")
    XCTAssertEqual(rows[1].remoteAddress, "2001:db8::1")
    XCTAssertEqual(rows[2].transport, "quic6")
    XCTAssertTrue(rows.allSatisfy { $0.hostname == nil && $0.flags.isEmpty })
  }

  func testParserRequiresHeaderAndRejectsNonLiteralRemoteNames() throws {
    XCTAssertThrowsError(try NettopSampler.parse("unrecognized output"))
    let csv = ",state,\nApp.1,,\ntcp4 127.0.0.1:1<->api2.amplitude.com:443,Established,\n"
    XCTAssertTrue(try NettopSampler.parse(csv).isEmpty)
  }

  func testParserRespectsColumnOrderAndUnconnectedSockets() throws {
    let csv =
      ",bytes_in,state,bytes_out,\nApp.5,,,\ntcp4 127.0.0.1:1<->127.0.0.1:2,0,Established,0,\nudp6 *.*<->*.*,0,,0,\n"
    let rows = try NettopSampler.parse(csv)
    XCTAssertEqual(rows.count, 1)
    XCTAssertEqual(rows[0].state, "Established")
  }

  func testFlagsNeverInferDomainFromAnIPAddress() throws {
    let rule = try FlagRule(pattern: "example.com", name: "Review")
    XCTAssertTrue(rule.matches(hostname: "ads.example.com", ipAddress: "192.0.2.1"))
    XCTAssertFalse(rule.matches(hostname: "notexample.com", ipAddress: "192.0.2.1"))
    XCTAssertFalse(rule.matches(hostname: nil, ipAddress: "192.0.2.1"))
    XCTAssertThrowsError(try FlagRule(pattern: "https://example.com/path", name: "Review"))
    XCTAssertThrowsError(try FlagRule(pattern: "example.com", name: ""))
  }

  func testIPFlagsCanonicalizeIPv6AndMatchOnlyExactAddress() throws {
    let rule = try FlagRule(pattern: "2001:0DB8:0000:0000:0000:0000:0000:0001", name: "Endpoint")
    XCTAssertEqual(rule.pattern, "2001:db8::1")
    XCTAssertEqual(rule.kind, "ip")
    XCTAssertTrue(rule.matches(hostname: nil, ipAddress: "2001:db8::1"))
    XCTAssertFalse(rule.matches(hostname: nil, ipAddress: "2001:db8::2"))
    XCTAssertNil(canonicalIPAddress("https://192.0.2.1"))
  }

  func testStarterCatalogHasProvenanceAndNoTestOrIPRules() throws {
    let rules = try StarterFlagCatalog.rules()
    XCTAssertEqual(rules.count, 5)
    XCTAssertEqual(Set(rules.map(\.id)).count, 5)
    XCTAssertTrue(
      rules.allSatisfy {
        $0.sourceURL?.hasPrefix("https://") == true && $0.origin == "providerDocumentation"
          && $0.kind == "domain"
      })
    XCTAssertFalse(rules.contains { $0.pattern.hasSuffix("example.com") })
  }

  func testIPv4MappedIPv6UsesTheSameLiteralIPFlag() throws {
    let flag = try FlagRule(pattern: "192.0.2.1", name: "Endpoint")
    XCTAssertEqual(canonicalIPAddress("::ffff:192.0.2.1"), "192.0.2.1")
    XCTAssertTrue(flag.matches(hostname: nil, ipAddress: "::ffff:c000:201"))
  }

  func testInvalidSavedFlagConfigurationIsNotSilentlyOverwritten() throws {
    let suite = "PrivacyFirewallTests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let corrupt = Data("invalid-test-only-json".utf8)
    defaults.set(corrupt, forKey: "privacyFirewall.userFlagRules.v1")
    let monitor = try ConnectionMonitor(preferences: defaults)
    XCTAssertNotNil(try monitor.snapshot()["lastError"] as? String)
    XCTAssertThrowsError(try monitor.addFlag(pattern: "example.com", name: "Test"))
    XCTAssertEqual(defaults.data(forKey: "privacyFirewall.userFlagRules.v1"), corrupt)
  }

  func testRepeatedSamplesUpdateOneConnectionNotHTTPRequestCount() throws {
    var history = ObservationHistory()
    let flags = [try FlagRule(pattern: "192.0.2.1", name: "Investigate")]
    history.ingest([row("one", timestamp: 100)], rules: flags, now: 100)
    history.ingest([row("one", timestamp: 103)], rules: flags, now: 103)
    XCTAssertEqual(history.values.count, 1)
    XCTAssertEqual(history.values[0].firstSeen, 100)
    XCTAssertEqual(history.values[0].lastSeen, 103)
    XCTAssertEqual(history.values[0].flags.count, 1)
    history.reclassify(rules: [])
    XCTAssertTrue(history.values[0].flags.isEmpty)
  }

  func testCachedClassificationTracksNewHostnameAndChangedRules() throws {
    var history = ObservationHistory()
    let rules = [try FlagRule(pattern: "analytics.example", name: "Analytics")]
    func record(_ host: String?) -> ObservedConnection {
      ObservedConnection(
        id: "one", source: "networkExtension", appName: "test",
        remoteAddress: "192.0.2.10", remotePort: 443, hostname: host,
        transport: "tcp", state: "observed", timestamp: 100)
    }
    history.ingest([record(nil)], rules: rules, now: 100)
    history.ingest([record("analytics.example")], rules: rules, now: 101)
    XCTAssertEqual(history.values.first?.flags, rules)
    history.ingest([record("analytics.example")], rules: [], now: 102)
    XCTAssertEqual(history.values.first?.flags, [])
    XCTAssertFalse(DNSBlockingPolicy.domains.contains("analytics.example"))
  }

  func testRecentHistoryKeepsTheNewestThirtyThousandRecords() {
    var history = ObservationHistory()
    let rows = (0...30_000).map { row(String(format: "%05d", $0), timestamp: 100) }
    history.ingest(rows, rules: [], now: 100)
    XCTAssertEqual(history.values.count, 30_000)
    XCTAssertEqual(history.values.first?.id, "00001")
    XCTAssertEqual(history.evictedRecords, 1)
    history.prune(now: 21_700)
    XCTAssertEqual(history.values.count, 30_000)
    history.prune(now: 21_701)
    XCTAssertTrue(history.values.isEmpty)
  }

  func testShorteningRecentRetentionImmediatelyRemovesOldRecords() {
    var history = ObservationHistory()
    history.ingest([row("old", timestamp: 0), row("new", timestamp: 4000)], rules: [], now: 4000)
    history.applyLimits(capacity: 30_000, retention: 30 * 60, now: 4000)
    XCTAssertEqual(history.values.map(\.id), ["new"])
    XCTAssertEqual(history.retention, 1800)
  }

  func testHistoryCapacityAndRetentionAreBounded() {
    var history = ObservationHistory(capacity: 2, retention: 10)
    history.ingest(
      [row("a", timestamp: 100), row("b", timestamp: 101), row("c", timestamp: 102)], rules: [],
      now: 102)
    XCTAssertEqual(history.values.map(\.id), ["b", "c"])
    XCTAssertEqual(history.evictedRecords, 1)
    history.prune(now: 113)
    XCTAssertTrue(history.values.isEmpty)
  }

  func testObserverBufferRequiresSubscriberAndIsolatesUsers() {
    let buffer = PerUserObservationBuffer(capacity: 3)
    buffer.append(row("unsubscribed", timestamp: 100), uid: 501)
    buffer.register(uid: 501)
    buffer.register(uid: 502)
    buffer.append(row("first", timestamp: 100), uid: 501)
    buffer.append(row("other-user", timestamp: 100), uid: 502)
    XCTAssertEqual(buffer.snapshot(uid: 501, now: 100).connections.map(\.id), ["first"])
    XCTAssertEqual(buffer.snapshot(uid: 502, now: 100).connections.map(\.id), ["other-user"])
    XCTAssertTrue(buffer.snapshot(uid: 0, now: 100).connections.isEmpty)
    buffer.unregister(uid: 501)
    XCTAssertTrue(buffer.snapshot(uid: 501, now: 100).connections.isEmpty)
  }

  func testObserverLossesAndReferenceCountDoNotCrossUserBoundary() {
    let buffer = PerUserObservationBuffer(capacity: 1)
    buffer.register(uid: 501)
    buffer.register(uid: 501)
    buffer.register(uid: 502)
    buffer.append(row("a", timestamp: 100), uid: 501)
    buffer.append(row("b", timestamp: 100), uid: 502)
    XCTAssertEqual(buffer.snapshot(uid: 501, now: 100).evictedRecords, 1)
    XCTAssertEqual(buffer.snapshot(uid: 502, now: 100).evictedRecords, 0)
    buffer.unregister(uid: 501)
    XCTAssertTrue(buffer.hasSubscriber(uid: 501))
    buffer.unregister(uid: 501)
    XCTAssertFalse(buffer.hasSubscriber(uid: 501))
  }

  func testAuditTokenIdentityRejectsMissingOrShortTokens() {
    XCTAssertNil(FlowAuditIdentity(token: nil))
    XCTAssertNil(FlowAuditIdentity(token: Data(repeating: 0, count: 31)))
    let fields: [UInt32] = [0, 501, 20, 501, 20, 42, 0, 0]
    let data = fields.withUnsafeBytes { Data($0) }
    XCTAssertEqual(FlowAuditIdentity(token: data)?.uid, 501)
    XCTAssertEqual(FlowAuditIdentity(token: data)?.pid, 42)
  }

  func testUserFlagsPersistButActivityDoesNot() throws {
    let suite = "PrivacyFirewallTests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let monitor = try ConnectionMonitor(preferences: defaults)
    let id = try monitor.addFlag(pattern: "127.0.0.1", name: "Local test", category: "Data broker")
    let restored = try ConnectionMonitor(preferences: defaults)
    let snapshot = try restored.snapshot()
    let rules = try XCTUnwrap(snapshot["rules"] as? [[String: Any]])
    XCTAssertTrue(
      rules.contains { $0["id"] as? String == id && $0["category"] as? String == "Data broker" })
    XCTAssertEqual((snapshot["connections"] as? [Any])?.count, 0)
    try restored.removeFlag(id: id)
    XCTAssertEqual((try restored.snapshot()["rules"] as? [Any])?.count, 5)
  }

  private func row(_ id: String, timestamp: Double) -> ObservedConnection {
    ObservedConnection(
      id: id, source: "nettopSnapshot", appName: "Test app", pid: 42,
      remoteAddress: "192.0.2.1", remotePort: 443, transport: "tcp4", state: "Established",
      timestamp: timestamp)
  }
}
