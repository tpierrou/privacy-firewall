import UIKit

final class ContentBlockerRequestHandler: NSObject, NSExtensionRequestHandling {
  private static let extensionSuffix = ".SafariContentBlocker"
  private static let hostBundleIdentifier: String = {
    let extensionIdentifier = Bundle.main.bundleIdentifier ?? ""
    guard extensionIdentifier.hasSuffix(extensionSuffix) else {
      return "com.privacyfirewall.privacyFirewall"
    }
    return String(extensionIdentifier.dropLast(extensionSuffix.count))
  }()
  private static let appGroupIdentifier = "group.\(hostBundleIdentifier)"
  private static let rulesFilename = "blockerList.json"

  func beginRequest(with context: NSExtensionContext) {
    guard let rulesURL = preferredRulesURL() else {
      context.cancelRequest(
        withError: NSError(
          domain: "PrivacyFirewall.ContentBlocker",
          code: 1,
          userInfo: [NSLocalizedDescriptionKey: "No content blocker rules were found."]
        )
      )
      return
    }

    let item = NSExtensionItem()
    item.attachments = [NSItemProvider(contentsOf: rulesURL)].compactMap { $0 }
    context.completeRequest(returningItems: [item], completionHandler: nil)
  }

  private func preferredRulesURL() -> URL? {
    if let container = FileManager.default.containerURL(
      forSecurityApplicationGroupIdentifier: Self.appGroupIdentifier
    ) {
      let updatedRules = container.appendingPathComponent(Self.rulesFilename)
      if FileManager.default.fileExists(atPath: updatedRules.path) {
        return updatedRules
      }
    }

    return Bundle.main.url(forResource: "blockerList", withExtension: "json")
  }
}
