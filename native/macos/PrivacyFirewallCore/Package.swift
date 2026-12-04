// swift-tools-version: 5.9
import PackageDescription

let package = Package(
  name: "PrivacyFirewallCore",
  platforms: [.macOS(.v13)],
  products: [.library(name: "PrivacyFirewallCore", targets: ["PrivacyFirewallCore"])],
  targets: [
    .target(name: "PrivacyFirewallCore"),
    .testTarget(name: "PrivacyFirewallCoreTests", dependencies: ["PrivacyFirewallCore"]),
  ]
)
