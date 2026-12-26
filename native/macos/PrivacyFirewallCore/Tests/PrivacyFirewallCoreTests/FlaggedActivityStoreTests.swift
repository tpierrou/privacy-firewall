import Foundation
import XCTest

@testable import PrivacyFirewallCore

final class FlaggedActivityStoreTests: XCTestCase {
  func testArchivePersistsOnlyFlaggedOrBlockedRecordsAndExpiresAndClearsThem() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appendingPathComponent("activity.sqlite")
    let now = Date().timeIntervalSince1970
    var flagged = row("flagged", time: now)
    flagged.flags = [try FlagRule(pattern: "example.com", name: "Example")]
    let blocked = row("blocked", time: now - 60, state: "Refused locally")
    let expired = row(
      "expired", time: now - FlaggedActivityStore.Limits().retention - 1, state: "Refused locally")
    do {
      let store = try FlaggedActivityStore(url: url)
      try store.save([row("ordinary", time: now), flagged, blocked, expired], now: now)
      flagged.lastSeen = now + 1
      try store.save([flagged], now: now + 1)
    }
    let reopened = try FlaggedActivityStore(url: url)
    XCTAssertEqual(try reopened.records(now: now + 1), [flagged, blocked])
    try reopened.clear()
    XCTAssertTrue(try FlaggedActivityStore(url: url).records(now: now + 1).isEmpty)
  }

  func testChangingLimitsPersistsAndTrimsTheArchiveToTheNewestRecords() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appendingPathComponent("activity.sqlite")
    let suite = UUID().uuidString
    let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { preferences.removePersistentDomain(forName: suite) }
    let monitor = try ConnectionMonitor(preferences: preferences, archiveURL: url)
    XCTAssertThrowsError(try monitor.setActivityRecordLimits(recent: 60_001, saved: 30_000))
    try monitor.setActivityRecordLimits(recent: 60_000, saved: 30_000)
    let now = Date().timeIntervalSince1970
    let newer = row("newer", time: now, state: "Refused locally")
    let older = row("older", time: now - 1, state: "Refused locally")
    let archive = try FlaggedActivityStore(url: url)
    try archive.save([older, newer], now: now)
    try monitor.setActivityRecordLimits(
      recent: 45_000, saved: 1, recentMinutes: 720, savedDays: 60, savedMiB: 16)
    XCTAssertEqual(try archive.records(now: now), [newer])
    let reopened = try ConnectionMonitor(preferences: preferences, archiveURL: url)
    let snapshot = try reopened.snapshot()
    XCTAssertEqual(snapshot["capacity"] as? Int, 45_000)
    XCTAssertEqual(snapshot["archiveCapacity"] as? Int, 1)
    XCTAssertEqual(snapshot["retentionSeconds"] as? Double, 43_200)
    XCTAssertEqual(snapshot["archiveDays"] as? Int, 60)
    XCTAssertEqual(snapshot["archiveMiB"] as? Int, 16)
    reopened.clear { XCTAssertTrue($0) }
    XCTAssertEqual(try reopened.snapshot()["capacity"] as? Int, 45_000)
  }

  func testChangingArchiveAgeAndByteBudgetTrimsOnlyTheOldestRows() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = try FlaggedActivityStore(url: dir.appendingPathComponent("activity.sqlite"))
    let now = Date().timeIntervalSince1970
    let day: TimeInterval = 24 * 60 * 60
    let extended = FlaggedActivityStore.Limits(days: 60)
    let old = row("old", time: now - 40 * day, state: "Refused locally")
    try store.save([old], now: now, limits: extended)
    XCTAssertEqual(try store.records(now: now, retention: extended.retention), [old])
    let shorter = FlaggedActivityStore.Limits(days: 7)
    try store.applyLimits(shorter, now: now)
    XCTAssertTrue(try store.records(now: now, retention: extended.retention).isEmpty)

    let name = String(repeating: "x", count: 1024 * 1024)
    let newRows = (0..<9).map { offset in
      ObservedConnection(
        id: "new-\(offset)", source: "dnsProxy",
        appName: name, remoteAddress: "127.0.0.1", remotePort: 53,
        transport: "udp", state: "Refused locally", timestamp: now - Double(offset))
    }
    try store.save(newRows, now: now, limits: extended)
    let reduced = FlaggedActivityStore.Limits(days: 7, mebibytes: 8)
    try store.applyLimits(reduced, now: now)
    let remaining = try store.records(now: now, retention: extended.retention)
    XCTAssertEqual(remaining.map(\.id), Array(newRows.prefix(7)).map(\.id))
  }

  private func row(_ id: String, time: Double, state: String = "Forwarding attempted")
    -> ObservedConnection
  {
    ObservedConnection(
      id: id, source: "dnsProxy", appName: "Example", remoteAddress: "127.0.0.1",
      remotePort: 53, hostname: "example.com", transport: "udp", state: state, timestamp: time)
  }
}
