import CryptoKit
import Foundation

/// Strict uses all three sources. Custom can run with only personal blocks.
public struct ListSettings: Codable, Equatable, Sendable {
  public var custom = false
  public var pro = true
  public var adguard = true
  public var analytics = true
  public var allow: [String] = []
  public var block: [String] = []

  public init() {}

  public func validated() throws -> Self {
    guard allow.count + block.count <= 1000 else { throw ListError.invalidSettings }
    func normalized(_ names: [String]) throws -> [String] {
      try Set(names.map { try Hostname($0).value }).sorted()
    }
    var copy = self
    copy.allow = try normalized(allow)
    copy.block = try normalized(block)
    guard !copy.block.contains("example.com"),
      !copy.block.contains(where: { host in
        copy.allow.contains { host == $0 || host.hasSuffix("." + $0) }
      })
    else { throw ListError.invalidSettings }
    return copy
  }
}

public enum ListError: Error {
  case invalidSettings, invalidList, invalidSignature, invalidRegistry
}

/// The compiler merges equal domains. One byte records all matching sources.
/// Lookup checks only whole DNS labels, independent of the number of rules.
public struct DomainIndex: Sendable {
  static let pro: UInt8 = 1, advertising: UInt8 = 2, tracking: UInt8 = 4
  static let other: UInt8 = 8, exception: UInt8 = 16
  static let adguard = advertising | tracking | other
  public static let maxBytes = 20_000_000
  public let version: Int
  public let signedData: Data
  private let domains: [String: UInt8]
  public var count: Int { domains.count }
  public let proCount: Int
  public let adGuardCount: Int

  public init(signed: Data, key: Data) throws {
    guard signed.count > 64, signed.count <= Self.maxBytes else { throw ListError.invalidList }
    let body = signed.dropFirst(64)
    let verifier = try Curve25519.Signing.PublicKey(rawRepresentation: key)
    guard verifier.isValidSignature(signed.prefix(64), for: body) else {
      throw ListError.invalidSignature
    }
    var rows = body.split(separator: 10).makeIterator()
    guard let header = rows.next(), header.starts(with: "PF1 ".utf8),
      let stamp = Int(String(decoding: header.dropFirst(4), as: UTF8.self)), stamp > 0
    else { throw ListError.invalidList }
    var index: [String: UInt8] = [:]
    var pro = 0
    var adguard = 0
    for row in rows {
      guard row.count <= 256, let separator = row.firstIndex(of: 32),
        let mask = UInt8(String(decoding: row[..<separator], as: UTF8.self)),
        (1...31).contains(mask)
      else { throw ListError.invalidList }
      let domain = String(decoding: row[(separator + 1)...], as: UTF8.self)
      guard domain.contains("."), !domain.hasPrefix("."), !domain.hasSuffix("."),
        !domain.contains(".."), domain.utf8.count <= 253,
        domain.utf8.allSatisfy({
          (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 46
        }),
        index.updateValue(mask, forKey: domain) == nil, index.count <= 600_000
      else { throw ListError.invalidList }
      if mask & Self.pro != 0 { pro += 1 }
      if mask & Self.adguard != 0 { adguard += 1 }
    }
    guard pro > 0, adguard > 0 else { throw ListError.invalidList }
    domains = index
    signedData = signed
    version = stamp
    proCount = pro
    adGuardCount = adguard
  }

  func flags(_ host: String) -> UInt8 { domains[host] ?? 0 }
}

public struct DomainPolicy: Sendable {
  public let settings: ListSettings
  public let index: DomainIndex?
  public var appBlocks = AppBlocks()
  private let allowed: Set<String>
  private let blocked: Set<String>

  public init(index: DomainIndex? = nil, settings: ListSettings = ListSettings()) {
    self.index = index
    self.settings = settings
    allowed = Set(settings.allow)
    blocked = Set(settings.block)
  }

  public enum Decision: Equatable {
    case allow, pass
    case block(String, String, String)
    public var blocks: Bool {
      if case .block = self { return true }
      return false
    }
  }

  /// Callers supply a validated, lowercase hostname. User allows cover the
  /// entire subtree and take priority over both personal and list blocks.
  public func decision(_ host: String) -> Decision {
    var name = host[...]
    var personal: String?
    var pro: String?
    var adguard: (String, UInt8)?
    var exempt = false
    while let dot = name.firstIndex(of: ".") {
      let suffix = String(name)
      if allowed.contains(suffix) { return .allow }
      if personal == nil && blocked.contains(suffix) { personal = suffix }
      let flags = index?.flags(suffix) ?? 0
      if flags & DomainIndex.exception != 0 { exempt = true }
      if flags & DomainIndex.pro != 0 && pro == nil { pro = suffix }
      if flags & DomainIndex.adguard != 0 && adguard == nil { adguard = (suffix, flags) }
      name = name[name.index(after: dot)...]
    }
    if let personal { return .block(personal, "Personal block", "User-defined") }
    if host == DNSBlockingPolicy.canary { return .block(host, "Local test", "User-defined") }
    if (!settings.custom || settings.analytics) && DNSBlockingPolicy.domains.contains(host) {
      return .block(host, "Built-in analytics", "Analytics")
    }
    if let (domain, flags) = adguard, !exempt, !settings.custom || settings.adguard {
      let category =
        flags & DomainIndex.advertising != 0
        ? "Advertising" : flags & DomainIndex.tracking != 0 ? "Tracking" : "Other listed"
      return .block(domain, "AdGuard DNS", category)
    }
    if let pro, !settings.custom || settings.pro {
      return .block(pro, "HaGeZi Pro", "Other listed")
    }
    return .pass
  }

  public func blockedAlias(for host: String, targets: [String]) -> String? {
    guard decision(host) != .allow else { return nil }
    return targets.first { decision($0).blocks }
  }

  func evidence(for host: String) -> FlagRule? {
    guard case .block(let pattern, let source, let category) = decision(host),
      source != "Built-in analytics", source != "Local test"
    else { return nil }
    let url =
      source == "AdGuard DNS"
      ? "https://github.com/AdguardTeam/AdGuardSDNSFilter"
      : source == "HaGeZi Pro" ? "https://github.com/hagezi/dns-blocklists" : nil
    let digest = SHA256.hash(data: Data("\(source)/\(pattern)".utf8))
    return try? FlagRule(
      id: "list:" + Data(digest).base64EncodedString(), pattern: pattern, name: source,
      category: category,
      reason: url == nil
        ? "This domain is on your blocklist."
        : "Matched \(source) in list version \(index?.version ?? 0). A domain match alone cannot establish what data was sent.",
      sourceURL: url, origin: "blocklist")
  }
}
