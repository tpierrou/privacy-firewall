// swift-tools-version: 5.9
import PackageDescription

let package = Package(
  name: "PrivacyFirewallObserver",
  platforms: [.macOS(.v13)],
  dependencies: [.package(path: "../PrivacyFirewallCore")],
  targets: [
    .executableTarget(
      name: "PrivacyFirewallObserver",
      dependencies: [.product(name: "PrivacyFirewallCore", package: "PrivacyFirewallCore")]),
    .testTarget(name: "NetworkObserverTests", dependencies: ["PrivacyFirewallObserver"])
  ]
)
