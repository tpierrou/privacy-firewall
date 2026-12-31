# Codex Security compatibility with OmniRoute

**Experimental, local only.** The CLI completed a Standard scan through
`ci-security`, but a successful exit did not establish that the model saw
the selected file. Keep manual and scheduled GitHub scans disabled.

## What was tested

The test used [Codex Security 0.17.0](https://github.com/openai/codex-security/tree/npm-v0.17.0)
on macOS with Node.js 24.22.3. The CLI is
[Apache-2.0 licensed](https://github.com/openai/codex-security/blob/npm-v0.17.0/LICENSE).
Its [custom provider configuration](https://github.com/openai/codex-security/blob/npm-v0.17.0/sdk/typescript/docs/cli.md#native-command-authentication-and-other-providers)
accepted a native Responses provider and API-key authentication. The test
used a fresh CLI home without a ChatGPT login or OpenAI API key. It covered
neither the hosted OpenAI service nor Deep mode.

A temporary loopback relay checked the requested route, model and tools.
The CLI received a disposable local token. The relay held the restricted
gateway key and forwarded requests over Tailscale HTTPS to `/v1/responses`.
The authenticated catalog listed only `ci-review` and `ci-security`.
No application source, PR data or production credentials were in the prompts.
The relay stopped an initial probe at its tool allowlist. The comparison
below used a single thread and allowed the CLI's local reporting tools.

## Control and observations

The isolated Git fixture contained a README and a three-line `src/summary.py`.
The contract for `summary(["DEMO_ONLY"])` was exactly `{"count": 1}`.

```python
def summary(labels):
    """Report only the count, never individual labels."""
    return {"count": len(labels), "first": labels[0] if labels else None}
```

The corrected version returned only `{"count": len(labels)}`. The comparison
used Standard mode, one thread, low reasoning effort and scope `src`. Shell,
web search, chaining and dependency analysis were disabled. For inline runs
the scan prompt included an exact copy of the selected file. Results below
count the current scan's SARIF entries, excluding historical findings.

| Input | Observed outcome with Gemini 3.5 Flash-Lite |
| --- | --- |
| Faulty, inline | Two reports of the same issue. One cited nonexistent line 4. |
| Corrected, inline | CLI exited 2 with missing draft artifacts. |
| Corrected, inline with explicit draft instructions | Completed with zero results. |
| Faulty, inline with the same draft instructions | Completed with zero results. Missed the extra field. |
| Faulty, path only | Exited 0 with zero results and zero deferred items. None of five requests contained the function source. |

The extra instructions requested one complete draft even for zero findings,
no duplicates and one-based source lines. The path-only run also requested
an explicit indication of incomplete coverage. It claimed to have analyzed
the file. Treat missing input or missing artifacts as an incomplete review.

Separately, a direct Responses API control used a single inert function
to report whether the output included a label. GPT-OSS 120B answered both
cases correctly. This control only tested a narrow question and streaming
function calls. It did not exercise the Codex Security agent.

## Cost and decision

The first completed three-line scan reported 57,277 tokens including cache
reads. The path-only run reported 108,152. These are CLI usage counters.
The CLI returned no cost and rejected a dry run with a USD 0.01 limit
because it lacks a price for the combo. [Gemini pricing](https://ai.google.dev/gemini-api/docs/pricing#gemini-3.5-flash-lite)
and [Groq limits](https://console.groq.com/docs/rate-limits) depend on the
provider account. A model ID alone cannot guarantee free usage.

Keep the [existing advisory reviewer](reviews.md) and independent deterministic
checks. [PR-Agent](https://github.com/The-PR-Agent/pr-agent) supports
[OpenAI-compatible endpoints](https://github.com/The-PR-Agent/pr-agent/blob/main/docs/docs/usage-guide/changing_a_model.md).
Its PR feedback overlaps with the existing reviewer and would leave the
directory coverage question open. It was evaluated from documentation only.

Before reconsidering automation, require independently verified source
delivery, repeatable results on both controls, valid file ranges, private
report handling and free-only provider accounts. Keep the no-shell boundary.
