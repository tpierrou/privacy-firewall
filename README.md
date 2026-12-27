# Privacy Firewall

A local-first privacy firewall with source available for noncommercial use.

## macOS: start here

Open **Protection**, choose a mode and click **Start**. The app opens stopped with **Observe only** selected. To change modes, click **Stop** first.

| Mode | Blocks listed domains | Adds activity to the dashboard |
| --- | --- | --- |
| Observe only | No | Yes |
| Block only | Yes | No |
| Block & observe | Yes | Yes |

On macOS 15 or later the signed app uses the Mac’s DNS proxy slot and forwards allowed lookups to their original resolver. Under **Protection → Blocklists → Manage**, choose **Strict** for HaGeZi Pro, supported AdGuard DNS rules and five documented analytics hosts, or **Custom** to select sources. Both accept personal exceptions and blocks. The optional California registry only adds context. See [blocklist setup, licensing and updates](docs/blocklists.md). Personal flags only highlight matches. Enable **Protection → App connections** to see direct IP connections and transfer totals by app. To leave DNS unchanged, select **Observe only → Advanced options → Live IP snapshots**. Use the toolbar gear to adjust activity retention.

Use **Applications → Most data** to find high-volume apps and open one to review destinations. In a signed observer record, choose **Block for this app** to restrict one exact destination. IP blocks require **App connections**. DNS domain blocks work without it. [Coverage, measurement and test steps](docs/macos-dns-test.md#test-app-blocks-and-traffic-volumes)

By default, recent activity stays in memory for up to six hours or 30,000 records. Flagged and blocked records are stored locally for up to 30 days, subject to the archive size limits. [Mac testing guide](docs/macos-dns-test.md)

The observer package includes a matching extension for each host architecture. Runtime testing has been on Apple silicon.

The ordinary Flutter development build uses Apple's numeric-only `nettop` snapshots. The signed system extension supplies DNS and socket events. The direct-distribution sampler runs outside App Sandbox.

```sh
flutter pub get
flutter run -d macos
```

Read the [macOS release plan](docs/macos-release-plan.md) for the milestones from
signed network-extension testing to a notarized release, and the
[foundation guide](docs/macos-foundation.md) for scope and verification commands.
The host uses a local Swift package at `native/macos/PrivacyFirewallCore`.

Current instructions: [observation guide](docs/macos-observation.md),
[flag sources](docs/flag-sources.md), and [code-review index](docs/macos-code-review.md).
The foundation guide is the historical October milestone, not the current feature list.

## Before your first commit

Run these commands from the repository root on each Mac where you develop.

```sh
brew install betterleaks pre-commit
pre-commit install --install-hooks
```

The hook checks staged changes for secrets. To scan the full local Git history, run
`betterleaks git . --redact`. If a real credential was committed, revoke or rotate
it at the provider before removing it from the code.

## Existing iOS proof of concept

The current milestone deliberately proves a narrow claim: a normal, unmanaged
iPhone can use an App-Store-supported Safari declarative content blocker to
block a small synthetic list without a VPN, traffic inspection, or server.

## What is implemented

- Flutter status screen with enable/disable Settings shortcuts.
- Native Swift bridge reporting the real Safari content-blocker state.
- Safari content-blocker extension with three IANA-reserved test domains.
- Locally generated rule updates through a shared App Group.
- Pure Dart domain normalization, matching, and Safari-rule compilation tests.
- Android project retained and compiling, with filtering explicitly marked as
  unsupported during this iOS-first spike.

The iOS proof of concept does **not** claim system-wide filtering. The classic Safari declarative
API does not expose matched requests, so the blocked count is honestly shown as
unavailable rather than estimated.

Read [the iOS filtering spike](docs/ios-filtering-spike.md) before extending the
product. It explains the iOS 26 URL Filter path, its required PIR server and
distribution approval, and the restrictions on older Network Extension APIs.

## Run on a physical iPhone

Requirements: Flutter, Xcode 26 or newer, an Apple development team, and an
iPhone running iOS 16 or newer.

1. Run `flutter pub get`.
2. Open `ios/Runner.xcworkspace` in Xcode.
3. Select the **Runner** project, then set the same development team for the
   **Runner** and **SafariContentBlocker** targets.
4. In the project build settings, change `PRIVACY_FIREWALL_APP_ID` from
   `com.privacyfirewall.privacyFirewall` to a bundle identifier unique to your
   Apple developer account.
5. For both targets, confirm the App Groups capability contains
   `group.<your PRIVACY_FIREWALL_APP_ID>`. Xcode may ask to register it.
6. Select the connected iPhone and run the **Runner** scheme.
7. Tap **Enable in Safari Settings**, enable **Privacy Firewall**, and return to
   the app. On iOS versions before 26.2, navigate manually to Settings > Apps >
   Safari > Extensions if the generic app Settings page opens.
8. In Safari, visit `https://example.com`. Safari should prevent the page from
   loading while the extension is enabled. Disable the extension and reload to
   establish the control case.

`example.com`, `example.org`, and `example.net` are reserved for documentation
and testing. The iOS demo uses only these test domains.

Android release packages default to unsigned. To sign one, supply an ignored `android/key.properties` with `storeFile` (relative to `android/` or absolute), `storePassword`, `keyAlias` and `keyPassword`.

## Verify locally

```sh
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build ios --simulator --no-codesign
```

## Repository map

```text
lib/
  app/                         application shell and theme
  data/blocklists/             synthetic POC rules
  domain/blocking/             platform-independent models and compilers
  features/dashboard/          minimal spike UI
  features/desktop/            macOS foundation and native rule laboratory
  platform/desktop/            versioned macOS bridge protocol
  platform/filtering/          filtering abstraction and Flutter bridge
ios/
  Runner/                      native Flutter host and Safari bridge
  SafariContentBlocker/        declarative content-blocker extension
macos/                        Flutter desktop host and native bridge
native/macos/PrivacyFirewallCore/  shared native policy package and tests
integration_test/             real macOS bridge smoke test
docs/
  ios-filtering-spike.md       API decision record and risks
  privacy-architecture.md      privacy invariants
  macos-release-plan.md        active roadmap and release gates
  macos-foundation.md          desktop scope, run, and verification guide
```

## License

Privacy Firewall's original application code is available under the
[PolyForm Noncommercial License 1.0.0](LICENSE). You can inspect, use,
modify and share it for noncommercial purposes under those terms.
For commercial use outside the license, obtain separate permission.

HaGeZi Multi PRO, AdGuard DNS Filter and the merged DNS index retain
[GPLv3 terms](docs/blocklists.md#distribution-review). The application's
noncommercial restriction does not apply to that data. See [NOTICE.md](NOTICE.md)
for the scope of each license.
