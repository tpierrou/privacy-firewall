# Test system-wide hostname coverage on a Mac

Use the signed Privacy Firewall app in Applications on macOS 15 or later. DNS blocking is opt-in and stays on while the app runs. While blocking, closing the window keeps the app running. Quitting stops the DNS session. The five analytics domains are the same exact hosts shown in Flags & sources. The sixth host, `blocked.privacy-firewall.test`, is reserved for testing. Personal flags are informational.

## Observe domains

Open **Protection** and leave **Observe only** selected. Click **Start**. Approve the extension if macOS asks. This enables the local DNS proxy until you stop or quit. If you rely on another DNS proxy, select **Advanced options → Live IP snapshots** before starting. This skips DNS and shows numeric IP addresses. In the default DNS mode, open **Activity → DNS lookups** to see queries from your apps.

Choose **Stop** on any tab before switching modes. During setup you can choose **Cancel setup**. If the proxy remains enabled, select **Retry cleanup** or turn off **Privacy Firewall DNS** in System Settings.

## Enable and verify blocking

1. Open **Protection**, select **Block & observe** and click **Start**. Read the prompt and choose **Turn on blocking**. Approve Privacy Firewall if macOS asks. Another active DNS proxy can lose its slot when macOS enables this one. If you rely on another DNS proxy, use the loopback tests below instead.
2. Keep the app open. Wait for **Blocking & observing**. This indicates an authenticated reply from the provider. To verify that queries actually reach it, run the three commands below in Terminal.
3. Open **Activity** and search for `blocked.privacy-firewall.test`. A row marked **Refused locally** is the decision on that particular DNS lookup. Choose **DNS lookups** to see ordinary queries or **Blocked** to inspect local blocking decisions.
4. Choose **Stop** to end both blocking and observation. If name resolution fails, use this button immediately. You can also disable **Privacy Firewall DNS** in System Settings under **Network → VPN & Filters**. If the app was force-quit, open it again to clean up its configuration. Re-enable any previously active third-party DNS proxy yourself.

```sh
dig +time=2 +tries=1 blocked.privacy-firewall.test. A
dig +tcp +time=2 +tries=1 blocked.privacy-firewall.test. A
dig +time=2 +tries=1 example.com. A
```

Look for `status: REFUSED` on both test-domain queries and `status: NOERROR` with an address on the control. The local decisions in Activity distinguish Privacy Firewall refusals from a resolver that also refuses the name. The app checks an ordinary lookup for `example.com` before enabling the proxy and about 12 seconds after setup. The startup check verifies both forwarding and provider readiness. While running, the host repeats the lookup about every 30 seconds using the existing resolver and checks for new relay failures. A degraded check triggers a retry about 12 seconds later. A failed startup check or two consecutive degraded checks request shutdown. If disabling the saved proxy fails during Quit, the app stays open for retry or manual cleanup. This checks one DNS path. An encrypted resolver, another network filter, or a VPN can behave differently.

## Verify blocking without recording

Select **Block only**, click **Start**, confirm and wait for **Blocking only**. Repeat the three queries above. Check that the test lookups still receive refusals and the control still resolves. **Activity** should show only earlier records with no new timestamps. Existing records can expire. Choose **Stop** before returning to **Observe only**.

## Read the dashboard

By default, **Recent activity** keeps up to six hours of traffic or 30,000 in-memory records, whichever limit is reached first. Choose **30-day flagged history** to rank apps and destinations or search records that were flagged or blocked when saved. This view loads from local SQLite on selection and has its own refresh button. By default, the app keeps the newest 10,000 saved records or up to 32 MiB of record data, whichever limit is reached first. Counts represent observed DNS lookups and connection records. **Activity → Clear activity history** erases both views.

Open **Advanced settings** from the gear in the toolbar to change the limits. Recent activity can keep up to 60,000 records for 30 minutes to 24 hours. Saved flagged activity can keep up to 30,000 records for 1 to 90 days with an 8 to 128 MiB record-data budget. Each store applies whichever limit it reaches first. Lowering a limit immediately trims the oldest records above it. SQLite can reuse pages after trimming, so the file size can exceed the current record-data budget.

Click a count on Overview or a timeline bar to inspect its underlying records. In Destinations, choose **By service** and a category to see matched labels, or **By domain or IP** to include unclassified endpoints. Open a service to see the processes and destinations behind its records. A category marked **No rules** has no classification coverage in your current catalog.

In Applications, select a process to review its activity. Open a record for the hostname source, firewall decision and matching rule. **Flag this destination** fills in the address so you can save a local label and category. Removing a personal flag updates the classification of retained records. A browser process identifies which browser contacted an endpoint. Identifying the initiating tab or page requires additional browser data.

## Compare Chrome, Safari, Firefox and a native client

To also capture connections, open **Protection → Advanced options → Request macOS observer approval** while stopped. Approve the connection filter. Leave **Live IP snapshots** off and start **Block & observe**.

With each browser's normal privacy settings, visit `https://example.com/` as a control, then try the documented analytics endpoint `https://www.google-analytics.com/` during the test. For a native TCP comparison you can use `curl --http1.1 -I --max-time 5 https://www.google-analytics.com/`. The request may reach the destination if that path falls outside coverage. In Activity inspect the **application**, **hostname source**, and **state**. DNS queries, socket attempts, and HTTP requests count different things. Browser helpers or the system resolver may own an event. Where the kernel cannot attribute a query to the current user, the app omits the row.

| Evidence in Activity | Meaning |
| --- | --- |
| DNS question / Refused locally | The DNS proxy selected a local refusal for this exact question. |
| DNS question / Forwarding attempted | The proxy selected the resolver endpoint attached to the original datagram or TCP flow. |
| macOS | The OS supplied the socket hostname. |
| TLS ClientHello | The observer read a visible host from the initial outbound TLS handshake on TCP port 443. |
| Connection blocked locally | While blocking is on, the optional socket filter returned a drop verdict for an exact blocked hostname on port 80 or 443. |
| Possible domain from a recent DNS answer | The same process recently received one unambiguous directly matching A/AAAA answer for this IP. The app only displays the hint. |

Cached DNS, pooled connections, encrypted DNS, ECH, and QUIC affect visibility. Compare fresh connections with repeat visits separately and record the browser, VPN state, and observed source. A blank view alone says nothing about whether an ad was blocked. The prototype does not inspect page elements or attribute requests to individual tabs.

## Local verification and implementation

```sh
swift test --package-path native/macos/PrivacyFirewallCore
swift test --package-path native/macos/NetworkObserver
flutter test
```

The relay tests create real UDP and TCP loopback resolvers on ephemeral ports. They check the original query bytes, local refusal, a split TCP prefix and pipelined requests. They run without activating the extension. Live interception, user attribution, resolver routing during VPN changes, and recovery after a provider crash require separate macOS testing.

The two providers share one system-extension bundle, Mach service and bounded per-user observation buffer. DNS uses the original endpoint, transport, flow metadata and bound interface. Classification runs on-device. DNS answer hints expire at the smaller of the answer TTL and 60 seconds. A missing, ambiguous or encrypted name cannot trigger a hostname block. TCP/TLS parsing uses only a bounded initial handshake and discards the bytes. Rules and DNS queries never go to a classification service.

The host renews a short-lived blocking lease through authenticated XPC. Refusals require this lease. The short lease expires if the host stops renewing it. If the host crashes, forwarding can remain enabled until its configuration is disabled. The lease cannot guarantee connectivity if the DNS provider itself stops answering.

For source review start with `DNSProxySession.swift` in PrivacyFirewallCore and `DNSProxyProvider.swift`, `DNSRelay.swift`, and `ObservationProvider.swift` in NetworkObserver. The packaging script checks both signing profiles for the content-filter and DNS-proxy entitlements.
