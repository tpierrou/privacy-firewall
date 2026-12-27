# Test system-wide hostname coverage on a Mac

Use the signed Privacy Firewall app in Applications on macOS 15 or later. DNS blocking is opt-in and stays on while the app runs. While blocking, closing the window keeps the app running. Quitting stops the DNS session. Open **Protection → Blocklists → Manage** while stopped to choose [Strict or Custom and add exceptions](blocklists.md). The host `blocked.privacy-firewall.test` is reserved for testing. Personal flags are informational.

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

Open **Advanced settings** from the gear in the toolbar to change the limits. **Restore defaults** fills in the original values. Review and apply them to save, or cancel to keep your current limits. Recent activity can keep up to 60,000 records for 30 minutes to 24 hours. Saved flagged activity can keep up to 30,000 records for 1 to 90 days with an 8 to 128 MiB record-data budget. Each store applies whichever limit it reaches first. Lowering a limit immediately trims the oldest records above it. SQLite can reuse pages after trimming, so the file size can exceed the current record-data budget.

Click a count on Overview or a timeline bar to inspect its underlying records. Select the **Top applications** heading for all apps or a row to see that app’s flagged or blocked activity. Use **Back** to return or select **Activity** to reset the filters.

Open **Destinations → Domains & IPs** to search all observed addresses. Select one to see which apps contacted it. Choose **Flag matches** and a category to explore matched labels. A category marked **No rules** has no classification coverage in your current catalog.

In Applications, select a process to review its activity. Open a record for the hostname source, firewall decision and matching rule. **Flag this destination** fills in the address. Enter a label, choose a category and select **Save flag**. To flag an address before visiting it, use **Flags & sources → Add flag**. Removing a personal flag updates the classification of retained records. A browser process identifies which browser contacted an endpoint. Identifying the initiating tab or page requires additional browser data.

## Test app blocks and traffic volumes

Use a signed, notarized installation with extension version 9 or later. This feature is experimental. The packaged extension needs a live test on each target Mac.

1. With protection stopped, leave **Live IP snapshots** off. Under **Protection → App connections**, choose **Set up… → Enable in macOS** and approve the filter if prompted. Skip setup if you see **Enabled in macOS**. Start **Observe only** and check for **Active**. If **DNS only** persists, stop and open **Details → Set up again**. DNS alone cannot measure transfers or enforce IP blocks.
2. Open a new connection, for example with `curl --http1.1 --max-time 10 -o /dev/null https://example.org/`. Inspect **Activity → Connections**. Check the app identity and destination, then allow time for a statistics or close report. Open **Applications → Most data**. Select the app to see app–destination pairs. Missing counters are excluded. Compare repeated requests and look for additional bytes.
3. For an isolated DNS test, run `dig +time=2 +tries=1 example.org. A`. In Activity open the DNS record attributed to dig, choose **Block for this app** and review the exact pair. Saving a block keeps observation mode unchanged. Repeat the query and check that it still forwards.
4. Stop, choose **Block & observe** and start. Wait for sync under **Protection → App blocks**. Repeat dig and check for **Refused locally** with an app-specific match. A fresh query from a different app identifier should still forward if no other rule applies. A helper or system resolver can own the lookup instead of the foreground app.
5. For a socket check, repeat with an unlisted test destination from an identified connection. A domain requires a visible name. An IP-only record permits a rule on that exact address across all ports, which may affect unrelated services sharing that IP. Use a dedicated test server. Confirm another app can still reach it. Existing connections may stay open.
6. Remove each rule in **Protection → App blocks**. Wait for sync, then retry with a fresh connection. Choose **Stop** and verify connectivity again. **Clear activity history** removes the recent chart and local records while preserving saved app rules. Repeat in **Block only** to verify no new activity appears.

### How to interpret the numbers

The connection filter requests low-frequency [macOS statistics](https://developer.apple.com/documentation/networkextension/nefilterreport) and a final close report for observed outbound sockets. Each report updates cumulative received and sent bytes for one flow. The chart adds only positive changes by the minute they were reported. Hover over a bar to see both totals. Reporting can lag, and short flows or metadata dropped under load can be missing. These counters do not reveal content or establish that personal data was uploaded.

The chart is an in-memory aggregate for the recent time window. It can include bytes from records already evicted for space. The totals and rankings use only retained connections with counters. Saved history shows the latest totals captured for flagged or blocked connections, without a historical minute chart. **Live IP snapshots** instead measure changes from the first sample, can miss short-lived sockets and cannot create app-specific rules. Neither source measures all device traffic.

### Scope and recovery

App rules persist locally and sync on the next authenticated poll, normally within three seconds. Up to 500 exact pairs are supported. Matching uses the source app signing identifier and the current user's blocking lease. A display name, PID or possible DNS hint never grants a match. **Always allow** overrides a visible hostname match. An IP rule can still apply when the hostname is unavailable. Shared DNS caches, encrypted lookups and app helpers can limit attribution.

Only sockets with a matching rule candidate may pause for app identification. If identity cannot be resolved within the 200 ms timeout or the queue is full, the app rule is skipped. Independent global rules still apply. Stopping, losing the lease or switching to observation removes app-specific enforcement. If DNS cleanup fails, follow the recovery instructions above.

## Compare Chrome, Safari, Firefox and a native client

To also capture connections, enable **Protection → App connections** while stopped. Leave **Live IP snapshots** off and start **Block & observe**.

With each browser's normal privacy settings, visit `https://example.com/` as a control, then try the documented analytics endpoint `https://www.google-analytics.com/` during the test. For a native TCP comparison you can use `curl --http1.1 -I --max-time 5 https://www.google-analytics.com/`. The request may reach the destination if that path falls outside coverage. In Activity inspect the **application**, **hostname source**, and **state**. DNS queries, socket attempts, and HTTP requests count different things. Browser helpers or the system resolver may own an event. Where the kernel cannot attribute a query to the current user, the app omits the row.

| Evidence in Activity | Meaning |
| --- | --- |
| DNS question / Refused locally | The DNS proxy selected a local refusal for the question or an alias in its DNS answer. |
| DNS question / Forwarding attempted | The proxy selected the resolver endpoint attached to the original datagram or TCP flow. |
| macOS | The OS supplied the socket hostname. |
| TLS ClientHello | The observer read a visible host from the initial outbound TLS handshake on TCP port 443. |
| Connection blocked locally | While blocking is on, the optional socket filter returned a drop verdict for a matching visible hostname on port 80 or 443, or an app rule on any port. |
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
