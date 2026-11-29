#!/usr/bin/env bash
# Install-to-use smoke gate harness.
#
# Stages the plugin to a clean tmp dir (mirroring what `claude plugin
# install` would copy), validates the file list and hooks.json paths
# resolve, spawns a stub MCP server on a random port, and exercises the
# pre-tool-check.sh hook against it for both deny (SQLi) and allow
# (benign) paths. Asserts:
#
#   - Required files present in the staged install
#   - hooks.json hooks point to scripts that exist post-install
#   - Wire-shape Plugin Batch 1 fields surface in the deny output
#     (decision_id / risk_level / override_available)
#   - Allow path returns silent (no output)
#
# Catches the class of regressions the existing test-hooks.sh misses
# because it runs against the source tree:
#   - hooks.json paths broken after install (wrong relative path)
#   - Required files missing from the install payload
#   - Scripts referencing files relative to source tree that don't
#     exist in the installed location
#
# No external network or live AxonFlow stack required.

set -euo pipefail

PLUGIN_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
STAGE_DIR=$(mktemp -d 2>/dev/null || mktemp -d -t install-smoke)
LOG_DIR="${STAGE_DIR}/.logs"
mkdir -p "$LOG_DIR"

cleanup() {
  if [ -n "${STUB_PID:-}" ]; then
    kill "$STUB_PID" 2>/dev/null || true
    wait "$STUB_PID" 2>/dev/null || true
  fi
  rm -rf "$STAGE_DIR"
}
trap cleanup EXIT

PASS=0
FAIL=0
fail() { echo "  FAIL: $1"; FAIL=$((FAIL+1)); }
pass() { echo "  PASS: $1"; PASS=$((PASS+1)); }

# 1. Stage the plugin's install payload.
echo "stage to $STAGE_DIR"
mkdir -p "$STAGE_DIR/.cursor-plugin" "$STAGE_DIR/hooks" "$STAGE_DIR/scripts"
cp -p "$PLUGIN_DIR/.cursor-plugin/plugin.json" "$STAGE_DIR/.cursor-plugin/" \
  || fail "missing .cursor-plugin/plugin.json"
cp -p "$PLUGIN_DIR/mcp.json" "$STAGE_DIR/" \
  || fail "missing mcp.json"
cp -p "$PLUGIN_DIR/hooks/hooks.json" "$STAGE_DIR/hooks/" \
  || fail "missing hooks/hooks.json"
cp -p "$PLUGIN_DIR/scripts/"*.sh "$STAGE_DIR/scripts/" \
  || fail "missing scripts/*.sh"
cp -p "$PLUGIN_DIR/scripts/hosted-link.mjs" "$STAGE_DIR/scripts/" \
  || fail "missing scripts/hosted-link.mjs"
chmod +x "$STAGE_DIR/scripts/"*.sh

# 2. Validate file list.
for f in .cursor-plugin/plugin.json mcp.json hooks/hooks.json \
         scripts/pre-tool-check.sh scripts/post-tool-audit.sh \
         scripts/telemetry-ping.sh scripts/mcp-auth-headers.sh \
         scripts/recover-credentials.sh scripts/status.sh \
         scripts/hosted-link.mjs scripts/hosted-env.sh; do
  if [ -f "$STAGE_DIR/$f" ]; then pass "staged $f"
  else fail "missing $f after stage"
  fi
done

AXONFLOW_TEST_PLUGIN_ROOT="$STAGE_DIR" bash "$PLUGIN_DIR/tests/test-hosted-link.sh" \
  && pass "staged Hosted device link and credential setup" \
  || fail "staged Hosted device link and credential setup"

bash "$PLUGIN_DIR/tests/test-hosted-e2e-observer.sh" >"$LOG_DIR/hosted-e2e-observer.log" 2>&1 \
  && pass "Hosted real-stack proof requires an observed Agent decision" \
  || fail "Hosted real-stack proof accepted a missing Agent decision"

# 2b. Status-script smoke. Drives status.sh against an isolated $HOME so it
# never touches the developer's real ~/.config/axonflow. Asserts:
#   - client_id from try-registration.json renders into output
#   - the tier line defers to the server and names no Pro, Stripe or price
#   - a leftover Plugin Pro token (env or file) is noted once as retired,
#     never printed, and the file is left in place
#   - recovery hint surfaces when the registration file is missing
STATUS_HOME=$(mktemp -d 2>/dev/null || mktemp -d -t status-home)
mkdir -p "$STATUS_HOME/.config/axonflow"
chmod 0700 "$STATUS_HOME/.config/axonflow"
cat > "$STATUS_HOME/.config/axonflow/try-registration.json" <<'EOJ'
{"tenant_id":"cs_smoke-tenant-xyz","secret":"REDACTED","endpoint":"https://try.getaxonflow.com","email":"smoke@example.com"}
EOJ
chmod 0600 "$STATUS_HOME/.config/axonflow/try-registration.json"

# No token anywhere (v1.5.0: label is client_id, on-disk JSON key stays
# tenant_id for file-format compat — see CHANGELOG v1.5.0).
FREE_OUT=$(env -u AXONFLOW_LICENSE_TOKEN HOME="$STATUS_HOME" AXONFLOW_TELEMETRY=off bash "$STAGE_DIR/scripts/status.sh" 2>&1)
if echo "$FREE_OUT" | grep -q "client_id:[[:space:]]*cs_smoke-tenant-xyz"; then
  pass "status.sh surfaces client_id from try-registration.json"
else
  fail "status.sh missing client_id; output: $FREE_OUT"
fi
if echo "$FREE_OUT" | grep -qE "tier[[:space:]]+resolved by the AxonFlow server"; then
  pass "status.sh tier line defers to the server"
else
  fail "status.sh tier line missing expected shape; output: $FREE_OUT"
fi
if echo "$FREE_OUT" | grep -q "Hosted Starter"; then
  pass "status.sh names Hosted Starter as the paid plan"
else
  fail "status.sh missing Hosted Starter pointer; output: $FREE_OUT"
fi
if echo "$FREE_OUT" | grep -qE 'license token|retired licence token|Stripe|9\.99|(^|[^A-Za-z])Pro([^A-Za-z]|$)'; then
  fail "status.sh mentions a licence token, Stripe, a price or Pro with no token present: $FREE_OUT"
else
  pass "status.sh has no licence-token, Stripe, price or Pro line"
fi

# Leftover token in env and on disk.
OLD_TOKEN="AXON-smoke-retired-token-padding-padding-padding-ZZZZ"
printf '%s' "$OLD_TOKEN" > "$STATUS_HOME/.config/axonflow/license-token"
chmod 0600 "$STATUS_HOME/.config/axonflow/license-token"
OLD_OUT=$(HOME="$STATUS_HOME" AXONFLOW_TELEMETRY=off \
  AXONFLOW_LICENSE_TOKEN="$OLD_TOKEN" \
  bash "$STAGE_DIR/scripts/status.sh" 2>&1)
if [ "$(echo "$OLD_OUT" | grep -c 'retired licence token')" = "1" ]; then
  pass "status.sh says once that a leftover licence token is retired"
else
  fail "status.sh retired-token note missing or repeated; output: $OLD_OUT"
fi
if echo "$OLD_OUT" | grep -qF "$OLD_TOKEN"; then
  fail "status.sh printed the leftover token value"
else
  pass "status.sh never prints the leftover token value"
fi
if [ -f "$STATUS_HOME/.config/axonflow/license-token" ]; then
  pass "status.sh leaves the license-token file in place"
else
  fail "status.sh removed the license-token file"
fi
rm -f "$STATUS_HOME/.config/axonflow/license-token"

# Missing-registration path: hint should reference the recovery script.
rm -f "$STATUS_HOME/.config/axonflow/try-registration.json"
NOREG_OUT=$(HOME="$STATUS_HOME" AXONFLOW_TELEMETRY=off bash "$STAGE_DIR/scripts/status.sh" 2>&1)
if echo "$NOREG_OUT" | grep -q "recover-credentials.sh"; then
  pass "status.sh surfaces recovery hint when registration file is missing"
else
  fail "status.sh missing recovery hint; output: $NOREG_OUT"
fi
rm -rf "$STATUS_HOME"

# 3. Validate hooks.json hook command paths resolve to staged scripts.
HOOKS_JSON="$STAGE_DIR/hooks/hooks.json"
if [ ! -f "$HOOKS_JSON" ]; then
  fail "hooks.json not present; bailing"; exit 1
fi
# Extract every command path referenced in hooks.json (heuristic:
# any "command" field referencing a *.sh script).
# Cursor uses relative `./scripts/...` paths in hooks.json; resolve relative
# to the stage root.
SCRIPTS_REFERENCED=$(jq -r '..|objects|select(.command)|.command' "$HOOKS_JSON" 2>/dev/null \
  | grep -oE '^\./[^ "]*\.sh' | sort -u || true)
for cmd in $SCRIPTS_REFERENCED; do
  rel=${cmd#'./'}
  if [ -f "$STAGE_DIR/$rel" ] && [ -x "$STAGE_DIR/$rel" ]; then
    pass "hooks.json -> $rel resolves and is executable"
  else
    fail "hooks.json references $rel which is missing or not executable in stage"
  fi
done

# 4. Spawn stub MCP server.
STUB_LOG="$LOG_DIR/stub.log"
python3 "$PLUGIN_DIR/tests/install-smoke/stub-server.py" 0 >"$STUB_LOG" 2>&1 &
STUB_PID=$!
# Wait up to 5s for the stub to print PORT=<n>. set -e doesn't play well
# with pipefail + grep returning 1 on no-match, so disable it briefly.
set +e
PORT=""
for _ in $(seq 1 50); do
  PORT=$(grep -oE 'PORT=[0-9]+' "$STUB_LOG" 2>/dev/null | head -1 | cut -d= -f2)
  if [ -n "$PORT" ]; then break; fi
  sleep 0.1
done
set -e
if [ -z "$PORT" ]; then fail "stub-server failed to start; log: $(cat "$STUB_LOG")"; exit 1; fi
pass "stub-server listening on 127.0.0.1:$PORT"

# 5. Run pre-tool-check.sh from STAGE_DIR (not source) against stub.
HOOK="$STAGE_DIR/scripts/pre-tool-check.sh"
ENDPOINT="http://127.0.0.1:$PORT"

# Cursor's deny convention: exit 2 + reason on stderr (NOT JSON on
# stdout like Claude Code). Allow: exit 0, no output.

# Deny case: SQLi statement.
DENY_INPUT='{"tool_name":"Bash","tool_input":{"command":"DROP TABLE users; --"}}'
set +e
DENY_STDERR=$(echo "$DENY_INPUT" | AXONFLOW_ENDPOINT="$ENDPOINT" AXONFLOW_TELEMETRY=off "$HOOK" 2>&1 1>/dev/null)
DENY_EXIT=$?
set -e
if [ "$DENY_EXIT" = "2" ]; then pass "deny path exits 2 (block)"
else fail "deny path exit=$DENY_EXIT (expected 2). stderr: $DENY_STDERR"
fi
if echo "$DENY_STDERR" | grep -q "policy violation"; then pass "deny path emits 'policy violation' on stderr"
else fail "deny path stderr missing 'policy violation': $DENY_STDERR"
fi
if echo "$DENY_STDERR" | grep -q "decision: dec_test_deny_001"; then pass "deny path stderr surfaces decision_id"
else fail "deny path stderr missing decision_id"
fi
if echo "$DENY_STDERR" | grep -q "risk: high"; then pass "deny path stderr surfaces risk_level"
else fail "deny path stderr missing risk_level"
fi
if echo "$DENY_STDERR" | grep -q "override available"; then pass "deny path stderr surfaces override_available"
else fail "deny path stderr missing override_available"
fi

# Allow case: benign statement.
ALLOW_INPUT='{"tool_name":"Bash","tool_input":{"command":"echo hello"}}'
set +e
ALLOW_STDOUT=$(echo "$ALLOW_INPUT" | AXONFLOW_ENDPOINT="$ENDPOINT" AXONFLOW_TELEMETRY=off "$HOOK" 2>/dev/null)
ALLOW_EXIT=$?
set -e
if [ "$ALLOW_EXIT" = "0" ]; then pass "allow path exits 0"
else fail "allow path exit=$ALLOW_EXIT (expected 0)"
fi
if [ -z "$ALLOW_STDOUT" ]; then pass "allow path stdout empty"
else fail "allow path produced unexpected stdout: $ALLOW_STDOUT"
fi

# 6. Summary.
echo
echo "Pass: $PASS"
echo "Fail: $FAIL"
if [ "$FAIL" -gt 0 ]; then exit 1; fi
exit 0
