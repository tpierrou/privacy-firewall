import Foundation

/// Per flow. Ignore unrelated records, stale replies and unsupported encodings.
/// Only the chain rooted at the echoed question can change a DNS decision.
public struct DNSAliases {
  private struct Key: Hashable {
    let resolver: String
    let id: UInt16
  }
  private struct Request {
    let question: DNSQuestion
    let recordID: String
    let expires: Double
  }
  private var pending: [Key: Request] = [:]
  public init() {}

  public mutating func sent(
    _ question: DNSQuestion, resolver: String, recordID: String,
    now: Double = ProcessInfo.processInfo.systemUptime
  ) {
    pending = pending.filter { $0.value.expires > now }
    guard pending.count < 128 else { return }
    pending[Key(resolver: resolver, id: question.id)] =
      Request(question: question, recordID: recordID, expires: now + 15)
  }

  public mutating func received(
    _ data: Data, resolver: String,
    now: Double = ProcessInfo.processInfo.systemUptime
  )
    -> (question: DNSQuestion, recordID: String, targets: [String])?
  {
    guard (17...65535).contains(data.count) else { return nil }
    let bytes = [UInt8](data)
    func word(_ i: Int) -> Int { Int(bytes[i]) * 256 + Int(bytes[i + 1]) }
    let key = Key(resolver: resolver, id: UInt16(word(0)))
    guard let request = pending[key], request.expires > now,
      bytes[2] & 0xfa == 0x80, bytes[3] & 15 == 0, word(4) == 1, word(6) <= 128
    else { return nil }
    var cursor = 12
    guard Self.name(bytes, &cursor) == request.question.hostname, cursor + 4 <= bytes.count,
      word(cursor) == request.question.type, word(cursor + 2) == 1
    else { return nil }
    pending[key] = nil
    cursor += 4
    var aliases: [String: String] = [:]
    for _ in 0..<word(6) {
      guard let owner = Self.name(bytes, &cursor), cursor + 10 <= bytes.count else { return nil }
      let end = cursor + 10 + word(cursor + 8)
      guard end <= bytes.count else { return nil }
      if word(cursor) == 5 && word(cursor + 2) == 1 {
        cursor += 10
        guard let target = Self.name(bytes, &cursor), cursor == end,
          aliases.updateValue(target, forKey: owner) == nil
        else { return nil }
      }
      cursor = end
    }
    var targets: [String] = []
    var current = request.question.hostname
    while let target = aliases[current] {
      guard targets.count < 16, !targets.contains(target) else { return nil }
      targets.append(target)
      current = target
    }
    return targets.isEmpty ? nil : (request.question, request.recordID, targets)
  }

  private static func name(_ bytes: [UInt8], _ cursor: inout Int) -> String? {
    var position = cursor
    var resume: Int?
    var labels: [String] = []
    var length = 0
    var jumps = 0
    while position < bytes.count {
      let size = Int(bytes[position])
      if size == 0 {
        cursor = resume ?? (position + 1)
        return try? Hostname(labels.joined(separator: ".")).value
      }
      if size >= 192 {
        guard position + 1 < bytes.count, jumps < 16 else { return nil }
        let offset = (size & 63) * 256 + Int(bytes[position + 1])
        guard offset >= 12, offset < position else { return nil }
        if resume == nil { resume = position + 2 }
        position = offset
        jumps += 1
        continue
      }
      position += 1
      length += size + 1
      guard size <= 63, length <= 254, position + size < bytes.count,
        let label = String(bytes: bytes[position..<(position + size)], encoding: .ascii),
        label.utf8.allSatisfy({
          (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45
        })
      else { return nil }
      labels.append(label)
      position += size
    }
    return nil
  }
}
