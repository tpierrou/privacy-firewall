# iOS filtering technical spike

Last validated: 4 September 2026 against Xcode 26.6 and the iPhoneOS 26.5 SDK.

## Decision

Use a **Safari declarative content blocker** for the first distributable,
serverless proof of concept. Continue a separate iOS 26 **Network Extension URL
Filter** spike only after a PIR test service and Apple capability approval plan
exist.

This decision produces a legitimate blocker on an ordinary, unmanaged iPhone
today without creating a fake VPN or claiming visibility Apple does not expose.
It does not meet the eventual system-wide product goal by itself.

## Capability matrix

| Approach | Ordinary consumer iPhone | Scope | Backend | Local event visibility | Decision |
|---|---|---|---|---|---|
| Safari content blocker | Yes | Safari loads only | None | None | Implemented POC |
| iOS 26 URL Filter | Yes, iOS 26+ | WebKit and URLSession automatically; other clients must opt in | PIR server required | App/extension do not see traffic; no reporting API in installed 26.5 SDK | Follow-up spike |
| `NEFilterDataProvider` content filter | No for a general adult consumer device | System network flows | Not inherently | Flow-level data inside a highly restricted extension | Reject for this product |
| `NEDNSProxyProvider` | No for general consumer deployment | DNS | Usually a resolver/proxy | DNS flows | Reject |
| Packet tunnel | Technically installable as VPN | Routed packets | VPN implementation/service | Depends on VPN design | Explicitly prohibited as a filtering workaround |

Apple's deployment technote says classic iOS content-filter providers are for
supervised devices, with a Screen Time exception for authorized child devices,
and DNS proxy providers are supervised/per-app-managed. Those are not a valid
foundation for an ordinary consumer privacy app.

## Implemented Safari POC

The `SafariContentBlocker` app extension returns a JSON rule list to Safari. The
rules block the IANA-reserved domains `example.com`, `example.org`, and
`example.net`. Safari compiles and evaluates these rules; neither the containing
app nor extension is called for each page load.

The Flutter layer compiles domain rules to declarative JSON. Native Swift writes
updates atomically to the shared App Group, validates that the payload is a JSON
array, and asks `SFContentBlockerManager` to reload the extension. The extension
uses its bundled rules if the shared file is not available.

### Answers for the milestone

- **Selected filtering API:** Safari declarative content blocking.
- **Why:** supported on unmanaged devices, no server, no traffic interception,
  mature App Store distribution path, and sufficient to prove a real block.
- **Limitations:** Safari only; the user enables/disables it in Settings; no
  matched-request log, blocked count, originating app, or system-wide coverage.
- **Entitlements:** an App Group for local rule sharing. No Network Extension or
  VPN entitlement is used by the implemented POC.
- **Backend:** none.
- **System-wide:** no.
- **Source-app attribution:** no.
- **Blocked-request statistics:** no. `SFContentBlockerManager` reports whether
  the extension is enabled, not which rules matched.
- **Minimum iOS:** 16.0 for this project (the underlying content blocker API is
  older; 16 is a product/build choice).
- **App Store risk:** comparatively low, subject to normal review, accurate
  marketing, functioning rules, and valid dataset licenses.

## iOS 26 URL Filter findings

The installed SDK contains `NEURLFilterManager`, `NEURLFilter`,
`NEURLFilterControlProvider`, and the `url-filter-provider` Network Extension
entitlement. The extension point is
`com.apple.networkextension.url-filter-control`. Minimum OS is iOS 26.0.

### Deployment and scope

Apple documents consumer and managed deployment. On unmanaged devices the host
app loads, configures, enables, and saves `NEURLFilterManager`. The system
automatically evaluates HTTP(S) URL requests made through WebKit and
`URLSession`. Software using other networking stacks is not automatically
covered; it must voluntarily call `NEURLFilter.verdict(for:)` and honor the
answer. “System-wide” therefore needs this qualification in product copy.

### Required service

A PIR server is not optional. The app supplies:

- the PIR server URL and authentication token;
- optionally a Privacy Pass issuer URL;
- the URL Filter control-provider bundle identifier;
- an on-device Bloom prefilter supplied by its app extension.

A negative Bloom match is allowed locally. A possible match goes through
privacy-preserving PIR for a definitive result, avoiding Bloom-filter false
positives. Static Bloom data may ship in the extension, but the authoritative
PIR database still has to be reachable.

For distribution-signed builds, Apple says the developer must request and
receive approval so traffic can use Apple's Oblivious HTTP relay. Development-
signed builds are exempt for testing. Apple's URL Filter configuration also
needs registration in the CloudKit Console Identity & Trust area. This creates
real operational cost and launch risk despite strong query privacy.

### Visibility and statistics

The system performs matching. Apple states that the app and control extension do
not execute in the filtering path and do not receive the requested URLs. This is
a strong privacy property, but it rules out a local browsing/activity log and
source-app attribution.

Apple's online documentation now references blocked-URL report configuration,
but the installed iOS 26.5 SDK exposes no `reportEndpoint`, `reportFormat`, or
`reportInterval` members on `NEURLFilterManager`. Even where server-side reports
become available, uploading URL-level activity would conflict with this
project's default local-only privacy model. Do not design the MVP statistics UI
around an API that is absent from the installed SDK or requires remote event
collection.

### URL Filter next experiment

1. Start from Apple's `SimpleURLFilter` sample and its matching PIR server.
2. Use only the reserved test URL dataset.
3. Create a separate iOS 26 app/extension target with the
   `url-filter-provider` entitlement.
4. Development-sign the build and run the PIR server on a reachable test host.
5. Verify enable/disable, WebKit and URLSession blocks, false-positive behavior,
   fail-open behavior during server loss, battery impact, and ordinary traffic.
6. Ask Apple about capability approval and current reporting semantics before
   any TestFlight plan.

Do not add this target to the shipping app until those prerequisites exist. A
configuration with a fake endpoint is not a working proof of concept.

## Primary Apple references

- [URL filters](https://developer.apple.com/documentation/networkextension/url-filters)
- [Filtering traffic by URL sample](https://developer.apple.com/documentation/networkextension/filtering-traffic-by-url)
- [Setting up a PIR server](https://developer.apple.com/documentation/networkextension/setting-up-a-pir-server-for-url-filtering)
- [WWDC25: Filter and tunnel network traffic with NetworkExtension](https://developer.apple.com/videos/play/wwdc2025/234/)
- [TN3134: Network Extension provider deployment](https://developer.apple.com/documentation/technotes/tn3134-network-extension-provider-deployment)
- [Creating a content blocker](https://developer.apple.com/documentation/safariservices/creating-a-content-blocker)
- [Configuring network extensions](https://developer.apple.com/documentation/xcode/configuring-network-extensions/)
