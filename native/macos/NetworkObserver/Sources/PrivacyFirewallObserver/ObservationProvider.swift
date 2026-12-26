import Darwin
import Foundation
import Network
import NetworkExtension
import PrivacyFirewallCore
import Security

/// Connection observation, with exact-host enforcement only during an authenticated blocking session.
@objc(ObservationProvider)
final class ObservationProvider: NEFilterDataProvider {
  private let buffer = ObservationService.shared.buffer
  private let metadataQueue = DispatchQueue(label: "privacy-firewall.observer-metadata")
  private let metadataSlots = DispatchSemaphore(value: 128)

  override func startFilter(completionHandler: @escaping (Error?) -> Void) {
    do { try ObservationService.shared.start() } catch {
      completionHandler(error)
      return
    }
    apply(
      NEFilterSettings(rules: [], defaultAction: .filterData), completionHandler: completionHandler)
  }

  override func stopFilter(
    with reason: NEProviderStopReason, completionHandler: @escaping () -> Void
  ) {
    ObservationService.shared.stop()
    completionHandler()
  }

  override func handleNewFlow(_ flow: NEFilterFlow) -> NEFilterNewFlowVerdict {
    switch observe(flow, tlsName: nil) {
    case .drop: return .drop()
    case .allow: return .allow()
    case .peek:
      return .filterDataVerdict(
        withFilterInbound: false, peekInboundBytes: 0,
        filterOutbound: true, peekOutboundBytes: 16_389)
    }
  }

  override func handleOutboundData(
    from flow: NEFilterFlow, readBytesStartOffset offset: Int,
    readBytes: Data
  ) -> NEFilterDataVerdict {
    if offset == 0, let name = TLSHostname.parse(readBytes), observe(flow, tlsName: name) == .drop {
      return .drop()
    }
    return .allow()
  }

  override func handleOutboundDataComplete(for flow: NEFilterFlow) -> NEFilterDataVerdict {
    .allow()
  }

  private enum FlowDecision { case allow, drop, peek }

  private func observe(_ flow: NEFilterFlow, tlsName: String?) -> FlowDecision {
    guard flow.direction == .outbound,
      let socket = flow as? NEFilterSocketFlow,
      let token = flow.sourceAppAuditToken,
      let identity = FlowAuditIdentity(token: token), identity.uid > 0
    else { return .allow }
    let recording = buffer.hasSubscriber(uid: identity.uid)
    let blocking = ObservationService.shared.permitsBlocking(for: identity.uid)
    guard recording || blocking else { return .allow }

    let address: String
    let port: Int
    if #available(macOS 15, *), let endpoint = socket.remoteFlowEndpoint,
      case .hostPort(let host, let endpointPort) = endpoint
    {
      address = canonicalIPAddress(String(describing: host)) ?? ""
      port = Int(endpointPort.rawValue)
    } else if let endpoint = socket.remoteEndpoint as? NWHostEndpoint {
      address = canonicalIPAddress(endpoint.hostname) ?? ""
      port = Int(endpoint.port) ?? 0
    } else {
      return .allow
    }
    let hostname = socket.remoteHostname.flatMap { try? Hostname($0).value } ?? tlsName
    guard port > 0, !address.isEmpty || hostname != nil else { return .allow }
    let block =
      (port == 80 || port == 443) && hostname.map(DNSBlockingPolicy.domains.contains) == true
      && blocking
    if !recording {
      if block { return .drop }
      return hostname == nil && socket.socketProtocol == IPPROTO_TCP && port == 443 ? .peek : .allow
    }
    // Signing metadata can involve disk/service work: never do it on the flow
    // callback. Bound the queue and expose losses instead of delaying traffic.
    guard metadataSlots.wait(timeout: .now()) == .success else {
      buffer.recordLoss(uid: identity.uid)
      return block ? .drop : .allow
    }
    let id = "ne:\(flow.identifier.uuidString)"
    let transport =
      socket.socketProtocol == IPPROTO_TCP
      ? "tcp" : socket.socketProtocol == IPPROTO_UDP ? "udp" : "other"
    let timestamp = Date().timeIntervalSince1970
    metadataQueue.async { [buffer, metadataSlots] in
      defer { metadataSlots.signal() }
      let candidate =
        hostname == nil ? buffer.possibleHostname(owner: token, ip: address, now: timestamp) : nil
      let app = Self.appIdentity(auditToken: token)
      buffer.append(
        ObservedConnection(
          id: id, source: "networkExtension", appName: app.0,
          appIdentifier: app.1, pid: Int(identity.pid), remoteAddress: address,
          remotePort: port, hostname: hostname, transport: transport,
          state: block ? "Connection blocked locally" : "Connection observed", timestamp: timestamp,
          hostnameSource: hostname == nil ? nil : (tlsName == nil ? "macOS" : "TLS ClientHello"),
          possibleDNSHostname: candidate), uid: identity.uid)
    }
    if block { return .drop }
    return hostname == nil && transport == "tcp" && port == 443 ? .peek : .allow
  }

  private static func appIdentity(auditToken: Data) -> (String, String?) {
    var guest: SecCode?
    let attributes = [kSecGuestAttributeAudit as String: auditToken] as CFDictionary
    guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &guest) == errSecSuccess,
      let guest
    else { return ("Unknown application", nil) }
    var code: SecStaticCode?
    guard SecCodeCopyStaticCode(guest, [], &code) == errSecSuccess, let code else {
      return ("Unknown application", nil)
    }
    var raw: CFDictionary?
    guard
      SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &raw)
        == errSecSuccess,
      let information = raw as? [String: Any]
    else { return ("Unknown application", nil) }
    let identifier = information[kSecCodeInfoIdentifier as String] as? String
    let executable = information[kSecCodeInfoMainExecutable as String] as? URL
    return (executable?.lastPathComponent ?? identifier ?? "Unknown application", identifier)
  }

}
