"""Publish only the advisory for the current PR head, using a separate job."""

import http.client
import json
import os
import re
from contextlib import closing

REPO = "tpierrou/privacy-firewall"
MARKER = "<!-- privacy-firewall-ai-review:v1 -->"
INCOMPLETE = ("**Review incomplete.** The full context could not be screened, delivered or "
              "verified. Check the workflow run. No safety conclusion is available.")


def github(path, method="GET", body=None):
    headers = {"Authorization": "Bearer " + os.environ["GH_TOKEN"],
               "User-Agent": "privacy-firewall-review", "Content-Type": "application/json"}
    with closing(http.client.HTTPSConnection("api.github.com", timeout=15)) as conn:
        conn.request(method, f"/repos/{REPO}/{path}", json.dumps(body) if body else None, headers)
        response = conn.getresponse()
        if response.status not in (200, 201):
            raise SystemExit(f"GitHub {method} {path} returned HTTP {response.status}")
        return json.load(response)


def previous(number):
    page = 1
    while True:
        comments = github(f"issues/{number}/comments?per_page=100&page={page}")
        for comment in comments:
            if (comment["user"]["login"] == "github-actions[bot]"
                    and comment["body"].startswith(MARKER + "\n")):
                return comment["id"]
        if len(comments) < 100:
            return None
        page += 1


def advisory():
    general = json.loads(os.environ.get("REPORT") or "null") or INCOMPLETE
    if os.environ.get("AI_SECURITY_REVIEW", "").lower() != "true":
        return general
    security = json.loads(os.environ.get("SECURITY_REPORT") or "null") or INCOMPLETE
    return (f"### General review\n\n{general}\n\n"
            f"### Security and privacy contracts\n\n{security}")


def publish(number, head, report):
    if not re.fullmatch(r"[1-9][0-9]*", number) or not re.fullmatch(r"[a-f0-9]{40}", head):
        raise ValueError("Invalid event")
    existing = previous(number)
    pr = github(f"pulls/{number}")
    if (pr["state"] != "open" or pr["draft"] or pr["base"]["ref"] != "main"
            or pr["head"]["sha"] != head or not pr["head"]["repo"]
            or pr["head"]["repo"]["full_name"] != REPO or pr["user"]["login"] != "tpierrou"):
        print("Skipping stale or ineligible review.")
        return
    body = (f"{MARKER}\n## AI review · advisory\n\n"
            f"Revision [`{head[:10]}`](https://github.com/{REPO}/pull/{number}/commits/{head})"
            f" · Verify findings before acting.\n\n{report or INCOMPLETE}")
    if existing is None:
        github(f"issues/{number}/comments", "POST", {"body": body})
    else:
        github(f"issues/comments/{existing}", "PATCH", {"body": body})


if __name__ == "__main__":
    publish(os.environ["PR_NUMBER"], os.environ["PR_HEAD"], advisory())
