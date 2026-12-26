import AppKit
import Foundation

public enum NettopSampler {
  public enum SamplingError: Error { case failed, outputTooLarge, unsupportedOutput }

  /// Apple's numeric-only diagnostic utility. No shell, sudo, packet capture,
  /// DNS lookup, or user-controlled command arguments. Run off the main thread.
  public static func sample() throws -> [ObservedConnection] {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
    process.arguments = ["-L", "1", "-n", "-x", "-J", "state,bytes_in,bytes_out"]
    let output = Pipe()
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    try process.run()
    let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 4, execute: timeout)
    defer { timeout.cancel() }
    var data = Data()
    do {
      while let chunk = try output.fileHandleForReading.read(upToCount: 65_536), !chunk.isEmpty {
        guard data.count + chunk.count <= 2_000_000 else {
          process.terminate()
          throw SamplingError.outputTooLarge
        }
        data.append(chunk)
      }
    } catch {
      if process.isRunning { process.terminate() }
      process.waitUntilExit()
      throw error
    }
    process.waitUntilExit()
    guard process.terminationStatus == 0, let text = String(data: data, encoding: .utf8) else {
      throw SamplingError.failed
    }
    return try parse(text).map { connection in
      guard let pid = connection.pid, let app = NSRunningApplication(processIdentifier: pid_t(pid))
      else {
        return connection
      }
      var result = ObservedConnection(
        id: connection.id, source: connection.source,
        appName: app.localizedName ?? connection.appName, appIdentifier: app.bundleIdentifier,
        pid: pid, remoteAddress: connection.remoteAddress, remotePort: connection.remotePort,
        transport: connection.transport, state: connection.state, timestamp: connection.lastSeen)
      result.bytesIn = connection.bytesIn
      result.bytesOut = connection.bytesOut
      return result
    }
  }

  public static func parse(_ csv: String, timestamp: Double = Date().timeIntervalSince1970) throws
    -> [ObservedConnection]
  {
    var processName: String?
    var processID: Int?
    var result: [ObservedConnection] = []
    var recognizedHeader = false
    var stateColumn = 1
    var inbound: Int?
    var outbound: Int?
    for line in csv.split(whereSeparator: \.isNewline) {
      let fields = csvFields(String(line))
      guard let first = fields.first else { continue }
      if first.isEmpty, let index = fields.firstIndex(of: "state") {
        recognizedHeader = true
        stateColumn = index
        inbound = fields.firstIndex(of: "bytes_in")
        outbound = fields.firstIndex(of: "bytes_out")
        processName = nil
        continue
      }
      if first.contains("<->") {
        guard recognizedHeader, let processName, let processID,
          let space = first.firstIndex(of: " ")
        else { continue }
        let transport = String(first[..<space])
        guard ["tcp4", "tcp6", "udp4", "udp6", "quic4", "quic6"].contains(transport) else {
          continue
        }
        let endpoints = first[first.index(after: space)...].components(separatedBy: "<->")
        guard endpoints.count == 2,
          let remote = parseEndpoint(endpoints[1], ipv6: transport.hasSuffix("6"))
        else { continue }
        let state = fields.indices.contains(stateColumn) ? fields[stateColumn] : ""
        if state.lowercased() == "listen" { continue }
        func counter(_ column: Int?) -> Int? {
          guard let column, fields.indices.contains(column), let bytes = Int(fields[column]),
            bytes >= 0
          else { return nil }
          return bytes
        }
        var record = ObservedConnection(
          id: "nettop:\(processID):\(first)", source: "nettopSnapshot", appName: processName,
          pid: processID, remoteAddress: remote.0, remotePort: remote.1,
          transport: transport, state: state.isEmpty ? "Observed" : state, timestamp: timestamp)
        record.bytesIn = counter(inbound)
        record.bytesOut = counter(outbound)
        result.append(record)
      } else {
        // A malformed/unknown process header must not inherit the preceding PID.
        processName = nil
        processID = nil
        guard let dot = first.lastIndex(of: "."),
          let pid = Int(first[first.index(after: dot)...]), pid > 0, pid <= Int(Int32.max)
        else { continue }
        processName = String(first[..<dot].prefix(200))
        processID = pid
      }
    }
    guard recognizedHeader else { throw SamplingError.unsupportedOutput }
    return result
  }

  private static func parseEndpoint(_ endpoint: String, ipv6: Bool) -> (String, Int)? {
    let separator: Character = ipv6 ? "." : ":"
    guard let split = endpoint.lastIndex(of: separator),
      let port = Int(endpoint[endpoint.index(after: split)...]), (1...65535).contains(port)
    else { return nil }
    let rawAddress = String(endpoint[..<split]).components(separatedBy: "%")[0]
    guard let address = canonicalIPAddress(rawAddress) else { return nil }
    return (address, port)
  }

  private static func csvFields(_ row: String) -> [String] {
    var fields: [String] = []
    var field = ""
    var quoted = false
    var index = row.startIndex
    while index < row.endIndex {
      let character = row[index]
      if character == "\"" {
        let next = row.index(after: index)
        if quoted, next < row.endIndex, row[next] == "\"" {
          field.append("\"")
          index = next
        } else {
          quoted.toggle()
        }
      } else if character == ",", !quoted {
        fields.append(field)
        field = ""
      } else {
        field.append(character)
      }
      index = row.index(after: index)
    }
    fields.append(field)
    return fields
  }
}
