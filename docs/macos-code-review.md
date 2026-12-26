# Reviewing the macOS observer

## First walkthrough

Suppose Chrome asks for `www.google-analytics.com` while ordinary observation is running. Follow that one lookup through these files, then repeat the trace with the blocking enabled.

1. **Identify the caller and the queried name.** In `handleNewFlow`, find the process identity supplied by macOS, the parsed DNS question, and the subscriber check. The query’s remote IP belongs to the resolver. The queried hostname identifies the destination the app wants to reach. [DNSProxyProvider.swift](../native/macos/NetworkObserver/Sources/PrivacyFirewallObserver/DNSProxyProvider.swift)
2. **Follow the network decision.** In `route`, trace both exits. A local refusal returns a DNS reply to the caller. Otherwise the relay sends the query to the endpoint attached to the original flow. Read the UDP and TCP loopback tests alongside it to see which bytes reach the resolver. [DNSRelay.swift](../native/macos/NetworkObserver/Sources/PrivacyFirewallObserver/DNSRelay.swift) · [DNSRelayTests.swift](../native/macos/NetworkObserver/Tests/NetworkObserverTests/DNSRelayTests.swift)
3. **Check the flag.** In `ObservationHistory.ingest`, a hostname can match a flag even when the lookup was forwarded. Notice how the matcher excludes the resolver IP for DNS records. `reclassify` repeats this logic when the user edits a flag. Keeping the two paths consistent is a good first readability review. [ObservedConnection.swift](../native/macos/PrivacyFirewallCore/Sources/PrivacyFirewallCore/ObservedConnection.swift)
4. **Account for the dashboard count.** In `SessionInsights`, find the group keyed by application identifier (or process name when unavailable). Trace an event that is both flagged and blocked. It should contribute one record to that app’s ranking. A separate socket event can contribute another. [session_insights.dart](../lib/domain/activity/session_insights.dart) · [session_insights_test.dart](../test/session_insights_test.dart)

## First design finding

Review [domain precedence](../native/macos/PrivacyFirewallCore/Sources/PrivacyFirewallCore/DomainPolicy.swift), [alias correlation](../native/macos/PrivacyFirewallCore/Sources/PrivacyFirewallCore/DNSAliases.swift) and [signed updates](../native/macos/PrivacyFirewallCore/Sources/PrivacyFirewallCore/ListStore.swift). Adding a dashboard flag leaves the block list unchanged. Review this boundary when changing either catalog. [DNSMessage.swift](../native/macos/PrivacyFirewallCore/Sources/PrivacyFirewallCore/DNSMessage.swift)

## Second pass

Given the earlier loss of internet connectivity, prioritize session cleanup. Walk through Start, Stop during approval, Stop during a preference save, an unsuccessful startup lookup, and quitting while observing. For each path, identify who owns the DNS preference and where the app disables it. Loopback relay tests exercise forwarding. Verifying recovery of the installed system extension also requires a live Mac test. [DNSProxySession.swift](../native/macos/PrivacyFirewallCore/Sources/PrivacyFirewallCore/DNSProxySession.swift) · [Mac test guide](macos-dns-test.md)

For privacy, follow one record across the extension boundary. Check the code-signing requirement on each peer, how the extension obtains the user ID, and when the user’s records are removed after the last subscriber disconnects. [ObservationService.swift](../native/macos/NetworkObserver/Sources/PrivacyFirewallObserver/ObservationService.swift) · [ObserverInstallation.swift](../native/macos/PrivacyFirewallCore/Sources/PrivacyFirewallCore/ObserverInstallation.swift) · [PerUserObservationBuffer.swift](../native/macos/PrivacyFirewallCore/Sources/PrivacyFirewallCore/PerUserObservationBuffer.swift)

## Full source package

```sh
bash scripts/export_macos_review.sh
```

Creates `build/review/macos-observation-source.tar.gz` with macOS/native/Flutter
source, tests, scripts, project files, and documentation. It excludes generated
Pods, Swift/Flutter caches, Xcode user data, binaries, runtime activity, and
provisioning profiles. Existing iOS/Android platform directories are not included
in this focused macOS review package. No publication or commit is performed.
