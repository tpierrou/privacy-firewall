import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var firewallBridge: MacOSFirewallBridge?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    firewallBridge = MacOSFirewallBridge(messenger: flutterViewController.engine.binaryMessenger)
    title = "Privacy Firewall — local network insights"
    minSize = NSSize(width: 640, height: 620)
    setContentSize(NSSize(width: 1100, height: 820))

    super.awakeFromNib()
  }

  var dnsBlockingEnabled: Bool { firewallBridge?.dnsBlockingEnabled == true }
  var needsDNSCleanup: Bool { firewallBridge?.needsDNSCleanup ?? false }
  func finishDNSSession() async -> Bool {
    await firewallBridge?.finishDNSSession()
    return !needsDNSCleanup
  }
  func stopObservation() { firewallBridge?.shutdown() }
}
