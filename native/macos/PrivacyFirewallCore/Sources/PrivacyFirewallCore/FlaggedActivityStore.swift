import Foundation
import SQLite3

/// Called only on the monitor's state queue. SQLite reuses freed pages.
final class FlaggedActivityStore {
  struct Limits {
    static let maximumCapacity = 30_000
    static let daysRange = 1...90
    static let mebibytesRange = 8...128

    var capacity = 10_000
    var days = 30
    var mebibytes = 32

    var retention: TimeInterval { Double(days) * 24 * 60 * 60 }
    var bytes: Int { mebibytes * 1024 * 1024 }
  }

  private let database: OpaquePointer
  private let encoder = JSONEncoder()
  private let decoder = JSONDecoder()

  init(url: URL) throws {
    let directory = url.deletingLastPathComponent()
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    // Create the file with owner-only permissions before SQLite opens it.
    if !FileManager.default.fileExists(atPath: url.path) {
      guard
        FileManager.default.createFile(
          atPath: url.path, contents: nil,
          attributes: [.posixPermissions: 0o600])
      else { throw StoreError.unavailable }
    }
    var file = url
    var resources = URLResourceValues()
    resources.isExcludedFromBackup = true
    try? file.setResourceValues(resources)
    var handle: OpaquePointer?
    guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK,
      let handle
    else {
      sqlite3_close(handle)
      throw StoreError.unavailable
    }
    database = handle
    do {
      try execute("PRAGMA secure_delete = ON")
      try execute(
        """
        CREATE TABLE IF NOT EXISTS activity (
          id TEXT PRIMARY KEY, seen REAL NOT NULL, payload BLOB NOT NULL
        );
        CREATE INDEX IF NOT EXISTS activity_seen ON activity(seen DESC, id DESC);
        """)
    } catch {
      sqlite3_close(handle)
      throw error
    }
  }

  deinit { sqlite3_close(database) }

  func save(_ records: [ObservedConnection], now: Double, limits: Limits = Limits()) throws {
    guard !records.isEmpty else { return }
    try transaction {
      try withStatement(
        """
        INSERT INTO activity VALUES (?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET seen = excluded.seen, payload = excluded.payload
        WHERE excluded.seen >= activity.seen
        """
      ) { statement in
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for record in records where record.isFlaggedOrBlocked {
          let data = try encoder.encode(record)
          try check(sqlite3_bind_text(statement, 1, record.id, -1, transient), SQLITE_OK)
          try check(sqlite3_bind_double(statement, 2, record.lastSeen), SQLITE_OK)
          try data.withUnsafeBytes { bytes in
            try check(
              sqlite3_bind_blob(statement, 3, bytes.baseAddress, Int32(bytes.count), transient),
              SQLITE_OK)
          }
          try check(sqlite3_step(statement), SQLITE_DONE)
          try check(sqlite3_reset(statement), SQLITE_OK)
        }
      }
      try enforce(limits, now: now)
    }
  }

  func applyLimits(_ limits: Limits, now: Double) throws {
    try transaction { try enforce(limits, now: now) }
  }

  private func enforce(_ limits: Limits, now: Double) throws {
    try prune(now: now, retention: limits.retention)
    try trim(to: limits.capacity)
    let overBudget = try withStatement("SELECT COALESCE(SUM(length(payload)), 0) FROM activity") {
      try check(sqlite3_step($0), SQLITE_ROW)
      return sqlite3_column_int64($0, 0) > limits.bytes
    }
    if overBudget {
      try withStatement(
        """
        DELETE FROM activity WHERE id IN (
          SELECT id FROM (
            SELECT id, SUM(length(payload)) OVER (ORDER BY seen DESC, id DESC) AS bytes
            FROM activity
          ) WHERE bytes > ?
        )
        """
      ) {
        try check(sqlite3_bind_int64($0, 1, Int64(limits.bytes)), SQLITE_OK)
        try check(sqlite3_step($0), SQLITE_DONE)
      }
    }
  }

  private func transaction(_ changes: () throws -> Void) throws {
    try execute("BEGIN IMMEDIATE")
    do {
      try changes()
      try execute("COMMIT")
    } catch {
      try? execute("ROLLBACK")
      throw error
    }
  }

  private func trim(to capacity: Int) throws {
    try withStatement(
      """
      DELETE FROM activity WHERE id IN (
        SELECT id FROM activity ORDER BY seen DESC, id DESC LIMIT -1 OFFSET ?
      )
      """
    ) {
      try check(sqlite3_bind_int64($0, 1, Int64(capacity)), SQLITE_OK)
      try check(sqlite3_step($0), SQLITE_DONE)
    }
  }

  func prune(now: Double, retention: TimeInterval) throws {
    try withStatement("DELETE FROM activity WHERE seen < ?") {
      try check(sqlite3_bind_double($0, 1, now - retention), SQLITE_OK)
      try check(sqlite3_step($0), SQLITE_DONE)
    }
  }

  func records(now: Double, retention: TimeInterval = Limits().retention) throws
    -> [ObservedConnection]
  {
    try prune(now: now, retention: retention)
    return try withStatement("SELECT payload FROM activity ORDER BY seen DESC, id DESC") {
      statement in
      var records: [ObservedConnection] = []
      var result = sqlite3_step(statement)
      while result == SQLITE_ROW {
        guard let bytes = sqlite3_column_blob(statement, 0) else { throw StoreError.unavailable }
        let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 0)))
        records.append(try decoder.decode(ObservedConnection.self, from: data))
        result = sqlite3_step(statement)
      }
      try check(result, SQLITE_DONE)
      return records
    }
  }

  func clear() throws { try execute("DELETE FROM activity") }

  private func execute(_ sql: String) throws {
    try check(sqlite3_exec(database, sql, nil, nil, nil), SQLITE_OK)
  }

  private func withStatement<T>(_ sql: String, _ body: (OpaquePointer) throws -> T) throws -> T {
    var statement: OpaquePointer?
    defer { sqlite3_finalize(statement) }
    try check(sqlite3_prepare_v2(database, sql, -1, &statement, nil), SQLITE_OK)
    guard let statement else { throw StoreError.unavailable }
    return try body(statement)
  }

  private func check(_ actual: Int32, _ expected: Int32) throws {
    guard actual == expected else { throw StoreError.unavailable }
  }

  enum StoreError: Error { case unavailable }
}
