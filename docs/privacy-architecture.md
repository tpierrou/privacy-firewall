# Privacy architecture

Privacy requirements are implementation constraints, not marketing decoration.

## Invariants

- Filtering rules and their compilation stay on device for the implemented POC.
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

Explicit Start → numeric-only local nettop sampling (or authenticated native
observer) → bounded host-memory records → local flag matching → Flutter views.
There is no activity database or browsing-history upload. User flag rules alone
persist locally. The IP sampler does not resolve names and cannot classify a
domain that was not observed. The optional extension can refuse trial DNS queries or drop connections to trial hosts during explicit blocking tests. It exposes only the connected user's app-owned records through signature-pinned XPC.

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

## Future rule updates

A future updater should fetch a signed, versioned blocklist over HTTPS and avoid
stable per-user identifiers. It should validate size, schema, signature,
version, and license metadata before atomically replacing local rules. Update
requests must not contain browsing or match history.
