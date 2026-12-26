"""Compile the supported DNS rules. Run on a release machine, never in the app."""
import argparse
import collections
import hashlib
import json
from pathlib import Path
import re
import time
import urllib.request

SOURCES = {
    "pro": "https://raw.githubusercontent.com/hagezi/dns-blocklists/main/wildcard/pro-onlydomains.txt",
    "adguard": "https://adguardteam.github.io/AdGuardSDNSFilter/Filters/filter.txt",
    "HaGeZi-LICENSE": "https://raw.githubusercontent.com/hagezi/dns-blocklists/main/LICENSE",
    "AdGuard-LICENSE": "https://raw.githubusercontent.com/AdguardTeam/AdGuardSDNSFilter/master/LICENSE",
}
# Same bits as DomainIndex in PrivacyFirewallCore.
PRO, ADS, TRACKING, OTHER, EXCEPTION = 1, 2, 4, 8, 16
LABEL = re.compile(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?")
BROAD = {"co.uk", "com.au", "github.io", "appspot.com", "cloudfront.net", "amazonaws.com"}


def valid(domain):
    labels = domain.split(".")
    return (len(domain) <= 253 and len(labels) >= 2 and not labels[-1].isdigit()
            and all(LABEL.fullmatch(label) for label in labels))


def compile_rules(pro, adguard):
    rules = collections.defaultdict(int)
    skipped = collections.Counter()
    for line in pro.splitlines():
        domain = line.strip().lower()
        if not domain or domain.startswith("#"):
            continue
        if valid(domain):
            rules[domain] |= PRO
        else:
            skipped["pro"] += 1

    # Only unconditional domain rules. Never broaden a URL or scoped block.
    disabled = {line.removesuffix("$badfilter") for line in adguard.splitlines()
                if line.endswith("$badfilter")}
    category = OTHER
    for line in adguard.splitlines():
        line = line.strip()
        if line.startswith("! Source name:"):
            name = line.lower()
            if "ad server" in name or "adserver" in name:
                category = ADS
            elif "tracking" in name or "easyprivacy" in name:
                category = TRACKING
            else:
                category = OTHER
        if not line or line.startswith("!") or line in disabled:
            continue
        match = re.fullmatch(r"(@@)?\|\|([a-zA-Z0-9.-]+)\^\|?", line)
        if match and valid(match[2].lower()):
            rules[match[2].lower()] |= EXCEPTION if match[1] else category
        elif line.startswith("@@"):
            # Exempt the fixed parent of wildcard exceptions conservatively.
            pattern = line[2:].strip("|^").lower()
            parent = pattern if valid(pattern) else pattern.split("*")[-1].partition(".")[2]
            if valid(parent):
                rules[parent] |= EXCEPTION
            else:
                skipped["unsupported exceptions"] += 1
        else:
            skipped["unsupported AdGuard"] += 1
    return rules, dict(skipped)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--version", type=int, help="Reuse a source manifest timestamp for reproduction")
    parser.add_argument("--sources", type=Path, help="Reuse a previously saved source directory")
    parser.add_argument("--output", type=Path, default=Path("build/blocklists"))
    args = parser.parse_args()
    output = args.output
    sources = output / "Sources"
    sources.mkdir(parents=True, exist_ok=True)
    metadata = {}
    for name, url in SOURCES.items():
        if args.sources:
            data = (args.sources / name).read_bytes()
        else:
            with urllib.request.urlopen(url, timeout=60) as response:
                data = response.read(16_000_001)
        if not data or len(data) > 16_000_000:
            raise ValueError(f"Unexpected size for {name}")
        if name.endswith("LICENSE") and b"Version 3, 29 June 2007" not in data:
            raise ValueError(f"Review license for {name}")
        (sources / name).write_bytes(data)
        metadata[name] = dict(url=url, sha256=hashlib.sha256(data).hexdigest())

    rules, skipped = compile_rules((sources / "pro").read_text(), (sources / "adguard").read_text())
    counts = {key: sum(bool(value & bit) for value in rules.values())
              for key, bit in (("pro", PRO), ("adguard", ADS | TRACKING | OTHER))}
    if min(counts.values()) < 100_000 or len(rules) > 600_000 or BROAD.intersection(rules):
        raise ValueError("Unexpected coverage or overly broad domain. Review inputs.")
    version = args.version or int(time.time())
    with (output / "rules.txt").open("w") as out:
        out.write(f"PF1 {version}\n")
        for host, flags in sorted(rules.items()):
            out.write(f"{flags} {host}\n")
    report = dict(version=version, counts=counts, unique=len(rules), skipped=skipped,
                  sha256=hashlib.sha256((output / "rules.txt").read_bytes()).hexdigest(),
                  sources=metadata)
    (sources / "manifest.json").write_text(json.dumps(report, indent=2))
    (sources / "NOTICE.txt").write_text(
        "Privacy Firewall DNS list data, GPL-3.0. Modified at Unix time " + str(version) +
        ".\nHaGeZi Multi PRO and AdGuard DNS filter converted to a merged domain index.\n"
        "See manifest.json for sources, changes and versions. Original lists and licenses are included.\n")
    (sources / "compile_blocklists.py").write_bytes(Path(__file__).read_bytes())
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
