#!/usr/bin/env bash
# The retired Plugin Pro licence token must never reach the wire.
#
# Plugin Pro is retired on the platform side: a request that still carries
# X-License-Token is served exactly as one without it, and the token grants
# nothing. The plugin therefore stops sending it. This test pins that for the
# MCP connection's header sources:
#
#   - mcp.json's static `headers` block (what Cursor actually sends; Cursor
#     expands ${VAR} templates there from the environment), and
#   - scripts/mcp-auth-headers.sh (the reference header helper, also the
#     header source tests/host-cli-shim drives).
#
# Each leg sets AXONFLOW_LICENSE_TOKEN to a well-formed token AND writes a
# well-formed, 0600 ~/.config/axonflow/license-token file, which is the
# configuration that made the old header sources emit the header. The legs
# also assert that Authorization and X-Axonflow-Client are still sent, so a
# source that simply emitted nothing could not pass.
#
# Usage: bash tests/test-no-license-token-header.sh

set -uo pipefail
unset AXONFLOW_CONFIG_DIR AXONFLOW_USER_TOKEN AXONFLOW_PEP_AUDIENCE

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MCP_JSON="$ROOT/mcp.json"
fail=0
pass() { echo "PASS: $1"; }
bad() { echo "FAIL: $1"; fail=1; }

if ! command -v jq >/dev/null 2>&1; then
  echo "SKIP: jq not on PATH"
  exit 0
fi

TOKEN="AXON-retired-plugin-pro-token-0123456789abcdefXYZW"
TMPHOME="$(mktemp -d)"
trap 'rm -rf "$TMPHOME"' EXIT
CFG="$TMPHOME/.config/axonflow"
mkdir -p "$CFG"
chmod 0700 "$CFG"
printf '%s' "$TOKEN" > "$CFG/license-token"
chmod 0600 "$CFG/license-token"

# no_license_header <label> <json>
no_license_header() {
  local label="$1" out="$2"
  if ! printf '%s' "$out" | jq -e 'type == "object"' >/dev/null 2>&1; then
    bad "$label: did not produce a JSON object: $out"
    return
  fi
  if printf '%s' "$out" | jq -e 'keys | map(ascii_downcase) | index("x-license-token") | not' >/dev/null 2>&1; then
    pass "$label: no X-License-Token"
  else
    bad "$label: carries X-License-Token: $out"
  fi
  if printf '%s' "$out" | grep -q "$TOKEN"; then
    bad "$label: the token value appears in the headers: $out"
  fi
  if printf '%s' "$out" | jq -e '."X-Axonflow-Client" | startswith("cursor-plugin/")' >/dev/null 2>&1; then
    pass "$label: X-Axonflow-Client still sent"
  else
    bad "$label: X-Axonflow-Client missing: $out"
  fi
  if printf '%s' "$out" | jq -e '.Authorization == "Basic dGVzdGF1dGg="' >/dev/null 2>&1; then
    pass "$label: Authorization unchanged"
  else
    bad "$label: Authorization wrong: $out"
  fi
}

echo "== retired licence token: MCP header sources =="

# 1) mcp.json declares no X-License-Token header and no template for it.
if jq -e '.mcpServers.axonflow.headers | keys | map(ascii_downcase) | index("x-license-token") | not' "$MCP_JSON" >/dev/null 2>&1; then
  pass "mcp.json static headers declare no X-License-Token"
else
  bad "mcp.json static headers still declare X-License-Token"
fi
if grep -q 'AXONFLOW_LICENSE_TOKEN' "$MCP_JSON"; then
  bad "mcp.json still templates \${AXONFLOW_LICENSE_TOKEN}"
else
  pass "mcp.json does not template \${AXONFLOW_LICENSE_TOKEN}"
fi

# 2) mcp.json headers as Cursor expands them, with the token in the env.
EXPANDED="$(AXONFLOW_AUTH='dGVzdGF1dGg=' AXONFLOW_LICENSE_TOKEN="$TOKEN" python3 -I - "$MCP_JSON" <<'PY'
import json, os, re, sys
headers = json.load(open(sys.argv[1]))["mcpServers"]["axonflow"]["headers"]
expand = lambda v: re.sub(r"\$\{([A-Za-z_][A-Za-z0-9_]*)\}", lambda m: os.environ.get(m.group(1), ""), v)
print(json.dumps({k: expand(v) for k, v in headers.items()}))
PY
)"
no_license_header "mcp.json headers expanded, env+file" "$EXPANDED"

# 3) Reference helper, self-hosted endpoint with explicit auth, env + file.
OUT="$(HOME="$TMPHOME" AXONFLOW_ENDPOINT=http://127.0.0.1:9 AXONFLOW_AUTH='dGVzdGF1dGg=' AXONFLOW_LICENSE_TOKEN="$TOKEN" AXONFLOW_TELEMETRY=off bash "$ROOT/scripts/mcp-auth-headers.sh" 2>/dev/null)"
no_license_header "mcp-auth-headers.sh, env+file" "$OUT"

# 4) Reference helper, file only.
OUT="$(env -u AXONFLOW_LICENSE_TOKEN HOME="$TMPHOME" AXONFLOW_ENDPOINT=http://127.0.0.1:9 AXONFLOW_AUTH='dGVzdGF1dGg=' AXONFLOW_TELEMETRY=off bash "$ROOT/scripts/mcp-auth-headers.sh" 2>/dev/null)"
no_license_header "mcp-auth-headers.sh, file only" "$OUT"

# 5) The user's old token file is left exactly where it was.
if [ -f "$CFG/license-token" ] && grep -q "$TOKEN" "$CFG/license-token"; then
  pass "license-token file left untouched"
else
  bad "license-token file was modified or removed"
fi

echo ""
if [ "$fail" -eq 0 ]; then
  echo "All retired-licence-token header checks passed."
  exit 0
fi
echo "Retired-licence-token header checks FAILED."
exit 1
