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
3. The [reviewer](review.py) sends one non-streaming request over verified
   private HTTPS. The budget is 2,000 files per tree, 1.5 MB for the snapshot
   with changes and 980,000 UTF-8 bytes for instructions and evidence together.
   It requests low reasoning effort and up to 8,192 output tokens including
   reasoning. The byte limit is conservative for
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
