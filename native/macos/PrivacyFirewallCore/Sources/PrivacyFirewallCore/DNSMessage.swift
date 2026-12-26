import Foundation

/// Reads only the question in an ordinary single-question DNS request. Unsupported
/// wire formats still travel to the original resolver, byte for byte.
public struct DNSQuestion {
  public let id: UInt16
  public let type: UInt16
  public let hostname: String
  private let question: Data

  public init?(_ message: Data) {
    let bytes = [UInt8](message.prefix(272))
    guard message.count <= 65535, bytes.count >= 17, bytes[2] & 0xF8 == 0,
      bytes[4...9].elementsEqual([0, 1, 0, 0, 0, 0])
    else { return nil }
    var cursor = 12
    var labels: [String] = []
    while cursor < bytes.count {
      let length = Int(bytes[cursor])
      cursor += 1
      if length == 0 { break }
      guard length <= 63, cursor + length < bytes.count,
        let label = String(bytes: bytes[cursor..<(cursor + length)], encoding: .ascii),
        label.utf8.allSatisfy({
          (65...90).contains($0) || (97...122).contains($0)
            || (48...57).contains($0) || $0 == 45
        })
      else { return nil }
      labels.append(label)
      cursor += length
    }
    guard cursor + 4 <= bytes.count, bytes[cursor + 2] == 0, bytes[cursor + 3] == 1,
      let host = try? Hostname(labels.joined(separator: "."))
    else { return nil }
    id = UInt16(bytes[0]) << 8 | UInt16(bytes[1])
    type = UInt16(bytes[cursor]) << 8 | UInt16(bytes[cursor + 1])
    hostname = host.value
    question = Data(message.prefix(cursor + 4))
  }

  /// REFUSED, zero answers, preserve transaction ID, RD, CD and the exact question.
  /// No fabricated addresses and no negative-cache TTL.
  public func refusal() -> Data {
    var bytes = Array(question)
    bytes[2] = 0x80 | (bytes[2] & 1)
    bytes[3] = 0x05 | (bytes[3] & 0x10)
    bytes[6..<12] = ArraySlice(repeating: 0, count: 6)
    return Data(bytes)
  }
}

/// DNS over TCP uses a two-byte length before each message. A read may end
/// mid-prefix, mid-message, or include several messages.
public struct DNSStreamFrames {
  private var pending = Data()
  public init() {}

  public mutating func consume(_ data: Data, handle: (Data) -> Void) {
    pending.append(data)
    while pending.count >= 2 {
      let prefix = pending.prefix(2)
      let length = Int(prefix.first!) * 256 + Int(prefix.last!)
      guard pending.count >= 2 + length else { return }
      let message = Data(pending.dropFirst(2).prefix(length))
      pending.removeFirst(2 + length)
      handle(message)
    }
  }

  public var hasPartialMessage: Bool { !pending.isEmpty }

  public static func frame(_ message: Data) -> Data {
    precondition(message.count <= 65535)
    return Data([UInt8(message.count >> 8), UInt8(truncatingIfNeeded: message.count)]) + message
  }
}

public enum DNSBlockingPolicy {
  public static let canary = "blocked.privacy-firewall.test"
  public static let domains: Set<String> = [
    canary, "www.google-analytics.com", "region1.google-analytics.com",
    "api2.amplitude.com", "api.eu.amplitude.com", "api.mixpanel.com",
  ]
}
