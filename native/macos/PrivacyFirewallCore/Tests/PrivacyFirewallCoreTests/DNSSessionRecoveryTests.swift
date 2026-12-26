import XCTest

@testable import PrivacyFirewallCore

@MainActor
private final class TestDNSPreferences: DNSPreferences {
  var enabled = false
  var rejectDisable = false
  func enable() async throws { enabled = true }
  func disableIfOwned(markPending: () -> Void) async throws {
    if enabled { markPending() }
    if rejectDisable { throw CocoaError(.fileWriteNoPermission) }
    enabled = false
  }
}

final class DNSSessionRecoveryTests: XCTestCase {
  @MainActor
  func testSessionModesStopAndRecoverWithoutImplicitObservation() async throws {
    let prefs = TestDNSPreferences()
    let monitor = try ConnectionMonitor(preferences: UserDefaults(suiteName: UUID().uuidString)!)
    let session = DNSProxySession(
      monitor: monitor, preferences: prefs, probe: { true }, providerHealth: { (false, 0) })
    for mode in [DNSProxySession.Mode.observeOnly, .blockOnly, .blockAndObserve] {
      await session.enable(mode: mode)
      XCTAssertTrue(prefs.enabled)
      XCTAssertEqual(session.activeMode, mode)
      XCTAssertEqual(session.blockingEnabled, mode != .observeOnly)
      XCTAssertThrowsError(try session.start(using: ObserverInstallation(), mode: .observeOnly))
      if mode == .blockOnly {
        await session.checkHealth(startup: true)
      } else {
        await session.stop()
      }
      XCTAssertNil(session.activeMode)
      XCTAssertFalse(session.blockingEnabled)
      XCTAssertFalse(prefs.enabled)
      XCTAssertNil(monitor.activeMode)
    }
    XCTAssertThrowsError(try monitor.start(mode: "nettopSnapshot", session: .blockOnly))
  }

  @MainActor
  func testOngoingMonitoringAndQuitRetry() async throws {
    let prefs = TestDNSPreferences()
    var resolves = true
    var ready = true
    var failures = 0
    let monitor = try ConnectionMonitor(preferences: UserDefaults(suiteName: UUID().uuidString)!)
    let session = DNSProxySession(
      monitor: monitor, preferences: prefs, probe: { resolves },
      providerHealth: { (ready, failures) })
    for scenario in ["resolver", "provider", "relay"] {
      ready = true
      resolves = true
      failures = 0
      await session.enable(mode: .observeOnly)
      await session.checkHealth(startup: true)
      XCTAssertTrue(prefs.enabled)
      resolves = scenario != "resolver"
      ready = scenario != "provider"
      if scenario == "relay" { failures += 1 }
      await session.checkHealth(startup: false)
      XCTAssertTrue(prefs.enabled)
      if scenario == "relay" { failures += 1 }
      await session.checkHealth(startup: false)
      XCTAssertFalse(prefs.enabled)
      XCTAssertFalse(session.needsCleanup)
      XCTAssertNil(monitor.activeMode)
    }

    await session.enable(mode: .observeOnly)
    prefs.rejectDisable = true
    await session.stop()
    XCTAssertTrue(prefs.enabled)
    XCTAssertTrue(session.needsCleanup)
    prefs.rejectDisable = false
    await session.stop()
    XCTAssertFalse(session.needsCleanup)
    XCTAssertFalse(prefs.enabled)
  }
}
