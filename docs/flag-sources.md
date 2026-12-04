# Sources and the meaning of a flag

## Current default: small, inspectable evidence catalog

`StarterFlagCatalog` contains five independently authored records for documented
analytics ingestion hosts: Google Analytics (default/EU), Amplitude (default/EU),
and Mixpanel (default). Each has a provider-documentation URL, category, reason,
matching scope, stable ID, and catalog version `2026-11-04.1`.

These are factual endpoint descriptions, not a copied proprietary/non-commercial
tracker list. Descriptions are our own. Exact-host matching is used for the
starter records; broad company domains/CDN IP ranges are not flagged by default.

- [Google Analytics Measurement Protocol](https://developers.google.com/analytics/devguides/collection/protocol/ga4/reference)
- [Amplitude HTTP V2](https://www.amplitude.com/docs/apis/analytics/http-v2)
- [Mixpanel SDK API host documentation](https://mixpanel.github.io/mixpanel-php/classes/Mixpanel.html)

A match means **observed contact with a documented analytics endpoint**, not
proof of malicious behaviour, personal-data transmission, cross-site tracking,
or a successful analytics upload. Necessary first-party analytics and consented
telemetry can use the same endpoint. Never label all five as malware.

User flags are a separate source. A user-defined IP flag says only that the
user wants to flag that exact address; it does not identify a company/domain.
User domain flags include subdomains. Raw IPs are never converted into domain
matches through reverse DNS or whole-CDN ownership assumptions.

## Recommended expansion

Evaluate a pinned release/commit of **HaGeZi Normal** as a broad baseline of
advertising/tracking/unwanted domains, with the final dataset integration
reviewed before redistribution. It is not a per-company identity database or
proof of the purpose of an individual connection. Avoid importing an aggressive
list and calling every entry a tracker or malware.

The project publishes its lists under GPL-3.0 and documents redistribution and
upstream-source considerations. This is not a non-commercial-only licence, but
its conditions and the final source-code/distribution licence must be reviewed
together. No HaGeZi data is bundled/downloaded in this milestone, and no licence
is silently selected for the user's original code.

- [HaGeZi published licensing guidance](https://github.com/hagezi/dns-blocklists/blob/main/FAQ.md#15-licensing-and-liability)
- [HaGeZi licence](https://github.com/hagezi/dns-blocklists/blob/main/LICENSE)

For company explanations, maintain a separately versioned evidence database
using provider documentation and reviewed contributions. Preserve Unknown when
ownership, CNAME indirection, or attribution is uncertain. A list of domains
alone does not justify a company or data-broker label.

## Sources not included by default

DuckDuckGo Tracker Radar, Disconnect tracking-protection data, and Ghostery
TrackerDB have published **CC BY-NC-SA 4.0** data licences. Do not assume that
"public GitHub repository" permits the intended commercial redistribution;
obtain an appropriate licence/permission or choose other data first. Their
software licences and data licences must not be confused.

- [DuckDuckGo data licence](https://github.com/duckduckgo/tracker-radar/blob/main/LICENSE)
- [Disconnect data licence](https://github.com/disconnectme/disconnect-tracking-protection/blob/master/LICENSE)
- [Ghostery data licence](https://github.com/ghostery/trackerdb/blob/main/LICENSE)

## Before a production updater

Record dataset identity, version/commit, content hash, source URL, licence,
attributions, scope, category definitions, and review date. Authenticate updates
with a pinned signing key, enforce size/schema limits, and retain last-known-good
data. Keep classification entirely local; never send observed destinations to
an intelligence API. Update fetching and dataset import are deliberately not
implemented in this milestone.
