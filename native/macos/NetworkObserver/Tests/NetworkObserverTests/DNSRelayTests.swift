import CryptoKit
import Foundation
import Network
import PrivacyFirewallCore
import XCTest

@testable import PrivacyFirewallObserver

final class DNSRelayTests: XCTestCase {
  func testBlockOnlyRenewsWithoutObservingActivity() throws {
    let service = ObservationService.shared
    service.dnsStarted()
    defer { service.dnsStopped() }
    let buffer = PerUserObservationBuffer()
    let signer = Curve25519.Signing.PrivateKey()
    let client = ClientEndpoint(
      uid: 501, buffer: buffer, publicKey: signer.publicKey.rawRepresentation)
    client.renewBlockingLease { ready, _, _ in XCTAssertFalse(ready) }
    let body = Data("PF1 1\n3 blocked.example\n".utf8)
    let signed = try signer.signature(for: body) + body
    client.configurePolicy(try JSONEncoder().encode(ListSettings()), signedIndex: signed) {
      XCTAssertTrue($0)
    }
    client.renewBlockingLease { ready, failures, _ in
      XCTAssertTrue(ready)
      XCTAssertEqual(failures, 0)
    }
    XCTAssertNotNil(service.blockingPolicy())
    XCTAssertNotNil(service.blockingPolicy(for: 501))
    XCTAssertNil(service.blockingPolicy(for: 502))
    XCTAssertFalse(buffer.hasSubscriber(uid: 501))
    client.readDNSBlockingSnapshot { XCTAssertNotNil($0) }
    XCTAssertTrue(buffer.hasSubscriber(uid: 501))
    client.renewBlockingLease { ready, _, _ in XCTAssertTrue(ready) }
    XCTAssertFalse(buffer.hasSubscriber(uid: 501))
    client.close()
    XCTAssertNil(service.blockingPolicy())
    client.renewBlockingLease { ready, _, _ in XCTAssertFalse(ready) }
  }

  func testObservingDNSDoesNotGrantABlockingLease() {
    let service = ObservationService()
    let client = UUID()
    service.configure(client, policy: DomainPolicy())
    service.dnsStarted()
    XCTAssertTrue(service.renew(client, uid: 501, blocking: false))
    XCTAssertNil(service.blockingPolicy())
    XCTAssertTrue(service.renew(client, uid: 501, blocking: true))
    XCTAssertNotNil(service.blockingPolicy())
    XCTAssertTrue(service.renew(client, uid: 501, blocking: false))
    XCTAssertNil(service.blockingPolicy())
    service.dnsStopped()
  }

  func testBlockingRenewsBeyondTwoMinutesAndStopsWithoutHeartbeat() {
    let service = ObservationService()
    let client = UUID()
    service.configure(client, policy: DomainPolicy())
    let start = DispatchTime.now()
    service.dnsStarted()
    for seconds in stride(from: 0, through: 180, by: 3) {
      let now = start + .seconds(seconds)
      XCTAssertTrue(service.renew(client, uid: 501, blocking: true, now: now))
      XCTAssertNotNil(service.blockingPolicy(at: now))
    }
    XCTAssertNil(service.blockingPolicy(at: start + .seconds(189)))
    XCTAssertTrue(service.renew(client, uid: 501, blocking: false, now: start + .seconds(190)))
    XCTAssertNil(service.blockingPolicy(at: start + .seconds(190)))
  }

  func testClearRequestUsesTheUIDBoundToTheClient() {
    let buffer = PerUserObservationBuffer()
    let client: ObservationXPC = ClientEndpoint(uid: 501, buffer: buffer)
    client.readSnapshot { _ in }
    buffer.register(uid: 502)
    let row = ObservedConnection(
      id: "dns", source: "dnsProxy", appName: "test",
      remoteAddress: "127.0.0.1", remotePort: 53, transport: "udp", state: "Forwarding attempted")
    buffer.append(row, uid: 501)
    buffer.append(row, uid: 502)
    client.clearHistory { XCTAssertTrue($0) }
    client.readSnapshot { data in
      let batch = data.flatMap { try? JSONDecoder().decode(ObserverBatch.self, from: $0) }
      XCTAssertEqual(batch?.connections, [])
    }
    XCTAssertEqual(buffer.snapshot(uid: 502).connections, [row])
  }

  func testUDPSendsOriginalQuestionOnlyToSelectedResolver() throws { try roundTrip(tcp: false) }
  func testTCPRefusesOnePipelinedQueryAndRelaysFragmentedAnswer() throws {
    try roundTrip(tcp: true)
  }

  private func roundTrip(tcp: Bool) throws {
    let queue = DispatchQueue(label: "dns-relay-test")
    let ready = expectation(description: "loopback resolver ready")
    let responses = expectation(description: "received allowed and refused answers")
    responses.expectedFulfillmentCount = 2
    let params: NWParameters = tcp ? .tcp : .udp
    params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
    let listener = try NWListener(using: params)
    let allowed = query("allowed.example", id: 1)
    let blocked = query(DNSBlockingPolicy.canary, id: 2)
    var answer = allowed
    answer[2] = 0x81
    answer[3] = 0x80
    let expectedRefusal = try XCTUnwrap(DNSQuestion(blocked)).refusal()
    var upstream: [Data] = []
    var received: [Data] = []
    var peers: [NWConnection] = []
    listener.stateUpdateHandler = { if case .ready = $0 { ready.fulfill() } }
    listener.newConnectionHandler = { connection in
      peers.append(connection)
      connection.start(queue: queue)
      func handle(_ data: Data?) {
        guard let data else { return }
        upstream.append(data)
        if tcp {
          let frame = DNSStreamFrames.frame(answer)
          connection.send(
            content: frame.prefix(1),
            completion: .contentProcessed { _ in
              connection.send(content: frame.dropFirst(), completion: .idempotent)
            })
        } else {
          connection.send(content: answer, completion: .idempotent)
        }
      }
      if tcp {
        let size = DNSStreamFrames.frame(allowed).count
        connection.receive(minimumIncompleteLength: size, maximumLength: size) { data, _, _, _ in
          handle(data)
        }
      } else {
        connection.receiveMessage { data, _, _, _ in handle(data) }
      }
    }
    listener.start(queue: queue)
    wait(for: [ready], timeout: 5)
    let endpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: try XCTUnwrap(listener.port))
    let frames = DNSStreamFrames.frame(blocked) + DNSStreamFrames.frame(allowed)
    let input =
      tcp ? [[Data(frames.prefix(1))], [Data(frames.dropFirst())]] : [[blocked, allowed]]
    let flow = TestFlow(tcp: tcp, input: input.map { $0.map { ($0, endpoint) } })
    flow.onWrite = { batch in
      for (bytes, source) in batch {
        XCTAssertEqual(source, endpoint)
        let message = tcp ? Data(bytes.dropFirst(2)) : bytes
        received.append(message)
        responses.fulfill()
      }
    }
    let relay = DNSRelay(
      flow: flow, queue: queue,
      refusal: { bytes, _ in
        guard let question = DNSQuestion(bytes),
          DNSBlockingPolicy.domains.contains(question.hostname)
        else { return nil }
        return question.refusal()
      }, onClose: {})
    queue.async { relay.start() }
    wait(for: [responses], timeout: 5)
    queue.sync {
      XCTAssertEqual(Set(received), [answer, expectedRefusal])
      XCTAssertEqual(upstream, [tcp ? DNSStreamFrames.frame(allowed) : allowed])
      relay.close()
      peers.forEach { $0.cancel() }
      listener.cancel()
    }
  }

  private func query(_ domain: String, id: UInt8) -> Data {
    var bytes: [UInt8] = [0, id, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0]
    for label in domain.split(separator: ".") {
      bytes.append(UInt8(label.count))
      bytes += label.utf8
    }
    return Data(bytes + [0, 0, 1, 0, 1])
  }
}

private final class TestFlow: DNSFlowIO {
  let isTCP: Bool
  private var input: [[Datagram]]
  var onWrite: (([Datagram]) -> Void)?
  init(tcp: Bool, input: [[Datagram]]) {
    isTCP = tcp
    self.input = input
  }
  func parameters() -> NWParameters { isTCP ? .tcp : .udp }
  func open(_ completion: @escaping (Error?) -> Void) { completion(nil) }
  func read(_ completion: @escaping ([Datagram]?, Error?) -> Void) {
    if !input.isEmpty { completion(input.removeFirst(), nil) }
  }
  func write(_ output: [Datagram], completion: @escaping (Error?) -> Void) {
    onWrite?(output)
    completion(nil)
  }
  func close(_ error: Error?) {}
}
