import Foundation
import XCTest

@testable import PrivacyFirewallCore

final class DNSCoverageTests: XCTestCase {
  private func query(_ hostname: String, id: UInt8 = 7) -> Data {
    var bytes: [UInt8] = [0, id, 1, 0x10, 0, 1, 0, 0, 0, 0, 0, 0]
    for label in hostname.split(separator: ".") {
      bytes.append(UInt8(label.count))
      bytes += label.utf8
    }
    return Data(bytes + [0, 0, 1, 0, 1])
  }

  func testRefusalEchoesQuestionAndDropsEDNSAdditionals() throws {
    let wire = query("WWW.Google-Analytics.com")
    var extended = wire
    extended[11] = 1
    extended.append(contentsOf: [0, 0, 41, 4, 208, 0, 0, 0, 0, 0, 0])
    let question = try XCTUnwrap(DNSQuestion(extended))
    XCTAssertEqual(question.hostname, "www.google-analytics.com")
    var expected = wire
    expected[2] = 0x81
    expected[3] = 0x15
    XCTAssertEqual(question.refusal(), expected)
    XCTAssertTrue(DNSBlockingPolicy.domains.contains(question.hostname))
    XCTAssertFalse(DNSBlockingPolicy.domains.contains("www.google-analytics.com.example"))
    XCTAssertEqual(DNSBlockingPolicy.domains.count, 6)
    for count in 0..<wire.count { XCTAssertNil(DNSQuestion(Data(wire.prefix(count)))) }
    var multiple = wire
    multiple[5] = 2
    XCTAssertNil(DNSQuestion(multiple))
  }

  func testStreamDecoderHandlesEverySplitAndPipelining() {
    let queries = [query("example.com"), query("api.mixpanel.com")]
    let bytes = queries.reduce(into: Data()) { $0.append(DNSStreamFrames.frame($1)) }
    for split in 0...bytes.count {
      var stream = DNSStreamFrames()
      var parsed = [Data]()
      stream.consume(bytes.prefix(split)) { parsed.append($0) }
      stream.consume(bytes.dropFirst(split)) { parsed.append($0) }
      XCTAssertEqual(parsed, queries)
      XCTAssertFalse(stream.hasPartialMessage)
    }
  }

  func testDNSHintsRequireMatchingResolverQuestionProcessAndUnexpiredUniqueAnswer() {
    let buffer = PerUserObservationBuffer()
    let owner = [UInt32(0), 501, 0, 0, 0, 5678, 0, 10].withUnsafeBytes { Data($0) }
    let differentProcess = [UInt32(0), 501, 0, 0, 0, 5678, 0, 11].withUnsafeBytes { Data($0) }
    buffer.register(uid: 501)
    func add(_ domain: String, ttl: UInt8) {
      let wire = query(domain)
      var response = wire
      response[2] = 0x81
      response[7] = 1
      response.append(contentsOf: [192, 12, 0, 1, 0, 1, 0, 0, 0, ttl, 0, 4, 192, 0, 2, 1])
      var hints = DNSAnswerHints()
      hints.sent(wire, resolver: "A", now: 1)
      XCTAssertTrue(hints.received(response, resolver: "B", now: 2).isEmpty)
      let matched = hints.received(response, resolver: "A", now: 2)
      XCTAssertEqual(matched.count, 1)
      XCTAssertTrue(hints.received(response, resolver: "A", now: 2).isEmpty)
      buffer.remember(matched, owner: owner, now: 2)
    }
    func name(_ token: Data, _ now: Double) -> String? {
      buffer.possibleHostname(owner: token, ip: "192.0.2.1", now: now)
    }
    add("a.example", ttl: 240)
    XCTAssertEqual(name(owner, 3), "a.example")
    XCTAssertNil(name(differentProcess, 3))
    XCTAssertNil(name(owner, 62))
    add("b.example", ttl: 5)
    XCTAssertNil(name(owner, 4))
    XCTAssertEqual(name(owner, 8), "a.example")
    buffer.unregister(uid: 501)
    XCTAssertNil(name(owner, 8))
  }

  func testClearDiscardsOnlySubscribersHistoryAndOutstandingDNSQuestions() {
    let buffer = PerUserObservationBuffer()
    let owner = [UInt32(0), 501, 0, 0, 0, 5678, 0, 10].withUnsafeBytes { Data($0) }
    buffer.register(uid: 501)
    buffer.register(uid: 502)
    let row = ObservedConnection(
      id: "before", source: "dnsProxy", appName: "test",
      remoteAddress: "127.0.0.1", remotePort: 53, transport: "udp", state: "Forwarding attempted")
    for uid: UInt32 in [501, 502] { buffer.append(row, uid: uid) }
    let flow = UUID()
    let wire = query("a.example")
    var response = wire
    response[2] = 0x81
    response[7] = 1
    response.append(contentsOf: [192, 12, 0, 1, 0, 1, 0, 0, 0, 30, 0, 4, 192, 0, 2, 1])
    buffer.sent(wire, resolver: "A", uid: 501, flow: flow)
    buffer.received(response, resolver: "A", owner: owner, flow: flow)
    let now = Date().timeIntervalSince1970
    XCTAssertEqual(buffer.possibleHostname(owner: owner, ip: "192.0.2.1", now: now), "a.example")
    buffer.sent(wire, resolver: "A", uid: 501, flow: flow)
    buffer.clear(uid: 501)
    buffer.received(response, resolver: "A", owner: owner, flow: flow)
    buffer.append(row, uid: 501)
    XCTAssertNil(buffer.possibleHostname(owner: owner, ip: "192.0.2.1", now: now))
    XCTAssertTrue(buffer.snapshot(uid: 501).connections.isEmpty)
    XCTAssertEqual(buffer.snapshot(uid: 502).connections, [row])
  }

  func testTLSReaderIgnoresEncryptedOuterNameAndTruncation() {
    func hello(ech: Bool) -> Data {
      func length(_ bytes: [UInt8]) -> [UInt8] { [0, UInt8(bytes.count)] + bytes }
      let name = length(Array("example.com".utf8))
      var extensions = [UInt8(0), 0] + length(length([0] + name))
      if ech { extensions += [0xfe, 0x0d, 0, 1, 0] }
      var body: [UInt8] = [3, 3] + Array(repeating: 0, count: 32)
      body += [0, 0, 2, 0x13, 1, 1, 0]
      body += length(extensions)
      let handshake = [UInt8(1), 0] + length(body)
      return Data([22, 3, 1] + length(handshake))
    }
    let plain = hello(ech: false)
    XCTAssertEqual(TLSHostname.parse(plain), "example.com")
    XCTAssertNil(TLSHostname.parse(hello(ech: true)))
    for count in 0..<plain.count { XCTAssertNil(TLSHostname.parse(Data(plain.prefix(count)))) }
  }
}
