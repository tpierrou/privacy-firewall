"""Build a screened, in-memory snapshot from a Git commit without a checkout."""

import difflib
import json
import os
import re
import secrets
import subprocess
from pathlib import Path, PurePosixPath

MAX_BYTES = 1_500_000
MAX_FILES = 2_000
PROJECT_DOCS = {"README.md", "docs/privacy-architecture.md"}
TEXT = {
    ".dart", ".swift", ".kt", ".kts", ".gradle", ".java", ".py", ".sh", ".md",
    ".yaml", ".yml", ".xml", ".plist", ".entitlements", ".json", ".pbxproj",
    ".storyboard", ".xib", ".xcconfig", ".xcscheme", ".xcworkspacedata",
    ".xcsettings", ".h", ".m", ".properties", ".lock", ".txt",
}
NAMES = {"LICENSE", "Podfile", ".gitignore", ".metadata"}
SENSITIVE = re.compile(
    r"(^|/)(\.env([./]|$)|\.ssh/|\.aws/|\.npmrc|key\.properties|local\.properties|"
    r"google-services\.json|GoogleService-Info\.plist|\.netrc|id_rsa|\.gitmodules|"
    r"[^/]*(credential|secret|private[-_]key|service[-_]account|\.env\.))",
    re.I,
)


def git(*args):
    return subprocess.check_output(
        ["git", "--no-replace-objects", *args], timeout=60, stderr=subprocess.DEVNULL,
        env={"PATH": os.environ["PATH"], "GIT_TERMINAL_PROMPT": "0", "GIT_CONFIG_NOSYSTEM": "1"},
    )


def snapshot(commit):
    if not re.fullmatch(r"[a-f0-9]{40}", commit):
        raise ValueError("Expected a full commit SHA")
    tree = git("ls-tree", "-rlz", commit).rstrip(b"\0").split(b"\0")
    if len(tree) > MAX_FILES:
        raise ValueError("Too many files for one review")
    files, images = {}, []
    size = 0
    for entry in tree:
        meta, raw = entry.split(b"\t", 1)
        mode, kind, oid, length = meta.split()
        name = raw.decode("utf-8")
        path = PurePosixPath(name)
        if mode not in (b"100644", b"100755") or kind != b"blob":
            raise ValueError("Links and submodules require manual review")
        if not re.fullmatch(r"[a-zA-Z0-9_./+@ -]{1,300}", name) or SENSITIVE.search(name):
            raise ValueError("Unsafe or sensitive path in review input")
        if path.suffix.lower() == ".png":
            images.append(name)
            continue
        if path.suffix.lower() not in TEXT and path.name not in NAMES:
            raise ValueError("Unknown file type requires manual review")
        size += int(length)
        if size > MAX_BYTES:
            raise ValueError("Source exceeds the review budget")
        text = git("cat-file", "blob", oid.decode()).decode("utf-8")
        if "\0" in text:
            raise ValueError("Binary data in a text file")
        files[name] = text
    if not files:
        raise ValueError("No reviewable text")
    return {"commit": commit, "files": files, "images_omitted": images}


def scan(raw):
    subprocess.run(
        ["betterleaks", "stdin", "--redact", "--silent", "--no-allow-signatures"],
        input=raw, check=True, timeout=60, env={"PATH": os.environ["PATH"]},
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )


def changes(before, after):
    """Keep both sides of each change, with one-based source line numbers."""
    diff = {}
    for path in sorted(before.keys() | after.keys()):
        if before.get(path) == after.get(path):
            continue
        old = before.get(path, "").splitlines(keepends=True)
        new = after.get(path, "").splitlines(keepends=True)
        removed, added = [], []
        for kind, a, b, c, d in difflib.SequenceMatcher(None, old, new).get_opcodes():
            if kind != "equal":
                removed.extend(enumerate(old[a:b], a + 1))
                added.extend(enumerate(new[c:d], c + 1))
        diff[path] = {"removed": removed, "added": added}
    return diff


def screened_payload(commit, base=None):
    data = snapshot(commit)
    raw = list(data["files"].values())
    if base:
        previous = snapshot(base)
        data["base"] = base
        data["changes"] = changes(previous["files"], data["files"])
        if not data["changes"]:
            raise ValueError("No text changes")
        # Scan the original form of changed files too, including deleted secrets.
        raw.extend(previous["files"].get(name, "") for name in data["changes"])
    payload = json.dumps(data, ensure_ascii=False, separators=(",", ":")).encode()
    if len(payload) > MAX_BYTES:
        raise ValueError("Encoded source exceeds the review budget")
    scan("\n".join(raw).encode() + b"\n" + payload)
    return payload


def evidence(data, *, security=False):
    """Partition an already screened snapshot and mark the required inputs."""
    files = list(data["files"].items())
    split = len(files) // 2
    receipts = [secrets.token_hex(5) for _ in range(3)]
    diff = data["changes"]
    if security:
        if not diff or not PROJECT_DOCS <= data["files"].keys():
            raise ValueError("Missing security review context")
        for path, change in diff.items():
            if change["added"] and path not in data["files"]:
                raise ValueError("Missing changed source")
        # Preserve the shared snapshot for the general reviewer.
        diff = {path: dict(change, receipt=secrets.token_hex(5)) for path, change in diff.items()}
        receipts.extend(change["receipt"] for change in diff.values())
    payload = {
        "start": receipts[0],
        "files_1": dict(files[:split]),
        "middle": receipts[1],
        "files_2": dict(files[split:]),
        "images_omitted": data["images_omitted"],
        "changes": diff,
        "end": receipts[2],
    }
    return json.dumps(payload, ensure_ascii=False, separators=(",", ":")), receipts


def prepare():
    number, head = os.environ["PR_NUMBER"], os.environ["PR_HEAD"]
    if not re.fullmatch(r"[1-9][0-9]*", number) or not re.fullmatch(r"[a-f0-9]{40}", head):
        raise ValueError("Invalid event")
    # Public fetch into Git's object store only. Never materialize the PR tree.
    git("fetch", "--no-tags", "--no-recurse-submodules", "--unshallow",
        "https://github.com/tpierrou/privacy-firewall.git",
        "refs/heads/main", f"refs/pull/{number}/head:refs/review/head")
    if git("rev-parse", "refs/review/head").decode().strip() != head:
        raise ValueError("Stale event")
    base = git("merge-base", "HEAD", head).decode().strip()
    payload = screened_payload(head, base)
    data = json.loads(payload)
    if not PROJECT_DOCS <= data["files"].keys():
        raise ValueError("Missing project documentation")
    print(f"Screened {len(data['files'])} text files and {len(data['changes'])} changed paths.")
    return payload


if __name__ == "__main__":
    try:
        if "PR_NUMBER" in os.environ:
            Path(os.environ["RUNNER_TEMP"], "review.json").write_bytes(prepare())
            raise SystemExit(0)
        packed = screened_payload(git("rev-parse", "HEAD").decode().strip())
    except (OSError, ValueError, subprocess.SubprocessError):
        raise SystemExit("Context unavailable. Check file types, size and Betterleaks.") from None
    data = json.loads(packed)
    print(f"{len(data['files'])} text files, {len(data['images_omitted'])} images omitted, "
          f"{len(packed)} bytes. Nothing sent.")
