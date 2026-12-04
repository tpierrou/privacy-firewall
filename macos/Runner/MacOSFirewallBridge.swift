import Cocoa
import FlutterMacOS
import PrivacyFirewallCore

/// All activity comes from a native observer. Rule previews remain separate.
@MainActor
final class MacOSFirewallBridge {
  private let channel: FlutterMethodChannel
  private let monitor: ConnectionMonitor?
  private let installation = ObserverInstallation()

  private let dnsTrial: DNSProxyTrial?

  init(messenger: FlutterBinaryMessenger) {
    monitor = try? ConnectionMonitor()
    dnsTrial = monitor.map { DNSProxyTrial(monitor: $0) }
    channel = FlutterMethodChannel(name: "com.privacyfirewall/desktop", binaryMessenger: messenger)
    if dnsAvailable { Task { await dnsTrial?.recover() } }
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    do {
      switch call.method {
      case "getObservationSnapshot":
        guard let monitor else { throw BridgeError.monitorUnavailable }
        var snapshot = try monitor.snapshot()
        snapshot["installationStatus"] = installation.status
        snapshot["extensionBundled"] = hasBundledSystemExtension
        snapshot["dnsAvailable"] = dnsAvailable
        snapshot["dnsNeedsCleanup"] = dnsTrial?.needsCleanup ?? false
        snapshot["dnsBusy"] = dnsTrial?.busy ?? false
        snapshot["dnsStatus"] = dnsTrial?.status ?? ""
        snapshot["dnsDeadline"] = dnsTrial?.deadline?.timeIntervalSince1970 as Any? ?? NSNull()
        result(snapshot)
      case "startObservation":
        guard let monitor, let arguments = call.arguments as? [String: Any],
          let mode = arguments["mode"] as? String
        else { throw BridgeError.invalidInput }
        if mode == "networkExtension", dnsAvailable, let dnsTrial {
          try dnsTrial.start(using: installation, observationOnly: true)
        } else {
          try monitor.start(mode: mode)
        }
        result(nil)
      case "startDNSTrial":
        guard dnsAvailable, let dnsTrial else { throw BridgeError.monitorUnavailable }
        try dnsTrial.start(using: installation)
        result(nil)
      case "stopDNSTrial":
        Task {
          await dnsTrial?.endBlockingTest()
          result(nil)
        }
      case "stopObservation":
        Task {
          if needsDNSCleanup { await dnsTrial?.stop(restoreObservation: false) }
          monitor?.stop()
          result(nil)
        }
      case "clearObservationHistory":
        guard let monitor else { throw BridgeError.monitorUnavailable }
        monitor.clear { cleared in
          if cleared {
            result(nil)
          } else {
            result(
              FlutterError(
                code: "clear_failed",
                message: "The extension could not confirm clearing its history.", details: nil))
          }
        }
      case "addFlag":
        guard let monitor, let arguments = call.arguments as? [String: Any],
          let pattern = arguments["pattern"] as? String, let name = arguments["name"] as? String,
          pattern.utf8.count <= 253
        else { throw BridgeError.invalidInput }
        let category = arguments["category"] as? String ?? "User-defined"
        result(try monitor.addFlag(pattern: pattern, name: name, category: category))
      case "removeFlag":
        guard let monitor, let arguments = call.arguments as? [String: Any],
          let id = arguments["id"] as? String, id.count <= 100
        else { throw BridgeError.invalidInput }
        try monitor.removeFlag(id: id)
        result(nil)
      case "activateDomainObserver":
        try installation.activate()
        result(nil)
      case "disableDomainObserver":
        Task {
          if needsDNSCleanup { await dnsTrial?.stop(restoreObservation: false) }
          monitor?.stop()
          installation.disable()
          result(nil)
        }
      case "getReadiness":
        let rules = try DiagnosticPolicy.rules()
        result([
          "schemaVersion": 1,
          "phase": "foundation",
          "operatingSystem": ProcessInfo.processInfo.operatingSystemVersionString,
          "bundleIdentifier": Bundle.main.bundleIdentifier ?? "Unknown",
          "ruleCount": rules.count,
          "extensionBundled": hasBundledSystemExtension,
        ])
      case "previewRule":
        guard let arguments = call.arguments as? [String: Any],
          let hostname = arguments["hostname"] as? String,
          hostname.utf8.count <= 1024
        else {
          result(
            FlutterError(
              code: "invalid_input", message: "Enter a hostname, not a URL.", details: nil))
          return
        }
        let engine = try RuleEngine(rules: DiagnosticPolicy.rules())
        let evaluation = engine.evaluate(hostname: hostname)
        result([
          "schemaVersion": 1,
          "action": evaluation.action.rawValue,
          "reason": evaluation.reason.rawValue,
          "hostname": evaluation.hostname as Any? ?? NSNull(),
          "ruleID": evaluation.ruleID as Any? ?? NSNull(),
          "enforced": false,
        ])
      default:
        result(FlutterMethodNotImplemented)
      }
    } catch {
      // Do not include submitted hostnames in errors or console logs.
      result(
        FlutterError(
          code: "native_failure",
          message:
            "The operation failed. Check the hostname/IP, collector mode, or signed observer setup.",
          details: nil))
    }
  }

  var needsDNSCleanup: Bool { dnsTrial?.needsCleanup == true || dnsTrial?.busy == true }
  func finishDNSTrial() async { await dnsTrial?.stop(restoreObservation: false) }

  private var dnsAvailable: Bool {
    if #available(macOS 15, *) { return hasBundledSystemExtension }
    return false
  }

  func shutdown() { monitor?.stop() }
  private enum BridgeError: Error { case invalidInput, monitorUnavailable }

  private var hasBundledSystemExtension: Bool {
    let directory = Bundle.main.bundleURL.appendingPathComponent(
      "Contents/Library/SystemExtensions")
    let entries =
      (try? FileManager.default.contentsOfDirectory(
        at: directory, includingPropertiesForKeys: nil
      )) ?? []
    return entries.contains { $0.pathExtension == "systemextension" }
  }
}
