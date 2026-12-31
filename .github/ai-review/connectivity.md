# Private AI connectivity

Run **Actions → Private AI connectivity → Run workflow** on `main` as the
repository owner. The job checks the gateway without checking out the repository,
reading a pull request or asking a model to generate anything. It runs only on
manual dispatch and is independent of the required checks.

## Trust settings

1. Restrict the `ai-review` GitHub environment to the branch `main` only.
   Store the private DNS hostname without a scheme as `OMNIROUTE_HOST` and the
   restricted chat key as `OMNIROUTE_API_KEY`. Never use a dashboard password.
2. In Tailscale, define the admin-owned tag `tag:privacy-firewall-ci`. Grant it
   only TCP 443 on the single gateway address. Remove any overlapping grants.
   Keep policy tests that allow this connection and deny SSH, HTTP, RDP, the
   backend port and access to other devices. Tailscale Serve terminates TLS.
   The gateway enforces API permissions for requests on that port.
3. Configure [workload identity federation](https://tailscale.com/docs/features/workload-identity-federation)
   with issuer `https://token.actions.githubusercontent.com`. Use the exact
   [GitHub OIDC subject](https://docs.github.com/en/actions/reference/security/oidc)
   for this repository and environment. Append `:environment:ai-review` to
   the `sub_claim_prefix` returned by the repository's
   `actions/oidc/customization/sub` endpoint when using immutable subjects.
   Match the repository ID, owner as actor, event `workflow_dispatch`, ref
   `refs/heads/main` and the full `workflow_ref` ending in
   `/.github/workflows/ai-connectivity.yml@refs/heads/main`. Use no wildcards.
4. Allow only writable auth keys scoped to the CI tag. Save the client ID and
   audience as `TS_CLIENT_ID` and `TS_AUDIENCE` in the same GitHub environment.
   No reusable Tailscale credential is needed. The pinned action connects an
   ephemeral runner and logs it out during cleanup.

## Interpreting a run

The job validates TLS, requires a Tailscale address, and checks that anonymous
catalog requests return 401. It checks that SSH and the direct backend are
unreachable before sending the key over HTTPS. The key must receive 403 for
key administration and list exactly `ci-review` and `ci-security`.
Connection failures alone cannot prove a policy denial. Keep the Tailscale
tests in place as well.

If authentication fails, compare the issuer, audience and exact claims with
the configured workflow. For network failures, check MagicDNS, Serve and the
grant. For unexpected access, remove the CI grant, revoke the federation
credential and check for active CI devices before retrying. Rotate the API key
if it may have been disclosed. Review any new workflow or trigger separately.
