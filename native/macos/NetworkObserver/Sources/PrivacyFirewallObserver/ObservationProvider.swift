import Darwin
import Foundation
import Network
import NetworkExtension
import PrivacyFirewallCore
import Security

/// Only flows to a destination with an app-specific rule wait for signing metadata.
/// A timeout and a metadata result can race, but the flow must resume only once.
final class PendingVerdict: @unchecked Sendable {
  private let lock = NSLock()
  private var pending = true

  func claim() -> Bool {
    lock.withLock {
      guard pending else { return false }
      pending = false
      return true
    }
  }
}

@objc(ObservationProvider)
final class ObservationProvider: NEFilterDataProvider {
  private let buffer = ObservationService.shared.buffer
  private let metadataQueue = DispatchQueue(label: "privacy-firewall.observer-metadata")
  private let reportSlots = DispatchSemaphore(value: 2_000)
  private let metadataSlots = DispatchSemaphore(value: 128)

  override func startFilter(completionHandler: @escaping (Error?) -> Void) {
    do { try ObservationService.shared.start() } catch {
      completionHandler(error)
      return
    }
    apply(
      NEFilterSettings(rules: [], defaultAction: .filterData)
    ) { error in
      ObservationService.shared.setFilteringSockets(error == nil)
      completionHandler(error)
    }
  }

  override func stopFilter(
    with reason: NEProviderStopReason, completionHandler: @escaping () -> Void
  ) {
    ObservationService.shared.setFilteringSockets(false)
    ObservationService.shared.stop()
    completionHandler()
  }

  override func handleNewFlow(_ flow: NEFilterFlow) -> NEFilterNewFlowVerdict {
    let decision = observe(flow, tlsName: nil)
    return newVerdict(decision, flow: flow)
  }

  override func handleOutboundData(
    from flow: NEFilterFlow, readBytesStartOffset offset: Int,
    readBytes: Data
  ) -> NEFilterDataVerdict {
    var decision = FlowDecision.allow
    if offset == 0, let name = TLSHostname.parse(readBytes) {
      decision = observe(flow, tlsName: name)
    }
    return dataVerdict(decision, flow: flow)
  }

  override func handleOutboundDataComplete(for flow: NEFilterFlow) -> NEFilterDataVerdict {
    .allow()
  }

  private enum FlowDecision { case allow, drop, peek, pause }

  private func shouldMeasure(_ flow: NEFilterFlow) -> Bool {
    guard flow.direction == .outbound,
      let owner = FlowAuditIdentity(token: flow.sourceAppAuditToken)
    else { return false }
    return buffer.hasSubscriber(uid: owner.uid)
  }

  private func newVerdict(_ decision: FlowDecision, flow: NEFilterFlow) -> NEFilterNewFlowVerdict {
    let result: NEFilterNewFlowVerdict
    switch decision {
    case .pause: return .pause()
    case .drop: return .drop()
    case .allow: result = .allow()
    case .peek:
      result = .filterDataVerdict(
        withFilterInbound: false, peekInboundBytes: 0,
        filterOutbound: true, peekOutboundBytes: 16_389)
    }
    if shouldMeasure(flow) {
      result.shouldReport = true
      result.statisticsReportFrequency = .low
    }
    return result
  }

  private func dataVerdict(_ decision: FlowDecision, flow: NEFilterFlow) -> NEFilterDataVerdict {
    if decision == .pause { return .pause() }
    if decision == .drop { return .drop() }
    let result = NEFilterDataVerdict.allow()
    if shouldMeasure(flow) {
      result.shouldReport = true
      result.statisticsReportFrequency = .low
    }
    return result
  }

  override func handle(_ report: NEFilterReport) {
    guard report.event == .statistics || report.event == .flowClosed,
      let flow = report.flow, let identity = FlowAuditIdentity(token: flow.sourceAppAuditToken),
      buffer.hasSubscriber(uid: identity.uid)
    else { return }
    let id = "ne:\(flow.identifier.uuidString)"
    let incoming = report.bytesInboundCount
    let outgoing = report.bytesOutboundCount
    let closed = report.event == .flowClosed
    let now = Date().timeIntervalSince1970
    // Keep reports ordered with the asynchronous insertion of their socket.
    guard reportSlots.wait(timeout: .now()) == .success else {
      buffer.recordLoss(uid: identity.uid)
      return
    }
    metadataQueue.async { [buffer, reportSlots] in
      defer { reportSlots.signal() }
      buffer.report(
        uid: identity.uid, id: id, received: incoming, sent: outgoing,
        closed: closed, now: now)
    }
  }

  private func observe(_ flow: NEFilterFlow, tlsName: String?) -> FlowDecision {
    guard flow.direction == .outbound,
      let socket = flow as? NEFilterSocketFlow,
      let token = flow.sourceAppAuditToken,
      let identity = FlowAuditIdentity(token: token), identity.uid > 0
    else { return .allow }
    let recording = buffer.hasSubscriber(uid: identity.uid)
    let policy = ObservationService.shared.blockingPolicy(for: identity.uid)
    guard recording || policy != nil else { return .allow }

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
    let decision = hostname.flatMap { policy?.decision($0) }
    let block = (port == 80 || port == 443) && decision?.blocks == true
    let peek = hostname == nil && socket.socketProtocol == IPPROTO_TCP && port == 443
    let fallback: FlowDecision = block ? .drop : (peek ? .peek : .allow)
    let needsIdentity =
      !block && decision != .allow
      && policy?.appBlocks.targets(host: hostname, address: address) == true
    guard recording || needsIdentity else { return fallback }
    guard metadataSlots.wait(timeout: .now()) == .success else {
      buffer.recordLoss(uid: identity.uid)
      return fallback
    }
    let id = "ne:\(flow.identifier.uuidString)"
    let transport =
      socket.socketProtocol == IPPROTO_TCP
      ? "tcp" : socket.socketProtocol == IPPROTO_UDP ? "udp" : "other"
    let timestamp = Date().timeIntervalSince1970
    let pending = needsIdentity ? PendingVerdict() : nil
    func finish(_ decision: FlowDecision) {
      if tlsName == nil {
        self.resumeFlow(flow, with: self.newVerdict(decision, flow: flow))
      } else {
        self.resumeFlow(flow, with: self.dataVerdict(decision, flow: flow))
      }
    }
    if let pending {
      DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(200)) {
        if pending.claim() { finish(fallback) }
      }
    }
    metadataQueue.async { [buffer, metadataSlots] in
      defer { metadataSlots.signal() }
      let app = Self.appIdentity(auditToken: token)
      var appBlocked = false
      if let pending, pending.claim() {
        // Recheck the lease and the current rule after the identity lookup.
        let current = ObservationService.shared.blockingPolicy(for: identity.uid)
        appBlocked =
          current?.appBlocks.blocks(app: app.1, host: hostname, address: address) == true
          && hostname.flatMap { current?.decision($0) } != .allow
        finish(appBlocked ? .drop : fallback)
      }
      guard recording else { return }
      let candidate =
        hostname == nil ? buffer.possibleHostname(owner: token, ip: address, now: timestamp) : nil
      var row = ObservedConnection(
        id: id, source: "networkExtension", appName: app.0,
        appIdentifier: app.1, pid: Int(identity.pid), remoteAddress: address,
        remotePort: port, hostname: hostname, transport: transport,
        state: block || appBlocked ? "Connection blocked locally" : "Connection observed",
        timestamp: timestamp,
        hostnameSource: hostname == nil ? nil : (tlsName == nil ? "macOS" : "TLS ClientHello"),
        possibleDNSHostname: candidate)
      if appBlocked { row.appBlockMatch = true }
      buffer.append(row, uid: identity.uid)
    }
    return needsIdentity ? .pause : fallback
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
