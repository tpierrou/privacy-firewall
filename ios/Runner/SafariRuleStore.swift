import Foundation

/// The extension reads the active file on each reload. Keep a journal until
/// Safari accepts the change, including across termination of the host app.
@MainActor
final class SafariRuleStore {
  private var updating = false

  func update(_ data: Data, at file: URL, reload: () async throws -> Void) async throws {
    guard !updating else { throw StoreError.updateInProgress }
    updating = true
    defer { updating = false }
    let journal = file.appendingPathExtension("previous")
    let files = FileManager.default
    func restore() throws {
      let previous = try Data(contentsOf: journal)
      if !previous.isEmpty {
        try previous.write(to: file, options: .atomic)
      } else if files.fileExists(atPath: file.path) {
        try files.removeItem(at: file)  // Use the extension's bundled rules.
      }
    }

    if files.fileExists(atPath: journal.path) {
      try restore()
    }
    let previous = files.fileExists(atPath: file.path) ? try Data(contentsOf: file) : Data()
    try previous.write(to: journal, options: .atomic)
    do {
      try data.write(to: file, options: .atomic)
      try await reload()
    } catch {
      try restore()
      try await reload()
      try files.removeItem(at: journal)
      throw error
    }
    try files.removeItem(at: journal)
  }

  enum StoreError: Error { case updateInProgress }
}
