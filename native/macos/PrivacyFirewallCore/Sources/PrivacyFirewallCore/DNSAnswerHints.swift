import Darwin
import Foundation

/// Tracks outstanding questions on one resolver flow. Only an answer whose ID,
/// resolver, echoed question and type match an outgoing query can supply a hint.
public struct DNSAnswerHints {
  private struct Key: Hashable {
    let resolver: String
    let id: UInt16
  }
  private struct Pending {
    let hostname: String
    let type: UInt16
    let expires: Double
  }
  public struct Address {
    public let hostname: String
    public let ip: String
    public let ttl: Int
  }

  private var pending: [Key: Pending] = [:]
  public init() {}

  public mutating func sent(_ message: Data, resolver: String, now: Double) {
    guard let question = DNSQuestion(message) else { return }
    let key = Key(resolver: resolver, id: question.id)
    pending = pending.filter { $0.value.expires > now }
    guard pending.count < 128 else { return }
    pending[key] = Pending(hostname: question.hostname, type: question.type, expires: now + 15)
  }

  public mutating func received(_ message: Data, resolver: String, now: Double) -> [Address] {
    guard message.count >= 17, message.count <= 65535 else { return [] }
    let bytes = [UInt8](message)
    func word(_ offset: Int) -> Int { Int(bytes[offset]) * 256 + Int(bytes[offset + 1]) }
    guard bytes[2] & 0xFA == 0x80, bytes[3] & 0x0F == 0, word(4) == 1,
      let request = pending[Key(resolver: resolver, id: UInt16(word(0)))], request.expires > now
    else { return [] }
    // Ordinary responses echo the uncompressed original question. Only accept
    // answers that explicitly use that owner (the standard pointer to byte 12).
    var pos = 12
    var labels: [String] = []
    while pos < bytes.count && bytes[pos] != 0 {
      let length = Int(bytes[pos])
      pos += 1
      guard length <= 63, pos + length < bytes.count, pos + length <= 267,
        let label = String(bytes: bytes[pos..<(pos + length)], encoding: .ascii),
        !label.contains(".")
      else { return [] }
      labels.append(label)
      pos += length
    }
    guard labels.joined(separator: ".").lowercased() == request.hostname,
      pos + 5 <= bytes.count, word(pos + 1) == Int(request.type), word(pos + 3) == 1
    else { return [] }
    pending.removeValue(forKey: Key(resolver: resolver, id: UInt16(word(0))))
    pos += 5
    var result: [Address] = []
    for _ in 0..<word(6) {
      guard pos + 12 <= bytes.count, word(pos) == 0xC00C else { return result }
      let type = word(pos + 2)
      let length = word(pos + 10)
      guard pos + 12 + length <= bytes.count else { return [] }
      let ttl = min(60, word(pos + 6) * 65536 + word(pos + 8))
      if word(pos + 4) == 1 && type == Int(request.type) && ttl > 0
        && ((type == 1 && length == 4) || (type == 28 && length == 16))
      {
        var address = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        let ip = bytes.withUnsafeBytes {
          inet_ntop(
            type == 1 ? AF_INET : AF_INET6, $0.baseAddress!.advanced(by: pos + 12),
            &address, socklen_t(address.count))
        }
        if ip != nil {
          result.append(Address(hostname: request.hostname, ip: String(cString: address), ttl: ttl))
        }
      }
      pos += 12 + length
    }
    return result
  }
}
