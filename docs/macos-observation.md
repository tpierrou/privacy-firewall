# macOS flagged-endpoint observation

For the current signed DNS observation and blocking, see the [Mac testing guide](macos-dns-test.md). The following describes the earlier observation milestone.

Implemented milestone: 4 November 2026. Observation only: **no traffic is blocked**.
The existing iOS spike and native rule-preview laboratory are retained separately.

## What works now

```sh
flutter pub get
flutter run -d macos
```

Open **Protection** and click **Start**. The development build uses **Live IP snapshots**. Collection is off at
launch and starts only on this explicit action. The native host calls Apple's
`/usr/bin/nettop -L 1 -n -x -J state,bytes_in,bytes_out` every three seconds, on a
background queue. `-n` disables name resolution. No shell, sudo, external DNS,
packet capture, proxy, certificate, or remote classification is used.

This direct-distribution build is **not App Sandbox-isolated**: nettop needs
access to socket metadata. Removing this app's sandbox entitlement does not grant
admin access or disable macOS SIP/Gatekeeper, but it is a material security design
choice requiring review before distribution. Do not call this a Mac App Store
build or hide this change behind a feature flag.

The sampler sees socket snapshots, including already-established connections and
some system processes, not every attempted request. Short-lived connections can
be missed. Snapshot endpoints do not establish which side initiated a connection.
Original hostnames and full URLs are unavailable in this mode. Its
CSV parser fails explicitly if the expected format is unavailable.

### Flag an endpoint on this computer

1. Start IP observation.
2. Open **Activity** and turn off **Flagged records only**.
3. Inspect a connection's app/process, IP, port, transport, and source.
4. In **Flags & sources**, add that literal IP with an explanatory label.
5. Existing and subsequent matching records become flagged. This is your local
   classification, not a company-ownership, maliciousness, or exfiltration verdict.

Domain flags can be saved now, but **cannot match an IP-only snapshot**. We never
resolve a flag domain to IPs and pretend that unrelated tenants on those IPs are
the same tracker. Domain matching uses original hostnames from the signed
observer below, where supplied by macOS.

### Quick test on this Mac

From Terminal:

```sh
cd '/Users/timmy/Documents/ChatGPT/ad blocker'
/Users/timmy/development/flutter/bin/flutter run -d macos
```

Leave Terminal running while using the app. Start **Live IP snapshots**, open
**Activity**, and turn off **Flagged records only**. Use a browser or another
networked app, then allow several seconds for a sample. Follow the IP-flag steps
above; inspect the resulting match in Activity and its group in Applications.
An empty flagged view before adding an IP rule is expected: the five starter
rules are domains, and this mode does not observe hostnames.

For a repeatable test without contacting any external website, quit the manually
running app and run:

```sh
/Users/timmy/development/flutter/bin/flutter test integration_test/macos_observation_test.dart -d macos
```

This holds a real local TCP connection open, checks the native observation and
temporary IP flag through the dashboard, then removes its temporary rule. Run
the normal app command again afterward to return to the interactive dashboard.
This test does not install or validate the signed domain observer.

## Dashboard views

- **Overview:** retained observed connections, flagged records, app/process groups,
  hostname visibility, last successful sample, and bounded-buffer information.
- **Activity:** flagged-only/all-records toggle, search, source/app/endpoint
  details, match explanations, and clear-session confirmation.
- **Applications:** app-identifier groups when available, otherwise explicitly
  process-name groups; observed/flagged totals and distinct observed destinations.
  Browser helpers may remain separate. Clicking a group filters activity.
- **Flags & sources:** inspectable starter evidence, local domain/IP rules,
  source links and rule removal.

Connection IDs are flow IDs or sampled PID/socket tuples, **not HTTP request
counts**. Repeated samples update existing records. A reused socket tuple can
merge observations; a snapshot is not proof of a newly initiated connection.
Records retain their source if modes are changed. No payload, full URL, bytes
saved, tracking-success score, or sensor-data transmission is inferred.

## Retention and privacy

- By default, recent activity keeps up to 30,000 records for up to six hours in host memory. The current build also saves flagged or blocked records to a local, bounded SQLite archive. See the [retention limits](macos-dns-test.md#read-the-dashboard).
- Your user-defined flag rules persist in app UserDefaults; they can be removed
  individually. Default evidence records live in source code, not a remote API.
- The extension has an additional bounded 2,000-record/30-minute memory buffer
  and a bounded 128-item metadata queue. Buffer/queue losses are disclosed.
- Activity is never printed to the console, sent to a flag provider, or included
  in the source-review archive.
- Clear erases local history and requests deletion of the authenticated user’s records, pending DNS questions and address hints from the active extension. A timestamp cutoff discards older in-flight samples.
  If sampling continues, currently open sockets can appear again as newly seen.
- The app stops its sampler/XPC client at termination. The extension retains
  records only for users with an authenticated connected client; disconnecting
  the last client removes that user's records. The pass-through configuration
  may remain installed; use **Disable our observer configuration** to turn it off.

## Signed hostname observer

The optional socket filter records outbound connection metadata. It prefers the hostname supplied by macOS. For a TCP connection to port 443 with an unknown hostname, it requests up to 16,389 bytes of the initial outbound TLS handshake to read a visible server name. The parser skips encrypted ClientHello names and discards the handshake bytes. During blocking, broad domain lists cover ports 80 and 443. [App-specific rules](macos-dns-test.md#test-app-blocks-and-traffic-volumes) cover identified sockets on any port. Statistics and close reports supply byte counts. The separate DNS proxy observes ordinary DNS and can refuse matching names and CNAME answers. See the [DNS testing guide](macos-dns-test.md).

App identity is resolved from the kernel's
**source-app audit token**, not the iOS-only `sourceAppIdentifier`, a reverse-DNS
lookup, or an unverified PID. If the app exits before identity resolution or
signing metadata is unavailable, identity is shown as Unknown. Signing metadata
work runs off the flow callback on a bounded queue.

Host and extension exchange bounded JSON snapshots through XPC. Both peers use
`setCodeSigningRequirement` to pin the exact bundle ID and signing team under an
Apple signing anchor. The extension derives the requesting UID from XPC and the
flow-owning UID from the kernel audit token. It never accepts a requested UID
from a message or exposes another user's/root's records. This isolation is
unit-tested, but the installed XPC/sandbox path still needs an actual signed run.

### Provisioned setup

The installed Apple Development certificate is not sufficient by itself. You need:

1. Owned, explicit host and extension IDs and compatible provisioning profiles.
   Current IDs are `com.privacyfirewall.privacyFirewall.macOS` and its `.Observer`
   suffix. If changing them, update AppInfo.xcconfig, ObserverConfiguration,
   the extension Info.plist, packaging script, and integration-test expectation.
2. Host entitlements for system-extension installation and content-filter system
   extension use; an extension profile with the matching content-filter entitlement.
3. For testing with normal macOS security checks on our direct-distribution path,
   a **Developer ID Application** identity and matching **Developer ID** profiles,
   followed by notarization of the packaged app and its extension. An Apple
   Development identity is not a substitute for this notarized build. No private
   key/profile is committed here.

Use your paid Apple Developer team to create the certificate (Account Holder
role), register the two explicit IDs, enable the relevant capabilities, and
generate/download the matching profiles. See Apple's
[Developer ID certificate instructions](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/)
and [Network Extension entitlement reference](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.networking.networkextension).

First [prepare and verify the signed DNS lists](blocklists.md#prepare-a-signed-build).

```sh
export PF_SIGN_IDENTITY='Developer ID Application: your name (YOURTEAMID)'
export PF_TEAM_ID='YOURTEAMID'
export PF_HOST_PROFILE='/absolute/path/to/host.provisionprofile'
export PF_OBSERVER_PROFILE='/absolute/path/to/observer.provisionprofile'
bash scripts/build_macos_observer.sh
```

The script validates team/explicit IDs and required entitlement entries, compiles
the host and observer, packages into a **new build directory**, and signs
inside-out. It does not install, activate, notarize, or publish. It builds and verifies an observer slice for every architecture present in the host. Runtime testing on Intel hardware remains pending.

**Before installing:** notarize the packaged app including its extension, then
staple and validate the ticket. The build script does not perform this step.
Apple requires App Store distribution or notarization for system extensions;
normal Xcode development builds are not automatically notarized. Follow Apple's
[notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)
and [system-extension requirements](https://developer.apple.com/documentation/systemextensions).
The notarization service receives the submitted application binary, not dashboard
connection history. Keep signing credentials in your keychain, outside this repo.

After notarization succeeds, copy the resulting app into `/Applications` yourself, launch it, open
**Protection → Advanced options**, and request approval for the optional connection filter. Complete normal macOS prompts yourself;
do not disable SIP/Gatekeeper or use undocumented development workarounds.
Then choose **Observe only**, leave **Live IP snapshots** off and click **Start**. A saved/enabled
configuration alone does not establish health: the UI requires an authenticated
snapshot. If it fails, stop/restart the client and inspect the setup before
assuming there is no activity. Disable only our configuration when finished.

## Verification

```sh
dart format --output=none --set-exit-if-changed lib test integration_test
flutter analyze
flutter test
swift test --package-path native/macos/PrivacyFirewallCore
swift build --package-path native/macos/NetworkObserver -c release
flutter test integration_test/macos_observation_test.dart -d macos
flutter test integration_test/macos_foundation_test.dart -d macos
flutter build macos --release
bash -n scripts/build_macos_observer.sh scripts/export_macos_review.sh
```

The live test holds a real TCP connection on `127.0.0.1`, adds a temporary local
flag, verifies the actual native sampler reports the correct PID/port and flag,
and confirms that no domain is invented. It removes only its own flag and closes
its sockets. It makes no external network connection. Fixture-based UI/parser
tests are separate from this live test.

Not verified yet: provisioned extension installation/activation, signed XPC in
the deployed sandbox, real hostname coverage, notarization, sustained-load
performance, Intel runtime behaviour, and other supported macOS versions.

## Validation record — 4 November 2026

On this Apple silicon Mac (macOS 26.3, Xcode 26.6, Flutter 3.32.8):

- 25 Swift tests passed, including user isolation, retention, matching, parser
  boundaries, IPv4-mapped IPv6, and preservation of invalid saved configuration.
- 19 Flutter tests passed, including all four views, narrow-window layout,
  provenance, strict protocol decoding, read failures, and stale-read races.
- Both native Mac integration tests passed: the existing bridge test and the
  real, held TCP loopback connection test with an actual matched local flag.
- Flutter analysis, formatting, plist validation, shell syntax checks, and
  macOS debug/release builds passed.
- The separate Network Extension executable builds in release mode.

The signed-extension packaging script was not run with actual profiles, no
extension was installed/activated, and nothing was published. Compiler/tests are
not a security audit or evidence of live domain coverage.
