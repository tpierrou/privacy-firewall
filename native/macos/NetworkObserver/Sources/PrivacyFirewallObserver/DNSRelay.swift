import Foundation
import Network
import PrivacyFirewallCore

typealias Datagram = (Data, NWEndpoint)

/// The system flow and the loopback test harness use the same relay. A UDP
/// socket may address multiple resolvers. TCP uses one full-duplex connection.
protocol DNSFlowIO {
  var isTCP: Bool { get }
  func parameters() -> NWParameters
  func open(_ completion: @escaping (Error?) -> Void)
  func read(_ completion: @escaping ([Datagram]?, Error?) -> Void)
  func write(_ output: [Datagram], completion: @escaping (Error?) -> Void)
  func close(_ error: Error?)
}

final class DNSRelay {
  private let flow: DNSFlowIO
  private let queue: DispatchQueue
  private let refusal: (Data, NWEndpoint) -> Data?
  private let onResponse: (Data, NWEndpoint) -> Data?
  private let onFailure: () -> Void
  private let onClose: () -> Void
  private var peers: [NWEndpoint: NWConnection] = [:]
  private var clientFrames = DNSStreamFrames()
  private var serverFrames = DNSStreamFrames()
  private var outbox: [Datagram] = []
  private var queuedBytes = 0
  private var writing = false
  private var inputEnded = false
  private var outputEnded = false
  private var closed = false
  private var idleTimer: DispatchSourceTimer?

  init(
    flow: DNSFlowIO, queue: DispatchQueue, refusal: @escaping (Data, NWEndpoint) -> Data?,
    onResponse: @escaping (Data, NWEndpoint) -> Data? = { _, _ in nil },
    onFailure: @escaping () -> Void = {},
    onClose: @escaping () -> Void
  ) {
    self.flow = flow
    self.queue = queue
    self.refusal = refusal
    self.onResponse = onResponse
    self.onFailure = onFailure
    self.onClose = onClose
  }

  func start() {
    let timer = DispatchSource.makeTimerSource(queue: queue)
    timer.setEventHandler { [weak self] in self?.close(POSIXError(.ETIMEDOUT)) }
    idleTimer = timer
    touch()
    timer.resume()
    flow.open { error in
      self.queue.async {
        guard !self.closed else { return }
        if let error { self.close(error) } else { self.readClient() }
      }
    }
  }

  func close(_ error: Error? = nil) {
    guard !closed else { return }
    closed = true
    idleTimer?.cancel()
    idleTimer = nil
    peers.values.forEach { $0.cancel() }
    peers.removeAll()
    outbox.removeAll()
    flow.close(error)
    onClose()
  }

  private func touch() { idleTimer?.schedule(deadline: .now() + 120) }

  private func readClient() {
    flow.read { packets, error in
      self.queue.async {
        guard !self.closed else { return }
        if let error {
          self.close(error)
          return
        }
        guard let packets, !packets.isEmpty else {
          self.endInput()
          return
        }
        self.touch()
        let sends = DispatchGroup()
        for (bytes, endpoint) in packets {
          if self.flow.isTCP {
            self.clientFrames.consume(bytes) { self.route($0, to: endpoint, sends: sends) }
          } else {
            self.route(bytes, to: endpoint, sends: sends)
          }
        }
        // Backpressure on incoming requests while Network is sending this batch.
        sends.notify(queue: self.queue) { if !self.closed { self.readClient() } }
      }
    }
  }

  private func route(_ message: Data, to endpoint: NWEndpoint, sends: DispatchGroup) {
    guard !closed else { return }
    if let reply = refusal(message, endpoint) {
      enqueue(reply, from: endpoint)
      return
    }
    guard let connection = peer(for: endpoint) else { return }
    sends.enter()
    connection.send(
      content: flow.isTCP ? DNSStreamFrames.frame(message) : message,
      completion: .contentProcessed { error in
        if let error { self.failed(connection, at: endpoint, error: error) }
        sends.leave()
      })
  }

  private func peer(for endpoint: NWEndpoint) -> NWConnection? {
    if let existing = peers[endpoint] { return existing }
    guard peers.count < 32 else {
      close(POSIXError(.ENOBUFS))
      return nil
    }
    let connection = NWConnection(to: endpoint, using: flow.parameters())
    peers[endpoint] = connection
    connection.stateUpdateHandler = { [weak self, weak connection] state in
      guard let self, let connection, !self.closed else { return }
      switch state {
      case .ready: self.receive(connection, from: endpoint)
      case .failed(let error), .waiting(let error):
        self.failed(connection, at: endpoint, error: error)
      default: break
      }
    }
    connection.start(queue: queue)
    return connection
  }

  private func failed(_ connection: NWConnection, at endpoint: NWEndpoint, error: Error) {
    guard peers[endpoint] === connection else { return }
    onFailure()
    peers.removeValue(forKey: endpoint)
    connection.cancel()
    if flow.isTCP { close(error) }
    // UDP clients can retry this or another resolver on the same flow.
  }

  private func receive(_ connection: NWConnection, from endpoint: NWEndpoint) {
    let reply: (Data?, NWConnection.ContentContext?, Bool, NWError?) -> Void = {
      data, _, complete, error in
      guard !self.closed, self.peers[endpoint] === connection else { return }
      if let data {
        self.touch()
        if self.flow.isTCP {
          self.serverFrames.consume(data) { self.deliver($0, from: endpoint) }
        } else {
          self.deliver(data, from: endpoint)
        }
      }
      if let error {
        self.failed(connection, at: endpoint, error: error)
        return
      }
      if self.flow.isTCP && complete {
        self.outputEnded = true
        self.flush()
      } else if !self.closed {
        self.receive(connection, from: endpoint)
      }
    }
    if flow.isTCP {
      connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536, completion: reply)
    } else {
      connection.receiveMessage(completion: reply)
    }
  }

  private func deliver(_ message: Data, from endpoint: NWEndpoint) {
    enqueue(onResponse(message, endpoint) ?? message, from: endpoint)
  }

  private func enqueue(_ message: Data, from endpoint: NWEndpoint) {
    guard !closed else { return }
    let bytes = flow.isTCP ? DNSStreamFrames.frame(message) : message
    guard queuedBytes + bytes.count <= 1_048_576, outbox.count < 1024 else {
      close(POSIXError(.ENOBUFS))
      return
    }
    queuedBytes += bytes.count
    outbox.append((bytes, endpoint))
    flush()
  }

  // Local refusals and resolver responses share one writer. This prevents
  // a refusal from being interleaved with half a TCP response frame.
  private func flush() {
    guard !writing, !closed else { return }
    guard !outbox.isEmpty else {
      if outputEnded { close(serverFrames.hasPartialMessage ? POSIXError(.EPROTO) : nil) }
      return
    }
    let batch = outbox
    outbox.removeAll(keepingCapacity: true)
    queuedBytes = 0
    writing = true
    flow.write(batch) { error in
      self.queue.async {
        self.writing = false
        if let error { self.close(error) } else { self.flush() }
      }
    }
  }

  private func endInput() {
    guard !inputEnded else { return }
    inputEnded = true
    guard flow.isTCP, !clientFrames.hasPartialMessage, let peer = peers.values.first else {
      outputEnded = true
      flush()
      return
    }
    peer.send(
      content: nil, contentContext: .finalMessage, isComplete: true,
      completion: .contentProcessed { if let error = $0 { self.close(error) } })
  }
}
