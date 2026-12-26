import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply
  {
    guard let window = mainFlutterWindow as? MainFlutterWindow, window.needsDNSCleanup else {
      return .terminateNow
    }
    Task { @MainActor in
      while !(await window.finishDNSSession()) {
        let alert = NSAlert()
        alert.messageText = "Privacy Firewall could not confirm DNS was turned off."
        alert.informativeText =
          "Retry cleanup, or turn off Privacy Firewall DNS in System Settings → Network → VPN & Filters before quitting."
        alert.addButton(withTitle: "Retry cleanup")
        alert.addButton(withTitle: "Open Network Settings")
        alert.addButton(withTitle: "Stay open")
        let choice = alert.runModal()
        if choice != .alertFirstButtonReturn {
          window.makeKeyAndOrderFront(nil)
          if choice == .alertSecondButtonReturn,
            let url = URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension")
          {
            NSWorkspace.shared.open(url)
          }
          sender.reply(toApplicationShouldTerminate: false)
          return
        }
      }
      sender.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }

  override func applicationWillTerminate(_ notification: Notification) {
    (mainFlutterWindow as? MainFlutterWindow)?.stopObservation()
    super.applicationWillTerminate(notification)
  }
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return (mainFlutterWindow as? MainFlutterWindow)?.dnsBlockingEnabled != true
  }

  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool)
    -> Bool
  {
    if !flag { mainFlutterWindow?.makeKeyAndOrderFront(nil) }
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
