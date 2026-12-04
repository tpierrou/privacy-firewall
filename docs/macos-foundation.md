# macOS foundation: run and verify

Historical milestone: 18 October 2026. For the current live-observation build,
read [the observation guide](macos-observation.md); statements below describe M0.

## What this build does

- Runs a macOS-specific Flutter desktop screen, separate from the iOS dashboard.
- Reads actual OS and bundle information through a native Swift method channel.
- Checks whether this app contains a system-extension bundle. This check is not
  an installation, approval, configuration, or enforcement-status query.
- Evaluates hostnames with the same dependency-free Swift core intended for the
  future native filter. The laboratory does not make a network request.
- Uses only reserved example domains, including one explicit allow exception.

There is **no active network filtering or live activity collection**. No system
extension is embedded, installed, or activated. No DNS settings, proxy, VPN, TLS
certificate, or Network Extension preferences are changed. There is no activity
database. Laboratory input/results are transient UI state, not network events.
The release app has no outgoing-network entitlement; the debug build permits
the Flutter development service, not analytics or traffic inspection.

## Run

Requirements: Flutter 3.32.8 / Dart 3.8.1 or a compatible newer SDK, Xcode, and
macOS 13+. Runtime compatibility has only been checked on the development Mac;
the provisional deployment target is not a tested release support matrix.

```sh
flutter pub get
flutter run -d macos
```

The foundation does not need the Network Extension entitlement. Signing and
system approval are required for the separate M1 extension milestone, not for
these pure rule evaluations.

Try these hostnames in **Rule laboratory**:

| Hostname | Expected preview |
|---|---|
| `ads.example.com` | Would block, synthetic rule `test-block-com` |
| `safe.example.com` | Would allow, explicit exception `test-allow-safe` |
| `notexample.com` | Would allow, no matching rule |
| `https://example.com/path` | Invalid hostname |

The words **Would block** are deliberate: these are local evaluations, never
proof of enforcement. Attempts and history remain unavailable/not recording.
The lab's policy allows missing/invalid hostnames; it does not guess a domain
from an IP. Production policy and performance must pass the later roadmap gates.

## Verification commands

```sh
dart format --output=none --set-exit-if-changed lib test integration_test
flutter analyze
flutter test
swift test --package-path native/macos/PrivacyFirewallCore
flutter build macos --debug
flutter build macos --release
flutter test integration_test/macos_foundation_test.dart -d macos
```

The integration test launches the actual Mac app and exercises the Flutter →
Swift → native rule-engine path, without a mock bridge or network interception.
Ordinary widget tests use test-only native responses to check rendering/errors.
The iOS domain/compiler tests remain part of `flutter test`.

## Source map

- `macos/Runner/MacOSFirewallBridge.swift`: diagnostics and preview bridge.
- `native/macos/PrivacyFirewallCore`: hostname validation and immutable policy.
- `lib/platform/desktop`: versioned native messages; no live-activity API yet.
- `lib/features/desktop`: foundation dashboard and laboratory.
- `test/desktop_foundation_test.dart`: protocol and widget regression tests.
- `integration_test/macos_foundation_test.dart`: actual macOS bridge smoke test.
- `docs/macos-release-plan.md`: implementation milestones and release gates.

## Validation record — 18 October 2026

Development machine: Apple silicon, macOS 26.3, Xcode 26.6, Flutter 3.32.8,
Dart 3.8.1. Checks completed on this machine:

- Dart formatting check: passed.
- Flutter static analysis: passed.
- Flutter domain, protocol, and widget tests: 12 passed.
- Swift native rule-engine tests: 11 passed.
- Actual macOS bridge integration test: 1 passed.
- macOS debug and release builds: passed.
- Release app launched and desktop layout inspected locally.

The release configuration is a local build, not a Developer ID-signed/notarized
distribution. Its current ad-hoc signature includes a development
`get-task-allow` entitlement; removing development entitlements is a release
gate, not a reason to treat this local artifact as ready to distribute.
This record does not establish network enforcement, production
performance, Intel compatibility, or compatibility with every macOS 13+ release.
The first real enforcement test remains M1.
