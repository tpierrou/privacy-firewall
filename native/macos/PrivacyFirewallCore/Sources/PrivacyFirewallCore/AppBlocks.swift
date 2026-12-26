import Foundation

/// Exact app–destination pairs. Never match a process name, PID or DNS hint.
public struct AppBlock: Codable, Hashable, Sendable {
  public let app: String
  public let destination: String

  public init(app: String, destination: String) throws {
    guard !app.isEmpty, app.utf8.count <= 255,
      app.rangeOfCharacter(from: .controlCharacters) == nil,
      destination.utf8.count <= 253, !destination.contains("\0")
    else { throw ListError.invalidSettings }
    self.app = app
    self.destination = try canonicalIPAddress(destination) ?? Hostname(destination).value
    guard self.destination != "example.com" else { throw ListError.invalidSettings }
  }
}

public struct AppBlocks: Sendable {
  public let rules: [AppBlock]
  private let apps: [String: Set<String>]

  public init() {
    rules = []
    apps = [:]
  }

  public init(_ rules: [AppBlock]) throws {
    guard rules.count <= 500, Set(rules).count == rules.count else {
      throw ListError.invalidSettings
    }
    var index: [String: Set<String>] = [:]
    for rule in rules {
      guard try AppBlock(app: rule.app, destination: rule.destination) == rule else {
        throw ListError.invalidSettings
      }
      index[rule.destination, default: []].insert(rule.app)
    }
    self.rules = rules
    apps = index
  }

  public init(data: Data) throws {
    guard data.count <= 1_000_000 else { throw ListError.invalidSettings }
    try self.init(JSONDecoder().decode([AppBlock].self, from: data))
  }

  public func targets(host: String?, address: String = "") -> Bool {
    apps[address] != nil || host.map { apps[$0] != nil } == true
  }

  public func blocks(app: String?, host: String?, address: String = "") -> Bool {
    guard let app else { return false }
    return apps[address]?.contains(app) == true || apps[host ?? ""]?.contains(app) == true
  }
}
