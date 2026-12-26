import Foundation
import Network
import NetworkExtension
import PrivacyFirewallCore

@available(macOS 15, *)
@objc(DNSProxyProvider)
final class DNSProxyProvider: NEDNSProxyProvider {
  private let queue = DispatchQueue(label: "privacy-firewall.dns")
  private var sessions: [UUID: DNSRelay] = [:]
  private var running = false

  override func startProxy(
    options: [String: Any]? = nil, completionHandler: @escaping (Error?) -> Void
  ) {
    queue.async {
      do {
        try ObservationService.shared.start()
        ObservationService.shared.dnsStarted()
        self.running = true
        completionHandler(nil)
      } catch { completionHandler(error) }
    }
  }

  override func stopProxy(
    with reason: NEProviderStopReason, completionHandler: @escaping () -> Void
  ) {
    queue.async {
      ObservationService.shared.dnsStopped()
      self.running = false
      for session in Array(self.sessions.values) { session.close() }
      ObservationService.shared.stop()
      completionHandler()
    }
  }

  override func handleNewFlow(_ flow: NEAppProxyFlow) -> Bool {
    guard let io = SystemDNSFlow(flow) else { return false }
    let owner = flow.metaData.sourceAppAuditToken
    let identity = FlowAuditIdentity(token: owner)
    let app = flow.metaData.sourceAppSigningIdentifier
    queue.async {
      guard self.running, self.sessions.count < 256 else {
        ObservationService.shared.relayFailed()
        io.close(POSIXError(.ENOBUFS))
        return
      }
      let id = UUID()
      let buffer = ObservationService.shared.buffer
      var aliases = DNSAliases()
      let relay = DNSRelay(
        flow: io, queue: self.queue,
        refusal: { bytes, endpoint in
          guard let question = DNSQuestion(bytes) else { return nil }
          let recordID = "dns:\(UUID())"
          let policy = ObservationService.shared.blockingPolicy()
          let decision = policy?.decision(question.hostname)
          let appBlocked =
            decision != .allow
            && identity.map {
              ObservationService.shared.blockingPolicy(for: $0.uid)?.appBlocks.blocks(
                app: app, host: question.hostname) == true
            } == true
          let refuse = decision?.blocks == true || appBlocked
          if !refuse {
            aliases.sent(question, resolver: endpoint.debugDescription, recordID: recordID)
          }
          if let identity, buffer.hasSubscriber(uid: identity.uid),
            case .hostPort(let host, let port) = endpoint
          {
            if !refuse {
              buffer.sent(bytes, resolver: endpoint.debugDescription, uid: identity.uid, flow: id)
            }
            var row = ObservedConnection(
              id: recordID, source: "dnsProxy",
              appName: app.isEmpty ? "Unknown application" : app,
              appIdentifier: app.isEmpty ? nil : app,
              pid: Int(identity.pid),
              remoteAddress: canonicalIPAddress(String(describing: host)) ?? "",
              remotePort: Int(port.rawValue), hostname: question.hostname,
              transport: io.isTCP ? "tcp" : "udp",
              state: refuse ? "Refused locally" : "Forwarding attempted",
              hostnameSource: "DNS question")
            if appBlocked { row.appBlockMatch = true }
            buffer.append(row, uid: identity.uid)
          }
          return refuse ? question.refusal() : nil
        },
        onResponse: { bytes, endpoint in
          let resolver = endpoint.debugDescription
          if let answer = aliases.received(bytes, resolver: resolver) {
            let policy = ObservationService.shared.blockingPolicy()
            let denied = policy?.blockedAlias(
              for: answer.question.hostname, targets: answer.targets)
            if let identity {
              buffer.recordAlias(
                uid: identity.uid, recordID: answer.recordID,
                targets: answer.targets, refused: denied != nil)
            }
            if denied != nil { return answer.question.refusal() }
          }
          if let owner { buffer.received(bytes, resolver: resolver, owner: owner, flow: id) }
          return nil
        }, onFailure: { ObservationService.shared.relayFailed() },
        onClose: { [weak self] in
          if let identity { buffer.closeFlow(id, uid: identity.uid) }
          self?.sessions.removeValue(forKey: id)
        })
      self.sessions[id] = relay
      relay.start()
    }
    return true
  }
}

@available(macOS 15, *)
private final class SystemDNSFlow: DNSFlowIO {
  private let flow: NEAppProxyFlow
  private let tcp: NEAppProxyTCPFlow?
  private let udp: NEAppProxyUDPFlow?
  var isTCP: Bool { tcp != nil }

  init?(_ flow: NEAppProxyFlow) {
    self.flow = flow
    tcp = flow as? NEAppProxyTCPFlow
    udp = flow as? NEAppProxyUDPFlow
    guard tcp != nil || udp != nil else { return nil }
  }

  func parameters() -> NWParameters {
    let parameters: NWParameters = isTCP ? .tcp : .udp
    flow.setMetadata(on: parameters)
    if flow.isBound, let interface = flow.interface { parameters.requiredInterface = interface }
    return parameters
  }

  func open(_ completion: @escaping (Error?) -> Void) {
    flow.open(withLocalFlowEndpoint: nil, completionHandler: completion)
  }

  func read(_ completion: @escaping ([Datagram]?, Error?) -> Void) {
    if let tcp {
      tcp.readData { data, error in
        completion(data.flatMap { $0.isEmpty ? nil : [($0, tcp.remoteFlowEndpoint)] }, error)
      }
    } else {
      udp?.readDatagrams(completionHandler: completion)
    }
  }

  func write(_ output: [Datagram], completion: @escaping (Error?) -> Void) {
    if let tcp {
      tcp.write(output.reduce(into: Data()) { $0.append($1.0) }, withCompletionHandler: completion)
    } else {
      udp?.writeDatagrams(output, completionHandler: completion)
    }
  }

  func close(_ error: Error?) {
    flow.closeReadWithError(error)
    flow.closeWriteWithError(error)
  }
}
