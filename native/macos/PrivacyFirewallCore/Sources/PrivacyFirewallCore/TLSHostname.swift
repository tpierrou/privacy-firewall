import Foundation

/// Extracts a hostname only from a complete, cleartext TLS ClientHello in one
/// record. ECH (including GREASE) makes the visible outer name unreliable.
public enum TLSHostname {
  public static func parse(_ data: Data) -> String? {
    let bytes = Array(data.prefix(16_389))
    var cursor = 0
    var end = bytes.count
    func number(_ width: Int) -> Int? {
      guard cursor + width <= end else { return nil }
      var value = 0
      for byte in bytes[cursor..<(cursor + width)] { value = value * 256 + Int(byte) }
      cursor += width
      return value
    }
    func skip(_ count: Int?) -> Bool {
      guard let count, cursor + count <= end else { return false }
      cursor += count
      return true
    }
    guard number(1) == 22, number(1) == 3, skip(1),
      let recordLength = number(2), cursor + recordLength <= end
    else { return nil }
    end = cursor + recordLength
    guard number(1) == 1, let helloLength = number(3), cursor + helloLength <= end else {
      return nil
    }
    end = cursor + helloLength
    guard skip(34), skip(number(1)), skip(number(2)), skip(number(1)),
      let extensionsLength = number(2), cursor + extensionsLength == end
    else { return nil }
    var hostname: String?
    while cursor < end {
      guard let type = number(2), let length = number(2), cursor + length <= end,
        type != 0xfe0d
      else { return nil }
      let next = cursor + length
      if type == 0 {
        guard hostname == nil, number(2) == length - 2, number(1) == 0,
          let nameLength = number(2), cursor + nameLength == next,
          let name = String(bytes: bytes[cursor..<next], encoding: .ascii),
          let host = try? Hostname(name), host.value == name.lowercased()
        else { return nil }
        hostname = host.value
      }
      cursor = next
    }
    return hostname
  }
}
