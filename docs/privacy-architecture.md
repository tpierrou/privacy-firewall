# Privacy architecture

Privacy requirements are implementation constraints, not marketing decoration.

## Invariants

- Domain matching stays on device. The release machine compiles public DNS rules for macOS.
- No browsing history, requested URL, domain match, or device identifier is
  uploaded.
- No analytics, advertising, attribution, crash-reporting, or account SDK is
  included.
- The app does not install a VPN, intercept TLS, install certificates, or store packet payloads. The macOS socket observer can parse a bounded TLS handshake for a visible server name.
- A count or originating app is shown only when the selected platform API
  legitimately supplies that information.
- Production blocklist data must be reviewed for license, attribution,
  redistribution, and update requirements before inclusion.

## macOS observation data flow

In **Observe only** or **Block & observe**, explicit Start → numeric-only local nettop sampling (or authenticated native
observer) → bounded host-memory records → local flag matching → Flutter views.
By default, recent traffic stays in memory for up to six hours or 30,000 records. Flagged and blocked records are stored in a user-local, bounded SQLite database for up to 30 days. Flag rules also persist locally. The IP sampler does not resolve names and cannot classify a
domain that was not observed. The optional extension can refuse DNS queries or drop connections to its configured hosts while blocking is enabled. It exposes only the connected user's app-owned records through signature-pinned XPC.

In **Block only**, the host renews its blocking lease over authenticated XPC and receives DNS readiness and a relay failure count. It does not subscribe to the per-user activity buffer. The extension still processes lookups to enforce the rules. The optional connection filter checks visible hostnames. A destination that is a candidate for an app-specific rule may also require temporary signing identity resolution. Block only never saves those identities or requests new statistics for the user. The signed observer can report filter readiness without transferring records. Health checks do not advance the activity timestamp. Earlier dashboard records remain subject to normal retention.

In recording modes, cumulative socket byte counts can accompany individual records, including those saved to the flagged archive. The recent chart stores only minute totals in memory. App blocks are stored separately in local preferences. Clearing activity does not remove rules. Stop ends the measurement session and resets counter baselines.

The direct sampler build is unsandboxed; the extension has separate privileged
signing/provisioning requirements. These are explicit review items, not hidden
implementation details. See `macos-observation.md` and `macos-code-review.md`.
The Mac test guide describes verification of the installed extension.

## Historical macOS foundation data flow

The desktop host reports native runtime information and evaluates reserved
test-domain rules in a local Swift package. Inputs and results remain transient
UI state. The preview API explicitly reports `enforced: false`; it is not an
activity source and does not increment statistics. No network collector, system
extension, or activity database is installed by this build.

Production persistent macOS traffic collection requires separate local-history consent, an
approved native extension, a validated sandbox-compatible reporting path,
authenticated IPC, bounded storage, retention/deletion controls, and provenance
for every displayed metric. See `macos-release-plan.md`. No full URL path/query,
payload, TLS decryption, external DNS switch, or cloud classification is assumed.

## Existing iOS data flow

1. The Flutter domain layer normalizes the bundled test domains and generates a
   Safari declarative-rule JSON array.
2. The Swift host validates the array and writes it atomically into the shared
   App Group.
3. Safari reloads the content-blocker extension and compiles the rules.
4. Safari evaluates network loads internally. It does not notify this app about
   matches.

The shared container contains only rules. It contains no browsing data or event
history.

## macOS rule updates

The bundled index works offline. An optional HTTPS feed serves the same signed file to everyone. The optional California registry import contacts the public CSV endpoint only on request. Servers see the client's IP address. Neither request includes browsing activity. Personal rules and imported registry matches stay local. See [update verification and rollback](blocklists.md#updates-and-recovery).
