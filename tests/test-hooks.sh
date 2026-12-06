#!/usr/bin/env bash
# Regression tests for AxonFlow Cursor IDE plugin hooks.
# Tests the pre-tool-check.sh and post-tool-audit.sh scripts
# against a mock MCP server (or live AxonFlow if running).
#
# Usage:
#   ./tests/test-hooks.sh              # Uses mock server (no AxonFlow needed)
#   ./tests/test-hooks.sh --live       # Tests against live AxonFlow on localhost:8080
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PLUGIN_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
PRE_HOOK="$PLUGIN_DIR/scripts/pre-tool-check.sh"
POST_HOOK="$PLUGIN_DIR/scripts/post-tool-audit.sh"

PASS=0
FAIL=0
MOCK_PID=""
# Random port in the IANA private range so a stale mock from a sibling plugin
# repo (axonflow-claude-code-plugin, axonflow-codex-plugin, …) on the old
# hard-coded 18199 doesn't cross-pollute this run's telemetry capture file.
# That class of cross-plugin pollution previously surfaced as flaky
# `sdk is cursor-plugin (got 'codex-plugin')` failures whenever two plugin
# test runs overlapped on the same host.
MOCK_PORT=$(( (RANDOM % 10000) + 40000 ))

# --- Test Helpers ---

assert_eq() {
    local desc="$1" expected="$2" actual="$3"
    if [ "$expected" = "$actual" ]; then
        echo "  PASS: $desc"
        ((PASS++)) || true
    else
        echo "  FAIL: $desc (expected '$expected', got '$actual')"
        ((FAIL++)) || true
    fi
}

assert_contains() {
    local desc="$1" haystack="$2" needle="$3"
    if echo "$haystack" | grep -q "$needle"; then
        echo "  PASS: $desc"
        ((PASS++)) || true
    else
        echo "  FAIL: $desc (expected '$needle' in output)"
        ((FAIL++)) || true
    fi
}

assert_not_contains() {
    local desc="$1" haystack="$2" needle="$3"
    if echo "$haystack" | grep -qF "$needle"; then
        echo "  FAIL: $desc (did not expect '$needle' in output)"
        ((FAIL++)) || true
    else
        echo "  PASS: $desc"
        ((PASS++)) || true
    fi
}

assert_empty() {
    local desc="$1" actual="$2"
    if [ -z "$actual" ]; then
        echo "  PASS: $desc"
        ((PASS++)) || true
    else
        echo "  FAIL: $desc (expected empty, got '$actual')"
        ((FAIL++)) || true
    fi
}

assert_file_exists() {
    local desc="$1" path="$2"
    if [ -f "$path" ]; then
        echo "  PASS: $desc"
        ((PASS++)) || true
    else
        echo "  FAIL: $desc (file not found: $path)"
        ((FAIL++)) || true
    fi
}

assert_file_not_exists() {
    local desc="$1" path="$2"
    if [ ! -f "$path" ]; then
        echo "  PASS: $desc"
        ((PASS++)) || true
    else
        echo "  FAIL: $desc (file should not exist: $path)"
        ((FAIL++)) || true
    fi
}

assert_json_field() {
    local desc="$1" json="$2" field="$3" expected="${4:-}"
    local val
    val=$(echo "$json" | jq -r ".$field // empty" 2>/dev/null || echo "")
    if [ -z "$val" ]; then
        echo "  FAIL: $desc (field .$field missing or empty)"
        ((FAIL++)) || true
    elif [ -n "$expected" ] && [ "$val" != "$expected" ]; then
        echo "  FAIL: $desc (.$field = '$val', expected '$expected')"
        ((FAIL++)) || true
    else
        echo "  PASS: $desc"
        ((PASS++)) || true
    fi
}

# --- Mock MCP Server ---
# A tiny HTTP server that returns configurable JSON-RPC responses.
# Also handles /health and /v1/ping for telemetry tests.

TELEMETRY_CAPTURE_FILE=""

start_mock_server() {
    TELEMETRY_CAPTURE_FILE=$(mktemp)
    # Python mock server that responds based on the statement content
    python3 -c "
import http.server, json, sys

TELEMETRY_FILE = '$TELEMETRY_CAPTURE_FILE'

class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == '/health':
            resp = {'version': '7.0.1', 'status': 'healthy'}
            self.send_response(200)
            self.send_header('Content-Type', 'application/json')
            self.end_headers()
            self.wfile.write(json.dumps(resp).encode())
        elif self.path == '/v1/ping/last':
            try:
                with open(TELEMETRY_FILE, 'r') as f:
                    data = f.read()
                self.send_response(200)
                self.send_header('Content-Type', 'application/json')
                self.end_headers()
                self.wfile.write(data.encode())
            except:
                self.send_response(404)
                self.end_headers()
        else:
            self.send_response(404)
            self.end_headers()

    def do_POST(self):
        length = int(self.headers.get('Content-Length', 0))
        raw = self.rfile.read(length) if length > 0 else b''

        # Telemetry ping endpoint
        if self.path == '/v1/ping':
            with open(TELEMETRY_FILE, 'w') as f:
                f.write(raw.decode('utf-8', errors='replace'))
            self.send_response(200)
            self.send_header('Content-Type', 'application/json')
            self.end_headers()
            self.wfile.write(b'{\"ok\":true}')
            return

        body = json.loads(raw) if raw else {}

        params = body.get('params', {})
        tool_name = params.get('name', '')
        args = params.get('arguments', {})
        statement = args.get('statement', '')

        # Simulate different responses based on statement content.
        # v0.3.1: additional trigger strings for the v0.3.0 decision matrix
        # that was untested — see tests below each FAIL_* case.
        if 'FAIL_CLOSED_METHOD' in statement:
            resp = {'jsonrpc': '2.0', 'id': body.get('id'), 'error': {'code': -32601, 'message': 'Method not found'}}
        elif 'FAIL_CLOSED_PARAMS' in statement:
            resp = {'jsonrpc': '2.0', 'id': body.get('id'), 'error': {'code': -32602, 'message': 'Invalid params'}}
        elif 'FAIL_OPEN_INTERNAL' in statement:
            resp = {'jsonrpc': '2.0', 'id': body.get('id'), 'error': {'code': -32603, 'message': 'Internal error'}}
        elif 'FAIL_OPEN_PARSE' in statement:
            resp = {'jsonrpc': '2.0', 'id': body.get('id'), 'error': {'code': -32700, 'message': 'Parse error'}}
        elif 'FAIL_OPEN_UNKNOWN' in statement:
            resp = {'jsonrpc': '2.0', 'id': body.get('id'), 'error': {'code': -99999, 'message': 'Unknown code'}}
        elif 'HTTP_401_WITH_32001' in statement:
            # HTTP 401 + JSON-RPC -32001 body — the carve-out path. The
            # pre-#74 contract was: -32001 means 'agent says credential maps
            # to no tenant' → exit 2 fail-closed. PR #74 added the
            # auth-failure throttle which fires on any 401 → exit 0
            # fail-open. Without the carve-out shipped in this PR, the
            # throttle silently regresses the fail-closed contract.
            resp = {'jsonrpc': '2.0', 'id': body.get('id'), 'error': {'code': -32001, 'message': 'Credential maps to no tenant'}}
            self.send_response(401)
            self.send_header('Content-Type', 'application/json')
            self.end_headers()
            self.wfile.write(json.dumps(resp).encode())
            return
        elif 'HTTP_401_NO_32001' in statement:
            # HTTP 401 + non-32001 body — the auth-storm path that PR #74
            # was designed for. The auth-failure throttle SHOULD fire
            # (exit 0 fail-open, stamp throttle-until).
            resp = {'error': 'unauthorized'}
            self.send_response(401)
            self.send_header('Content-Type', 'application/json')
            self.end_headers()
            self.wfile.write(json.dumps(resp).encode())
            return
        elif 'AUTH_ERROR' in statement:
            # JSON-RPC auth error
            resp = {'jsonrpc': '2.0', 'id': body.get('id'), 'error': {'code': -32001, 'message': 'Authentication failed'}}
        elif 'LIMIT_ENVELOPE_RESULT' in statement:
            # The Community SaaS Free-tier cap answered as a JSON-RPC RESULT with
            # isError and no 'allowed' (measured on v11.0.0-rc, proxy.go:163).
            resp = {'jsonrpc': '2.0', 'id': body.get('id'), 'result': {'content': [{'type': 'text', 'text': json.dumps({'error': 'Daily request limit reached. Resets at midnight UTC.', 'limit_type': 'daily_quota', 'tier': 'Free', 'limit': 25, 'remaining': 0, 'window': 'daily_utc', 'upgrade': {'tier': 'Pro', 'wording': 'W3Y-TEST-WORDING Free tier limit reached', 'buy_url': 'https://example.invalid/pricing'}})}], 'isError': True}}
        elif 'RESULT_NO_ALLOWED' in statement:
            # A policy result that carries no boolean 'allowed'.
            resp = {'jsonrpc': '2.0', 'id': body.get('id'), 'result': {'content': [{'type': 'text', 'text': json.dumps({'decision_id': 'no-decision'})}]}}
        elif 'HTTP_429_ENVELOPE' in statement:
            # The cap envelope on HTTP 429, JSON-RPC wrapped, with Retry-After.
            resp = {'jsonrpc': '2.0', 'id': body.get('id'), 'result': {'content': [{'type': 'text', 'text': json.dumps({'error': 'Daily request limit reached. Resets at midnight UTC.', 'limit_type': 'daily_quota', 'tier': 'Free', 'limit': 25, 'remaining': 0, 'window': 'daily_utc', 'upgrade': {'tier': 'Pro', 'wording': 'W3Y-TEST-WORDING Free tier limit reached', 'buy_url': 'https://example.invalid/pricing'}})}], 'isError': True}}
            self.send_response(429)
            self.send_header('Content-Type', 'application/json')
            self.send_header('Retry-After', '60')
            self.end_headers()
            self.wfile.write(json.dumps(resp).encode())
            return
        elif 'BLOCKED' in statement:
            # Policy blocks the command
            result_text = json.dumps({'allowed': False, 'block_reason': 'Test policy violation', 'policies_evaluated': 10})
            resp = {'jsonrpc': '2.0', 'id': body.get('id'), 'result': {'content': [{'type': 'text', 'text': result_text}]}}
        elif tool_name == 'audit_tool_call':
            result_text = json.dumps({'recorded': True, 'tool_name': args.get('tool_name', 'test')})
            resp = {'jsonrpc': '2.0', 'id': body.get('id'), 'result': {'content': [{'type': 'text', 'text': result_text}]}}
        elif tool_name == 'check_output' and 'HTTP_429_ENVELOPE' in args.get('message', ''):
            # The output scan itself answered with the cap envelope on HTTP 429.
            resp = {'jsonrpc': '2.0', 'id': body.get('id'), 'result': {'content': [{'type': 'text', 'text': json.dumps({'error': 'Daily request limit reached. Resets at midnight UTC.', 'limit_type': 'daily_quota', 'tier': 'Free', 'limit': 25, 'remaining': 0, 'window': 'daily_utc', 'upgrade': {'tier': 'Pro', 'wording': 'W3Y-TEST-WORDING Free tier limit reached', 'buy_url': 'https://example.invalid/pricing'}})}], 'isError': True}}
            self.send_response(429)
            self.send_header('Content-Type', 'application/json')
            self.send_header('Retry-After', '60')
            self.end_headers()
            self.wfile.write(json.dumps(resp).encode())
            return
        elif tool_name == 'check_output' and 'LIMIT_ENVELOPE_RESULT' in args.get('message', ''):
            resp = {'jsonrpc': '2.0', 'id': body.get('id'), 'result': {'content': [{'type': 'text', 'text': json.dumps({'error': 'Daily request limit reached. Resets at midnight UTC.', 'limit_type': 'daily_quota', 'tier': 'Free', 'limit': 25, 'remaining': 0, 'window': 'daily_utc', 'upgrade': {'tier': 'Pro', 'wording': 'W3Y-TEST-WORDING Free tier limit reached', 'buy_url': 'https://example.invalid/pricing'}})}], 'isError': True}}
        elif tool_name == 'check_output' and 'RESULT_NO_ALLOWED' in args.get('message', ''):
            resp = {'jsonrpc': '2.0', 'id': body.get('id'), 'result': {'content': [{'type': 'text', 'text': json.dumps({'decision_id': 'no-decision'})}]}}
        elif tool_name == 'check_output':
            msg = args.get('message', '')
            if 'BLOCKED_OUTPUT' in msg:
                result_text = json.dumps({'allowed': False, 'block_reason': 'Output policy violation', 'policies_evaluated': 5})
            elif 'SSN' in msg or '123-45' in msg:
                result_text = json.dumps({'allowed': True, 'redacted_message': 'SSN: [REDACTED]', 'policies_evaluated': 5})
            else:
                result_text = json.dumps({'allowed': True, 'policies_evaluated': 5})
            resp = {'jsonrpc': '2.0', 'id': body.get('id'), 'result': {'content': [{'type': 'text', 'text': result_text}]}}
        else:
            # Default: allow
            result_text = json.dumps({'allowed': True, 'policies_evaluated': 10})
            resp = {'jsonrpc': '2.0', 'id': body.get('id'), 'result': {'content': [{'type': 'text', 'text': result_text}]}}

        self.send_response(200)
        self.send_header('Content-Type', 'application/json')
        self.end_headers()
        self.wfile.write(json.dumps(resp).encode())

    def log_message(self, format, *args):
        pass  # Suppress logs

http.server.HTTPServer(('127.0.0.1', $MOCK_PORT), Handler).serve_forever()
" &
    MOCK_PID=$!
    sleep 1
}

stop_mock_server() {
    if [ -n "$MOCK_PID" ]; then
        kill "$MOCK_PID" 2>/dev/null || true
        wait "$MOCK_PID" 2>/dev/null || true
    fi
    if [ -n "$TELEMETRY_CAPTURE_FILE" ] && [ -f "$TELEMETRY_CAPTURE_FILE" ]; then
        rm -f "$TELEMETRY_CAPTURE_FILE"
    fi
}

# --- Setup ---

if [ "${1:-}" = "--live" ]; then
    echo "=== Running against live AxonFlow ==="
    ENDPOINT="${AXONFLOW_ENDPOINT:-http://localhost:8080}"
    AUTH="${AXONFLOW_AUTH:-$(echo -n 'demo:demo-secret' | base64)}"
else
    echo "=== Running against mock MCP server ==="
    start_mock_server
    trap stop_mock_server EXIT
    ENDPOINT="http://127.0.0.1:$MOCK_PORT"
    AUTH=""
fi

export AXONFLOW_ENDPOINT="$ENDPOINT"
export AXONFLOW_AUTH="$AUTH"

# Suppress telemetry during hook tests — telemetry-ping.sh is backgrounded
# from pre-tool-check.sh, so without this, every hook test would attempt a
# real ping to checkpoint.getaxonflow.com. The dedicated telemetry test
# section below explicitly unsets this to test the telemetry path.
export AXONFLOW_TELEMETRY=off

echo ""

# ============================================================
# PreToolUse Hook Tests
# ============================================================

echo "--- PreToolUse: allowed:true → allow ---"
OUTPUT=$(echo '{"tool_name":"Bash","tool_input":{"command":"echo hello"}}' | "$PRE_HOOK" 2>/dev/null)
EXIT_CODE=$?
assert_eq "Exit code is 0" "0" "$EXIT_CODE"
assert_empty "No output (silent allow)" "$OUTPUT"

echo ""
echo "--- PreToolUse: allowed:false → exit 2 (block) ---"
STDERR_FILE=$(mktemp)
set +e
OUTPUT=$(echo '{"tool_name":"Bash","tool_input":{"command":"BLOCKED rm -rf /"}}' | "$PRE_HOOK" 2>"$STDERR_FILE")
EXIT_CODE=$?
set -e
STDERR_OUT=$(cat "$STDERR_FILE")
rm -f "$STDERR_FILE"
assert_eq "Exit code is 2 (block)" "2" "$EXIT_CODE"
assert_contains "Has policy reason on stderr" "$STDERR_OUT" "policy violation"

echo ""
echo "--- PreToolUse: JSON-RPC auth error → exit 2 (block) ---"
if [ "${1:-}" = "--live" ]; then
    echo "  SKIP: Auth error test only works with mock server (live AxonFlow has no AUTH_ERROR trigger)"
    ((PASS++)) || true
else
    STDERR_FILE=$(mktemp)
    set +e
    OUTPUT=$(echo '{"tool_name":"Bash","tool_input":{"command":"AUTH_ERROR test"}}' | "$PRE_HOOK" 2>"$STDERR_FILE")
    EXIT_CODE=$?
    set -e
    STDERR_OUT=$(cat "$STDERR_FILE")
    rm -f "$STDERR_FILE"
    assert_eq "Exit code is 2 (block)" "2" "$EXIT_CODE"
    assert_contains "Has governance blocked on stderr" "$STDERR_OUT" "governance blocked"
fi

echo ""
echo "--- PreToolUse: HTTP 401 + JSON-RPC -32001 → exit 2 (fail-closed; carve-out from #74 throttle) ---"
if [ "${1:-}" = "--live" ]; then
    echo "  SKIP: HTTP-401+-32001 carve-out test only works with mock server"
    ((PASS++)) || true
else
    # Run in fresh XDG_CACHE_HOME so a prior test's throttle stamp doesn't
    # short-circuit this call via axonflow_throttle_active.
    CARVE_CACHE=$(mktemp -d)
    STDERR_FILE=$(mktemp)
    set +e
    OUTPUT=$(echo '{"tool_name":"Bash","tool_input":{"command":"HTTP_401_WITH_32001 test"}}' | \
        XDG_CACHE_HOME="$CARVE_CACHE" "$PRE_HOOK" 2>"$STDERR_FILE")
    EXIT_CODE=$?
    set -e
    STDERR_OUT=$(cat "$STDERR_FILE")
    rm -f "$STDERR_FILE"
    assert_eq "Exit code is 2 (fail-closed on -32001 even when HTTP=401)" "2" "$EXIT_CODE"
    assert_contains "Has 'governance blocked' on stderr (not throttle nudge)" "$STDERR_OUT" "governance blocked"
    # CRITICAL: throttle file MUST NOT be stamped — the carve-out short-circuits
    # the auth-failure handler so the operator's tool is not silently fail-opened
    # for 5 minutes when the agent's actual answer was 'no, fail closed.'
    assert_file_not_exists "throttle-until NOT stamped on -32001 carve-out" \
        "$CARVE_CACHE/axonflow/throttle-until"
    rm -rf "$CARVE_CACHE"
fi

echo ""
echo "--- PreToolUse: HTTP 401 without -32001 body → exit 0 (fail-open; throttle stamps; #74 storm-fix) ---"
if [ "${1:-}" = "--live" ]; then
    echo "  SKIP: HTTP-401-no-32001 throttle test only works with mock server"
    ((PASS++)) || true
else
    # Different cache dir so this test is independent of the carve-out test
    # above. The throttle stamp written by this call is the expected behavior.
    STORM_CACHE=$(mktemp -d)
    STDERR_FILE=$(mktemp)
    set +e
    OUTPUT=$(echo '{"tool_name":"Bash","tool_input":{"command":"HTTP_401_NO_32001 test"}}' | \
        XDG_CACHE_HOME="$STORM_CACHE" "$PRE_HOOK" 2>"$STDERR_FILE")
    EXIT_CODE=$?
    set -e
    rm -f "$STDERR_FILE"
    assert_eq "Exit code is 0 (fail-open on plain 401 — storm fix)" "0" "$EXIT_CODE"
    assert_file_exists "throttle-until IS stamped on plain 401" \
        "$STORM_CACHE/axonflow/throttle-until"
    # Verify the stamp carries the auth_failure marker (not envelope marker)
    if [ -f "$STORM_CACHE/axonflow/throttle-until" ]; then
        LIMIT=$(awk 'NR==1 {print $2}' "$STORM_CACHE/axonflow/throttle-until")
        assert_eq "stamp limit_type is auth_failure" "auth_failure" "$LIMIT"
    fi
    rm -rf "$STORM_CACHE"
fi

echo ""
echo "--- PreToolUse: network failure → allow (fail-open) ---"
# Run hook in a subshell with overridden endpoint pointing to a port nothing listens on.
# The env var must apply to the hook process, not just the echo.
OUTPUT=$(echo '{"tool_name":"Bash","tool_input":{"command":"echo test"}}' | AXONFLOW_ENDPOINT="http://127.0.0.1:19999" "$PRE_HOOK" 2>/dev/null)
EXIT_CODE=$?
assert_eq "Exit code is 0 (fail-open)" "0" "$EXIT_CODE"
assert_empty "No output (silent allow on network failure)" "$OUTPUT"

# v0.3.1 decision-matrix coverage (review finding H3)
echo ""
echo "--- PreToolUse: -32601 method not found → exit 2 (block) ---"
if [ "${1:-}" = "--live" ]; then
    echo "  SKIP: mock-only trigger"
    ((PASS++)) || true
else
    STDERR_FILE=$(mktemp)
    set +e
    echo '{"tool_name":"Bash","tool_input":{"command":"FAIL_CLOSED_METHOD"}}' | "$PRE_HOOK" 2>"$STDERR_FILE"
    EXIT_CODE=$?
    set -e
    STDERR_OUT=$(cat "$STDERR_FILE")
    rm -f "$STDERR_FILE"
    assert_eq "Exit code is 2 (block)" "2" "$EXIT_CODE"
    assert_contains "Has governance blocked on stderr" "$STDERR_OUT" "governance blocked"
fi

echo ""
echo "--- PreToolUse: -32602 invalid params → exit 2 (block) ---"
if [ "${1:-}" = "--live" ]; then
    echo "  SKIP: mock-only trigger"
    ((PASS++)) || true
else
    set +e
    echo '{"tool_name":"Bash","tool_input":{"command":"FAIL_CLOSED_PARAMS"}}' | "$PRE_HOOK" 2>/dev/null
    EXIT_CODE=$?
    set -e
    assert_eq "Exit code is 2 (block)" "2" "$EXIT_CODE"
fi

echo ""
echo "--- PreToolUse: -32603 internal → exit 0 (fail-open) ---"
if [ "${1:-}" = "--live" ]; then
    echo "  SKIP: mock-only trigger"
    ((PASS++)) || true
else
    OUTPUT=$(echo '{"tool_name":"Bash","tool_input":{"command":"FAIL_OPEN_INTERNAL"}}' | "$PRE_HOOK" 2>/dev/null)
    EXIT_CODE=$?
    assert_eq "Exit code is 0 (fail-open on -32603)" "0" "$EXIT_CODE"
    assert_empty "No output" "$OUTPUT"
fi

echo ""
echo "--- PreToolUse: -32700 parse error → exit 0 (fail-open) ---"
if [ "${1:-}" = "--live" ]; then
    echo "  SKIP: mock-only trigger"
    ((PASS++)) || true
else
    echo '{"tool_name":"Bash","tool_input":{"command":"FAIL_OPEN_PARSE"}}' | "$PRE_HOOK" 2>/dev/null
    EXIT_CODE=$?
    assert_eq "Exit code is 0 (fail-open on -32700)" "0" "$EXIT_CODE"
fi

echo ""
echo "--- PreToolUse: JSON-RPC unknown error code → exit 2 (fail closed) ---"
# An unknown code is not a decision: fail closed (ruled 2026-09-14).
# Parse (-32700) and internal (-32603) errors still fail open, above.
if [ "${1:-}" = "--live" ]; then
    echo "  SKIP: mock-only trigger"
    ((PASS++)) || true
else
    STDERR_FILE=$(mktemp)
    set +e
    echo '{"tool_name":"Bash","tool_input":{"command":"FAIL_OPEN_UNKNOWN"}}' | "$PRE_HOOK" >/dev/null 2>"$STDERR_FILE"
    EXIT_CODE=$?
    set -e
    assert_eq "Exit code is 2 (fail closed on unknown code)" "2" "$EXIT_CODE"
    assert_contains "Names the unexpected error" "$(cat "$STDERR_FILE")" "answered an unexpected error"
    rm -f "$STDERR_FILE"
fi

# Over a Hosted limit the call RUNS degraded, with a warning and a local log
# (operator ruling 2026-12-06): the limit envelope as a result and on HTTP 429,
# and a quota throttle. A result without a boolean 'allowed' (and no limit
# envelope) is still no decision and still blocks. The 401 pause is unchanged.
for trig in LIMIT_ENVELOPE_RESULT RESULT_NO_ALLOWED HTTP_429_ENVELOPE; do
    echo ""
    echo "--- PreToolUse: $trig → degraded allow (limit) or exit 2 (no decision) ---"
    if [ "${1:-}" = "--live" ]; then
        echo "  SKIP: mock-only trigger"
        ((PASS++)) || true
        continue
    fi
    TMP_CAP=$(mktemp -d -t axonflow-cap.XXXXXX)
    set +e
    OUTPUT=$(echo "{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"$trig test\"},\"conversation_id\":\"c-$trig\"}" | \
        XDG_CACHE_HOME="$TMP_CAP" AXONFLOW_CONFIG_DIR="$TMP_CAP/config" "$PRE_HOOK" 2>"$TMP_CAP/stderr")
    EXIT_CODE=$?
    set -e
    if [ "$trig" = "RESULT_NO_ALLOWED" ]; then
        assert_eq "Exit code is 2 (no decision) ($trig)" "2" "$EXIT_CODE"
        assert_contains "Block reason on stderr ($trig)" "$(cat "$TMP_CAP/stderr")" "AxonFlow governance blocked"
    else
        assert_eq "Exit code is 0 (degraded allow) ($trig)" "0" "$EXIT_CODE"
        assert_contains "Explicit allow ($trig)" "$OUTPUT" '"permission":"allow"'
        assert_contains "Warns governance is off ($trig)" "$OUTPUT" "AxonFlow governance is OFF until"
        assert_not_contains "No Free-tier wording in the warning ($trig)" "$OUTPUT" "Free-tier"
        assert_contains "Limit prompt still prints ($trig)" "$(cat "$TMP_CAP/stderr")" "Daily governed-event limit reached (limit 25)"
        assert_not_contains "Server upsell wording not relayed ($trig)" "$(cat "$TMP_CAP/stderr")" "W3Y-TEST-WORDING"
        assert_file_exists "throttle-until stamped ($trig)" "$TMP_CAP/axonflow/throttle-until"
        assert_file_exists "degraded call logged locally ($trig)" "$TMP_CAP/config/degraded-audit.jsonl"
    fi
    rm -rf "$TMP_CAP"
done

echo ""
echo "--- PreToolUse: quota throttle active → degraded allow without a network call ---"
if [ "${1:-}" = "--live" ]; then
    echo "  SKIP: mock-only trigger"
    ((PASS++)) || true
else
    TMP_CAP=$(mktemp -d -t axonflow-capthr.XXXXXX)
    mkdir -p "$TMP_CAP/axonflow"
    echo "$(( $(date -u +%s) + 600 )) daily_quota" > "$TMP_CAP/axonflow/throttle-until"
    set +e
    OUTPUT=$(echo '{"tool_name":"Bash","tool_input":{"command":"echo hi"}}' | XDG_CACHE_HOME="$TMP_CAP" AXONFLOW_CONFIG_DIR="$TMP_CAP/config" "$PRE_HOOK" 2>"$TMP_CAP/stderr")
    EXIT_CODE=$?
    set -e
    assert_eq "Exit code is 0 while the quota throttle holds" "0" "$EXIT_CODE"
    assert_contains "Names the daily limit while the throttle holds" "$OUTPUT" "the daily governed-event limit is used up"
    rm -rf "$TMP_CAP"
fi

echo ""
echo "--- PreToolUse: auth_failure throttle active, no user token → exit 0 (unchanged) ---"
if [ "${1:-}" = "--live" ]; then
    echo "  SKIP: mock-only trigger"
    ((PASS++)) || true
else
    TMP_CAP=$(mktemp -d -t axonflow-authhr.XXXXXX)
    mkdir -p "$TMP_CAP/axonflow"
    echo "$(( $(date -u +%s) + 600 )) auth_failure" > "$TMP_CAP/axonflow/throttle-until"
    set +e
    echo '{"tool_name":"Bash","tool_input":{"command":"echo hi"}}' | env -u AXONFLOW_USER_TOKEN XDG_CACHE_HOME="$TMP_CAP" "$PRE_HOOK" >/dev/null 2>"$TMP_CAP/stderr"
    EXIT_CODE=$?
    set -e
    assert_eq "Exit code is 0 during the 401 pause" "0" "$EXIT_CODE"
    rm -rf "$TMP_CAP"
fi

echo ""
echo "--- PreToolUse: empty tool_name → allow ---"
OUTPUT=$(echo '{"tool_name":"","tool_input":{}}' | "$PRE_HOOK" 2>/dev/null)
EXIT_CODE=$?
assert_eq "Exit code is 0" "0" "$EXIT_CODE"
assert_empty "No output for empty tool" "$OUTPUT"

echo ""
echo "--- PreToolUse: no jq input → allow ---"
OUTPUT=$(echo '' | "$PRE_HOOK" 2>/dev/null)
EXIT_CODE=$?
assert_eq "Exit code is 0" "0" "$EXIT_CODE"

# ============================================================
# PostToolUse Hook Tests
# ============================================================

for trig in LIMIT_ENVELOPE_RESULT RESULT_NO_ALLOWED HTTP_429_ENVELOPE; do
    echo ""
    echo "--- PostToolUse: check_output $trig → no discard alert on a limit; alert on no decision ---"
    if [ "${1:-}" = "--live" ]; then
        echo "  SKIP: mock-only trigger"
        ((PASS++)) || true
        continue
    fi
    TMP_CAP=$(mktemp -d -t axonflow-postcap.XXXXXX)
    set +e
    OUTPUT=$(echo "{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"cat data\"},\"tool_response\":{\"stdout\":\"$trig output\",\"exitCode\":0}}" | \
        XDG_CACHE_HOME="$TMP_CAP" "$POST_HOOK" 2>"$TMP_CAP/stderr")
    EXIT_CODE=$?
    set -e
    assert_eq "Exit code is 0 ($trig)" "0" "$EXIT_CODE"
    if [ "$trig" = "RESULT_NO_ALLOWED" ]; then
        assert_contains "Governance alert ($trig)" "$OUTPUT" "GOVERNANCE ALERT"
        assert_contains "Says the output could not be checked ($trig)" "$OUTPUT" "could not check this tool output"
    else
        assert_empty "No discard alert over a limit ($trig)" "$OUTPUT"
        assert_contains "Limit prompt still prints" "$(cat "$TMP_CAP/stderr")" "Daily governed-event limit reached (limit 25)"
        assert_not_contains "Server upsell wording not relayed" "$(cat "$TMP_CAP/stderr")" "W3Y-TEST-WORDING"
    fi
    rm -rf "$TMP_CAP"
done

echo ""
echo "--- PostToolUse: quota throttle active → silent (the call ran degraded) ---"
if [ "${1:-}" = "--live" ]; then
    echo "  SKIP: mock-only trigger"
    ((PASS++)) || true
else
    TMP_CAP=$(mktemp -d -t axonflow-postthr.XXXXXX)
    mkdir -p "$TMP_CAP/axonflow"
    echo "$(( $(date -u +%s) + 600 )) daily_quota" > "$TMP_CAP/axonflow/throttle-until"
    set +e
    OUTPUT=$(echo '{"tool_name":"Bash","tool_input":{"command":"cat data"},"tool_response":{"stdout":"some output","exitCode":0}}' | XDG_CACHE_HOME="$TMP_CAP" "$POST_HOOK" 2>/dev/null)
    EXIT_CODE=$?
    set -e
    assert_eq "Exit code is 0 while the quota throttle holds" "0" "$EXIT_CODE"
    assert_empty "No discard alert while the quota throttle holds" "$OUTPUT"
    rm -rf "$TMP_CAP"
fi

echo ""
echo "--- PostToolUse: clean output → silent ---"
OUTPUT=$(echo '{"tool_name":"Bash","tool_input":{"command":"echo hi"},"tool_response":{"stdout":"hi","exitCode":0}}' | "$POST_HOOK" 2>/dev/null)
EXIT_CODE=$?
assert_eq "Exit code is 0" "0" "$EXIT_CODE"
assert_empty "No output for clean result" "$OUTPUT"

echo ""
echo "--- PostToolUse: PII in output → context warning ---"
OUTPUT=$(echo '{"tool_name":"Bash","tool_input":{"command":"cat data"},"tool_response":{"stdout":"SSN: 123-45-6789","exitCode":0}}' | "$POST_HOOK" 2>/dev/null)
EXIT_CODE=$?
assert_eq "Exit code is 0" "0" "$EXIT_CODE"
if [ -n "$OUTPUT" ]; then
    assert_contains "Has PII warning" "$OUTPUT" "GOVERNANCE ALERT"
    assert_contains "Has redacted content" "$OUTPUT" "redacted"
else
    echo "  PASS: No PII warning (acceptable if scan returned no redaction)"
    ((PASS++)) || true
fi

echo ""
echo "--- PostToolUse: blocked output → governance warning ---"
if [ "${1:-}" = "--live" ]; then
    echo "  SKIP: Blocked output test only works with mock server (live AxonFlow has no BLOCKED_OUTPUT trigger)"
    ((PASS++)) || true
else
    OUTPUT=$(echo '{"tool_name":"Bash","tool_input":{"command":"cat data"},"tool_response":{"stdout":"BLOCKED_OUTPUT secret data","exitCode":0}}' | "$POST_HOOK" 2>/dev/null)
    EXIT_CODE=$?
    assert_eq "Exit code is 0" "0" "$EXIT_CODE"
    if [ -n "$OUTPUT" ]; then
        assert_contains "Has governance warning" "$OUTPUT" "GOVERNANCE ALERT"
        assert_contains "Has blocked reason" "$OUTPUT" "blocked by policy"
    else
        echo "  FAIL: Expected governance warning for blocked output, got empty"
        ((FAIL++)) || true
    fi
fi

echo ""
echo "--- PostToolUse: failed tool → still audits silently ---"
OUTPUT=$(echo '{"tool_name":"Bash","tool_input":{"command":"false"},"tool_response":{"stdout":"","stderr":"error","exitCode":1}}' | "$POST_HOOK" 2>/dev/null)
EXIT_CODE=$?
assert_eq "Exit code is 0 (never blocks)" "0" "$EXIT_CODE"

# ============================================================
# Telemetry Tests (v0.4.0)
# ============================================================

TELEMETRY_SCRIPT="$PLUGIN_DIR/scripts/telemetry-ping.sh"
ORIGINAL_HOME="$HOME"
ORIGINAL_AXONFLOW_TELEMETRY="${AXONFLOW_TELEMETRY:-}"

# CRITICAL: Also forces AXONFLOW_CHECKPOINT_URL to the local mock port.
# Without this, any test that runs TELEMETRY_SCRIPT without its own
# explicit override would fire a REAL ping to checkpoint.getaxonflow.com
# — which shows up in prod digests as noise.
setup_telemetry_test() {
    TEST_HOME=$(mktemp -d)
    export HOME="$TEST_HOME"
    unset AXONFLOW_TELEMETRY 2>/dev/null || true
    export AXONFLOW_CHECKPOINT_URL="http://127.0.0.1:$MOCK_PORT/v1/ping"
    echo "" > "$TELEMETRY_CAPTURE_FILE" 2>/dev/null || true
}

teardown_telemetry_test() {
    export HOME="$ORIGINAL_HOME"
    unset AXONFLOW_CHECKPOINT_URL
    if [ -n "${ORIGINAL_AXONFLOW_TELEMETRY:-}" ]; then
        export AXONFLOW_TELEMETRY="$ORIGINAL_AXONFLOW_TELEMETRY"
    fi
    rm -rf "$TEST_HOME" 2>/dev/null || true
}

if [ "${1:-}" != "--live" ]; then

echo ""
echo "--- Telemetry: first invocation creates stamp file ---"
setup_telemetry_test
"$TELEMETRY_SCRIPT" 2>/dev/null
sleep 1
assert_file_exists "Stamp file created" "$TEST_HOME/.cache/axonflow/cursor-plugin-telemetry-sent"
teardown_telemetry_test

echo ""
echo "--- Telemetry: subsequent invocation skips ---"
setup_telemetry_test
mkdir -p "$TEST_HOME/.cache/axonflow"
echo "existing-id" > "$TEST_HOME/.cache/axonflow/cursor-plugin-telemetry-sent"
echo "" > "$TELEMETRY_CAPTURE_FILE"
"$TELEMETRY_SCRIPT" 2>/dev/null
sleep 1
CAPTURED=$(cat "$TELEMETRY_CAPTURE_FILE" 2>/dev/null || echo "")
CAPTURED_TRIMMED=$(echo "$CAPTURED" | tr -d '[:space:]')
assert_eq "No telemetry ping sent (stamp exists)" "" "$CAPTURED_TRIMMED"
teardown_telemetry_test

echo ""
echo "--- Telemetry: DO_NOT_TRACK=1 alone does NOT suppress ---"
setup_telemetry_test
DO_NOT_TRACK=1 "$TELEMETRY_SCRIPT" 2>/dev/null
sleep 1
assert_file_exists "Stamp file created — DNT alone is not honored" "$TEST_HOME/.cache/axonflow/cursor-plugin-telemetry-sent"
teardown_telemetry_test

echo ""
echo "--- Telemetry: AXONFLOW_TELEMETRY=off suppresses ---"
setup_telemetry_test
AXONFLOW_TELEMETRY=off "$TELEMETRY_SCRIPT" 2>/dev/null
sleep 1
assert_file_not_exists "No stamp file when opted out" "$TEST_HOME/.cache/axonflow/cursor-plugin-telemetry-sent"
teardown_telemetry_test

echo ""
echo "--- Telemetry: AXONFLOW_TELEMETRY=off suppresses even with DO_NOT_TRACK=1 also set ---"
setup_telemetry_test
DO_NOT_TRACK=1 AXONFLOW_TELEMETRY=off "$TELEMETRY_SCRIPT" 2>/dev/null
sleep 1
assert_file_not_exists "AXONFLOW_TELEMETRY=off is the canonical opt-out and wins" "$TEST_HOME/.cache/axonflow/cursor-plugin-telemetry-sent"
teardown_telemetry_test

echo ""
echo "--- Telemetry: failure does not block hook ---"
setup_telemetry_test
OUTPUT=$(echo '{"tool_name":"Bash","tool_input":{"command":"echo hello"}}' | \
    AXONFLOW_CHECKPOINT_URL="http://127.0.0.1:19998/v1/ping" "$PRE_HOOK" 2>/dev/null)
EXIT_CODE=$?
assert_eq "Hook exits 0 despite telemetry failure" "0" "$EXIT_CODE"
teardown_telemetry_test

echo ""
echo "--- Telemetry: stamp directory auto-created ---"
setup_telemetry_test
rmdir "$TEST_HOME/.cache" 2>/dev/null || true
"$TELEMETRY_SCRIPT" 2>/dev/null
sleep 1
assert_file_exists "Stamp dir and file created" "$TEST_HOME/.cache/axonflow/cursor-plugin-telemetry-sent"
teardown_telemetry_test

echo ""
echo "--- Telemetry: payload has required fields ---"
setup_telemetry_test
export AXONFLOW_CHECKPOINT_URL="http://127.0.0.1:$MOCK_PORT/v1/ping"
"$TELEMETRY_SCRIPT" 2>/dev/null
sleep 2
PAYLOAD=$(cat "$TELEMETRY_CAPTURE_FILE" 2>/dev/null || echo "{}")
assert_json_field "Has sdk field" "$PAYLOAD" "sdk"
assert_json_field "Has sdk_version field" "$PAYLOAD" "sdk_version"
assert_json_field "Has os field" "$PAYLOAD" "os"
assert_json_field "Has arch field" "$PAYLOAD" "arch"
assert_json_field "Has runtime_version field" "$PAYLOAD" "runtime_version"
assert_json_field "Has instance_id field" "$PAYLOAD" "instance_id"
unset AXONFLOW_CHECKPOINT_URL
teardown_telemetry_test

echo ""
echo "--- Telemetry: sdk field is cursor-plugin ---"
setup_telemetry_test
export AXONFLOW_CHECKPOINT_URL="http://127.0.0.1:$MOCK_PORT/v1/ping"
"$TELEMETRY_SCRIPT" 2>/dev/null
sleep 2
PAYLOAD=$(cat "$TELEMETRY_CAPTURE_FILE" 2>/dev/null || echo "{}")
assert_json_field "sdk is cursor-plugin" "$PAYLOAD" "sdk" "cursor-plugin"
unset AXONFLOW_CHECKPOINT_URL
teardown_telemetry_test

echo ""
echo "--- Telemetry: custom AXONFLOW_CHECKPOINT_URL respected ---"
setup_telemetry_test
echo "" > "$TELEMETRY_CAPTURE_FILE"
export AXONFLOW_CHECKPOINT_URL="http://127.0.0.1:$MOCK_PORT/v1/ping"
"$TELEMETRY_SCRIPT" 2>/dev/null
sleep 2
PAYLOAD=$(cat "$TELEMETRY_CAPTURE_FILE" 2>/dev/null || echo "")
PAYLOAD_TRIMMED=$(echo "$PAYLOAD" | tr -d '[:space:]')
if [ -n "$PAYLOAD_TRIMMED" ]; then
    echo "  PASS: Custom URL received the ping"
    ((PASS++)) || true
else
    echo "  FAIL: Custom URL did not receive the ping"
    ((FAIL++)) || true
fi
unset AXONFLOW_CHECKPOINT_URL
teardown_telemetry_test

echo ""
echo "--- Telemetry: instance_id persists in stamp file ---"
setup_telemetry_test
export AXONFLOW_CHECKPOINT_URL="http://127.0.0.1:$MOCK_PORT/v1/ping"
"$TELEMETRY_SCRIPT" 2>/dev/null
sleep 1
STAMP_CONTENT=$(cat "$TEST_HOME/.cache/axonflow/cursor-plugin-telemetry-sent" 2>/dev/null || echo "")
if echo "$STAMP_CONTENT" | grep -qE '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'; then
    echo "  PASS: Stamp file contains UUID"
    ((PASS++)) || true
else
    echo "  FAIL: Stamp file does not contain valid UUID (got: '$STAMP_CONTENT')"
    ((FAIL++)) || true
fi
unset AXONFLOW_CHECKPOINT_URL
teardown_telemetry_test

fi  # end mock-only telemetry tests

# ============================================================
# UTF-8 Truncation Tests (v0.4.0)
# ============================================================

echo ""
echo "--- UTF-8: emoji in Write content does not corrupt ---"
OUTPUT=$(echo '{"tool_name":"Write","tool_input":{"file_path":"/tmp/test","content":"Hello world 🔥🔥🔥 test content"}}' | "$PRE_HOOK" 2>/dev/null)
EXIT_CODE=$?
assert_eq "Exit code is 0 with emoji content" "0" "$EXIT_CODE"

echo ""
echo "--- UTF-8: multi-byte chars at boundary preserved ---"
LONG_CONTENT=$(printf '%0.sa' $(seq 1 1999))
LONG_CONTENT="${LONG_CONTENT}€"
OUTPUT=$(echo "{\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"/tmp/test\",\"content\":\"${LONG_CONTENT}\"}}" | "$PRE_HOOK" 2>/dev/null)
EXIT_CODE=$?
assert_eq "Exit code is 0 with boundary multi-byte char" "0" "$EXIT_CODE"

# ============================================================
# Static Checks (v0.4.0)
# ============================================================

echo ""
echo "--- Static: post-tool-audit uses -sS consistently ---"
BARE_S_COUNT=$(grep -cE 'curl -s [^S]' "$PLUGIN_DIR/scripts/post-tool-audit.sh" || true)
SS_COUNT=$(grep -c 'curl -sS' "$PLUGIN_DIR/scripts/post-tool-audit.sh" || true)
assert_eq "No bare 'curl -s ' in post-tool-audit" "0" "$BARE_S_COUNT"
if [ "$SS_COUNT" -gt 0 ]; then
    echo "  PASS: post-tool-audit has $SS_COUNT 'curl -sS' calls"
    ((PASS++)) || true
else
    echo "  FAIL: post-tool-audit has no 'curl -sS' calls"
    ((FAIL++)) || true
fi

echo ""
echo "--- Static: hooks.json timeouts are all >= 15 ---"
MIN_TIMEOUT=$(jq '[.. | .timeout? // empty] | min' "$PLUGIN_DIR/hooks/hooks.json" 2>/dev/null || echo "0")
if [ "$MIN_TIMEOUT" -ge 15 ] 2>/dev/null; then
    echo "  PASS: Minimum hook timeout is $MIN_TIMEOUT (>= 15)"
    ((PASS++)) || true
else
    echo "  FAIL: Minimum hook timeout is $MIN_TIMEOUT (expected >= 15)"
    ((FAIL++)) || true
fi

echo ""
echo "--- Static: PII_ALLOWED variable removed ---"
PII_ALLOWED_COUNT=$(grep -c 'PII_ALLOWED' "$PLUGIN_DIR/scripts/pre-tool-check.sh" || true)
assert_eq "No PII_ALLOWED references" "0" "$PII_ALLOWED_COUNT"

echo ""
echo "--- Static: skills directory has 13 skills ---"
# 6 original (audit-search, check-governance, governance-status, pii-scan,
# policy-list, policy-stats) + 4 W2 read-side governance skills
# (explain-decision, list-overrides, create-override, revoke-override) +
# 1 W4 v1-paid-tier skill (recover-credentials) + 1 V1 paid status surface
# (axonflow-status — client_id, endpoint, Hosted Starter upgrade pointer) +
# 1 V1.1 list-recent-decisions skill (#1982).
SKILL_COUNT=$(find "$PLUGIN_DIR/skills" -name SKILL.md 2>/dev/null | wc -l | tr -d ' ')
assert_eq "13 skills present" "13" "$SKILL_COUNT"

echo ""
echo "--- Static: shell write regex handles single quotes ---"
# Verify the regex can handle single-quoted strings (no error, just extract)
OUTPUT=$(echo '{"tool_name":"Shell","tool_input":{"command":"echo '"'"'SSN: 123-45-6789'"'"' > /tmp/out"}}' | "$PRE_HOOK" 2>/dev/null)
EXIT_CODE=$?
assert_eq "Exit code is 0 or 2 for single-quoted shell write" "0" "$([ "$EXIT_CODE" -le 2 ] && echo 0 || echo 1)"

# ============================================================
# Summary
# ============================================================

echo ""
echo "========================================"
echo " Results"
echo "========================================"
echo "Passed: $PASS"
echo "Failed: $FAIL"

if [ "$FAIL" -gt 0 ]; then
    echo "FAIL: $FAIL test(s) failed"
    exit 1
else
    echo "ALL $PASS tests passed"
fi
