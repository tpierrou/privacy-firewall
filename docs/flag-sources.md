# Sources and the meaning of a flag

## Documented analytics hosts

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

## Domain lists and registry

The signed macOS app includes HaGeZi Pro and a supported subset of AdGuard DNS Filter. A rule match describes a listed destination. It does not identify the initiating webpage or establish what was sent. The optional California registry identifies exact primary websites only. A listed business can operate a privacy or opt-out page on the same host.

Read [blocklist scope, source licenses and update verification](blocklists.md) before packaging. Keep evidence of company ownership and endpoint purpose separate from list membership.

## Sources not included by default

DuckDuckGo Tracker Radar, Disconnect tracking-protection data, and Ghostery
TrackerDB have published **CC BY-NC-SA 4.0** data licences. Do not assume that
"public GitHub repository" permits the intended commercial redistribution;
obtain an appropriate licence/permission or choose other data first. Their
software licences and data licences must not be confused.

- [DuckDuckGo data licence](https://github.com/duckduckgo/tracker-radar/blob/main/LICENSE)
- [Disconnect data licence](https://github.com/disconnectme/disconnect-tracking-protection/blob/master/LICENSE)
- [Ghostery data licence](https://github.com/ghostery/trackerdb/blob/main/LICENSE)
