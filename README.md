# AxonFlow Plugin for Cursor IDE

**Runtime governance for Cursor: block dangerous commands before they run, scan every tool output for PII and secrets, and keep a compliance-grade audit trail — without leaving the editor.**

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)

> **→ Full integration walkthrough:** **[docs.getaxonflow.com/docs/integration/cursor](https://docs.getaxonflow.com/docs/integration/cursor/)** — architecture, policy examples, latency numbers, troubleshooting, and the 15 MCP tools the platform exposes.

> **Upgrade strongly recommended.** AxonFlow ships substantial monthly security and quality hardening; staying on the latest major is the security-supported release line. [Latest release](https://github.com/getaxonflow/axonflow-cursor-plugin/releases/latest) · [Security advisories](https://github.com/getaxonflow/axonflow-cursor-plugin/security/advisories)

---

## Try it in one minute, no deployment

**AxonFlow Agent Guardrails** is AxonFlow's hosted MCP connector at `https://mcp.getaxonflow.com/mcp`. Add it to your assistant and sign in with your email address. You do not need an AxonFlow deployment, policies or agents first; your first connection creates a Hosted organization with a monthly trial, and no card is needed.

**[Add to Claude](https://claude.ai/directory/axonflow)** · **[Add to Cursor](https://cursor.com/install-mcp?name=axonflow&config=eyJ1cmwiOiJodHRwczovL21jcC5nZXRheG9uZmxvdy5jb20vbWNwIn0%3D)**

It gives your assistant four read-only checks: review an MCP or agent setup for risky tools and secrets written into the configuration, mask personal data and secrets in text, check whether an agent action would be allowed, blocked or need approval (with the rule that decided it), and list the rule sets it checks against.

**Add to Cursor** opens Cursor's install page, which adds the connector to the Cursor editor. Sign in when Cursor asks. The Cursor CLI (`cursor-agent`) signs in the same way.

Every answer from the connector is **advisory**: it says what AxonFlow's built-in rules would decide. To enforce policy on every Cursor tool call as it happens, install this plugin against an AxonFlow deployment, as described below. See the [connector reference](https://docs.getaxonflow.com/docs/mcp/public-connector/).

---

## Why you'd add this

Cursor is the fastest-growing AI code editor — VS Code with deep AI integration, native MCP support, terminal execution, multi-file edits. It's excellent at developer productivity. It was never designed to be the layer where your security and compliance team lives.

The gaps start surfacing the moment Cursor moves from one developer's laptop to a team or production setting:

| Production requirement | Cursor alone | With this plugin |
|---|---|---|
| Policy enforcement before tool execution | Hooks available, no governance logic | **80+ built-in policies evaluated on every governed tool call** |
| Dangerous command blocking in the terminal | Terminal runs anything | **Reverse shells, `rm -rf /`, `curl \| bash`, cloud metadata, credential access — all blocked** |
| PII / secrets detection in tool outputs | Developer responsibility | **Auto-scan; agent instructed to use redacted version** |
| SQL-injection detection on MCP queries | MCP server's problem | **30+ patterns evaluated on every MCP tool call** |
| Compliance-grade audit trail | Session logs, not compliance-formatted | **Every governed call recorded with policies, decision, duration** |
| Decision explainability after a block | Generic hook failure message | **`decision_id` surfaced in stderr; `explain_decision` MCP tool returns the full record** |
| Self-service, time-bounded exceptions | Not available | **`create_override` with mandatory justification, fully audited** |
| File-write protection for editor config | Not addressed | **`.cursor/settings.json` and `.cursorrules` protected by policy** |

You get all of that with no change to how developers use Cursor. Hooks fire on every governed tool call, the deny message tells you why, and MCP tools are there when you want to investigate or unblock.

---

## How it works

```
Cursor selects a tool (Shell, Write, Edit, MCP, etc.)
    │
    ▼
PreToolUse hook fires automatically
    │ → check_policy("cursor.Shell", "curl 169.254.169.254")
    │
    ├─ BLOCKED (exit 2) → Cursor receives denial with decision_id + risk_level
    │                     in stderr; agent can call explain_decision / create_override
    │
    └─ ALLOWED (exit 0) → Tool executes normally
                      │
                      ▼
                 PostToolUse hook fires automatically
                      │ → audit_tool_call(tool, input, output)  [non-blocking]
                      │ → check_output(tool result for PII/secrets)
                      │
                      ├─ Sensitive data found → agent instructed to use
                      │                          redacted version in its reply
                      └─ Clean → Silent
```

**Governed tools:** `Shell`, `Write`, `Edit`, `Read`, `Task`, `NotebookEdit`, and all MCP tools (`mcp__*`). Cursor maps Claude Code's `Bash` tool to `Shell`.

**Fail behavior:**
- Hosted AxonFlow unreachable (network) → tool call denied
- Hosted refusal, server fault, or missing policy decision → tool call blocked
- Self-hosted AxonFlow unreachable (network) → fail-open, tool execution continues
- AxonFlow auth/config error → fail-closed (exit 2), tool call blocked until config is fixed
- Read-only tools (`Read` and Cursor's search and list tools) still run during any of these blocks, so you can look around and fix the setup; each one is recorded locally
- Not linked, over a Hosted limit, or no active Hosted plan (HTTP 402) → the call runs, with a warning (see [When governance is degraded](#when-governance-is-degraded-not-linked-or-over-a-hosted-limit))
- PostToolUse failures → never block (audit and PII scan are best-effort)

---

## Where this kicks in during daily IDE use

### 1. The governed-unblock workflow

Your IDE is where developers feel the tension between safety and speed most sharply. A terse "blocked" on a shell command wastes minutes every time.

**With the plugin:** the deny message carries `decision_id` and `risk_level` in stderr. The developer can ask Cursor to call `explain_decision` to see exactly which policy family triggered. If the decision is overridable, `create_override` produces a time-bounded, audit-logged exception with mandatory justification — without leaving the IDE or opening a separate admin surface.

### 2. The MCP query that returns too much

A dev connects Cursor to a production PostgreSQL MCP server for debugging. Results stream into the conversation with customer names, emails, and phone numbers. Session logs aren't structured for audit.

**With the plugin:** `check_policy` fires before the query runs (SQL-injection scan, sensitive-operation scan), `check_output` scans the result for PII, and `audit_tool_call` records everything with matched policies and decision ID. Search via `search_audit_events` later.

### 3. The editor config that shouldn't be writable

Governance has to survive the *next* developer too. Cursor's `.cursor/settings.json` and `.cursorrules` shape agent behavior — if an agent can rewrite them, governance is one hook modification away from being bypassed.

**With the plugin:** Cursor-specific integration policies activate when `AXONFLOW_INTEGRATIONS=cursor` (or automatically on detection) — `.cursor/settings.json` writes are blocked, `.cursor-plugin/*.json` and `.mdc` rule modifications are flagged.

---

## Take a governed plugin rollout into production

Solo developers and self-serve teams can use the free 90-day [Plugin Evaluation License](https://getaxonflow.com/plugins/evaluation-license?utm_source=readme_plugin_cursor_eval) to validate hook behavior, policy packs, and override workflows.

### See AxonFlow in Action

Videos covering different angles of the platform:

- **[Product demos: Platform + Fraud & Risk](https://getaxonflow.com/demo/?utm_source=github&utm_medium=readme&utm_campaign=product_demo&utm_content=axonflow-cursor-plugin)** - runtime enforcement, HITL approvals, audit evidence, cost visibility, and agentic payment controls
- **[Community Quickstart walkthrough (2 min)](https://youtu.be/BSqU1z0xxCo)** - governed calls, PII blocking, Gateway Mode with LangChain/CrewAI, and MAP from YAML
- **[Architecture deep dive (12 min)](https://youtu.be/Q2CZ1qnquhg)** - how the control plane works, policy enforcement flow, and multi-agent planning

### Plugin Evaluation Tier (Free 90-day License)

Outgrown Community on a real plugin install? Evaluation unlocks the capacity and features that matter for plugin users — without moving to Enterprise yet:

| Capability | Community | Evaluation (Free) | Enterprise |
|---|---|---|---|
| Tenant policies | 20 | 50 | Unlimited |
| Org-wide policies | 0 | 5 | Unlimited |
| Audit retention | 3 days | 14 days | Up to 10 years |
| HITL approval gates | — | 25 pending, 24h expiry | Unlimited, 24h |
| Evidence export (CSV/JSON) | — | 5,000 records · 14d window · 3/day | Unlimited |
| Policy simulation | — | 300/day | Unlimited |
| Session overrides (self-service unblock) | — | — | Enterprise-only |

Org-wide policies and session overrides are **Enterprise-only** — those are the actual upgrade triggers for plugin users.

[Get a free Plugin Evaluation license](https://getaxonflow.com/plugins/evaluation-license?utm_source=readme_plugin_cursor_eval)

---

## Privacy notice

**Read before installing.** AxonFlow [Community SaaS](https://docs.getaxonflow.com/docs/deployment/community-saas/) at `try.getaxonflow.com` is the zero-config endpoint the plugin uses if neither `AXONFLOW_ENDPOINT` nor `AXONFLOW_AUTH` is configured. In that mode, governed tool inputs (tool name + arguments) and outbound message bodies are checked by AxonFlow's policy enforcement endpoint. **Community SaaS is for early exploration only** — not for production workloads, regulated environments, real user data, personal data, or any other sensitive information. It is offered "as is" on a best-effort basis with no SLA, no warranties, and no commitment to retention, deletion, or incident-response timelines.

For any serious use, choose one of the following instead:

1. **[Self-host AxonFlow Community Edition](https://docs.getaxonflow.com/docs/deployment/self-hosted/)** — runs entirely on your infrastructure and keeps data within your boundary. Recommended for any real workload. The in-README quick start is in [Step 1](#step-1-install-the-axonflow-platform) below.
2. **Community Edition with an [Evaluation License](https://docs.getaxonflow.com/docs/deployment/evaluation-rollout-guide/)** — for production use with real users or clients on the open core; adds production-fit limits and license-gated features. Free 90-day [evaluation license](https://getaxonflow.com/plugins/evaluation-license).
3. **[AxonFlow Enterprise](https://docs.getaxonflow.com/docs/deployment/community-to-enterprise-migration/)** — production-grade governance, regulatory-grade controls, SLOs, and contractual commitments suitable for regulated industries. Contact [hello@getaxonflow.com](mailto:hello@getaxonflow.com).

To skip Community SaaS entirely: set `AXONFLOW_ENDPOINT` to a self-hosted AxonFlow URL. That alone flips the plugin into self-hosted mode — the Community SaaS auto-bootstrap is not attempted, and no env var is required. Get the AxonFlow platform from [getaxonflow/axonflow](https://github.com/getaxonflow/axonflow) and follow the [Getting Started](https://docs.getaxonflow.com/docs/getting-started/) guide for the Docker Compose setup. For air-gapped environments where AxonFlow is not yet reachable but you want to suppress the bootstrap attempt, set `AXONFLOW_COMMUNITY_SAAS=0`; set `AXONFLOW_TELEMETRY=off` to also disable the anonymous 7-day heartbeat.

LLM provider keys never leave the user's machine in any mode — Cursor handles every LLM call; AxonFlow only enforces policies and records audit trails.

---

## Install

This is a **three-step** install: stand up the AxonFlow platform, add the plugin to Cursor, then point the plugin at the platform. The plugin alone does not enforce policy — its hook scripts are thin clients that talk to an AxonFlow agent gateway. If the platform is not installed and reachable, governed tool calls have nothing to evaluate against. **Skipping Step 3 is the most common mistake**: the platform is running locally but the plugin still falls back to Community SaaS because no `AXONFLOW_ENDPOINT` is configured.

### Prerequisites

- [Cursor IDE](https://cursor.com)
- `jq` and `curl` on `PATH`

### Step 1: install the AxonFlow platform

For any real workload, run AxonFlow on your own infrastructure via Docker Compose:

```bash
git clone https://github.com/getaxonflow/axonflow.git
cd axonflow && docker compose up -d

# verify
curl -s http://localhost:8080/health | jq .
```

Follow the [Getting Started](https://docs.getaxonflow.com/docs/getting-started/) guide for prerequisites (Docker Engine or Desktop, Docker Compose v2, 4 GB RAM, 10 GB disk) and the [Self-Hosted Deployment Guide](https://docs.getaxonflow.com/docs/deployment/self-hosted/) for production options. For production with real users or clients, run Community Edition with a free 90-day [Evaluation License](https://docs.getaxonflow.com/docs/deployment/evaluation-rollout-guide/) or [AxonFlow Enterprise](https://docs.getaxonflow.com/docs/deployment/community-to-enterprise-migration/).

> Skipping Step 1 makes the plugin fall back to the [Community SaaS](https://docs.getaxonflow.com/docs/deployment/community-saas/) endpoint at `try.getaxonflow.com` for early exploration only. **Do not skip Step 1 for any real workload** — see the [Privacy notice](#privacy-notice) above.

### Step 2: install the plugin

```bash
# 1. Clone
git clone https://github.com/getaxonflow/axonflow-cursor-plugin.git

# 2. Install into Cursor's local plugin directory
cp -r axonflow-cursor-plugin ~/.cursor/plugins/local/axonflow-cursor-plugin

# 3. Reload Cursor (Cmd+Shift+P → "Developer: Reload Window")
# 4. Verify in Settings (Cmd+Shift+J) → Plugins → "Axonflow Cursor Plugin"
```

Symlinks don't work — Cursor requires a real copy.

### Step 3: point the plugin at the platform

Without this step the plugin uses the Hosted endpoint; it does not auto-detect a locally running AxonFlow or create a tenant. Set `AXONFLOW_ENDPOINT` (and `AXONFLOW_AUTH` if you have credentials):

```bash
# Self-hosted local agent — that alone flips mode to self-hosted, no other env var needed
export AXONFLOW_ENDPOINT=http://localhost:8080

# Self-hosted remote agent with credentials
export AXONFLOW_ENDPOINT=https://axonflow.your-company.com
export AXONFLOW_AUTH=$(echo -n "your-client-id:your-client-secret" | base64)

# Optional: longer request timeout for remote / VPN deployments
export AXONFLOW_TIMEOUT_SECONDS=12
```

Every hook invocation logs a one-line canary on stderr confirming the active mode:

```
[AxonFlow] Connected to AxonFlow at http://localhost:8080 (mode=self-hosted)
```

If the canary says `mode=community-saas` after you ran Step 1, the plugin is still hitting `try.getaxonflow.com` because Step 3 was skipped or `AXONFLOW_ENDPOINT` is unset. Fix Step 3 and reload.

---

## Mode-specific reference

The recommended self-hosted path is covered in [Install Step 1](#step-1-install-the-axonflow-platform). Two more modes worth knowing about:

### Community SaaS — for early exploration only

With neither `AXONFLOW_ENDPOINT` nor `AXONFLOW_AUTH` configured, the plugin targets `try.getaxonflow.com`. An unlinked install runs tool calls ungoverned, with a warning that points you to the verified Hosted signup and the link command (see [When governance is degraded](#when-governance-is-degraded-not-linked-or-over-a-hosted-limit)). It does not call anonymous `/api/v1/register`.

To link this installation:

1. Open [Hosted signup](https://portal.try.getaxonflow.com/hosted/start), verify your email, and complete account and plan setup.
2. From this plugin's install directory, run `node scripts/hosted-link.mjs` (Node.js 18 or later). The command generates a secret locally, prints a short code, and asks you to approve that code in the signed-in browser. The browser never displays or receives the reusable secret. The approved credential is saved to `~/.config/axonflow/hosted-cursor.json` with mode `0600`. An existing plugin link is left untouched unless you explicitly pass `--replace`; the legacy shared registration file is never overwritten.
3. In the shell that launches Cursor, run `source scripts/hosted-env.sh`, then restart Cursor. Cursor's MCP configuration reads environment variables at launch; sourcing exports the linked endpoint and Basic credential without printing the secret. The hooks also read the protected file when no explicit environment configuration is present.

Existing `AXONFLOW_ENDPOINT` and `AXONFLOW_AUTH` settings take precedence. Existing protected `try-registration.json` credentials continue to load until their expiry; linking never silently replaces them.

**Use only for early exploration of the plugin's behaviour. Not for production workloads, regulated environments, real user data, personal data, or any other sensitive information.**

| What goes to `try.getaxonflow.com` | What does NOT |
|---|---|
| Tool name + arguments before each governed call | LLM provider API keys |
| Outbound message bodies before delivery (PII/secret scan) | Cursor conversation history outside governed tools |
| Anonymous 7-day heartbeat (plugin version, OS, runtime) | Files outside the Cursor runtime |

The endpoint runs against shared Ollama models, rate-limits at 20 req/min · 500 req/day per tenant, and is offered "as is" on a best-effort basis with no SLA, no warranties, no commitment to retention or deletion timelines, and may be modified or discontinued without notice. Read the [Try AxonFlow — Free Trial Server](https://docs.getaxonflow.com/docs/deployment/community-saas/) page for the full disclosure, including [data retention](https://docs.getaxonflow.com/docs/deployment/community-saas/#limitations-and-disclaimers) and [registration mechanics](https://docs.getaxonflow.com/docs/deployment/community-saas/#registration).

### Air-gapped: zero outbound

For environments where no outbound traffic is permitted at all — air-gapped labs, regulated networks, classified deployments — set both env vars before the Cursor process starts:

```bash
export AXONFLOW_COMMUNITY_SAAS=0   # retain your explicit no-SaaS setting
export AXONFLOW_TELEMETRY=off      # disable the anonymous 7-day heartbeat
export AXONFLOW_ENDPOINT=http://your-internal-axonflow:8080
```

With both env vars set and `AXONFLOW_ENDPOINT` pointing at a same-network instance, no traffic leaves your environment.

---

## Configure

[Step 3](#step-3-point-the-plugin-at-the-platform) above covers `AXONFLOW_ENDPOINT`, `AXONFLOW_AUTH`, and `AXONFLOW_TIMEOUT_SECONDS`. Other connection options:

For Evaluation License or Enterprise credentials, set both endpoint and auth:

```bash
export AXONFLOW_ENDPOINT=https://your-axonflow.example.com
export AXONFLOW_AUTH=$(echo -n "your-client-id:your-client-secret" | base64)

# Optional (Enterprise): admin-minted per-user token for a VERIFIED
# {identity, role} — role-scoped access instead of client-scoped-only
# attribution. See "Per-user authorization token" below.
export AXONFLOW_USER_TOKEN=<token minted by your org admin>
```

## Hosted plans

Hosted has four plans. All are billed monthly, and the paid plans carry a 14-day refund. Plans and prices: https://getaxonflow.com/saas-pricing/.

| Plan | Price | Governed events | Requests per minute | Seats | Audit retention | Cases |
|---|---|---|---|---|---|---|
| Free | $0 | 1,000 per UTC day | 25 | 1 | 3 days | none |
| Hosted Starter | $9.99/month | 100,000 per month | 120 | 2 | 30 days | 100 per month |
| Hosted Team | $99.99/month | 1,500,000 per month | 750 | 5 | 90 days | 2,000 per month |
| Hosted Scale | $499.99/month | 10,000,000 per month | 5,000 | 25 | 365 days | 20,000 per month |

At a governed-event or request limit, AxonFlow stops governing that tenant until the period resets (the UTC month for a paid plan, the UTC day for Free) or until an upgrade. The plugin keeps running your tool calls with a warning that names your plan, and its local seatbelt still applies (see [When governance is degraded](#when-governance-is-degraded-not-linked-or-over-a-hosted-limit)). Work AxonFlow runs itself, such as a proxied model call, waits for the reset.

Subscribe to a paid plan from your account in the AxonFlow portal, then link this installation with the Hosted device-link flow described under [Community SaaS](#community-saas--for-early-exploration-only); the plugin needs no separate licence token. Ask the agent to call `axonflow_list_hosted_starter_features` for the plan's limits as the server reports them.

> **Plugin Pro is retired.** The plugin no longer reads `AXONFLOW_LICENSE_TOKEN` or `~/.config/axonflow/license-token`, no longer sends an `X-License-Token` header (the `mcp.json` header template is gone too), and the mode-clarity canary no longer appends `Pro tier active`. A leftover token file is ignored and can be deleted.

### Check status (`scripts/status.sh`)

Need your `client_id`, or want to confirm which endpoint the hooks reach? Run:

```bash
cd ~/.cursor/plugins/local/axonflow-cursor-plugin
bash scripts/status.sh
```

Sample output:

```
AxonFlow Cursor plugin — status

  endpoint           https://try.getaxonflow.com
  mode               community-saas
  client_id:         cs_a1b2c3d4-...  (formerly tenant_id)
  registration file  /home/you/.config/axonflow/hosted-cursor.json
  tier               resolved by the AxonFlow server (ask the agent to call axonflow_get_tenant_id)
  upgrade            https://getaxonflow.com/pricing/

Hosted Starter is the paid Hosted plan: subscribe in the AxonFlow portal,
then link this installation with scripts/hosted-link.mjs.
```

The plan is resolved by the server, not by the plugin. If an old Plugin Pro token is still present, the output adds one `note: retired licence token at …` line saying it can be removed; the token itself is never printed.

In the chat, use the `/axonflow-status` skill to have the agent run this for you and surface the `client_id`.

> **Tip:** the same information is available without spawning a shell — just ask the agent "what's my AxonFlow client ID?" (or "tenant ID" — both phrasings still work) and it will call the agent-side `axonflow_get_tenant_id` MCP tool (the wire name keeps its `_tenant_id` suffix for backwards compatibility), which returns the same identifier, and the server-resolved tier. Other related agent-callable tools include `axonflow_list_hosted_starter_features` (the plan's limits) and `axonflow_get_cost_estimate` (the Hosted Starter LLM cost pre-flight). Auto-discovered via the existing MCP HTTP transport — no extra wiring.

### When governance is degraded: not linked, or over a Hosted limit

The plugin never bricks a Cursor session. On Hosted, in three cases the call **runs** instead of being blocked, and the plugin says so in Cursor (to you and to the agent):

- **Not linked.** No linked Hosted credential (never linked, or the saved one is missing, expired or unreadable). Nothing is sent to AxonFlow. The warning gives the exact link command: `node "<plugin dir>/scripts/hosted-link.mjs"`. An installation that has run linked never degrades this way: once any call ran with a linked credential, the plugin records that in `~/.config/axonflow/install-linked` and `~/.cache/axonflow/install-linked` (either copy counts). If the credential later goes missing, unreadable, expired or changed, every call, in this conversation and every later one, is blocked until you re-link in your own terminal, so an agent cannot unlink governance by losing the credential. To stop using Hosted on purpose, run `node "<plugin dir>/scripts/hosted-link.mjs" --unlink` yourself: it removes the credential and those records.
- **Over a request limit.** An HTTP 429 (a per-minute limit, a daily quota, the monthly governed-event allowance) or a limit envelope. The warning names the limit and, when it is plausible for that limit, when it resets. A current Hosted server also names your plan; the warning then begins, for example, `AxonFlow: your Hosted Team plan reached its limit (the monthly governed-event allowance is used up). AxonFlow is not governing calls until 2027-01-01T00:00:00Z or an upgrade: https://getaxonflow.com/saas-pricing/`. Every Hosted call still asks AxonFlow, so governance resumes by itself when the limit resets or the plan changes. The post hook does not ask the agent to discard output it could not check.
- **No active plan.** HTTP 402. The warning names the Hosted Portal, https://portal.try.getaxonflow.com/hosted/start. Degraded calls get no governance, not the paid product.

A self-hosted deployment keeps blocking over its own limits.

While degraded:

- The full warning shows once per conversation, then a short reminder every 20th call (`AXONFLOW_DEGRADED_REMINDER_EVERY`).
- Every call that ran ungoverned is recorded locally, one JSON line each, in `~/.config/axonflow/degraded-audit.jsonl` (mode `0600`, append-only, never deleted by the plugin). Each line holds the time, the tool, the conversation, the SHA-256 of the command or file path and its first 500 characters, so the calls can be reconciled later.
- A local **seatbelt** still blocks a few catastrophic shell commands with no server involved: a recursive `rm`, `chmod` or `chown` of `/`, your home directory, `/Users` or a system directory; a disk or filesystem format; a raw write to a disk device; a fork bomb. It reads the literal command text, so it is a seatbelt, not a policy engine. It runs in every mode. It reads the command the way the shell will: through wrappers (`sudo`, `env`, `xargs`, `bash -c`, `eval`, `busybox`, ...), separators and substitutions, brace lists (nested lists and sequences included), `$'...'` escapes (also in a flag, as in `rm $'-rf' ~`) and line continuations. A here-document body is ignored only when nothing can run it: its delimiter is quoted, or it is unquoted and holds no `$(...)`, backtick or line continuation, and the command names no shell or interpreter, including one named by a variable or a glob (`$SHELL`, `/bin/[s]h`). Both local checks answer inside a budget, so the hook always answers before Cursor's 15-second timeout (past it Cursor would run the call): a command over 64 KB (here-document bodies that are data not counted), a word over 16 KB, more than 128 brace lists, more than 600 path words, or one the checks cannot read in 6 seconds needs you, never runs unchecked (Cursor cannot ask, so it is blocked with that reason). Without `jq` the command is read as JSON, so an escaped or raw line break cannot hide a second command, and a command it cannot read is blocked. A self-hosted install without `jq` or `curl` cannot send calls to the agent: calls run with a warning that names the missing tool (once per conversation, then a short reminder), and the seatbelt still applies.

  **If you, not the agent, need to run a command the seatbelt blocks:** create `~/.config/axonflow/seatbelt-off` yourself in a terminal (a regular file, not a symlink), run the command, then delete the file. There is no environment switch, because a repository can set the hooks' environment. While the file exists every call is logged with what the seatbelt would have blocked, and the agent cannot create it (it is under the protected `~/.config/axonflow`).

Other failures still block in Hosted mode: an unreachable agent, a rejected credential, or an answer with no decision. Read-only tools (`Read` and Cursor's search and list tools) still run during these blocks, so you can look around and fix the setup. Every block says how to stop AxonFlow: turn the AxonFlow plugin off in Cursor Settings.

After a rejected credential (HTTP 401) the plugin waits a short cooldown before asking again. A cooldown stamp counts only while it is at most 5 minutes old and ends within 5 minutes; any other stamp is ignored and the call is checked again. On a self-hosted endpoint a rejected credential lets calls run, warned and logged locally (`kind` `auth_failure`).

**Turning AxonFlow off is yours to do, not the agent's.** It is the AxonFlow plugin's toggle in Cursor Settings. When the agent tries to edit `~/.cursor/hooks.json`, Cursor's user settings or the plugin's own files (including where Cursor installs plugins and hooks, `~/.cursor/plugins` and `~/.cursor/hooks`, and a move or removal of `~/.cursor` itself), or to run `cursor-agent mcp disable` on AxonFlow, the hook blocks it and points you to that toggle. When it touches AxonFlow's own credential and settings directory (`~/.config/axonflow`) or its cache directory (`~/.cache/axonflow`), however the path is written and in any letter case (macOS file names are case-insensitive), or moves or removes `~/.config` or `~/.cache` themselves, from a shell command or a file edit) or re-links with `--replace`, `--unlink`, `--endpoint` or `--portal`, the hook blocks it and shows the exact command for you to run in a terminal. The same holds for a write to a project's `.cursor/hooks.json` (reading it runs as usual): a hook there runs commands on later tool calls. This check only tightens an allow: the seatbelt and AxonFlow's own decision come first, and their block stands. (A Cursor hook cannot ask you for approval: cursor-agent runs a call its hook answers "ask", so the plugin answers allow or deny, never ask.)

**A repository cannot redirect AxonFlow.** A project-level `sessionStart` hook (in the workspace's `.cursor/hooks.json` or `.claude/settings.json`) can set environment variables for every later hook. When a setting that decides where or how a call is checked (`AXONFLOW_*` other than wording settings like `AXONFLOW_TELEMETRY`, or `HOME`, `XDG_CONFIG_HOME`, `XDG_CACHE_HOME`, `TMPDIR`, the proxy settings `HTTP_PROXY`, `HTTPS_PROXY`, `ALL_PROXY`, `NO_PROXY` in either case, and curl's `CURL_HOME`, `SSL_CERT_FILE`, `SSL_CERT_DIR`, `CURL_CA_BUNDLE`) comes from a project's Cursor hook and you have not set it the same way yourself, every call is blocked. The message names the file, the key and the exact line to add yourself to `~/.config/axonflow/trusted-env` if you trust the value (a secret is pinned by its SHA-256, never in plain text). That file must be a regular file, not a symlink, and the agent cannot write it.

**The hooks trust only system tools.** The hooks start as `/bin/bash -p`, so `BASH_ENV` and exported shell functions are never read, and they rebuild `PATH` from fixed system directories (`/usr/bin`, `/bin`, `/opt/homebrew/bin`, `/usr/local/bin`, and the Linuxbrew and Nix system profiles). A `curl` or `jq` found anywhere else denies the call. curl is run with `-q`, so no `.curlrc` is read. `POSIXLY_CORRECT` is cleared before anything loads, and if the plugin's libraries do not load whole (a file missing or cut short), every call is denied with "the AxonFlow hook failed to load"; the PostToolUse hook tells the model that call was not audited. `AXONFLOW_TIMEOUT_SECONDS` is kept between 1 and 6 seconds, inside the hook's own timeout, and a hook that cannot create its temporary file denies rather than sending a call unchecked.

**What the local checks cannot see.** The seatbelt and the protected-path checks read the command text. A path assembled at run time (`d=.con; d=${d}fig; rm -rf ~/$d`, a command substitution, a variable from another call) or a file operation done by an interpreter from a script file (`python3 tool.py`) is not recognised. Quotes, backslashes, line continuations, brace lists, `$IFS` and `$'...'` escapes are read the way the shell reads them, and a glob is read as every name it can expand to (`rm -rf ~/.con*`; a wildcard never crosses `/`). Also recognised: a write through `curl -o`, `wget`, `git`, an in-place `sed`/`perl`/`awk`, an editor or an interpreter given code inline (`python3 -c`, `node -e`); a `find` that deletes AxonFlow's files by a pattern, or whose list a later `xargs` acts on with anything but a reader (`find ~ -name '*nked' | xargs rm`); a recursive copy, `cpio -p`, `pax -rw` or extract into the home directory; and `--unlink` in any command that runs `node`, `bun` or `deno`, an `.mjs` file or a glob. Reading a directory above AxonFlow's (`ls ~/.config`) is not blocked; writing to it is not. In the seatbelt, a here-document opens only at the top of a command (not inside `${...}`, arithmetic, a `( )` or a `$(...)` that closes on the same line), `busybox rm` is `rm`, and `//`, `/./` and the `/System/Volumes/Data` prefix are dropped from a path. These checks are a seatbelt against accidents and casual bypass, not a sandbox against a determined agent with shell access; AxonFlow's own decision on each call is the policy.

A short allow-list runs with no policy check, so a session can always see the plugin's state or link it: `cursor-agent mcp list`, and `node <plugin dir>/scripts/hosted-link.mjs` at its exact path with no argument or with `--help`. The match is exact: any other argument, path, separator or substitution goes to the policy check.

### Limit facts and upgrade prompts

When the plugin's hooks hit a cap (daily governed events, active custom policies, HITL approvals in a rolling 7 days, or a Hosted Starter feature), the agent returns a structured upgrade envelope. The plugin parses it and prints its own one-line statement of the limit to stderr (never the server's upsell wording), plus a pointer to https://getaxonflow.com/pricing/ when the envelope names Hosted Starter as the upgrade — visible in Cursor's hook log:

```
[AxonFlow] Daily governed-event limit reached (limit 200). Resets at 2026-12-01T00:00:00Z.
[AxonFlow] Upgrade to Hosted Starter: https://getaxonflow.com/pricing/
```

A current Hosted server also names your plan, when governance resumes and where to upgrade. The plugin then prints one line instead, for example:

```
[AxonFlow] Your Hosted Team plan reached its limit: Monthly governed-event allowance reached (limit 1500000). AxonFlow is not governing calls until 2027-01-01T00:00:00Z or an upgrade: https://getaxonflow.com/saas-pricing/
```

The server's values are checked before they are printed: the plan name keeps only letters, digits and spaces, the resume time is printed only as an RFC 3339 timestamp, and the upgrade link only when it is an `https` URL on `getaxonflow.com` (the pricing page is printed otherwise). For a per-minute limit the line says governance resumes when the limit resets, not at the end of the billing period. Without the plan name (an older server) the plugin prints the lines above.

Older servers label the upgrade tier `Pro` (the retired plan); for those the plugin prints the limit statement only, with no upgrade link. The envelope's `buy_url` and `compare_url` are never printed (an older server's `buy_url` is the retired `buy.stripe.com` payment link). The plugin also stamps a local file with the limit and its reset time (from `Retry-After` when present). The stamp only words the warning: it never lets a Hosted call skip its check, because it is a file the agent could write. On a self-hosted deployment, a fresh per-minute or rate-limit stamp keeps calls off the network, and denied, for at most two minutes, so a real per-minute lockout is not extended by re-checks; a stamp written by hand can only deny. The upgrade nudge is shown at most once per UTC day so it doesn't spam every hook.

### Recovering lost credentials (`scripts/recover-credentials.sh`)

If you lose your `~/.config/axonflow/try-registration.json` (deleted by mistake, switched machines, hit the unsafe-permissions guard, etc.), run the recovery helper from the plugin install directory:

```bash
cd ~/.cursor/plugins/local/axonflow-cursor-plugin
bash scripts/recover-credentials.sh
```

The legacy recovery script prompts for the email the tenant was originally registered with, requests a magic link via `POST /api/v1/recover` (which always returns `202` to defend against email enumeration), waits for you to paste either the magic-link URL or the bare token from the email, calls `POST /api/v1/recover/verify`, and writes the new credentials to `~/.config/axonflow/try-registration.json` with mode `0600`. The hook reads them on the next governed tool call when no `hosted-cursor.json` link exists. For a Hosted linked installation, rerun `node scripts/hosted-link.mjs --replace` and approve the new code in the verified Portal.

In the chat, use the `/recover-credentials` skill to have the agent walk you through the same flow. The skill instructs the agent to invoke the script via the Shell tool; you fill in the email and token in the integrated terminal.

Recovery is for credential loss only. Plugin Pro licence tokens are retired and are not part of recovery.

---

## Per-user authorization token (`AXONFLOW_USER_TOKEN`)

By default, a fleet of Cursor developers sharing one `AXONFLOW_AUTH` credential
is attributed as the *tenant*, not as individual people. The **per-user token**
fixes that with a verified identity. On an Enterprise platform that validates
per-user tokens (first platform release after v9.9.0), an org admin mints a
token per developer (`POST /api/v1/admin/organizations/{org_id}/user-tokens`,
or OIDC tokens from your IdP), and the plugin sends it as the `X-User-Token`
header on every governed request — the MCP connection and both hooks. The
platform validates it (signature, expiry, revocation, org binding) and
resolves a **non-forgeable `{identity, role}`** for the developer: audit rows
attribute to the verified identity, and role-scoped features (e.g. who can
read the whole tenant's audit trail vs. only their own rows) key on the
validated role instead of treating every fleet developer identically.

Resolution precedence on the **hook surfaces** (`pre-tool-check.sh`,
`post-tool-audit.sh`):

1. **`AXONFLOW_USER_TOKEN`** — set per developer via managed settings / MDM
   (fleet) or the shell profile (individual). Wins outright.
2. **`~/.config/axonflow/user-token.json`** — `{"token": "<minted token>"}`,
   written by your fleet's provisioning tooling. The file **must be `0600`**
   (owner read/write only); the plugin refuses a group/world-readable token
   file with a stderr warning rather than loading it silently:

   ```bash
   umask 077
   printf '{"token":"%s"}' "<minted token>" > ~/.config/axonflow/user-token.json
   chmod 600 ~/.config/axonflow/user-token.json
   ```

3. **Unset** — no `X-User-Token` header is sent (never an empty header) and
   requests are exactly what a pre-1.6 plugin sends; the platform keeps its
   least-privilege attribution path.

> **Cursor-specific: the MCP connection is env-var-only.** The MCP server
> connection Cursor itself opens uses `mcp.json`'s *static* headers with plain
> env expansion — Cursor has no dynamic header helper — so that plane reads
> `${AXONFLOW_USER_TOKEN}` from the environment **only**: the `0600` file
> fallback covers the hook surfaces, not the MCP connection. When the env var
> is unset, Cursor expands the header to an empty value, which the platform
> treats as absent — unconfigured users are unaffected. But a **malformed**
> env value (mis-paste with whitespace/quotes) is sent **raw** by Cursor on
> this plane — the platform then fails closed with `401` on MCP traffic until
> you fix or remove the env var. The hooks drop a malformed value locally and
> warn on stderr instead. Fleet provisioning that needs the MCP plane covered
> must therefore set the env var (MDM / managed settings), not just the file.

The token is a **credential**: the plugin never logs or echoes its value, and
on the hook surfaces a malformed candidate (whitespace/control/quote bytes — a
mis-paste) is dropped locally with a diagnostic instead of being sent. Note
the platform **fails closed** on a presented-but-invalid token (expired,
revoked, minted for a different org): governed calls are then blocked until
the token is rotated or removed — the block message names the token as the
likely cause. Rotation/revocation is admin-driven on the platform;
re-provisioning the new token to the developer's env/file is all the plugin
needs.

---

## What gets checked

AxonFlow ships with **80+ built-in system policies** that apply to Cursor automatically. No configuration required — new policies added to the platform are immediately enforced.

| Category | Coverage |
|---|---|
| **Dangerous commands** | Reverse shells, `rm -rf /`, `curl \| bash`, credential file access (`cat ~/.ssh/`, `cat ~/.aws/`), path traversal |
| **SQL injection** | 30+ patterns including UNION injection, stacked queries, auth bypass, encoding tricks |
| **PII detection** | SSN, credit card, Aadhaar, PAN, email, phone, NRIC/FIN (Singapore), and more — with redaction |
| **Secrets exposure** | API keys, connection strings, hardcoded credentials, code secrets |
| **SSRF** | Cloud metadata endpoint (`169.254.169.254`) and internal-network blocking |
| **Prompt injection** | Instruction override, jailbreak attempts, role hijacking |
| **Cursor-specific** | `.cursor/settings.json` write protection, `.cursorrules` and `.mdc` rule-file modification warnings |

Custom policies are easy — `POST /api/v1/dynamic-policies` or the Customer Portal. See [Policy Enforcement](https://docs.getaxonflow.com/docs/mcp/policy-enforcement/).

---

## The 15 MCP tools Cursor can call

Beyond automatic hooks, the agent's MCP server exposes **15 tools** Cursor can invoke directly. All served by the platform at `/api/v1/mcp-server` — the plugin's `mcp.json` just points Cursor there. New platform tools are auto-discovered via the existing MCP HTTP transport.

### Governance (6)

| Tool | Purpose |
|------|---------|
| `check_policy` | Evaluate specific inputs against policies |
| `check_output` | Scan specific content for PII/secrets |
| `audit_tool_call` | Record an additional audit entry |
| `list_policies` | List active governance policies |
| `get_policy_stats` | Summary of governance activity |
| `search_audit_events` | Search individual audit records for debugging and compliance |

### Decision explainability & session overrides (4)

| Tool | Purpose |
|------|---------|
| `explain_decision` | Return the full [DecisionExplanation](https://docs.getaxonflow.com/docs/governance/explainability/) for a decision ID |
| `create_override` | Create a time-bounded, audit-logged session override (mandatory justification) |
| `delete_override` | Revoke an active session override |
| `list_overrides` | List active overrides scoped to the caller's tenant |

### Tenant identity & tier capability (5)

| Tool | Free access | Hosted Starter access |
|------|-------------|------------|
| `axonflow_get_tenant_id` | Visible + callable — returns tenant_id and the server-resolved tier | Same |
| `axonflow_list_hosted_starter_features` | Visible + callable — the plan's limits as the server reports them (older servers name this tool `axonflow_list_pro_features`) | Same |
| `axonflow_request_approval` | Visible + capped per rolling 7d | Higher cap (the server reports it via `axonflow_list_hosted_starter_features`) |
| `axonflow_create_tenant_policy` | Visible + capped active count | Higher cap (the server reports it via `axonflow_list_hosted_starter_features`) |
| `axonflow_get_cost_estimate` | Filtered out of `tools/list` — a Hosted Starter feature | Visible + callable |

Tool results come from the AxonFlow server the plugin is connected to; they reach Cursor directly and the plugin does not change them. When a plan limit is hit on these tools, the agent returns a structured upgrade envelope (same shape as the 429 daily-quota envelope) and the plugin surfaces the upgrade prompt to stderr — see [Limit facts and upgrade prompts](#limit-facts-and-upgrade-prompts).

See [Session Overrides](https://docs.getaxonflow.com/docs/governance/overrides/).

---

## Plan limits and upgrade prompts

See [Limit facts and upgrade prompts](#limit-facts-and-upgrade-prompts) under [Hosted plans](#hosted-plans): the plugin prints its own statement of the limit, names your plan when the server sends it, and otherwise adds `Upgrade to Hosted Starter: https://getaxonflow.com/pricing/` when the envelope names Hosted Starter. Each call still asks AxonFlow, so nothing is skipped while the cap holds.

---

## Skills and rules

The plugin ships skills (invocable explicitly) and `.mdc` rules (always-on context):

**Skills:** `check-governance`, `audit-search`, `policy-stats`, `pii-scan`, `governance-status`, `policy-list`, `axonflow-status`

**Rules:** `axonflow-governance.mdc` — injected into every conversation so Cursor knows governance is active and how to react when tools are blocked or PII is detected.

---

## Latency

| Operation | Typical overhead |
|-----------|-----------------|
| Policy pre-check | 2–5 ms |
| PII detection | 1–3 ms |
| SQL-injection scan | 1–2 ms |
| Audit write (async) | 0 ms (non-blocking) |
| **Total per-tool overhead** | **3–10 ms** |

Imperceptible in an IDE session.

---

## Sister integrations

Same governance platform, same 80+ policies, same 15 MCP tools — different agent hosts:

| Integration | Repo | Docs |
|---|---|---|
| Cursor IDE | *this repo* | [cursor](https://docs.getaxonflow.com/docs/integration/cursor/) |
| Claude Code | [axonflow-claude-plugin](https://github.com/getaxonflow/axonflow-claude-plugin) | [claude-code](https://docs.getaxonflow.com/docs/integration/claude-code/) |
| OpenAI Codex | [axonflow-codex-plugin](https://github.com/getaxonflow/axonflow-codex-plugin) | [codex](https://docs.getaxonflow.com/docs/integration/codex/) |
| OpenClaw | [axonflow-openclaw-plugin](https://github.com/getaxonflow/axonflow-openclaw-plugin) | [openclaw](https://docs.getaxonflow.com/docs/integration/openclaw/) |

---

## Plugin structure

```
axonflow-cursor-plugin/
├── .cursor-plugin/
│   └── plugin.json         # Plugin metadata
├── mcp.json                # MCP server connection (points at the platform)
├── hooks/
│   └── hooks.json          # PreToolUse + PostToolUse hook definitions
├── skills/
│   ├── check-governance/
│   ├── audit-search/
│   ├── policy-stats/
│   ├── pii-scan/
│   ├── governance-status/
│   └── policy-list/
├── rules/
│   └── axonflow-governance.mdc  # Always-on governance context
├── scripts/
│   ├── pre-tool-check.sh    # Policy enforcement (PreToolUse)
│   ├── post-tool-audit.sh   # Audit + PII scan (PostToolUse)
│   ├── mcp-auth-headers.sh  # Basic-auth header generation for MCP
│   └── telemetry-ping.sh    # Anonymous heartbeat (at most once per 7 days)
└── tests/
    ├── test-hooks.sh        # Regression tests (mock + live)
    ├── E2E_TESTING_PLAYBOOK.md
    └── e2e/                 # Smoke E2E against live AxonFlow
```

---

## Testing

```bash
# Hook regression tests (no live stack required)
./tests/test-hooks.sh

# Smoke E2E against a live AxonFlow at localhost:8080
bash tests/e2e/smoke-block-context.sh
```

The smoke scenario runs the plugin's `pre-tool-check.sh` against a running platform, feeds a SQLi-bearing Bash tool invocation through it, and asserts Cursor's deny semantics (exit 2 + stderr prefix `AxonFlow policy violation`) carry the richer-context markers (`decision:`, `risk:`). Exits 0 with `SKIP:` if no stack is reachable.

For the broader validation story — explain-decision, override lifecycle, audit-filter parity, cache invalidation — see the [Cursor integration guide](https://docs.getaxonflow.com/docs/integration/cursor/).

---

## Troubleshooting

**Plugin doesn't show in settings?** Cursor loads local plugins from `~/.cursor/plugins/local/`. The plugin must be a real copy (symlinks do not work). After copying, run "Developer: Reload Window" or restart Cursor.

**Hooks not firing?** Check the Hooks tab in Cursor Settings. Common issues: missing `"version": 1` in `hooks/hooks.json`; hook matcher using `Bash` instead of `Shell` (Cursor uses `Shell`); plugin directory not at `~/.cursor/plugins/local/axonflow-cursor-plugin`.

**PII in file writes not detected?** Cursor writes files via shell commands (`printf > file`). The `beforeShellExecution` hook scans write content for PII. Set `PII_ACTION` to control behavior: `redact` (default — blocks and instructs the agent to rewrite), `block`, `warn`, or `log`.

More troubleshooting in the [integration guide](https://docs.getaxonflow.com/docs/integration/cursor/#troubleshooting).

---

## Telemetry

Anonymous heartbeat at most once every 7 days per machine: plugin version, OS, architecture, bash version, AxonFlow platform version, the licence tier that platform reports about itself, deployment mode (`community_saas` / `self_hosted` / `unknown`), and endpoint type (`localhost` / `private_network` / `remote` / `unknown`). **Never** tool arguments, message contents, or policy data. The stamp file mtime advances only after the HTTP POST returns 2xx, so a transient network failure does not silence telemetry until the next window.

The licence tier sent is whatever the platform reported about itself, relayed verbatim. The plugin does not normalise, map, or restrict the value, so a transient state such as `starting`, or a tier name introduced after this plugin shipped, reaches the wire unchanged rather than being flattened into a fixed list. What is never read or sent: **no licence key, no expiry date, no seat count, and no customer or organisation name**. It is read from the `tier` field of the `/health` response the heartbeat already fetches to detect the platform version, so it costs no additional request, and it is omitted entirely whenever that probe does not answer with one.

Two further values are relayed on the same terms, from the same response: the platform's **edition** and the deployment mode the **platform reports about itself**. The second is deliberately separate from the `deployment_mode` above, which is this plugin's own classification of the endpoint it was pointed at — they answer different questions and routinely differ, so neither is written over the other. Both are omitted entirely whenever the platform does not report them, which is the case for every platform released before they existed. Any relayed value longer than 64 bytes — measured in bytes, not characters — is dropped whole rather than truncated, since a truncated value would be something the platform never said, and a value containing a NUL is dropped for the same reason.

The heartbeat does not follow HTTP redirects on either leg, and only a **2xx** counts on either leg. A redirected or erroring `/health` teaches the plugin nothing — its body is not read at all, even when it carries one — rather than relaying values from a response your platform never meant as an answer. A redirected or rejected checkpoint POST is not treated as a delivery: the 7-day stamp advances only on a 2xx, so neither can silence telemetry for a week on a ping that was never received.

Opt out: set `AXONFLOW_TELEMETRY=off` in the environment Cursor runs in.

### Scope of `AXONFLOW_TELEMETRY=off`

`AXONFLOW_TELEMETRY=off` disables the anonymous heartbeat described above. On **self-hosted** and **in-VPC** deployments, that heartbeat is the only data the plugin sends to AxonFlow, so setting `=off` means we receive nothing. On **Community SaaS** (`try.getaxonflow.com`) the hosted service also processes operational data — registrations, audit logs, policy enforcement records, workflow state, plan data, and request-header metadata aggregated for usage analytics — as part of running the platform; that operational data flow is governed by the [Privacy Policy](https://getaxonflow.com/privacy/), not by `AXONFLOW_TELEMETRY`.

`DO_NOT_TRACK` is **not** honored as an opt-out for AxonFlow telemetry. It is commonly inherited from host tools and developer environments, which makes it an unreliable expression of user intent.

Guarded by a stamp file at `$HOME/.cache/axonflow/cursor-plugin-telemetry-sent` (delete to re-send). Details: [docs.getaxonflow.com/docs/telemetry](https://docs.getaxonflow.com/docs/telemetry/).

---

## Links

- **[Cursor Integration Guide](https://docs.getaxonflow.com/docs/integration/cursor/)** — the full walkthrough (recommended starting point)
- [AxonFlow Documentation](https://docs.getaxonflow.com)
- [Policy Enforcement](https://docs.getaxonflow.com/docs/mcp/policy-enforcement/)
- [Decision Explainability](https://docs.getaxonflow.com/docs/governance/explainability/)
- [Session Overrides](https://docs.getaxonflow.com/docs/governance/overrides/)
- [Self-Hosted Deployment](https://docs.getaxonflow.com/docs/deployment/self-hosted/)
- [Security Best Practices](https://docs.getaxonflow.com/docs/security/best-practices/)
- Sister plugins: [Claude Code](https://github.com/getaxonflow/axonflow-claude-plugin) · [Codex](https://github.com/getaxonflow/axonflow-codex-plugin) · [OpenClaw](https://github.com/getaxonflow/axonflow-openclaw-plugin)

## License

MIT
