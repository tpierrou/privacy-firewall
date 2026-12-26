import Foundation

/// A verified bundled snapshot is the recovery floor. The cache holds the
/// current release and one previous release. Never trust a cached file by name.
public struct ListStore: Sendable {
  let key: Data
  let directory: URL
  let bundled: DomainIndex
  public private(set) var current: DomainIndex
  private var active: URL { directory.appendingPathComponent("active.pfl") }
  private var previous: URL { directory.appendingPathComponent("previous.pfl") }
  private var rejected: URL { directory.appendingPathComponent("rejected") }

  public init(resources: URL, directory: URL) throws {
    key = try Data(contentsOf: resources.appendingPathComponent("public.key"))
    self.directory = directory
    bundled = try Self.load(resources.appendingPathComponent("rules.pfl"), key: key)
    current = bundled
    for url in [active, previous] {
      if let candidate = try? Self.load(url, key: key), candidate.version >= bundled.version,
        hasExpectedCoverage(candidate), candidate.version != rejectedVersion
      {
        current = candidate
        break
      }
    }
  }

  private static func load(_ file: URL, key: Data) throws -> DomainIndex {
    let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    guard size > 64 && size <= DomainIndex.maxBytes else { throw ListError.invalidList }
    return try DomainIndex(signed: Data(contentsOf: file), key: key)
  }

  private var rejectedVersion: Int {
    (try? String(contentsOf: rejected, encoding: .utf8)).flatMap(Int.init) ?? 0
  }

  private func hasExpectedCoverage(_ index: DomainIndex) -> Bool {
    index.proCount >= bundled.proCount / 2 && index.adGuardCount >= bundled.adGuardCount / 2
  }

  public mutating func install(_ data: Data) throws -> Bool {
    try installVerified(DomainIndex(signed: data, key: key))
  }

  mutating func installVerified(_ next: DomainIndex) throws -> Bool {
    guard next.version > max(current.version, rejectedVersion) else { return false }
    guard hasExpectedCoverage(next) else { throw ListError.invalidList }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try current.signedData.write(to: previous, options: .atomic)
    try next.signedData.write(to: active, options: .atomic)
    current = next
    return true
  }

  public mutating func rollBack() throws {
    guard current.version > bundled.version else { return }
    let prior = try? Self.load(previous, key: key)
    let fallback =
      prior.flatMap {
        (hasExpectedCoverage($0) && $0.version >= bundled.version && $0.version < current.version)
          ? $0 : nil
      } ?? bundled
    try String(current.version).write(to: rejected, atomically: true, encoding: .utf8)
    try fallback.signedData.write(to: active, options: .atomic)
    current = fallback
  }
}

/// No cookies, credentials, per-domain requests or activity identifiers.
public enum ListDownload {
  public static func read(_ url: URL, limit: Int) async throws -> Data {
    guard url.scheme == "https", url.user == nil, url.password == nil else {
      throw ListError.invalidList
    }
    let config = URLSessionConfiguration.ephemeral
    config.httpShouldSetCookies = false
    config.urlCredentialStorage = nil
    config.timeoutIntervalForResource = 90
    let session = URLSession(configuration: config)
    defer { session.invalidateAndCancel() }
    let (bytes, response) = try await session.bytes(from: url)
    guard let http = response as? HTTPURLResponse, http.statusCode == 200,
      http.url?.scheme == "https", http.expectedContentLength <= limit
    else { throw ListError.invalidList }
    var data = Data()
    for try await byte in bytes {
      guard data.count < limit else { throw ListError.invalidList }
      data.append(byte)
    }
    return data
  }
}
