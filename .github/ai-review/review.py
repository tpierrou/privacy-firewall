"""Submit one screened snapshot to OmniRoute and render a bounded advisory."""

import argparse
import http.client
import ipaddress
import json
import os
import re
import subprocess
import textwrap
from contextlib import closing
from pathlib import Path
from urllib.parse import quote

from context import evidence, scan

ROOT = Path(__file__).parent
REPO = "https://github.com/tpierrou/privacy-firewall"
SEVERITY = ("critical", "high", "medium", "low")
MAX_INPUT = 980_000
MAX_RESPONSE = 128_000


class IncompleteReview(ValueError):
    """Only fixed, non-sensitive diagnostic messages belong in this exception."""


def build_request(data, *, security=False):
    model, instructions = ("ci-security", "privacy.md") if security else ("ci-review", "instructions.md")
    policy = (ROOT / instructions).read_text(encoding="utf-8")
    content, receipts = evidence(data, security=security)
    size = len(policy.encode()) + len(content.encode())
    if size > MAX_INPUT:
        raise IncompleteReview("Full prompt exceeds the input budget")
    body = {
        # Reasoning and the final JSON share this allowance on Gemini.
        "model": model, "stream": False, "max_tokens": 8192,
        "reasoning_effort": "high" if security else "low",
        "response_format": {"type": "json_object"},
        "messages": [
            {"role": "system", "content": policy},
            {"role": "user", "content": content},
        ],
    }
    return json.dumps(body, ensure_ascii=False).encode(), receipts, size


def request(host, key, body):
    if not re.fullmatch(r"[a-z0-9-]+\.[a-z0-9-]+\.ts\.net", host) or not key:
        raise IncompleteReview("Invalid gateway configuration")
    with closing(http.client.HTTPSConnection(host, timeout=180)) as client:
        client.connect()
        peer = ipaddress.ip_address(client.sock.getpeername()[0])
        if not any(peer in ipaddress.ip_network(net) for net in ("100.64.0.0/10", "fd7a:115c:a1e0::/48")):
            raise IncompleteReview("Unexpected gateway address")
        client.request("POST", "/v1/chat/completions", body,
                       {"Authorization": "Bearer " + key, "Content-Type": "application/json"})
        response = client.getresponse()
        if response.status != 200:
            print(f"Gateway returned HTTP {response.status}.")
            raise IncompleteReview("Review unavailable")
        raw = response.read(MAX_RESPONSE + 1)
        if len(raw) > MAX_RESPONSE:
            raise IncompleteReview("Oversized response")
        return json.loads(raw)


def decode(response, receipts, size):
    choice = response["choices"][0]
    message = choice["message"]
    if choice["finish_reason"] == "length":
        raise IncompleteReview("Model exhausted its output allowance")
    if choice["finish_reason"] != "stop" or any(
        message.get(key) for key in ("tool_calls", "function_call", "refusal")
    ):
        raise IncompleteReview("Model did not complete a text review")
    # A coarse truncation check for this codebase, not an exact tokenizer.
    tokens = response["usage"]["prompt_tokens"]
    if type(tokens) is not int or tokens < size // 6:
        raise IncompleteReview("Unexpectedly small input")
    print(f"Gateway reported {tokens} input tokens for {size} prompt bytes.")
    result = json.loads(message["content"])
    if result["receipts"] != receipts or result["complete"] is not True:
        raise IncompleteReview("Missing context markers or incomplete coverage")
    findings = result["findings"]
    if not isinstance(findings, list) or len(findings) > 8:
        raise IncompleteReview("Invalid finding count")
    return findings


def prose(value):
    if not isinstance(value, str) or not value.strip() or len(value) > 400 or not value.isprintable():
        raise IncompleteReview("Invalid finding text")
    if re.search(r"@|://|www\.|<!--", value, re.I):
        raise IncompleteReview("Unexpected link or mention")
    # Model text is always an indented code block, never Markdown or HTML.
    return "\n".join("    " + line for line in textwrap.wrap(value, width=88))


def render(data, findings):
    count = len(data["files"])
    images = len(data["images_omitted"])
    lines = [f"Submitted **{count} text files** and the PR changes. Omitted {images} PNG images."]
    if not findings:
        lines.append("No actionable findings reported. This is not a security guarantee.")
    seen = set()
    for item in findings:
        severity, path = item["severity"], item["path"]
        side, line = item["side"], item["line"]
        if severity not in SEVERITY or side not in ("added", "removed") or type(line) is not int:
            raise IncompleteReview("Invalid finding")
        if not any(n == line for n, _ in data["changes"][path][side]):
            raise IncompleteReview("Not a changed line")
        issue, fix = prose(item["issue"]), prose(item["fix"])
        key = (path, side, line, issue.casefold())
        if key in seen:
            continue
        seen.add(key)
        sha = data["commit"] if side == "added" else data["base"]
        url = f"{REPO}/blob/{sha}/{quote(path)}#L{line}"
        lines.append(f"**{severity.upper()}** · [`{path}:{line}`]({url}) ({side})")
        lines.append(issue)
        lines.append("Suggested fix\n\n" + fix)
    report = "\n\n".join(lines)
    scan(report.encode())
    return report


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--security", action="store_true", help="Check security and privacy contracts")
    args = parser.parse_args()
    data = json.loads(Path(os.environ["RUNNER_TEMP"], "review.json").read_bytes())
    body, receipts, size = build_request(data, security=args.security)
    reply = request(os.environ["GATEWAY"], os.environ["CI_KEY"], body)
    report = render(data, decode(reply, receipts, size))
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
        print("report=" + json.dumps(report), file=output)


if __name__ == "__main__":
    try:
        main()
    except IncompleteReview as error:
        raise SystemExit(f"Review incomplete. {error}.") from None
    except (OSError, ValueError, KeyError, TypeError, IndexError, RecursionError,
            http.client.HTTPException, subprocess.SubprocessError) as error:
        raise SystemExit(f"Review incomplete ({type(error).__name__}). No model text logged.") from None
