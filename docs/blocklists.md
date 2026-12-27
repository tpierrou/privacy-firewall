# macOS blocklists

## Choose what to block

With protection stopped, open **Protection → Blocklists → Manage**. **Strict** enables HaGeZi Pro, the supported AdGuard DNS rules and five documented analytics hosts. **Custom** lets you toggle those three sources independently. The selected profile does not start blocking. Start in **Observe only** to review matches first.

- Open **My rules**. Add one domain per line to **Always allow** or **Block in blocking modes**, then choose **Save rules**. Both profiles keep personal rules. Use ASCII or Punycode hostnames without schemes, paths, wildcards or IPs. The limit is 1,000 personal rules total.
- A personal allow covers the name and its subdomains, including an allowed query that resolves through an otherwise blocked alias. A child allow can override a parent block. Remove any block fully covered by an allow before saving.
- Personal blocks take precedence over source exceptions. The test host `blocked.privacy-firewall.test` remains available in both profiles. The five analytics rules match exact hosts. AdGuard exceptions apply only to AdGuard. HaGeZi can still block the same name. Personal flags and documented analytics evidence remain visible independently of blocking settings.
- DNS matches use whole labels. If a forwarded answer contains a CNAME chain from the original question to a blocked target, blocking modes can refuse that answer. The resolver has already received the question. The parser ignores unrelated records, stale replies and unsupported encodings. It follows at most 16 aliases and tracks up to 128 outstanding questions per flow for 15 seconds. Cached answers, private resolvers, encrypted DNS, first-party ads and shared domains limit coverage.
- The [California Data Broker Registry](https://cppa.ca.gov/data_broker_registry/) is optional in either profile. Open **Data brokers**, choose **Import registry** or **Refresh registry**, then select **Save rules**. This contacts the registry directly and reveals your IP to the site. Only business names and unambiguous exact primary website hosts are kept in local preferences. A website match alone cannot demonstrate tracking or a sale of data. It never causes a block on its own. Removing the registry stops future matches. Saved history can still contain earlier findings until expiry or **Clear activity history**.

## Test on a signed installation

Follow the [DNS safety and cleanup instructions](macos-dns-test.md). In **Observe only**, use `dig +time=2 +tries=1 ad.doubleclick.net. A`. Check the matching record and source in Activity. In **Block & observe**, repeat the lookup and look for **Refused locally**. Check that `example.com` still resolves. Stop, allow `ad.doubleclick.net`, save and repeat. Expect forwarding for the allowed name. Resolver policy can still prevent an answer. Remove the test exception when done. Stop and confirm normal DNS works with protection off.

## Prepare a signed build

From the repository root on a Mac with Python 3.9+ and Swift, compile a fresh snapshot. Only the release machine fetches upstream DNS lists.

```sh
python3 scripts/test_compile_blocklists.py
python3 scripts/compile_blocklists.py
cat build/blocklists/Sources/manifest.json
```

Review the downloaded lists, licenses, skipped rules, domain counts, broad domains and changes from the previous release before signing. Keep the entire versioned Sources directory with each release. The compiler merges equal names into one rule with source bits. It accepts plain HaGeZi domains and unconditional AdGuard domain rules, honors simple disabled rules and retains domain exceptions. It conservatively exempts some wildcard parents. Unsupported syntax, including regex exceptions, can cause differences from [AdGuard DNS](https://adguard-dns.io/kb/general/dns-filtering-syntax/). The unique count includes exemptions. Categories are derived only from identified source sections. Other matches are labeled **Other listed**.

On a **new signing machine for a new distribution**, run `swift scripts/sign_blocklists.swift --initialize` once after review. This creates a private Ed25519 key at `~/Library/Application Support/Privacy Firewall Signing/list-signing-key` and signs the snapshot. Protect and back up the key separately. Never publish or package it. For existing distributions, preserve the original key and run the following commands without initialization.

```sh
swift scripts/sign_blocklists.swift
swift scripts/sign_blocklists.swift --verify
export PF_TEST_LISTS="$PWD/build/blocklists"
swift test -c release --package-path native/macos/PrivacyFirewallCore
swift test -c release --package-path native/macos/NetworkObserver
```

Optionally set `PF_TEST_REGISTRY` to an absolute path to the [registry CSV](https://cppa.ca.gov/data_broker_registry/registry.csv) for the import smoke test. Keep raw CSV files outside source control. Follow the [packaging guide](macos-observation.md). The script checks the release files, embeds the public key in both components and includes the data sources in the app. A new signing key requires a new trusted app and extension build.

To reproduce the unsigned index offline from saved sources, use the compiler included with that version. This example compares it with the original build.

```sh
sources=build/blocklists/Sources
version=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$sources/manifest.json")
python3 "$sources/compile_blocklists.py" --sources "$sources" --version "$version" --output build/reproduced
cmp build/blocklists/rules.txt build/reproduced/rules.txt
```

## Updates and recovery

By default there is no hosted feed. To test offline, copy a newer signed `rules.pfl` to `~/Library/Application Support/PrivacyFirewall/Blocklists/incoming.pfl`, then use **Protection → Advanced options → Check for list updates** while stopped. Leave private keys and source files out of this folder.

For online releases, set `PF_LIST_UPDATE_URL` to a public HTTPS file URL before packaging. Host the signed file and provide corresponding sources, notices and licenses for every release at an accessible location. The app checks at launch and every 24 hours while running. The server sees ordinary request metadata such as the IP address. No activity records, domains or rule selections accompany the request.

The host and extension verify signatures independently. The host checks the schema, size (20 MB), increasing version and coverage floor. Updates apply after stopping an active session. Failed downloads leave the current rules in place. The cache keeps one previous release and falls back to the packaged copy if needed. A DNS health failure during blocking stops the session and can roll back an updated release. This cannot detect every broken website. Use an allow rule or disable the affected source in Custom and report a false positive.

## Distribution review

[HaGeZi Pro](https://github.com/hagezi/dns-blocklists#disclaimer) and [AdGuard DNS Filter](https://github.com/AdguardTeam/AdGuardSDNSFilter/blob/master/LICENSE) publish their lists under GPLv3. Commercial distribution is permitted under the license conditions. Preserve notices, attribution, modification dates, license texts and corresponding source access. The [application license](../LICENSE) does not apply to these lists, the merged index or their GPL corresponding source. Preserve that separation in downloads and updates. See [NOTICE.md](../NOTICE.md) for the licensing boundary.

The app includes the original list inputs, license texts, compiler, manifest and modification notice under `Contents/Resources/Blocklists/Sources`. The California CSV is excluded. Review [California's terms](https://www.ca.gov/legal/conditions-of-use/) and any third-party rights before redistributing registry material.
