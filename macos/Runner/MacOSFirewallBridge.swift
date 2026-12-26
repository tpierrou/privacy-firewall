import Cocoa
import FlutterMacOS
import PrivacyFirewallCore

/// All activity comes from a native observer. Rule previews remain separate.
@MainActor
final class MacOSFirewallBridge {
  private let channel: FlutterMethodChannel
  private let monitor: ConnectionMonitor?
  private let installation = ObserverInstallation()

  private let dnsSession: DNSProxySession?

  init(messenger: FlutterBinaryMessenger) {
    let archiveURL = FileManager.default.urls(
      for: .applicationSupportDirectory, in: .userDomainMask
    )
    .first?.appendingPathComponent("PrivacyFirewall/FlaggedActivity.sqlite")
    monitor = try? ConnectionMonitor(archiveURL: archiveURL)
    dnsSession = monitor.map { DNSProxySession(monitor: $0) }
    channel = FlutterMethodChannel(name: "com.privacyfirewall/desktop", binaryMessenger: messenger)
    if dnsAvailable { Task { await dnsSession?.recover() } }
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    do {
      switch call.method {
      case "getObservationSnapshot":
        guard let monitor else { throw BridgeError.monitorUnavailable }
        readObservationSnapshot(monitor, result: result)
      case "setActivityRecordLimits":
        guard let monitor, let arguments = call.arguments as? [String: Int],
          let recent = arguments["recent"], let saved = arguments["saved"],
          let recentMinutes = arguments["recentMinutes"], let savedDays = arguments["savedDays"],
          let savedMiB = arguments["savedMiB"]
        else { throw BridgeError.invalidInput }
        DispatchQueue.global(qos: .userInitiated).async {
          let savedLimits =
            (try? monitor.setActivityRecordLimits(
              recent: recent, saved: saved,
              recentMinutes: recentMinutes, savedDays: savedDays, savedMiB: savedMiB)) != nil
          DispatchQueue.main.async {
            result(
              savedLimits
                ? nil
                : FlutterError(
                  code: "limits_failed",
                  message:
                    "Could not apply the activity limits. Check access to saved history and try again.",
                  details: nil))
          }
        }
      case "getArchivedActivity":
        guard let monitor else { throw BridgeError.monitorUnavailable }
        monitor.archivedActivity { data in
          if let data {
            result(String(decoding: data, as: UTF8.self))
          } else {
            result(
              FlutterError(
                code: "archive_unavailable", message: "Could not read saved activity.", details: nil
              ))
          }
        }
      case "startObservation":
        guard let monitor, let arguments = call.arguments as? [String: Any],
          let mode = arguments["mode"] as? String
        else { throw BridgeError.invalidInput }
        guard !needsDNSCleanup, monitor.activeMode == nil else { throw BridgeError.invalidInput }
        if mode == "networkExtension", dnsAvailable, let dnsSession {
          try dnsSession.start(using: installation, mode: .observeOnly)
        } else {
          try monitor.start(mode: mode)
        }
        result(nil)
      case "enableDNSBlocking":
        guard dnsAvailable, let dnsSession else { throw BridgeError.monitorUnavailable }
        guard let arguments = call.arguments as? [String: Bool],
          let recordActivity = arguments["recordActivity"]
        else { throw BridgeError.invalidInput }
        try dnsSession.start(
          using: installation, mode: recordActivity ? .blockAndObserve : .blockOnly)
        result(nil)
      case "stopObservation":
        Task {
          if needsDNSCleanup { await dnsSession?.stop() }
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
                message: "Could not confirm all local activity was cleared. Try again.",
                details: nil))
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
          if needsDNSCleanup { await dnsSession?.stop() }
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

  private func readObservationSnapshot(
    _ monitor: ConnectionMonitor, result: @escaping FlutterResult
  ) {
    // Sorting and serializing a full recent history can take time on a busy Mac.
    DispatchQueue.global(qos: .userInitiated).async {
      let snapshot = try? monitor.snapshot()
      DispatchQueue.main.async {
        guard var snapshot else {
          result(
            FlutterError(
              code: "snapshot_unavailable",
              message: "Could not read the current activity.", details: nil))
          return
        }
        snapshot["installationStatus"] = self.installation.status
        snapshot["extensionBundled"] = self.hasBundledSystemExtension
        snapshot["dnsAvailable"] = self.dnsAvailable
        snapshot["dnsNeedsCleanup"] = self.dnsSession?.needsCleanup ?? false
        snapshot["dnsBusy"] = self.dnsSession?.busy ?? false
        snapshot["dnsStatus"] = self.dnsSession?.status ?? ""
        snapshot["blockOnly"] = self.dnsSession?.activeMode == .blockOnly
        snapshot["dnsBlockingEnabled"] = self.dnsSession?.blockingEnabled ?? false
        result(snapshot)
      }
    }
  }

  var dnsBlockingEnabled: Bool { dnsSession?.blockingEnabled == true }
  var needsDNSCleanup: Bool { dnsSession?.needsCleanup == true || dnsSession?.busy == true }
  func finishDNSSession() async { await dnsSession?.stop() }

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
