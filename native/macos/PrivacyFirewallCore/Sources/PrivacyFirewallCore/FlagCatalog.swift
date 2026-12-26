import Darwin
import Foundation

public struct FlagRule: Codable, Equatable, Sendable {
  public let id: String
  public let kind: String
  public let pattern: String
  public let includesSubdomains: Bool
  public let name: String
  public let category: String
  public let reason: String
  public let sourceURL: String?
  public let origin: String

  public init(
    id: String = UUID().uuidString, pattern: String, name: String,
    category: String = "User-defined", reason: String = "Flagged by you; not a malware verdict.",
    sourceURL: String? = nil, origin: String = "user", includesSubdomains: Bool = true
  ) throws {
    guard !id.isEmpty, id.count <= 100, !name.trimmingCharacters(in: .whitespaces).isEmpty,
      name.count <= 100, reason.count <= 600, category.count <= 80,
      ["user", "providerDocumentation", "blocklist", "registry"].contains(origin)
    else { throw FlagError.invalidRule }
    if let ip = canonicalIPAddress(pattern) {
      self.kind = "ip"
      self.pattern = ip
    } else {
      self.kind = "domain"
      self.pattern = try Hostname(pattern).value
    }
    self.id = id
    self.name = name
    self.category = category
    self.reason = reason
    self.sourceURL = sourceURL
    self.origin = origin
    self.includesSubdomains = self.kind == "domain" && includesSubdomains
  }

  public func matches(hostname: String?, ipAddress: String) -> Bool {
    if kind == "ip" { return canonicalIPAddress(ipAddress) == pattern }
    guard let hostname, let candidate = try? Hostname(hostname),
      let domain = try? Hostname(pattern)
    else { return false }
    return candidate.matches(domain, includingSubdomains: includesSubdomains)
  }

  public func validated() throws -> FlagRule {
    let result = try FlagRule(
      id: id, pattern: pattern, name: name, category: category, reason: reason,
      sourceURL: sourceURL, origin: origin, includesSubdomains: includesSubdomains)
    guard result.kind == kind else { throw FlagError.invalidRule }
    return result
  }

  public enum FlagError: Error { case invalidRule }
}

/// Literal parsing only. Never resolves a domain, performs reverse DNS, or
/// associates a domain with another tenant on a shared CDN address.
public func canonicalIPAddress(_ input: String) -> String? {
  let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
  guard value.utf8.count <= 64, !value.contains("%") else { return nil }
  var v4 = in_addr()
  if value.withCString({ inet_pton(AF_INET, $0, &v4) }) == 1 {
    var output = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
    guard inet_ntop(AF_INET, &v4, &output, socklen_t(output.count)) != nil else { return nil }
    return String(cString: output)
  }
  var v6 = in6_addr()
  guard value.withCString({ inet_pton(AF_INET6, $0, &v6) }) == 1 else { return nil }
  let bytes = withUnsafeBytes(of: v6) { Array($0) }
  if bytes.prefix(10).allSatisfy({ $0 == 0 }), bytes[10] == 255, bytes[11] == 255 {
    return bytes.suffix(4).map(String.init).joined(separator: ".")
  }
  var output = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
  guard inet_ntop(AF_INET6, &v6, &output, socklen_t(output.count)) != nil else { return nil }
  return String(cString: output)
}

public enum StarterFlagCatalog {
  public static let version = "2026-11-04.1"

  /// Independently authored records of endpoints documented by their providers.
  /// Not a copied blocklist, comprehensive tracker database, or malware list.
  public static func rules() throws -> [FlagRule] {
    let google =
      "https://developers.google.com/analytics/devguides/collection/protocol/ga4/reference"
    let amplitude = "https://www.amplitude.com/docs/apis/analytics/http-v2"
    return try [
      ("www.google-analytics.com", "Google Analytics", google),
      ("region1.google-analytics.com", "Google Analytics", google),
      ("api2.amplitude.com", "Amplitude", amplitude),
      ("api.eu.amplitude.com", "Amplitude", amplitude),
      (
        "api.mixpanel.com", "Mixpanel",
        "https://mixpanel.github.io/mixpanel-php/classes/Mixpanel.html"
      ),
    ].map { domain, company, source in
      try FlagRule(
        id: "starter:\(domain)", pattern: domain, name: company, category: "Analytics",
        reason:
          "The provider documents this host for analytics/event collection. A connection alone does not reveal its contents or establish improper tracking.",
        sourceURL: source, origin: "providerDocumentation", includesSubdomains: false)
    }
  }
}
