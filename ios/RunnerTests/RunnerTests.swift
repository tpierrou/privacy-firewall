import Foundation
import XCTest

@testable import Runner

final class RunnerTests: XCTestCase {
  @MainActor
  func testRejectedRulesRestoreLastWorkingFileBeforeReload() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent("blockerList.json")
    let previous = Data("[{}]".utf8)
    let candidate = Data("[1]".utf8)
    try previous.write(to: file)
    var reads: [Data] = []
    do {
      try await SafariRuleStore().update(candidate, at: file) {
        reads.append(try Data(contentsOf: file))
        if reads.count == 1 { throw CocoaError(.fileReadCorruptFile) }
      }
      XCTFail("Expected the update error")
    } catch {
      XCTAssertEqual(reads, [candidate, previous])
      XCTAssertEqual(try Data(contentsOf: file), previous)
    }
  }
}
