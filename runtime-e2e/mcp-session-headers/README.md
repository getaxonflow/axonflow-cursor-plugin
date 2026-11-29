# MCP-session header injection (cursor#47)

Verifies that Cursor's MCP-session traffic to the AxonFlow agent carries
`X-Axonflow-Client: cursor-plugin/<version>`. (Plugin Pro is retired; the
`X-License-Token` header the plugin once declared here is gone.)

## What this asserts

Cursor reads the project's `.cursor/mcp.json` and, on first activation
of the MCP server, sends an HTTP request to the URL with the configured
`headers`. The plugin's shipped `mcp.json` declares the client header so
Cursor injects it on every MCP-session request, and the agent can
attribute MCP-session traffic to the plugin and its version.

## Prereqs

- Local AxonFlow agent running on `localhost:8080` (e.g. `docker compose
  -f docker-compose.yml -f docker-compose.community-saas.yml up -d` from
  `axonflow-enterprise/`).
- Logging proxy running on `localhost:8181` that forwards to the agent
  and logs `X-Axonflow-Client` per request to `/tmp/axonflow-e2e/proxy.log`.
- `cursor` CLI on PATH or `/Applications/Cursor.app` installed.

## How to run

```bash
export AXONFLOW_ENDPOINT=http://localhost:8181
./test.sh
```

## Expected output

```
PASS: <N> proxy hit(s) carrying X-Axonflow-Client=cursor-plugin/* — Cursor honored the headers field
```

## Why this can't run mocked

Per CLAUDE.md HARD RULE #0: a runtime test for a Cursor MCP-session
behavior MUST exercise the actual Cursor binary's MCP-config parser
+ HTTP client. Mocking Cursor's behavior with our own JSON-loader
proves nothing — the whole point of the test is "does Cursor actually
honor `headers` in `mcp.json`?".
