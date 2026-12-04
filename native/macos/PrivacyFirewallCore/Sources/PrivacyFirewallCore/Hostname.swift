import Foundation

/// An ASCII DNS hostname, never a URL, IP address, or inferred reverse-DNS name.
/// International names must arrive in their ASCII (punycode) representation.
public struct Hostname: Equatable, Hashable, Sendable {
  public let value: String

  public init(_ input: String) throws {
    let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.unicodeScalars.allSatisfy({ $0.isASCII }) else {
      throw ValidationError.invalidHostname
    }
    var candidate = trimmed.lowercased()
    if candidate.hasSuffix(".") {
      candidate.removeLast()
    }
    let labels = candidate.split(separator: ".", omittingEmptySubsequences: false)
    guard !candidate.isEmpty, candidate.utf8.count <= 253, labels.count >= 2,
      labels.allSatisfy(Self.isValidLabel),
      !labels.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } })
    else {
      throw ValidationError.invalidHostname
    }
    value = candidate
  }

  public func matches(_ domain: Hostname, includingSubdomains: Bool) -> Bool {
    value == domain.value || (includingSubdomains && value.hasSuffix("." + domain.value))
  }

  public enum ValidationError: Error {
    case invalidHostname
  }

  private static func isValidLabel(_ label: Substring) -> Bool {
    guard !label.isEmpty, label.utf8.count <= 63,
      !label.hasPrefix("-"), !label.hasSuffix("-")
    else { return false }
    return label.utf8.allSatisfy {
      (97...122).contains($0) || (48...57).contains($0) || $0 == 45
    }
  }
}
