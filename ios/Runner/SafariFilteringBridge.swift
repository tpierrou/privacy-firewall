import Flutter
import SafariServices
import UIKit

final class SafariFilteringBridge {
  private static let channelName = "com.privacyfirewall/filtering"
  private static let appBundleIdentifier =
    Bundle.main.bundleIdentifier ?? "com.privacyfirewall.privacyFirewall"
  private static let extensionIdentifier =
    "\(appBundleIdentifier).SafariContentBlocker"
  private static let appGroupIdentifier = "group.\(appBundleIdentifier)"
  private static let rulesFilename = "blockerList.json"

  @MainActor private lazy var ruleStore = SafariRuleStore()
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: Self.channelName,
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getStatus":
      getStatus(result: result)
    case "openExtensionSettings":
      openExtensionSettings(result: result)
    case "updateRules":
      updateRules(call.arguments, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func getStatus(result: @escaping FlutterResult) {
    SFContentBlockerManager.getStateOfContentBlocker(
      withIdentifier: Self.extensionIdentifier
    ) { state, error in
      DispatchQueue.main.async {
        if let error {
          result(
            FlutterError(
              code: "status_unavailable",
              message: error.localizedDescription,
              details: nil
            )
          )
          return
        }

        let enabled = state?.isEnabled == true
        result([
          "state": enabled ? "enabled" : "disabled",
          "scope": "Safari only",
          "detail": enabled
            ? "The declarative test rules are active in Safari."
            : "Enable the Privacy Firewall content blocker in Safari Settings.",
        ])
      }
    }
  }

  private func openExtensionSettings(result: @escaping FlutterResult) {
    if #available(iOS 26.2, *) {
      SFSafariSettings.openExtensionsSettings(
        forIdentifiers: [Self.extensionIdentifier]
      ) { error in
        if let error {
          result(
            FlutterError(
              code: "settings_unavailable",
              message: error.localizedDescription,
              details: nil
            )
          )
        } else {
          result(nil)
        }
      }
      return
    }

    guard let url = URL(string: UIApplication.openSettingsURLString) else {
      result(
        FlutterError(
          code: "settings_unavailable",
          message: "The Settings URL could not be created.",
          details: nil
        )
      )
      return
    }

    UIApplication.shared.open(url) { opened in
      if opened {
        result(nil)
      } else {
        result(
          FlutterError(
            code: "settings_unavailable",
            message: "iOS did not open Settings.",
            details: nil
          )
        )
      }
    }
  }

  private func updateRules(_ arguments: Any?, result: @escaping FlutterResult) {
    guard
      let arguments = arguments as? [String: Any],
      let json = arguments["json"] as? String,
      let data = json.data(using: .utf8),
      data.count <= 5_000_000
    else {
      result(
        FlutterError(
          code: "invalid_rules",
          message: "Rules must be valid UTF-8 JSON smaller than 5 MB.",
          details: nil
        )
      )
      return
    }

    do {
      let object = try JSONSerialization.jsonObject(with: data)
      guard object is [[String: Any]] else {
        throw RuleUpdateError.notAnArray
      }
      guard
        let container = FileManager.default.containerURL(
          forSecurityApplicationGroupIdentifier: Self.appGroupIdentifier
        )
      else {
        throw RuleUpdateError.appGroupUnavailable
      }

      let destination = container.appendingPathComponent(Self.rulesFilename)
      Task { @MainActor in
        do {
          try await ruleStore.update(data, at: destination) {
            try await SFContentBlockerManager.reloadContentBlocker(
              withIdentifier: Self.extensionIdentifier)
          }
          result(nil)
        } catch {
          result(
            FlutterError(code: "reload_failed", message: error.localizedDescription, details: nil))
        }
      }
    } catch {
      result(
        FlutterError(
          code: "rule_update_failed",
          message: error.localizedDescription,
          details: nil
        )
      )
    }
  }
}

private enum RuleUpdateError: LocalizedError {
  case notAnArray
  case appGroupUnavailable

  var errorDescription: String? {
    switch self {
    case .notAnArray:
      "The content blocker payload must be a JSON array."
    case .appGroupUnavailable:
      "The shared App Group is not configured for this signing team."
    }
  }
}
