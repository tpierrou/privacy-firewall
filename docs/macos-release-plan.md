# macOS product: foundation to release

Started: 18 October 2026. This is the active desktop delivery plan; the iOS
research and Safari proof of concept remain intact.

Update, 4 November 2026: the first product goal is now observation/flagging,
not blocking. The read-only sampler and dashboard are implemented; the signed
pass-through observer builds but still needs provisioned installation testing.
See `macos-observation.md`. Later enforcement and persistent history below are
future roadmap items, not claims about this observation milestone.

## Product and architecture decisions

Build a local-first outgoing privacy firewall with automatic app-level network
insights, not a remote VPN or a cloud DNS service. Use Flutter for the UI and
Swift for the macOS networking integration. The first intended distribution is
a Developer ID-signed, notarized download; assess a Mac App Store build later.
This is a reversible planning assumption, not an instruction to publish.

The native enforcement foundation will be a Network Extension content-filter
**system extension**, not iOS URL Filter and not a packet-tunnel workaround.
No PIR backend is required for this architecture. DNS settings remain unchanged
in the initial implementation. Do not install a root certificate or decrypt TLS.

The provisional development floor is macOS 13. The actual supported release
versions and Intel/Apple silicon matrix must be established by testing; compiling
with an older deployment target is not evidence of runtime compatibility.

### Components

- Flutter desktop: onboarding, protection state, app/destination history, rule
  explanations, exceptions, privacy settings, and diagnostics.
- Native host: activation and lifecycle management using SystemExtensions and
  NEFilterManager; authenticated communication with the extension.
- Native system extension: evaluate flows using immutable policy snapshots.
  Start with metadata only, without reading application payloads.
- Swift core: hostname validation, deterministic policy evaluation, and later
  versioned policy models. The host laboratory and extension must use the same
  implementation; do not duplicate enforcement decisions in Dart.
- Reporting bridge: use Apple's supported flow-reporting path and respect
  provider sandbox restrictions. Validate the exact report/control-provider/IPC
  route before designing persistent history around it.
- Local storage: bounded SQLite history and aggregates, outside the hot flow
  decision path; explicit retention and deletion controls.
- Rule intelligence: licensed, attributable tracker metadata and signed updates.
  Updates contain no observed hosts, browsing history, or stable client IDs.

## Milestones and exit criteria

Each milestone must meet its exit criteria before the next one relies on it.
No calendar release promise is made before the signed extension spike succeeds.

### M0 — Runnable foundation (implemented; see validation record)

- [x] Generate an independent macOS Flutter host, preserving iOS/Android work.
- [x] Link a dependency-free native Swift package into the host.
- [x] Test normalization, domain boundaries, exceptions, and invalid input.
- [x] Read native OS/build-bundle information through a versioned bridge.
- [x] Provide an explicitly labelled rule laboratory with reserved test domains.
- [x] Keep protection off, collection unavailable, and activity unrecorded.

**Exit:** debug/release builds and automated tests pass on this computer. A rule
preview cannot appear as a measured network event or increase a live counter.
The app does not change network settings or activate any system extension.

### M1 — Signed system-extension feasibility gate (next)

1. Establish owned host/extension bundle IDs, signing team, provisioning profiles,
   App Groups if needed, and the content-filter system-extension entitlements.
   An installed Apple Development identity alone does not prove entitlement
   eligibility. Keep personal signing settings outside committed source.
2. Add the actual system-extension target and its host embedding/activation path.
   Install the signed test app in the supported location and request the normal
   macOS approval. Do not disable SIP, Gatekeeper, or other security protections.
3. Begin with all flows allowed and a tiny controlled test workload. Confirm
   source-app attribution, remote endpoints, optional hostnames, decision reports,
   and the supported metadata delivery path out of the provider sandbox.
4. Collect only the consented synthetic test workload initially. Do not silently
   begin retaining the user's normal browsing or all-computer network history.
5. Enable one explicit synthetic deny rule. Demonstrate that the attempt is
   reported before/when denied, an allowed control succeeds, and removing the
   rule restores access. Record OS, transport, app, policy version, and outcome.
6. Demonstrate pause, disable, removal, process restart, and crash recovery.

**Exit:** a real attempt, correct originating app, optional destination hostname,
and actual enforcement decision reach the host through a supported mechanism.
The lab is not evidence for this gate. Stop and reconsider if metadata reporting
or signing cannot support the product. Do not build fake statistics around gaps.

### M2 — Reliable local enforcement

1. Add an immutable, versioned policy snapshot and atomic last-known-good updates.
2. Define exact/subdomain rules and explicit per-app exceptions. Bind app rules
   to verified identities where possible; PIDs are not stable identities.
3. Start with system-wide domain rules where the hostname is actually known.
   Unknown-host flows remain explicitly unclassified and allowed by default;
   do not guess domains from IPs or block an entire shared CDN indiscriminately.
4. Handle concurrent callbacks without blocking the networking hot path on disk,
   network fetches, a Flutter round trip, or a user prompt.
5. Add a time-limited pause and an accessible recovery path. Define behaviour
   when UI, extension, policy loading, reporting, or storage fails.
6. Benchmark large policy sets and replace linear scanning with an indexed
   matcher before importing large production lists. The diagnostic matcher is
   deliberately small and is not a performance-validated production engine.

**Exit:** repeatable app/domain allow/deny tests, deterministic exceptions,
bounded decision latency, safe policy rollback, and no uncontrolled network loss.

### M3 — Live activity and trustworthy statistics

1. Specify a versioned event schema: source and unit, timestamp, flow ID, app
   identity, endpoint, optional hostname plus provenance, action, rule ID, and
   policy version. Capture only metadata needed for the dashboard.
2. Keep flow attempts, DNS queries, and HTTP requests as different units. One
   multiplexed connection is not one request. Deduplicate lifecycle reports by
   flow ID; count retries separately from unique destinations/companies.
3. Use a bounded reporting queue, monitor dropped events, and disclose missing
   collection periods. Do not let dashboard backpressure stall networking.
4. Store metadata locally with documented protection and user separation. Start
   with seven days of detailed records and thirty days of coarse aggregates,
   plus configurable caps. Exclude activity from cloud backup where applicable.
5. Add live activity, per-app totals, per-destination totals, search and time
   filters. Measure bytes only when actually reported; never estimate bytes
   saved from the size of a blocked connection attempt.
6. Provide delete-all, pause-history, and privacy-redacted export. Test deletion,
   corrupt storage, disk-full operation, and expiry of records/aggregates.

**Exit:** tests reconcile controlled workloads with displayed counts, verify
retention/deletion, and distinguish unavailable data from zero measured events.

### M4 — Tracker intelligence and rule updates

1. Select source-code and dataset licences with the owner before redistribution.
   Review provenance, attribution, redistribution, and update obligations.
2. Separate a blocking rule from a company/category classification. A contacted
   domain is not proof that personal data was transmitted.
3. Build an inspectable local tracker database with source, reason, confidence,
   and version. Preserve Unknown rather than inventing a company or category.
4. Implement signed update manifests, size/schema checks, hash/signature
   verification, expiry handling, atomic swaps, and compatible rollback.
5. Keep updates independent from browsing activity; no per-domain cloud lookups.
6. Add false-positive reporting with explicit user review and minimal disclosure.

**Exit:** malicious/corrupt update tests pass, offline operation remains usable,
list licences are resolved, and every production classification has provenance.

### M5 — Consumer product experience

1. Implement understandable first-run approval and local-history consent.
2. Show actual installation/approval/configuration/runtime states independently.
   UI open, bundle present, and filter configuration enabled do not prove active
   enforcement. Verify health with a controlled diagnostic and allowed control.
3. Deliver app profiles, company profiles, rule explanations, time-limited
   exceptions, and a clear description of coverage limits.
4. Add menu-bar access, accessible keyboard navigation, VoiceOver, dark mode,
   text scaling, and usable empty/error/paused states.
5. Make local collection and retention choices obvious; avoid alarming claims
   about encrypted content, precise locations, or a made-up privacy score.

**Exit:** a nondeveloper can install, approve, understand a decision, recover a
broken app with an exception, pause, delete history, and uninstall unassisted.

### M6 — Domain coverage gate and optional browser companion

Test Safari, Chromium, Firefox, native URLSession/Network clients, custom sockets,
TCP/UDP/QUIC, encrypted DNS, IPv4/IPv6, sleep/wake, VPNs, Private Relay, captive
portals, proxies, virtual machines, containers, and multiple logged-in users.
Document which connections are outside visibility; system-wide is not universal.

The most important decision is whether known-host coverage yields a useful
tracker blocker. If not, evaluate a local DNS integration or browser companion
as a separate, explicit architecture change. Do not silently redirect DNS or
add an external resolver. A companion may add website/request context and
cosmetic blocking, but not unrestricted visibility into all desktop apps.

**Exit:** publish a measured coverage matrix and get owner agreement on the
launch promise. No universal hostname, full-URL, or all-ad-blocking claims.

### M7 — Security, reliability, and beta

1. Review the threat model and every privilege/entitlement; authenticate IPC
   clients using appropriate code-signing/audit information. Protect rules and
   event data against untrusted local clients and cross-user access.
2. Add CI for Flutter checks, Swift tests, native integration tests, and build
   checks. Keep signing/notarization secrets outside the repository and logs.
3. Exercise crashes, queue overload, malformed rules, hostile hostnames, storage
   errors, update interruption, rollback, and install/upgrade/uninstall loops.
4. Measure CPU, memory, battery, latency, disk growth, and event-loss rates under
   sustained load. Agree explicit release thresholds from measured baselines.
5. Test supported OS/hardware combinations on more than this development Mac.
   Run a multi-day local soak, then a small consenting external beta.
6. Obtain an independent security review before marketing as a security product.

**Exit:** no unresolved critical/high security issues, repeatable recovery,
acceptable measured overhead, and successful fresh-machine beta installations.

### M8 — Signed release and commercial readiness

1. Confirm branding, final licences, notices, privacy policy, support contact,
   distribution channel, and the actual tested support matrix.
2. Obtain Developer ID Application signing and the appropriate profiles and
   entitlements. Sign nested components correctly; enable hardened runtime;
   notarize and staple the deliverable. Verify that development/debug entitlements
   such as `get-task-allow` and debug JIT permissions are absent. A successful
   ad-hoc build is not a distributable security product.
3. Provide signed app updates, rollback/recovery, release notes, and a verified
   uninstaller that removes active filtering without stranding connectivity.
4. Validate the download on a clean Mac under normal Gatekeeper policy.
5. Add payments only after protection is reliable. Design any licensing check so
   it never includes observed hosts, activity, or browsing history; settle offline
   and expired-subscription behaviour without surprising network interruption.
6. Publish source, build instructions, dependency notices, coverage limitations,
   a security-reporting process, and an incident/update procedure.

**Exit:** the release checklist below is complete and the owner explicitly
authorizes publication. Building the product does not itself authorize a release.

## Current validation record

See `docs/macos-foundation.md` for exact commands and the verified scope of M0.
No installed network extension, live statistics, production rules, payments,
signed update service, or notarized release exists in this milestone.

## Release checklist

- [ ] Signed extension installed and approved without weakening macOS security.
- [ ] Real app-attributed attempts and decisions demonstrated end to end.
- [ ] Production rule updates authenticated, atomic, and recoverable.
- [ ] Activity provenance, counter units, gaps, and unknowns displayed honestly.
- [ ] Storage, retention, deletion, multi-user isolation, and IPC reviewed.
- [ ] Coverage, overhead, OS/hardware compatibility, and recovery measured.
- [ ] Critical/high issues resolved; independent review and beta completed.
- [ ] Source/dataset licences, branding, privacy policy, and notices approved.
- [ ] Developer ID signing, hardened runtime, notarization, and clean-Mac install verified.
- [ ] Signed app updates, safe uninstall, support, and incident process verified.
- [ ] Commercial behaviour tested without transmitting activity.
- [ ] Explicit owner approval to publish.

## Primary platform references

- [Provider deployment](https://developer.apple.com/documentation/technotes/tn3134-network-extension-provider-deployment)
- [macOS traffic filtering sample](https://developer.apple.com/documentation/networkextension/filtering-network-traffic)
- [System extension installation](https://developer.apple.com/documentation/systemextensions/installing-system-extensions-and-drivers)
- [Flow metadata](https://developer.apple.com/documentation/networkextension/nefilterflow)
- [Hostname limitations](https://developer.apple.com/documentation/networkextension/nefiltersocketflow/remotehostname)
- [Supported flow reporting](https://developer.apple.com/documentation/networkextension/nefilterreport)
- [Notarization](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)
