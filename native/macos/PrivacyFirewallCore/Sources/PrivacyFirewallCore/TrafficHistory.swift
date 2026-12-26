import Foundation

/// One minute per bucket, no app identifiers or hostnames. A byte is counted
/// in the minute we learn about it. The first IP sample establishes a baseline.
struct TrafficHistory {
  private struct Counters {
    let received: Int
    let sent: Int
  }
  private var previous: [String: Counters] = [:]
  private var minutes: [Int: Counters] = [:]
  private var firstSample = true

  mutating func endSession() {
    previous.removeAll()
    firstSample = true
  }

  mutating func ingest(_ records: [ObservedConnection], now: Double) {
    // Enforce an absolute one-day bound even while the UI isn't polling.
    minutes = minutes.filter { Double($0.key) >= now - 86_400 && Double($0.key) <= now }
    var next: [String: Counters] = [:]
    let minute = Int(now) / 60 * 60
    for row in records where row.source != "dnsProxy" {
      guard let received = row.bytesIn, let sent = row.bytesOut,
        received >= 0, sent >= 0, next[row.id] == nil
      else { continue }
      next[row.id] = Counters(received: received, sent: sent)
      if firstSample && row.source == "nettopSnapshot" { continue }
      let old = previous[row.id]
      let total = minutes[minute]
      let incoming = max(0, received - (old?.received ?? 0))
      let outgoing = max(0, sent - (old?.sent ?? 0))
      guard incoming <= Int.max - (total?.received ?? 0),
        outgoing <= Int.max - (total?.sent ?? 0)
      else { continue }
      minutes[minute] = Counters(
        received: (total?.received ?? 0) + incoming,
        sent: (total?.sent ?? 0) + outgoing)
    }
    previous = next
    firstSample = false
  }

  mutating func snapshot(now: Double, retention: Double) -> [[String: Int]] {
    minutes = minutes.filter { Double($0.key) >= now - retention && Double($0.key) <= now }
    return minutes.keys.sorted().compactMap { minute in
      guard let total = minutes[minute] else { return nil }
      return ["time": minute, "received": total.received, "sent": total.sent]
    }
  }
}

/// nettop reports lifetime counters. Keep offsets only for sockets visible at
/// the first sample, so a restart or Clear never imports earlier traffic.
struct IPSampleWindow {
  private struct Socket {
    let id = "nettop:\(UUID())"
    let received: Int
    let sent: Int
    var lastReceived: Int
    var lastSent: Int
  }
  private var active: [String: Socket] = [:]
  private var first = true

  mutating func measure(_ records: [ObservedConnection]) -> [ObservedConnection] {
    var next: [String: Socket] = [:]
    var rows: [ObservedConnection] = []
    for var row in records {
      let key = row.id
      guard next[key] == nil else { continue }
      let received = row.bytesIn ?? 0
      let sent = row.bytesOut ?? 0
      var socket: Socket
      if let old = active[key], received >= old.lastReceived, sent >= old.lastSent {
        socket = old
        socket.lastReceived = received
        socket.lastSent = sent
      } else {
        socket = Socket(
          received: first ? received : 0, sent: first ? sent : 0,
          lastReceived: received, lastSent: sent)
      }
      next[key] = socket
      row.id = socket.id
      row.bytesIn = row.bytesIn.map { $0 - socket.received }
      row.bytesOut = row.bytesOut.map { $0 - socket.sent }
      rows.append(row)
    }
    first = false
    active = next
    return rows
  }
}
