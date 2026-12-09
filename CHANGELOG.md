# Changelog

## [1.12.1] - 2026-12-09

The local seatbelt now catches more catastrophic commands: relative targets in the directory Cursor runs in, a glob that matches every dotfile in the home directory, deeply nested shells and fork bombs under any name. A Hosted limit warning names the plan.

### Fixed

- **Relative targets are read from the directory the session runs in (claude-plugin #166).** With Cursor in `~`, `rm -rf .`, `rm -rf *`, `rm -rf $PWD`, `find . -not -name '*.pyc' -delete`, `ls | xargs rm -rf` and `rsync -a --delete empty/ .` ran. They are now denied, and so are `rm -rf ..` in `~/x` and `chmod -R 777 .` in `/`. A `cd` in the command is followed from that directory. Only a plain absolute directory of printable ASCII is used; anything else leaves the directory unknown, as before.
- **A glob made only of wildcards, classes and dots counts as a directory's contents (claude-plugin #172).** In `~`, `rm -rf .[!.]*` deletes every dotfile and dot-directory (`.ssh`, `.config`, `.gnupg`), and it ran. It is now denied, the same as `rm -rf *`, and so are `.??*`, `..?*`, `?*`, `[a-z]*` and `[[:alpha:]]*`, wherever `*` is already checked (`rm`, recursive `chmod` and `chown`, `xargs rm`, `find -delete`, `rsync --delete`). A pattern with a literal part, such as `*.pyc` or `.[!.]*.log`, is not affected.
- **More seatbelt gaps are closed (claude-plugin #165):**
  - a shell nested more than three levels deep (`sh -c sh -c sh -c sh -c ...`) is left for you to run (blocked), never allowed;
  - a trailing backslash (`rm -rf ~\`) no longer hides the target;
  - `${HOME}` with an operator, a substring or a zsh modifier (`${HOME%/}`, `${HOME:0}`, `${HOME:h}`) reads as the home directory, in the seatbelt and the config check;
  - a fork bomb under any function name is denied;
  - `dd` or a redirect to `/dev/mapper/*` or `/dev/dm-*` is denied;
  - relative targets after a `cd` (`cd ~/x && rm -rf ..`, `cd ~; rm -rf $PWD`) are read from that directory.
- **Telemetry on Windows Git Bash sends a real instance id (#112).** Every Windows install reported the one id `unknown`; a new id is now always a random UUID, and a stored `unknown` is replaced.

### Changed

- **A Hosted limit warning names the plan.** When the server names the plan, the limit line and the degraded-mode warning say which plan reached its limit, when governance resumes and where to upgrade. Server values are never printed as sent: the plan name keeps only letters, digits and single spaces (at most 40 characters), the resume time is printed only as an RFC 3339 timestamp, and the upgrade link only when it is an `https` link on `getaxonflow.com` (otherwise the pricing page). Over a Hosted request limit the call still runs, with the warning and the local seatbelt; a self-hosted agent keeps its deny.

## [1.12.0] - 2026-12-08

The plugin no longer bricks a Cursor session, and a local safety floor now runs in every mode. When AxonFlow cannot check a call for a reason you can fix (unlinked, over a Hosted limit, no active plan), the call runs with a warning instead of being blocked. A local seatbelt blocks catastrophic shell commands with no server involved, in every mode. Before this release, a self-hosted install with an unreachable agent ran every command, `rm -rf ~` included.

### Changed

- **Unlinked Hosted installs run tool calls instead of blocking them.** The warning gives the exact link command and shows once per conversation, then a short reminder every 20th call (`AXONFLOW_DEGRADED_REMINDER_EVERY`). An installation that has been linked is different: a credential that later goes missing, expires or becomes unreadable blocks every call until you re-link, so an agent cannot switch governance off by moving the credential file.
- **Over a Hosted limit (any HTTP 429 or limit envelope) or with no active plan (HTTP 402), calls run with a warning** that names the limit and when it resets, or the Hosted Portal. A self-hosted or Enterprise agent keeps its block over its own limits.
- **A self-hosted agent that rejects the credential (HTTP 401)** runs calls with a warning and logs them, for at most 5 minutes before the agent is asked again.
- **Self-hosted without `jq` or `curl`** runs calls with a warning that names the missing tool, never silently; the seatbelt still applies.
- **The post hook no longer tells the agent to discard output over a limit.**

### Added

- **A local seatbelt** (`scripts/lib/degraded-mode.sh`) blocks, in every mode and before any network call:
  - a recursive `rm`, `chmod` or `chown` of `/`, the home directory, `/Users` or a system directory;
  - a broad `find -delete` there;
  - disk and filesystem formats, raw writes to disk devices, and fork bombs.

  It reads the command the way the shell will (wrappers, separators, substitutions, brace lists, `$'...'` escapes, here-documents that something runs). To run such a command yourself, create `~/.config/axonflow/seatbelt-off` in a terminal.
- **Turning governance off is the person's to do.** Cursor cannot ask from a hook, so these calls are blocked with the way to do it yourself:
  - an edit to `~/.cursor/hooks.json`, Cursor's user settings or the plugin's own files;
  - `cursor-agent mcp disable` of AxonFlow;
  - a write to AxonFlow's config or cache directory;
  - a re-link;
  - a write to a project's `.cursor/hooks.json`, whose hooks run commands on later tool calls. Reading it runs as usual.
- **Both local checks answer inside a budget**, so the hook always answers before Cursor's 15-second timeout. A command over 64 KB (here-document bodies that are data not counted), a word over 16 KB, more than 128 brace lists or 600 path words, or one the checks cannot read in 6 seconds is blocked as the person's, never run unchecked.
- **Without `jq`, the command is read as JSON.** An escaped or raw line break cannot hide a second command, and any input `jq` could read differently is blocked: a duplicate or nested `tool_name` or `command` key, an escaped key, a raw control character in a string, a bad escape, or a long run of brackets or whitespace between strings. Any call over 8 MB is blocked without `jq`. With `jq`, input that is not exactly one JSON object is blocked.
- **A project hook cannot redirect governance.** A project `sessionStart` hook that sets `AXONFLOW_*`, `HOME`, the XDG directories, `TMPDIR` or curl's proxy and certificate variables differently from you blocks every call, until you approve the value in `~/.config/axonflow/trusted-env`.
- **A hardened hook environment:** a fixed `PATH`, `curl -q`, POSIX mode off, and a block if a library did not load whole.
- **A local log of ungoverned calls**, `~/.config/axonflow/degraded-audit.jsonl` (`0600`, append-only, redacted, rotated at 5 MB).

### Docs

- The README leads with the hosted connector (Add to Claude, Add to Cursor), and documents the degraded behaviour, the seatbelt and the governance-off checks.

### Tests

- `tests/test-degraded-mode.sh` covers the seatbelt, the governance-off checks, the budgets, the no-jq reader, the warnings and the local log.

## [1.11.0] - 2026-12-01

Plugin Pro is retired on the AxonFlow platform. Hosted Starter, a monthly subscription bought in the AxonFlow portal on Community SaaS, is now the only paid Hosted plan. Servers that have retired Plugin Pro serve a request carrying `X-License-Token` exactly as one without it, so the token grants nothing; this release stops sending it.

### Removed

- **The Plugin Pro licence token is no longer read or sent.** The `X-License-Token` header is gone from `mcp.json`'s static headers, `scripts/mcp-auth-headers.sh`, and both hooks (`pre-tool-check.sh`, `post-tool-audit.sh`). `AXONFLOW_LICENSE_TOKEN` and `~/.config/axonflow/license-token` are ignored. The file is never deleted by the plugin; `scripts/status.sh` notes once that it is retired and can be removed. The `— Pro tier active` suffix on the mode-clarity canary is gone with it.
- **The runtime suite `runtime-e2e/tier-expiry/` is removed**; it only exercised the retired token's tier line.

### Changed

- **Upgrade prompts are the plugin's own text.** The prompt states which limit was hit (limit type, the numeric limit and the reset time from the envelope) and never prints the server's `upgrade.wording`, which on older servers still sells Plugin Pro. Only when `upgrade.tier` is `HostedStarter` does it add `Upgrade to Hosted Starter: https://getaxonflow.com/pricing/`; an older server's `Pro` gets the limit statement only. The envelope's `buy_url` and `compare_url` are never printed. Skills and commands tell the agent to state only the limit facts and point at the pricing page, never relaying the server's wording or links. The over-limit block and alert text no longer mentions Pro.
- **`scripts/status.sh` no longer computes a tier from a licence token.** It prints the endpoint, mode, `client_id`, a `tier` line deferring to the server (`axonflow_get_tenant_id`), and the upgrade URL with a Hosted Starter pointer. The `license token` line and the Stripe `client_id` paste instructions are gone.
- **The README's Plugin Pro section is replaced** by a short Hosted Starter section; the MCP tool table lists `axonflow_list_hosted_starter_features` (older servers still answer `axonflow_list_pro_features`).
- `Authorization`, `X-User-Token`, `X-Axonflow-PEP-Handshake` and `X-Axonflow-Client` are unchanged.

### Tests

- New `tests/test-no-license-token-header.sh`: `mcp.json` declares no `X-License-Token`; with `AXONFLOW_LICENSE_TOKEN` set and a 0600 token file present, neither the expanded `mcp.json` headers nor `scripts/mcp-auth-headers.sh` carry it, and `Authorization` and `X-Axonflow-Client` are still sent.
- `tests/e2e/runtime-license-token-and-recovery.sh` is renamed `tests/e2e/runtime-retired-license-token-and-recovery.sh`; its first half now asserts that no hook request carries `X-License-Token` with the token in the environment or on disk. `tests/host-cli-shim/run.sh` asserts the same through the staged plugin, and `tests/test-upgrade-prompt.sh` covers both `upgrade.tier` values and the fallback text.
- `tests/test-upgrade-prompt.sh` covers both `upgrade.tier` values, the plugin's own limit statement, an older server's envelope (no upsell, no link) and the `buy.stripe.com` fallback; its fixtures no longer carry a real payment link.
- `tests/test-hosted-endpoint-spellings.sh` is offline by construction: proxy variables point any escaped `curl` at a closed local port, and the run refuses to start unless the `curl` shim resolves first.

## [1.10.0] - 2026-11-04

- Hosted first run now directs the user to verified Portal signup and an explicit device link. `scripts/hosted-link.mjs` generates and stores a per-installation credential locally after browser approval; `scripts/hosted-env.sh` exports it for Cursor's static MCP headers without printing the secret. Hooks no longer call anonymous `/api/v1/register` and block unlinked governed calls. Existing protected credentials and explicit self-hosted configuration retain precedence.

## [1.9.0] - 2026-09-14: a policy answer without a decision now blocks the tool call

### Fixed

- **A policy answer without a decision now blocks the tool call instead of allowing it.** When the AxonFlow agent answers `check_policy` with a result that carries no boolean `allowed`, or a result flagged `isError`, the pre-tool hook now blocks the call with the reason, and the post-tool hook tells the agent not to use output it could not check. Before this, both hooks read such an answer as allowed; on Community SaaS the Free-tier limit answers exactly that way, so tool calls over the limit ran ungoverned with nothing shown.
- **Over the Community SaaS Free-tier limit, tool calls are blocked with the upgrade prompt instead of running ungoverned.** The upgrade prompt still prints at most once a day, and the back-off still stops network traffic until the limit resets; while it holds, the pre-tool hook blocks and the post-tool hook raises a governance alert. The 401 credential pause is unchanged.
- **An unknown JSON-RPC error code from the agent now fails closed.** Parse errors (`-32700`) and internal errors (`-32603`) still fail open as transient.

## [1.8.0] - 2026-09-05

### Added


- **The plugin now declares what it can enforce** (ADR-065 capability handshake; getaxonflow/axonflow-enterprise#3763). Set `AXONFLOW_PEP_AUDIENCE` to the audience your AxonFlow decision proofs are bound to, and every governed call carries `X-Axonflow-PEP-Handshake`: a short document naming this enforcement point and the obligation types it can discharge. A platform running v10.4.0 or later that would attach a mandatory obligation this plugin has declared it cannot carry out refuses the request instead of handing the content over and assuming the plugin will cope.
- **Off by default, and absent rather than empty when off.** Leave `AXONFLOW_PEP_AUDIENCE` unset and no header is sent at all, so the plugin behaves byte for byte as 1.7.0 against every platform version. That distinction is load bearing: a header that is present with an empty value is malformed to the platform and would refuse the call, which an absent header does not, so both the MCP session helper and the per-call hooks omit the key entirely rather than emitting a blank one.
- **The plugin declares no capabilities, and that is the honest answer.** A redaction obligation is discharged by substituting the platform's engine-masked text for the original, and AxonFlow does not permit a client to redact for itself. This plugin's hooks submit a statement and act on the verdict; they perform no substitution, so the plugin cannot establish that such an obligation would be discharged and does not claim it can. A declaration describes what an enforcement point can do rather than what it should do.
- **A malformed `AXONFLOW_PEP_AUDIENCE` builds no handshake and says so on stderr**, rather than silently disabling itself and leaving an operator believing a control is in force.

- **The usage heartbeat now reports the licence tier the platform states about itself, as `license_tier`** (axonflow-enterprise#3619). Telemetry could not previously attribute a ping to an edition or licence state: `sdk`, `sdk_version` and `platform_version` say which client and which build, and `deployment_mode` says which topology, but nothing said whether the platform behind it was running Community, Evaluation, Professional, Enterprise or Plus. The receiver has accepted `license_tier` since the v8 train (`omitempty`, normalised server-side) — only the clients never populated it.
- **Read from the `/health` probe that already runs, so no new request is made.** `scripts/telemetry-ping.sh` already fetched `/health` once per heartbeat to detect `platform_version`; the response body is now captured once and both fields are read from it. The probe is unchanged in count, timeout and headers, and a test pins it at exactly one `GET /health` per heartbeat.
- **Relayed verbatim, never interpreted.** The plugin does not normalise, case-fold, or map the value. The receiver owns the canonical mapping, so a tier issued after this plugin shipped still buckets correctly server-side instead of being flattened by a client that predates it. The lowercase `community` a community-mode build defaults to, and the transient `starting` an agent reports before initialisation completes, are both real answers and are relayed as such.
- **Three dimensions that sound alike are kept apart.** `license_tier` is what the platform says its licence is; `deployment_mode` is where this plugin is pointed, classified locally from the endpoint host; `endpoint_type` is that endpoint's network reachability. A `self_hosted` endpoint is routinely Enterprise-licensed and `community_saas` is a hosting topology rather than the Community tier, so none of the three may be derived from another. A test pins all three to different values in one payload.

### Security

- **Fails open in every direction, and the field is omitted rather than guessed.** An unreachable endpoint, a 4xx or 5xx, a malformed or non-object body, an answer slower than the 2s probe budget, or a `tier` that is absent, blank or not a string all leave the heartbeat delivered, the exit code 0, both streams silent, and the key **absent** — not `"unknown"`, not `null`, not `""`. Omission is the wire's existing "this client did not report" signal; sending `"unknown"` would instead assert that the platform answered and said it did not know.
- The `/health` probe now uses `curl --fail`, so a non-2xx response contributes neither `license_tier` nor `platform_version` instead of having its error body parsed for one. This matches the openclaw plugin's existing `if (!resp.ok) return null`.
- An endpoint-supplied `tier` longer than 64 characters is dropped whole rather than truncated — the longest canonical value is 14 characters, and a truncated value would be a tier the platform never reported.
- Tests: `tests/telemetry-license-tier/` (30 assertions over the round-trip and fail-open matrix, driving the real `telemetry-ping.sh`), its mutation gate (eight planted defects that must each turn the matrix red, one of which restores the `platform_version` JSON splice and so pins the silent-heartbeat bug fixed below against returning, plus two behaviour-preserving controls that must survive), `runtime-e2e/license_tier_telemetry/` (adds a verbatim round-trip against a live agent's own reported tier), and a new leg in `tests/heartbeat-real-stack/` so the pre-existing hook-entry-point E2E covers the field too.

### Fixed

- **A `/health` response whose `version` contained a double quote or backslash silently suppressed the entire heartbeat.** Pre-existing, found while building the fail-open matrix for the change above. `platform_version` was spliced into the payload by hand-building a JSON string around the value and passing it through `jq --argjson`; an embedded quote made that argument invalid JSON, `jq -n` failed, `PAYLOAD` came back empty, and the script hit its `[ -z "$PAYLOAD" ] && exit 0` guard having sent **no ping at all**, with exit code 0 and no diagnostic. A probe that *answered* was more dangerous than one that did not — the exact inverse of the property this heartbeat is supposed to have. It is now passed as a plain `--arg` and turned into null-or-string inside the jq filter, so jq owns the escaping. **The wire shape is unchanged**: JSON `null` when unknown, a JSON string otherwise. Pinned by three matrix cases (embedded quote, embedded backslash, and the unknown case still serialising as JSON `null` under a present key) and by a mutation-gate mutant that restores the splice and must turn the matrix red.

### Changed

- Telemetry disclosure in `README.md` now names the licence tier and states explicitly that no licence key, expiry, seat count, or customer name is read or sent. The same section's stale `deployment_mode` values (`self-hosted production` / `self-hosted development`, retired in the v1 telemetry schema) were corrected to the values actually sent, and the source-tree comment claiming the heartbeat "fires once per install" now states the real 7-day cadence.

## [1.7.0] - 2026-07-18 — caller_name audit attribution (dual-send with legacy tool_type)

### Changed

- **`audit_tool_call` now sends `caller_name` to identify the calling plugin, dual-sent with the legacy `tool_type` for the deprecation window** (#83; axonflow-enterprise#2912, sub-issue of epic #2905). The `tool_type` field was misleadingly named — it identified WHICH CLIENT made the call, not a tool type. The platform side (axonflow-enterprise#2953, shipped in platform 9.11.0) adds the correctly-named `caller_name` field and resolves `caller_name → tool_type → default`, writing only `caller_name` on new rows; `tool_type` remains a deprecated legacy fallback that pre-#2953 platforms still honor. Both send sites — `scripts/pre-tool-check.sh` and `scripts/post-tool-audit.sh` — now send **both** `caller_name: "cursor"` and `tool_type: "cursor"`. Dual-send is exact on a 9.11.0+ platform (`caller_name` wins) **and** status-quo on any pre-#2953 platform (the legacy `tool_type` still attributes the row) — critical because a pre-#2953 agent drops the unknown `caller_name` and defaults an absent `tool_type` to `"claude_code"`, misattributing every cursor row. `tool_type` will be dropped once the platform floor includes #2953. This matches the transition pattern across the claude/codex/openclaw siblings, and the aligned envelope-surface e2e + manual runbook now dual-send too. The host-CLI shim (`tests/host-cli-shim/run.sh`, CI-gated) now asserts the on-the-wire `audit_tool_call` payload carries both keys, so a silent revert fails CI rather than passing on request-count alone.

## [1.6.0] - 2026-07-17 — per-user authorization token (X-User-Token) on every governed request

### Added

- **The plugin now sends the admin-minted per-user token as `X-User-Token` on every governed request** (Cursor port of the Claude Code plugin's 1.10.0 capability; epic per-user identity + role on the fleet plane). The platform's fleet plane authenticates the *tenant* with the shared Basic credential; the per-user token additionally yields a **validated, non-forgeable `{identity, role}`** for the developer behind the session, which per-user read scoping and audit attribution key on. Covered send surfaces — all four header-assembly paths:
  - `mcp.json` static `headers` (the MCP connection Cursor opens; env-expanded `${AXONFLOW_USER_TOKEN}`),
  - `scripts/mcp-auth-headers.sh` (the readable reference impl, kept in sync),
  - `scripts/pre-tool-check.sh` (`check_policy` + the blocked-audit `audit_tool_call` POST + the shell-write `check_output` scan),
  - `scripts/post-tool-audit.sh` (`audit_tool_call` + `check_output`).
- **Resolution order** (new `scripts/user-token.sh`, mirrors the license-token discipline): `AXONFLOW_USER_TOKEN` env var (managed settings / MDM env block — wins) → `~/.config/axonflow/user-token.json` (`{"token": "<minted token>"}`). The file is **0600-guarded**: non-0600 permissions are rejected with a stderr warning, never loaded silently. Tokens are minted by an org admin via the platform admin user-tokens API.
- **Strictly additive and conditional**: when no token is configured, the header is omitted entirely on the hook surfaces (never empty) and every request is byte-identical to a 1.5.x plugin — the platform keeps its existing least-privilege attribution path.
- **Cursor-specific MCP-plane limitation (documented in README):** the MCP connection uses Cursor's *static* env expansion — no headersHelper — so that plane reads `AXONFLOW_USER_TOKEN` from the environment only (no 0600-file fallback, no local wire-safety check). Unset expands to an empty header value, which the platform treats as absent; a malformed env value is sent raw and the platform fails closed with 401 until it is fixed or removed.
- **Wire-safety guard, never logged**: on the hook surfaces, a candidate token containing whitespace, control bytes, quotes, or backslashes is dropped locally with a diagnostic that never prints the value — the platform fails closed on a presented-but-invalid token, so sending a mangled credential would turn every governed call into an auth denial. For the same reason, the hooks' `-32001` fail-closed block message now names a configured per-user token as a likely cause (expired / revoked / wrong org) instead of only pointing at `AXONFLOW_AUTH`.
- Tests: `tests/test-user-token.sh` (resolver unit + reference-impl wire shape), `tests/test-user-token-header-wire.sh` (drives the ACTUAL hooks against a header-capturing agent, asserting present-when-configured / absent-when-not on all five governed curls), `tests/test-mcp-json-alignment.sh` (NEW CI gate: `mcp.json`'s `X-Axonflow-Client` version must equal `plugin.json`'s + the `X-User-Token` template must exist), `runtime-e2e/user-token/` (live-stack, no mocks), and an X-User-Token leg in `runtime-e2e/mcp-enterprise-auth/`.

### Fixed

- **`mcp.json` reported a stale client version on the wire.** The static `X-Axonflow-Client` header was hardcoded at `cursor-plugin/1.3.0` while the plugin was at 1.5.3 — every MCP-connection request misreported the plugin version to the platform's per-client version telemetry. Now `cursor-plugin/1.6.0`, and the new `tests/test-mcp-json-alignment.sh` CI gate keeps it locked to `plugin.json` so the drift cannot recur. (Same class as the Claude Code plugin's on-wire version fix.)

## [1.5.3] - 2026-06-08 — Authenticate the MCP server connection on self-hosted / Enterprise agents

### Fixed

- **MCP server connection now authenticates to self-hosted / Enterprise
  (in-VPC) agents.** `mcp.json` set `X-Axonflow-Client` and `X-License-Token`
  static headers but **no `Authorization` header**, so against an agent that
  requires HTTP Basic auth the MCP connection arrived unauthenticated → the
  agent 401'd → Cursor fell into OAuth discovery and died on the agent's
  plaintext `404 page not found`, and governed tool calls were blocked. Added
  `"Authorization": "Basic ${AXONFLOW_AUTH}"` to the static headers (Cursor
  expands `${AXONFLOW_AUTH}` from the launching environment, same as the
  existing `${AXONFLOW_ENDPOINT}` / `${AXONFLOW_LICENSE_TOKEN}`). For an
  Enterprise/in-VPC agent set `AXONFLOW_AUTH=base64(org_id:license_key)` (bare
  base64 — the header adds the `Basic ` prefix). Verified at the wire level:
  the resulting header set returns HTTP 200 + `initialize` from a live
  in-vpc-enterprise agent. (Distinct from Cursor's lack of a dynamic header
  helper for per-session token refresh; `X-License-Token` is still forwarded
  statically via env expansion.)

## [1.5.2] - 2026-05-22 — 401 throttle follow-up: separate stamp file + JSON-RPC auth-error fail-closed carve-out + `org_id` in telemetry heartbeat

### Added

- **`org_id` field in the telemetry heartbeat body.** Brings the Cursor
  plugin's telemetry up to parity with the platform — every heartbeat
  now identifies which deployment-organization emitted it. Three
  sources in precedence order:
  1. The `ORG_ID` env var when set.
  2. The `tenant_id` from `~/.config/axonflow/try-registration.json`
     (the `cs_<uuid>` Community SaaS tenant identifier).
  3. The `local-dev-org` sentinel when neither is configured.

  Always emitted on the wire; older receivers ignore the field cleanly
  for backward compat. Honors `AXONFLOW_TELEMETRY=off` like every other
  heartbeat field. See
  [getaxonflow.com/privacy/](https://getaxonflow.com/privacy/) for the
  customer-facing commitment that covers this field.

### Fixed

- **The HTTP 401 stderr nudge is no longer silently suppressed by an
  earlier tier-limit envelope.** v1.5.1's auth-failure handler reused
  the upgrade-prompt's shared per-UTC-day stamp file
  (`~/.cache/axonflow/upgrade-prompt-last-shown`). If a 429 daily-quota
  envelope or 403 active-policies envelope fired earlier the same day,
  the 401 path's user-visible "credential failed → refresh at
  https://getaxonflow.com/dashboard" message was suppressed even
  though `throttle-until` was correctly written. Net effect: a user
  with a broken `AXONFLOW_AUTH` would see their tool calls quietly
  fall open with no diagnostic for up to 24h. Fix introduces a
  separate `~/.cache/axonflow/auth-failure-prompt-last-shown` stamp
  file used exclusively by the 401 path, so the two prompts are
  independent operator concerns and do not cross-suppress.

- **`-32001` (Authentication failed) fail-closed contract restored for
  HTTP 401 responses.** v1.5.1's auth-failure throttle fired
  unconditionally on HTTP 401 (before the JSON-RPC error-code parser).
  When the agent returned 401 with a JSON-RPC body of
  `{"error": {"code": -32001, "message": "..."}}` — its "your
  credential maps to no tenant" signal — the throttle short-circuited
  with `exit 0` (fail-open), regressing the previously documented
  `-32001` fail-closed semantics. The user's tool would proceed
  despite the agent explicitly saying "block." Fix: `pre-tool-check.sh`
  inspects the response body before invoking the auth-failure handler,
  and when HTTP 401 carries `error.code == -32001`, the JSON-RPC
  parser takes over (`exit 2`, fail-closed). Plain 401s (no JSON-RPC
  `-32001` body) still hit the throttle and the v1.5.1 storm-prevention
  fix holds. `post-tool-audit.sh` does not need the carve-out — the
  audit hook has no fail-closed path; failing-closed on a
  post-execution audit makes no sense.

### Changed

- **`scripts/telemetry-ping.sh` header comment** softened from "Anonymous
  telemetry heartbeat" to "Telemetry heartbeat" alongside the `org_id`
  addition — the operator-supplied `ORG_ID` is not anonymized.

## [1.5.1] - 2026-05-20 — Throttle on HTTP 401 to prevent auth-storm

### Fixed

- **HTTP 401 from the AxonFlow agent now stamps a 5-minute throttle.**
  When `AXONFLOW_AUTH` is invalid or expired, every PreToolUse and
  PostToolUse hook used to fire a 401, the envelope handler returned
  non-zero (it only fires on 429/403), and the script fell through.
  The next tool call immediately re-fired another 401 — a tight retry
  loop. One customer observed 716 retries against the audit endpoint
  from a single source IP in 24h. Now, on 401 the plugin stamps
  `~/.cache/axonflow/throttle-until` with a 5-minute cooldown and
  `auth_failure` limit_type, so subsequent hook fires short-circuit
  locally. The user sees a one-time-per-UTC-day nudge on stderr
  pointing at https://getaxonflow.com/dashboard. After 5 minutes the
  throttle clears automatically and the next hook retries — so a
  refreshed credential is picked up without further action. Wired into
  both pre- and post-tool hooks. Fail-open semantics preserved: the
  user's tool call is not blocked while the throttle is active.

## [1.5.0] - 2026-05-19 — Terminology: `tenant_id` → `client_id` in user-facing output

### Changed

- **`scripts/status.sh` output: `tenant_id:` label is now `client_id:`.**
  Same value, new user-facing term. Aligns Cursor plugin output with
  the rest of AxonFlow's v9 terminology (the `org_id` ↔ `client_id`
  ↔ deployment-license-identity three-identifier model). For this
  release, the output carries a parenthetical bridge note
  (`(formerly tenant_id)`) so existing users connect the old and new
  terms without surprise. The bridge note will be removed in v1.6.0.

  **Cosmetic only — no config change is required.** The on-disk
  registration file at `~/.config/axonflow/try-registration.json`
  continues to use the `tenant_id` JSON key (file-format compat with
  installed base); only the human-readable status output reads
  `client_id`. Wire-level `X-Axonflow-Client` header is unchanged. The
  agent-side MCP tool `axonflow_get_tenant_id` keeps its name
  (callable both as muscle-memory "what's my tenant ID?" and the new
  "what's my client ID?" — both return the same identifier).

  **Action required for users who scripted around the old output:** if
  your tooling greps for `tenant_id:` in `scripts/status.sh` stdout,
  update to grep for `client_id:` (or use the underlying
  `~/.config/axonflow/try-registration.json` file which still carries
  the legacy key).

- **README install-flow examples** updated to use `client_id`
  terminology consistently. The "Activate Pro tier" walkthrough notes
  that Stripe Checkout's custom field is still labeled "AxonFlow
  tenant ID" until that form is updated separately.

## [1.4.0] - 2026-05-09 — Decision History API + policy_version recorded on every decision + telemetry simplification

### Added

- **`list-recent-decisions` skill** — surfaces the caller's recent governance decisions via the new `list_recent_decisions` MCP tool from Composer/Agent mode. Tier-throttled per the platform's Free/Pro window+limit; Free callers hitting the cap see the upgrade envelope rendered to the host.

### Telemetry

- **`AXONFLOW_TELEMETRY=off` is the sole opt-out** for the plugin heartbeat — same single-lever model as the SDKs.
- **Heartbeat payload v1 schema additions**: `telemetry_type: "plugin"`, `endpoint_type` (`localhost | private_network | remote | unknown`), `deployment_mode` (`self_hosted | community_saas | unknown`). Set `AXONFLOW_TRY=1` if your stack proxies a custom hostname into try.getaxonflow.com so heartbeats classify as `community_saas` correctly.

## [1.3.0] - 2026-05-07 — V1 Plugin Pro upgrade-prompt envelope + 5 new MCP tools surfaced

Companion plugin release to AxonFlow agent v7.7.0. Surfaces the V1
Plugin Pro structured upgrade envelope to the operator on Community
SaaS rate-limit hits and documents 5 new agent-callable MCP tools.

### Added

- **V1 Plugin Pro upgrade-prompt envelope handling** in both PreToolUse and
 PostToolUse hooks. When the agent returns a 429 (daily-quota) or 403
 (graduated / Pro-only) with the structured envelope shape, the plugin:
 - Parses `upgrade.wording` + `upgrade.buy_url` and prints a single-line
 nudge to stderr (e.g. `[AxonFlow] Daily limit reached on Free tier
 (200 events). Pro raises this to 2,000/day. Resets at midnight UTC.`).
 Surfaced at most once per UTC day so it doesn't spam every hook.
 - Honours `Retry-After` / `resets_at` by stamping a back-off file at
 `${XDG_CACHE_HOME:-~/.cache}/axonflow/throttle-until`. Subsequent hook
 fires fall open locally without re-hammering the agent until the
 deadline passes. Prevents the silent-retry pattern (581 retries in
 18h pre-envelope) that motivated this work.
- **References to the 5 new agent-callable MCP tools** in the README. The
 agent can answer `"what's my tenant ID?"`, `"what would I get on Pro?"`,
 and related questions directly via:
 - `axonflow_get_tenant_id` — Free + Pro, no gate.
 - `axonflow_list_pro_features` — Free + Pro, locked feature list.
 - `axonflow_request_approval` — Free 1/7d rolling, Pro unlimited.
 - `axonflow_create_tenant_policy` — Free 2 active max, Pro unlimited.
 - `axonflow_get_cost_estimate` — Pro-only, hidden from Free `tools/list`.

 Auto-discovered via the existing MCP HTTP transport — no client-side
 registration needed.

### Changed

- **README "Pro tier license token" section** corrected to the locked V1
 numbers: 2,000 events/day (was 1,000), unlimited custom policies,
 unlimited HITL approvals, and the LLM cost pre-flight feature added.
- **README MCP-tools section** renumbered from "10 MCP tools" to "15 MCP
 tools" to include the new V1 Pro tier-identity / tier-capability tools.
- **`axonflow-status` skill — prefer the local `scripts/status.sh` over
 the MCP tool** for tenant_id / tier queries. The local script reads
 state directly and answers without an agent round-trip. Faster, works
 offline, and works exactly when the user typically asks ("the agent
 isn't reachable, what's my tenant ID for Stripe Checkout?"). The MCP
 tool stays as a documented fallback for the rare cases where
 server-truth matters (revocation, clock skew, server-side overrides).
 Same flip applied to claude / codex sister plugins.

### Internal

- the runtime test bundle — drives a fresh Free-tier
 tenant past the 200/day cap on `try.getaxonflow.com`, asserts the
 plugin's envelope helper prints the locked V1 wording to stderr
 and stamps a throttle deadline.
- `tests/test-upgrade-prompt.sh` — 21 unit assertions across 8
 scenarios for every branch of the envelope handler.
- `tests/test-skill-status-prefers-local.sh` — 4 content assertions
 locking the local-first SKILL.md ordering in; wired into
 `.github/workflows/test.yml`. The cursor-agent CLI is a separate
 runtime from Cursor IDE and does not load IDE plugins, so the
 end-to-end runtime proof for the skill flip lives in the sister
 `axonflow-claude-plugin` test (the wording change is structurally
 identical across plugins).

## [1.2.0] - 2026-05-06 — V1 paid Pro tier wire-up + X-Axonflow-Client header

Companion plugin release to platform v7.7.0. Surfaces the V1 SaaS Plugin
Pro tier — `AXONFLOW_LICENSE_TOKEN` paste activates Pro features
immediately, plus the agent-side scope-validation header on every governed
request via `mcp.json`'s `headers` field.

### Added

- **`X-Axonflow-Client: cursor/<version>` header** on every governed
 agent request. Declared via `mcp.json`'s `headers` field with
 `${AXONFLOW_CLIENT_HEADER}` interpolation; `pre-tool-check.sh`
 exports the env var on every hook-invoke. Agents at v7.7.0+ derive
 request scope from this header and reject cross-quadrant token misuse
 (e.g. a SaaS Plugin Pro token paired with an SDK request) at the
 validator boundary. Older agents (pre-v7.7.0) ignore the header and
 continue to work unchanged.

- **`scripts/status.sh` tier line now surfaces Pro license expiry date.**
 The status output's `tier` line parses the JWT `exp` claim from the
 configured Pro license token and renders one of three shapes: `Pro
 (expires YYYY-MM-DD, N days remaining)` when active, `Free (Pro
 expired YYYY-MM-DD — visit https://getaxonflow.com/pricing/ to renew)`
 when the token is on disk but its `exp` has passed (plugin will not
 forward an expired token), or `Free (no Pro license configured)`
 when no token is loaded. Lets users see their renewal date without
 hitting the agent and catches the lapsed-token state before their
 next governed call. Display only — JWT signature validation remains
 the platform's job.
- **Status surface (`scripts/status.sh` + `/axonflow-status` skill).** Prints
 the `tenant_id` (which Pro buyers paste into the custom field at Stripe
 Checkout), the active tier (`Free` or `Pro`), the agent endpoint, the
 config / token file paths, and the upgrade URL. The license token is
 redacted to last-4 chars (`AXON-...XXXX`) so the output is safe to
 screen-share or paste into a support ticket. Resolution mirrors
 `pre-tool-check.sh`: env first, then `~/.config/axonflow/license-token`
 (mode `0600` only — looser permissions are reported but not consumed).
 Surfaces a recovery hint when `try-registration.json` is missing.
- **Pro tier license token wiring (`AXONFLOW_LICENSE_TOKEN`).** Buyers who
 completed Stripe Checkout for the Pro tier receive an `AXON-`-prefixed
 license token by email; the plugin now forwards it as the `X-License-Token`
 header on every governed agent call, so the request joins the Pro tier
 rather than the free tier. Resolution order: env var first, then
 `~/.config/axonflow/license-token` (mode `0600` only — files with looser
 permissions are refused with a stderr warning). When a token is loaded,
 the mode-clarity canary appends a `Pro tier active` suffix so the active
 tier is visible at a glance.
- **Email-recovery helper (`scripts/recover-credentials.sh` +
 `/recover-credentials` skill).** Drives the full
 `/api/v1/recover` → magic-link → `/api/v1/recover/verify` flow against
 a live agent, then writes the new credentials to
 `~/.config/axonflow/try-registration.json` with mode `0600`. Accepts
 either the bare hex token or the full magic-link URL from the email,
 and the community-saas bootstrap picks up the new credentials on the
 next governed tool call. The `/recover-credentials` skill instructs the
 agent to invoke the script via the Shell tool when the user reports
 lost free-tier credentials.

### Fixed

- **Upgrade-pointer URL aligned with the canonical pricing page.** `AXONFLOW_UPGRADE_URL` default (the URL surfaced by `scripts/status.sh` and the `axonflow-status` skill to free-tier users, plus embedded in the `tier Free (Pro expired ... — visit ... to renew)` line) is now `https://getaxonflow.com/pricing/`. The previous default `https://getaxonflow.com/pro` returned 404 — that page was referenced in PRDs but never built. The pricing page already resolves and carries the Plugin Pro $9.99 tier card with the Stripe buy button, so plugin status output now points free-tier users at a working URL. Override via `AXONFLOW_UPGRADE_URL` env var if needed. Same fix landed in companion plugin releases (openclaw-plugin v2.2.0, claude-plugin v1.2.0, codex-plugin v1.2.0).

## [1.1.0] - 2026-05-04 — 4 read-side governance skills

### Added

- **4 new agent-callable governance skills.** Cursor agents can use the
 AxonFlow read-side governance surface directly in conversation:
 `explain-decision`, `list-overrides`, `create-override`, and
 `revoke-override`. Joins the existing `audit-search` skill for full
 read-side parity.

## [1.0.0] - 2026-04-29 — Production, quality, and security hardening — upgrade encouraged

**Upgrade strongly recommended.** Over the past month we've shipped substantial production, quality, and security hardening across the AxonFlow plugin and platform — upgrade to the latest version for a more secure, reliable, and bug-free experience.

**Security highlights from this release cycle:**
- **Plugin cache and credential-file permission hardening** (this release). `~/.config/axonflow/` and `~/.cache/axonflow/` are tightened to mode `0700` on every invocation (was: only set on creation, leaving pre-existing world-readable directories unchanged); `try-registration.json` is written with mode `0600`. Pre-existing world-readable credential files are detected and refused on first load. Documented in [`GHSA-qc7h-rq59-m293`](https://github.com/getaxonflow/axonflow-cursor-plugin/security/advisories/GHSA-qc7h-rq59-m293).
- **Cross-platform bootstrap reliability** (this release). macOS Community-SaaS bootstrap was silently no-op'ing because `flock(1)` is Linux-only; now uses a portable `mkdir`-based atomic lock with stale-lock reclamation, so first-install registration runs on macOS too.
- **Telemetry opt-out reliability** (this release). `DO_NOT_TRACK` was unreliable because host CLIs commonly inject `DO_NOT_TRACK=1` into hook subprocesses regardless of user intent; the canonical opt-out is now `AXONFLOW_TELEMETRY=off`, an AxonFlow-scoped signal hosts can't unilaterally set.

The full set of platform-side security fixes shipped alongside this release — including multi-tenant isolation in MAP execution, cross-tenant audit-log isolation, and SQLi enforcement on the Community SaaS endpoint — is documented in the consolidated platform advisory [`GHSA-9h64-2846-7x7f`](https://github.com/getaxonflow/axonflow/security/advisories/GHSA-9h64-2846-7x7f).

**Reliability and bug-fix highlights:**
- **7-day delivered-heartbeat with stamp-on-success** (this release). Telemetry stamp advances only after the POST returns 2xx, so a transient network failure no longer silences telemetry until the next 7-day window. Concurrent invocations are de-duplicated by an in-flight gate.
- **Mode-clarity canary log line** on every hook init (this release). Stderr emits `[AxonFlow] Connected to AxonFlow at <URL> (mode=...)` and a PR-blocking CI gate asserts the canary matches the actual outbound destination, guarding against silent endpoint drift.
- **PR-blocking install-to-use smoke against the live community stack** (this release). Catches plugin-side regressions against `try.getaxonflow.com` before they reach a user's terminal.

### BREAKING

- **`DO_NOT_TRACK` is no longer honored as an AxonFlow telemetry opt-out.** Use `AXONFLOW_TELEMETRY=off` instead. Host tools and CLIs commonly inject `DO_NOT_TRACK=1` regardless of user intent, which makes it unreliable as a signal.

### Added

- **First-run Community-SaaS bootstrap** — plugin connects to AxonFlow Community SaaS at `https://try.getaxonflow.com` when neither `AXONFLOW_ENDPOINT` nor `AXONFLOW_AUTH` is set. Registers via `/api/v1/register` on first run and persists `{tenant_id, secret, expires_at, endpoint}` to `~/.config/axonflow/try-registration.json` (mode 0600 inside a 0700 directory). Refuses to load a registration file with non-0600 permissions. HTTP 429 → 1-hour backoff. Existing self-hosted installs (`AXONFLOW_ENDPOINT` or `AXONFLOW_AUTH` set) are honoured untouched.
- **Mode-clarity canary** on every hook init: `[AxonFlow] Connected to AxonFlow at <URL> (mode=community-saas|self-hosted)` on stderr. A CI gate parses this canary and asserts it matches the actual outbound destination.
- **One-time setup disclosure** on first Community-SaaS connection. Stamped at `~/.cache/axonflow/cursor-plugin-disclosure-shown` so it fires exactly once per install.
- **Plugin/platform version compatibility check** (`scripts/version-check.sh`). Queries the agent's `/health` endpoint and warns if the plugin runtime is below the platform's expected floor. Skippable via `AXONFLOW_PLUGIN_VERSION_CHECK=off`.

### Changed

- **Telemetry switched to a 7-day delivered-heartbeat.** At most one anonymous ping per environment every 7 days, with the stamp advanced only after the POST returns 2xx — a transient network failure doesn't silence telemetry until the next window. Concurrent invocations are de-duplicated by an in-flight gate.

### Fixed

- The `DO_NOT_TRACK=1 is deprecated.` warning is no longer emitted on every hook invocation when `DO_NOT_TRACK=1` is set.
- Telemetry heartbeat now correctly classifies Community-SaaS sessions (was tagged `production` because the bootstrap-injected `AXONFLOW_AUTH` shadowed the resolver, sending `/health` probes to localhost and `platform_version=null` with the wrong `deployment_mode`).
- Bootstrap and heartbeat now run on macOS — `flock(1)` isn't on stock macOS, so the in-flight lock falls back to a `mkdir`-based atomic lock with stale-lock reclamation when `flock` is unavailable.

### Security

- `~/.config/axonflow/` and `~/.cache/axonflow/` permissions tightened to `0700` on every invocation (was: only set on creation via `mkdir -m 0700`, which left existing 0755 dirs unchanged).

## [0.5.2] - 2026-04-22

### Deprecated

- `DO_NOT_TRACK=1` as an AxonFlow telemetry opt-out — scheduled for removal after 2026-05-05 in the next major release. Use `AXONFLOW_TELEMETRY=off` instead. The plugin's `telemetry-ping.sh` emits a one-time stderr warning when `DO_NOT_TRACK=1` is the active control and `AXONFLOW_TELEMETRY=off` is not also set.

## [0.5.1] - 2026-04-19

### Added

- **Smoke E2E scenario** at the e2e test suite — runs
 `pre-tool-check.sh` against a reachable AxonFlow stack and asserts the
 hook exits 2 with `AxonFlow policy violation` + Plugin Batch 1
 richer-context markers on stderr. Exits 0 (`SKIP:`) when no stack is
 reachable.
- **`.github/workflows/smoke-e2e.yml`** — `workflow_dispatch` triggered job running the smoke scenario.
 Requires an operator-supplied endpoint (GitHub-hosted runners have no
 local stack), so not wired to PR events — PR smoke gating needs a
 self-hosted runner with a live stack.

Install-and-use matrix is exercised in the platform integration tests.

## [0.5.0] - 2026-04-18

### Added

- **Richer block reason surfaced to Cursor on policy blocks.** When the
 AxonFlow platform is v7.1.0+, the stderr message accompanying the
 `exit 2` block now includes `[decision: <id>, risk: <level>, active
 override: <ov>]` or a pointer to the `explain_decision` MCP tool so
 the user knows how to unblock themselves. Older platforms see the
 prior v0.4.0 message — fields are omitted when not returned.
- **Access to platform MCP tools** `explain_decision`, `create_override`,
 `delete_override`, `list_overrides` — available via the agent's MCP
 server when connected to a v7.1.0+ platform. Cursor's MCP client can
 invoke them directly.

### Compatibility

Companion to platform v7.1.0 and SDKs v5.4.0 / v6.4.0. Back-compatible.

## [0.4.0] - 2026-04-16

### Added

- **Anonymous telemetry ping** on first hook invocation. Sends plugin version, OS, architecture, bash version, and AxonFlow platform version to `checkpoint.getaxonflow.com`. No PII, no tool arguments, no policy data. Fires once per install (stamp file guard at `$HOME/.cache/axonflow/cursor-plugin-telemetry-sent`). Opt out with `DO_NOT_TRACK=1` or `AXONFLOW_TELEMETRY=off`.
- **3 new governance skills:** `pii-scan`, `governance-status`, `policy-list` — brings Cursor to parity with Codex plugin's 6-skill advisory governance model.

### Fixed

- **UTF-8 safe content truncation.** Write and Edit content extraction now uses character-level `cut -c1-2000` instead of byte-level `head -c 2000`. Prevents splitting multi-byte UTF-8 sequences (emoji, accented characters) at the truncation boundary.
- **Consistent curl error reporting.** `post-tool-audit.sh` now uses `-sS` (silent + show errors) matching `pre-tool-check.sh`.
- **Removed unused `PII_ALLOWED` variable** from shell write PII scanning block — the `REDACTED` check is sufficient.
- **Improved shell write content extraction regex.** Better handling of single-quoted strings and heredoc markers. Added documentation of known limitations.

### Changed

- **Hook timeout increased from 10s to 15s** across all 4 hook types (preToolUse, postToolUse, beforeShellExecution, afterFileEdit). Provides sufficient buffer above the 8s default curl timeout.

### Security

- Updated SECURITY.md timestamp to April 2026.

## [0.3.1] - 2026-04-10

### Added

- **Decision-matrix regression tests** for the v0.3.0 hook fail-open/fail-closed behavior. The v0.3.0 release only added a single stderr-string assertion update; the new branches (JSON-RPC -32601 method-not-found, -32602 invalid-params, -32603 internal, -32700 parse, and unknown error codes) were completely untested. This release adds mock-server cases for every branch so the decision matrix is now covered end-to-end.

## [0.3.0] - 2026-04-08

### Changed

- **Hook fail-open/fail-closed hardening.** `scripts/pre-tool-check.sh` now distinguishes curl exit code (network failure) from HTTP success with an error body. Fail-closed (exit 2, block tool) only on operator-fixable JSON-RPC errors: auth failures (-32001), method-not-found (-32601), and invalid-params (-32602). Fail-open (exit 0, allow) on everything else: curl timeouts/DNS failures/connection refused, empty response, server-internal errors (-32603), parse errors (-32700), and unknown error codes. Prevents transient governance infrastructure issues from blocking legitimate dev workflows while still catching broken configurations.

### Security

- Pinned all GitHub Actions to immutable commit SHAs to prevent supply chain attacks.
- Added Dependabot configuration for weekly GitHub Actions updates.

## [0.2.0] - 2026-04-06

Initial public release.

### Added

- `preToolUse` hook: evaluates tool inputs against AxonFlow policies before execution. Blocks dangerous commands, reverse shells, SSRF, credential access, path traversal via exit code 2.
- `postToolUse` hook: records tool execution in AxonFlow audit trail and scans output for PII/secrets.
- `beforeShellExecution` hook: additional shell command enforcement layer.
- `afterFileEdit` hook: audit trail for file modifications.
- PII detection in file writes via `check_output` scan on shell redirect commands. Configurable via `PII_ACTION` env var: `block`, `redact` (default — denies and instructs agent to rewrite with redacted content), `warn`, `log`.
- MCP server integration with 6 governance tools: `check_policy`, `check_output`, `audit_tool_call`, `list_policies`, `get_policy_stats`, `search_audit_events`.
- 3 governance skills: `check-governance`, `audit-search`, `policy-stats`.
- `.mdc` governance rules for always-on policy context.
- Audit logging for blocked attempts.
- Fail-open on network failure, fail-closed on auth/config errors.
- Governed tools: `Shell`, `Write`, `Edit`, `Read`, `Task`, `NotebookEdit`, and MCP tools (`mcp__*`).
- `AXONFLOW_TIMEOUT_SECONDS` environment variable to tune Cursor hook HTTP timeouts for remote or high-latency AxonFlow deployments.
- Plugin logo for marketplace and directory listings.
- `SECURITY.md` with plugin-specific vulnerability reporting guidance.
- Regression tests with mock MCP server (`tests/test-hooks.sh`, 20 tests).
- CI workflow: shellcheck, syntax check, regression tests, plugin structure validation.
- E2E testing playbook with 17 verified tests.

### Configuration

- `AXONFLOW_ENDPOINT` — AxonFlow Agent URL (default: `http://localhost:8080`).
- `AXONFLOW_AUTH` — Base64-encoded `clientId:clientSecret` for Basic auth.
- `AXONFLOW_TIMEOUT_SECONDS` — optional override for hook HTTP timeouts.
- `PII_ACTION` — PII enforcement mode: `block`, `redact` (default), `warn`, `log`.
- Plugin installed at `~/.cursor/plugins/local/axonflow-cursor-plugin` (copy, not symlink).
- `hooks.json` requires `"version": 1` for Cursor compatibility.
