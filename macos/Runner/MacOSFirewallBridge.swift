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
  private var checkingLists = false
  private let updateURL: URL? = {
    guard let file = Bundle.main.resourceURL?.appendingPathComponent("Blocklists/update-url"),
      let text = try? String(contentsOf: file, encoding: .utf8)
    else { return nil }
    return URL(string: text)
  }()

  init(messenger: FlutterBinaryMessenger) {
    let archiveURL = FileManager.default.urls(
      for: .applicationSupportDirectory, in: .userDomainMask
    )
    .first?.appendingPathComponent("PrivacyFirewall/FlaggedActivity.sqlite")
    monitor = try? ConnectionMonitor(archiveURL: archiveURL)
    dnsSession = monitor.map { DNSProxySession(monitor: $0) }
    channel = FlutterMethodChannel(name: "com.privacyfirewall/desktop", binaryMessenger: messenger)
    if dnsAvailable {
      installation.readFilterConfiguration()
      Task { await dnsSession?.recover() }
    }
    if dnsAvailable {
      Task { [weak self] in
        while let active = self?.dnsAvailable, active {
          await self?.checkLists()
          try? await Task.sleep(nanoseconds: 24 * 3600 * 1_000_000_000)
        }
      }
    }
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
      case "setAppBlock":
        guard let monitor, dnsAvailable, monitor.hasVerifiedLists,
          let args = call.arguments as? [String: Any], let app = args["app"] as? String,
          let destination = args["destination"] as? String, let enabled = args["enabled"] as? Bool
        else { throw BridgeError.invalidInput }
        do {
          try monitor.setAppBlock(app: app, destination: destination, enabled: enabled)
          result(nil)
        } catch {
          result(
            FlutterError(
              code: "app_rule_failed",
              message:
                "Could not save this app rule. Check Always allow, the 500-rule limit and the reserved health check example.com.",
              details: nil))
        }
      case "saveLists":
        guard let monitor, !needsDNSCleanup, monitor.activeMode == nil,
          let args = call.arguments as? [String: Any], let settings = args["settings"],
          let registry = args["registry"] as? String
        else { throw BridgeError.invalidInput }
        let data = try JSONSerialization.data(withJSONObject: settings)
        Task {
          do {
            var brokers: BrokerRegistry?
            if registry == "download" {
              let csv = try await ListDownload.read(BrokerRegistry.url, limit: 4_000_000)
              brokers = try BrokerRegistry(csv: csv)
            } else if registry == "remove" {
              brokers = BrokerRegistry()
            }
            guard !needsDNSCleanup else { throw ListError.invalidSettings }
            let imported = brokers
            try await Task.detached {
              try monitor.saveLists(data, brokers: imported)
            }.value
            result(nil)
          } catch {
            result(
              FlutterError(
                code: "lists_failed",
                message:
                  "Could not save your settings. Check the registry download and domain entries. Previous settings were kept.",
                details: nil))
          }
        }
      case "checkLists":
        Task {
          await checkLists(manual: true)
          result(nil)
        }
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
          guard monitor.hasVerifiedLists else { throw BridgeError.monitorUnavailable }
          try dnsSession.start(using: installation, mode: .observeOnly)
        } else {
          try monitor.start(mode: mode)
        }
        result(nil)
      case "enableDNSBlocking":
        guard dnsAvailable, monitor?.hasVerifiedLists == true, let dnsSession else {
          throw BridgeError.monitorUnavailable
        }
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

  private func checkLists(manual: Bool = false) async {
    guard let monitor, !checkingLists else { return }
    checkingLists = true
    defer { checkingLists = false }
    do {
      let data: Data
      if let updateURL {
        data = try await ListDownload.read(updateURL, limit: DomainIndex.maxBytes)
      } else {
        // Development builds can receive releases locally without a hosted feed.
        guard
          let folder = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
          ).first
        else { return }
        let file = folder.appendingPathComponent("PrivacyFirewall/Blocklists/incoming.pfl")
        guard FileManager.default.fileExists(atPath: file.path) else {
          if manual {
            monitor.setListStatus("No local update found. This build has no online feed.")
          }
          return
        }
        guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
          size <= DomainIndex.maxBytes
        else { throw ListError.invalidList }
        data = try Data(contentsOf: file)
      }
      try await Task.detached(priority: .utility) { try monitor.installLists(data) }.value
    } catch {
      monitor.setListStatus("List update failed. Previous rules kept.")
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
        snapshot["onlineListUpdates"] = self.updateURL != nil
        snapshot["installationStatus"] = self.installation.status
        snapshot["filterConfigured"] = self.installation.filterConfigured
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
