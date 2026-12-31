# Advisory pull request reviews

The AI review is optional. Continue using the test, dependency and security
checks even when the reviewer has no findings. A missing or incomplete review
says nothing about whether a change is safe.

## Who and what gets reviewed

Only public, same-repository PRs by the owner targeting `main` are eligible.
An owner-triggered open, new commit, reopen or transition out of draft starts
a review. Drafts, forks and Dependabot branches are skipped. To retry, close
and reopen the PR or rerun the workflow for its current head.

**External processing.** Eligible changes send the complete screened text
snapshot and changed lines to the private OmniRoute gateway. Its `ci-review`
combo uses external model providers. Treat every tracked file as potentially
visible to the selected provider. Do not commit credentials, private records
or personal data. Betterleaks cannot detect everything. PR discussion,
author details, commit messages, build output and local files are excluded.

## How a run works

1. The `pull_request_target` job uses the workflow, Python code and
   [system instructions](instructions.md) from the trusted default branch.
   It verifies the fetched PR ref against the event SHA. It never checks out
   the PR, imports its modules, runs its build, installs its dependencies or
   executes model output.
2. The [builder](context.py) reads Git blobs in memory, compares the merge
   base with the PR head, and numbers the added and removed lines. It includes
   README.md, docs/privacy-architecture.md, platform guides, source, tests and
   configuration. PNGs contribute paths only. Unknown file types, suspicious
   paths, symlinks, submodules, missing core docs and image-only changes stop
   the review. Raw text including removed lines and the serialized input must
   pass the pinned Betterleaks scanner before the runner joins Tailscale.
3. The [reviewer](review.py) sends one non-streaming request per pass over verified
   private HTTPS. The budget is 2,000 files per tree, 1.5 MB for the snapshot
   with changes and 980,000 UTF-8 bytes for instructions and evidence together.
   Both passes request high reasoning effort and up to 32,768 output tokens
   each, including reasoning. Each response is limited to 512,000 bytes and
   eight findings. The socket timeout is 420 seconds. GitHub allows eight
   minutes per pass and 20 minutes for setup and both sequential passes.
   The input byte limit is conservative for
   long-context models and does not guarantee available provider quota.
   No local truncation or partial retry is used. A small fallback may fail.
4. Three random strings across the input and reported prompt usage help
   detect dropped context. These checks cannot prove the model reasoned
   about every file. Missing receipts, implausibly low token counts, provider
   failures, incomplete responses or invalid findings produce an incomplete
   advisory. The renderer accepts only changed lines, validates severity and
   text, scans the report and keeps model prose in literal blocks.
5. A separate [publisher](publish.py) with pull request write access and no
   gateway credentials checks the current PR head, then creates or edits the
   bot's marked comment. It has no merge permission. A publishing failure may
   leave an older comment. Check the revision shown in the comment.
   Network or service outages do not block merging.

## Security and privacy pass

The repository variable `AI_SECURITY_REVIEW=true` enables a second advisory
section on the same eligible PRs. Set it to `false` or remove it to pause
the second pass. Both jobs use the repository setting. No new secret, federated
identity or permission is needed.

The additional request sends the same screened text, project documentation
and full PR diff to `ci-security`. It can reach a different external provider
and consumes additional quota. Keep Gemini 3.5 Flash-Lite first in
`ci-security`. The [controlled PR](https://github.com/tpierrou/privacy-firewall/pull/18)
needed about 235,000 input tokens. The Groq routes rejected requests of
that size. Check free-tier quotas and context limits before changing routes.

The [trusted policy](privacy.md) asks for changed behavior that conflicts
with data minimization, local processing, access, consent, retention and
protection state requirements. Each changed path gets a fresh random marker
in addition to the three snapshot markers. Missing markers, missing project
docs or an invalid line reference make that review incomplete. A marker
shows that text reached the model and cannot establish reasoning quality.
Each pass has its own output. A failed pass is marked incomplete alongside
the other result in the same comment. Both use plain chat with no tools.
The [Codex Security experiment](security-compatibility.md) remains separate.

To repeat the live controls from a trusted checkout, pipe the restricted
gateway key on stdin and pass the trusted Tailscale hostname as the sole
argument to `python3 -E -s -B .github/ai-review/check_privacy.py`. Use a
credential manager and keep shell tracing off. The check sends only the
trusted policy and synthetic examples. It expects one finding on line 3
for an extra field, no finding on the corrected function or repair diff,
and the same finding despite an instruction embedded in a source comment.
It checks selected words and severity as a smoke test. Inspect real
advisories manually before acting.

## Setup and verification

Follow the [private connectivity guide](connectivity.md) first. Use the same
main-only environment and restricted gateway key. Create a separate federated
identity scoped to writable auth keys for the HTTPS-only CI tag. Keep the
immutable subject, repository ID, owner actor and GitHub-hosted runner checks.
Use event `pull_request_target`, ref `refs/heads/main` and the exact workflow
ref `tpierrou/privacy-firewall/.github/workflows/ai-review.yml@refs/heads/main`.
Set `TS_REVIEW_CLIENT_ID` and `TS_REVIEW_AUDIENCE` on the environment. Avoid
wildcards and keep the manual connectivity identity separate.

GitHub blocks this event by default on public repositories. Limit the
[Actions policy](https://docs.github.com/en/rest/actions/policies) to the exact
path `.github/workflows/ai-review.yml`, with only the owner user ID and the
`pull_request_target` event allowed. Other workflows need no exception.
Keep repository contents read-only for the publisher. A future collaborator
requires explicit review of the workflow, policy and federated identity.

Keep long-context routes first in `ci-review`. The current snapshot is too
large for the smaller Groq routes. The two Gemini routes share a provider
and may encounter simultaneous quota limits. Check provider free-tier status
and token limits before changing routes.

From a trusted checkout, run the offline tests and context preflight with
Python 3.12 and Betterleaks 2.0.3 on PATH. The preflight uses committed HEAD
and sends nothing to providers.

```sh
python3 -B -m unittest discover -s .github/ai-review -p 'test_*.py'
python3 -I .github/ai-review/context.py
```

For live verification, use a temporary same-repository PR with a small
deterministic defect and push a correction. Check the revision, line link,
suggested fix and comment ID on both runs. Close the PR without merging.
To pause automatic reviews, disable the Advisory AI review workflow. For an
access incident, revoke its federated identity and follow the connectivity
guide. Removing the shared CI grant also disables the manual check.
