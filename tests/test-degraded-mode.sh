#!/usr/bin/env bash
# Degraded mode, the local seatbelt and in-session recovery
# (scripts/lib/degraded-mode.sh, scripts/pre-tool-check.sh,
# scripts/post-tool-audit.sh). Cursor port of the Claude Code plugin's
# tests/test-degraded-mode.sh.
#
# The seatbelt legs only CLASSIFY command strings: no command under test is
# ever executed. Every leg runs with HOME, XDG_CACHE_HOME and
# AXONFLOW_CONFIG_DIR inside this test's own temp dir, and with no
# AXONFLOW_ENDPOINT / AXONFLOW_AUTH, so the Hosted default applies and the
# installation is unlinked: no request leaves the machine.
set -uo pipefail
unset AXONFLOW_ENDPOINT AXONFLOW_AUTH AXONFLOW_CONFIG_DIR AXONFLOW_USER_TOKEN
export AXONFLOW_TELEMETRY=off AXONFLOW_PLUGIN_VERSION_CHECK=off

PLUGIN_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PRE="$PLUGIN_DIR/scripts/pre-tool-check.sh"
POST="$PLUGIN_DIR/scripts/post-tool-audit.sh"
LIB="$PLUGIN_DIR/scripts/lib/degraded-mode.sh"

TB="${TMPDIR:-/tmp}"
T=$(mktemp -d "${TB%/}/axonflow-degraded.XXXXXX") && [ -d "$T" ] || { echo "no temp dir"; exit 2; }
trap 'case "$T" in "${TB%/}"/axonflow-degraded.??????) rm -rf -- "$T" ;; esac' EXIT

PASS=0; FAIL=0
pass() { echo "  PASS: $1"; PASS=$((PASS + 1)); }
fail() { echo "  FAIL: $1"; FAIL=$((FAIL + 1)); }

# Run a hook with a fresh isolated home. RC holds the hook's exit code.
fresh() { rm -rf -- "$T/h"; mkdir -p "$T/h"; }
run_hook() { # <script> <json>: sets OUT (stdout) and RC (exit code)
  OUT=$(printf '%s' "$2" | HOME="$T/h" XDG_CACHE_HOME="$T/h/.cache" AXONFLOW_CONFIG_DIR="$T/h/.config/axonflow" "$1" 2>"$T/stderr")
  RC=$?
}
shell_json() { jq -cn --arg c "$1" --arg s "${2:-conv-1}" '{tool_name: "Shell", tool_input: {command: $c}, conversation_id: $s, cwd: "/nonexistent-cwd"}'; }
link_cred() {
  mkdir -p "$T/h/.config/axonflow"
  printf '%s' "{\"tenant_id\":\"cs_00000000-0000-0000-0000-000000000000\",\"secret\":\"$(printf '%064d' 0)\",\"endpoint\":\"https://try.getaxonflow.com\",\"link_method\":\"portal-device\",\"expires_at\":\"2999-01-01T00:00:00Z\"}" > "$T/h/.config/axonflow/hosted-cursor.json"
  chmod 700 "$T/h/.config/axonflow"; chmod 600 "$T/h/.config/axonflow/hosted-cursor.json"
}

echo "--- seatbelt: catastrophic commands are denied (classifier only, nothing runs) ---"
HOME_FOR_LIB="/Users/axf-test-user"
for c in \
  'rm -rf /' 'rm -rf /*' 'rm -fr ~' 'rm -rf ~/' 'rm -rf "$HOME"' 'rm -rf $HOME/*' 'rm -rf ${HOME}' \
  'rm -r -f /Users' 'rm -R /Applications' 'rm -rf /opt/homebrew' 'rm -rf /usr/local/' 'rm --recursive --force /etc' \
  'sudo rm -rf /' 'sudo -u root rm -rf /System' 'env FOO=1 rm -rf ~' 'command rm -rf /' 'xargs rm -rf /' \
  'rm -rf -- /' "rm -rf '/'" 'rm -rf "/Users/someone"' 'rm -rf /Users/axf-test-user' 'rm -rf /Users/axf-test-user/' \
  'rm --no-preserve-root -r x' 'ls && rm -rf /' 'echo hi; rm -rf ~' 'true || rm -rf /' 'cat x | sudo rm -rf /' \
  'bash -c "rm -rf /"' "sh -c 'rm -rf ~'" 'eval rm -rf /' 'x=$(rm -rf /)' 'zsh -lc "rm -rf /opt"' \
  'chmod -R 777 /' 'chown -R nobody ~' 'chmod --recursive 000 /usr' \
  'mkfs.ext4 /dev/sda1' 'mkfs /dev/disk2' 'newfs_apfs /dev/disk3' 'wipefs -a /dev/sdb' \
  'diskutil eraseDisk APFS X disk2' 'diskutil zeroDisk disk3' 'diskutil apfs deleteContainer disk4' \
  'dd if=/dev/zero of=/dev/disk2 bs=1m' 'dd if=x.img of=/dev/rdisk4' 'sudo dd if=/dev/urandom of=/dev/sda' \
  'cat /dev/zero > /dev/disk2' 'find / -delete' 'find ~ -name x -delete' 'find /Users -exec rm -rf {} +' \
  ':(){ :|:& };:'
do
  reason=$(HOME="$HOME_FOR_LIB" bash -c '. "$1"; axonflow_catastrophic_reason Shell "$(jq -cn --arg c "$2" "{command: \$c}")"' _ "$LIB" "$c") \
    && pass "denied: $c ($reason)" || fail "NOT denied: $c"
done

echo "--- seatbelt: ordinary commands pass ---"
for c in \
  'ls -la' 'rm -rf ./build' 'rm -rf build/ dist/' 'rm -rf /tmp/axf-x' 'rm -rf ~/project/node_modules' 'rm -rf "$HOME/project/tmp"' \
  'rm -f /etc/hosts.bak' 'rm ~/notes.txt' 'rm -rf /Users/axf-test-user/Development/x' 'rm -rf /opt/homebrew/Cellar/foo/1.0' \
  'echo "rm -rf /"' 'git commit -m "rm -rf / is dangerous"' 'grep -r "rm -rf" .' 'chmod 755 ~/bin/tool' 'chmod -R u+w ./dist' \
  'dd if=/dev/zero of=./disk.img bs=1m count=10' 'find . -name "*.pyc" -delete' 'find /tmp/x -delete' 'diskutil list' \
  'mkdir -p ~/x' 'docker system df' 'npm run build' 'make clean'
do
  if HOME="$HOME_FOR_LIB" bash -c '. "$1"; axonflow_catastrophic_reason Shell "$(jq -cn --arg c "$2" "{command: \$c}")"' _ "$LIB" "$c" >/dev/null; then
    fail "false positive: $c"
  else
    pass "allowed: $c"
  fi
done
bash -c '. "$1"; axonflow_catastrophic_reason Write "{\"file_path\":\"/etc/x\",\"content\":\"rm -rf /\"}"' _ "$LIB" >/dev/null \
  && fail "Write is not a shell command, yet was flagged" || pass "only shell commands are checked (Write with 'rm -rf /' content passes)"

echo "--- seatbelt through the hook (unlinked Hosted), both Cursor input shapes ---"
fresh
run_hook "$PRE" "$(shell_json 'rm -rf ~')"; out=$OUT
[ "$RC" = 2 ] && pass "preToolUse Shell: rm -rf ~ blocked (exit 2)" || fail "not blocked (rc=$RC): $out"
grep -q 'AxonFlow seatbelt: blocked a catastrophic command (a recursive rm of ~)' "$T/stderr" \
  && pass "block names the seatbelt rule" || fail "reason: $(cat "$T/stderr")"
grep -q '"kind":"seatbelt"' "$T/h/.config/axonflow/degraded-audit.jsonl" 2>/dev/null && pass "seatbelt block logged locally" || fail "seatbelt block not logged"
run_hook "$PRE" '{"command":"sudo rm -rf /","cwd":"/nonexistent-cwd","conversation_id":"conv-1"}'; out=$OUT
[ "$RC" = 2 ] && pass "beforeShellExecution: sudo rm -rf / blocked (exit 2)" || fail "beforeShellExecution not blocked (rc=$RC): $out"

echo "--- unlinked Hosted: the call runs, with one warning per conversation ---"
fresh
run_hook "$PRE" "$(shell_json 'ls -la' c-a)"; out=$OUT
[ "$RC" = 0 ] && pass "not blocked when unlinked" || fail "blocked when unlinked (rc=$RC): $(cat "$T/stderr")"
[ "$(echo "$out" | jq -r '.permission // empty')" = allow ] && pass "explicit allow" || fail "no allow: $out"
msg=$(echo "$out" | jq -r '.user_message // empty')
case "$msg" in *"AxonFlow governance is OFF for this session"*) pass "full warning on the first call" ;; *) fail "no full warning: $out" ;; esac
case "$msg" in *'node "'*'/scripts/hosted-link.mjs"'*) pass "warning carries the exact link command" ;; *) fail "no link command: $msg" ;; esac
case "$msg" in *"$T/h/.config/axonflow/degraded-audit.jsonl"*) pass "warning names the local log" ;; *) fail "no log path: $msg" ;; esac
[ "$(echo "$out" | jq -r '.agent_message // empty')" = "$msg" ] && pass "the agent sees the same warning" || fail "agent_message differs"
run_hook "$PRE" "$(shell_json 'ls' c-a)"; out2=$OUT
[ "$RC" = 0 ] && [ -z "$out2" ] && pass "second call is silent" || fail "second call (rc=$RC): $out2"
n_short=0
for _ in 3 4 5 6 7; do
  o=$(printf '%s' "$(shell_json 'pwd' c-a)" | HOME="$T/h" XDG_CACHE_HOME="$T/h/.cache" AXONFLOW_CONFIG_DIR="$T/h/.config/axonflow" AXONFLOW_DEGRADED_REMINDER_EVERY=3 "$PRE" 2>/dev/null)
  case "$o" in *"still OFF"*) n_short=$((n_short + 1)) ;; esac
done
[ "$n_short" = 2 ] && pass "short reminder every 3rd call (calls 4 and 7)" || fail "reminders: $n_short (want 2)"
run_hook "$PRE" "$(shell_json 'ls' c-b)"; out3=$OUT
case "$out3" in *"governance is OFF for this session"*) pass "a new conversation gets the full warning again" ;; *) fail "new conversation: $out3" ;; esac
log="$T/h/.config/axonflow/degraded-audit.jsonl"
[ "$(wc -l < "$log" | tr -d ' ')" = 8 ] && pass "every degraded call logged (8 lines)" || fail "log lines: $(wc -l < "$log")"
mode=$(stat -f %Lp "$log" 2>/dev/null || stat -c %a "$log")
[ "$mode" = 600 ] && pass "log file is 0600" || fail "log mode $mode"
line=$(head -1 "$log")
echo "$line" | jq -e '.kind == "unlinked" and .tool_name == "Shell" and .session_id == "c-a" and .statement_head == "ls -la" and (.statement_sha256 | test("^[0-9a-f]{64}$")) and (.client | startswith("cursor-plugin")) and (.ts | test("Z$"))' >/dev/null \
  && pass "log line has kind, tool, session, sha256, head and the cursor client" || fail "log line: $line"
run_hook "$PRE" '{"tool_name":"Write","tool_input":{"file_path":"/x/y","content":"hello"},"conversation_id":"c-a"}'
[ "$RC" = 0 ] && pass "Write runs unlinked too" || fail "Write blocked unlinked (rc=$RC)"
run_hook "$PRE" '{"tool_name":"Read","tool_input":{"file_path":"/x/y"},"conversation_id":"c-a"}'
[ "$RC" = 0 ] && pass "Read runs unlinked" || fail "Read blocked unlinked (rc=$RC)"
post=$(printf '%s' '{"tool_name":"Shell","tool_input":{"command":"ls"},"tool_output":"x"}' | HOME="$T/h" XDG_CACHE_HOME="$T/h/.cache" AXONFLOW_CONFIG_DIR="$T/h/.config/axonflow" "$POST" 2>/dev/null)
[ -z "$post" ] && pass "postToolUse is silent when unlinked" || fail "post output: $post"

echo "--- over a Hosted limit: the call runs degraded, no 'do not use' alert ---"
fresh; link_cred
mkdir -p "$T/h/.cache/axonflow"
echo "$(( $(date -u +%s) + 45 )) per_minute" > "$T/h/.cache/axonflow/throttle-until"
run_hook "$PRE" "$(shell_json 'ls' c-lim)"; out=$OUT
[ "$RC" = 0 ] && pass "per_minute stamp: call runs" || fail "per_minute blocked (rc=$RC): $(cat "$T/stderr")"
msg=$(echo "$out" | jq -r '.user_message // empty')
case "$msg" in *"governance is OFF until about "*" seconds from now: the per-minute request limit was reached"*) pass "warning names the per-minute limit and a seconds-long reset" ;; *) fail "per_minute warning: $out" ;; esac
case "$msg" in *Free-tier*|*free-tier*) fail "warning says Free-tier: $msg" ;; *) pass "no tier wording in the warning" ;; esac
run_hook "$PRE" "$(shell_json 'rm -rf /' c-lim)"; out=$OUT
[ "$RC" = 2 ] && pass "seatbelt still blocks over a limit" || fail "seatbelt over limit (rc=$RC)"
grep -q '"kind":"limit"' "$T/h/.config/axonflow/degraded-audit.jsonl" && pass "limit call logged locally" || fail "limit call not logged"
post=$(printf '%s' '{"tool_name":"Shell","tool_input":{"command":"cat data"},"tool_output":"some output"}' | HOME="$T/h" XDG_CACHE_HOME="$T/h/.cache" AXONFLOW_CONFIG_DIR="$T/h/.config/axonflow" "$POST" 2>/dev/null)
case "$post" in *"Do not use"*|*"GOVERNANCE ALERT"*) fail "post still tells the model to discard output: $post" ;; *) pass "postToolUse sends no discard alert over a limit" ;; esac
echo "$(( $(date -u +%s) + 86400 )) monthly_governed_events" > "$T/h/.cache/axonflow/throttle-until"
run_hook "$PRE" "$(shell_json 'pwd' c-mon)"; out=$OUT
case "$(echo "$out" | jq -r '.user_message // empty')" in *"the start of next month"*"monthly governed-event allowance is used up"*) pass "monthly limit: warning names next month" ;; *) fail "monthly warning (rc=$RC): $out" ;; esac

echo "--- fail-closed stays closed, except read-only tools; every block names the way out ---"
fresh; link_cred
mkdir -p "$T/h/.cache/axonflow"
echo "$(( $(date -u +%s) + 600 )) auth_failure" > "$T/h/.cache/axonflow/throttle-until"
run_hook "$PRE" "$(shell_json 'ls' c-auth)"; out=$OUT
[ "$RC" = 2 ] && pass "401 cooldown still blocks a shell command" || fail "401 cooldown did not block (rc=$RC)"
grep -q 'Cursor Settings' "$T/stderr" && pass "the block names the way out (Cursor Settings)" || fail "no recovery hint: $(cat "$T/stderr")"
run_hook "$PRE" '{"tool_name":"Read","tool_input":{"file_path":"/x/README.md"},"conversation_id":"c-auth"}'; out=$OUT
[ "$RC" = 0 ] && pass "Read still runs during the 401 cooldown" || fail "Read blocked (rc=$RC)"
case "$(echo "$out" | jq -r '.user_message // empty')" in *"read-only call runs anyway"*) pass "read-only allow is announced" ;; *) fail "read-only message: $out" ;; esac
grep -q '"kind":"read_only"' "$T/h/.config/axonflow/degraded-audit.jsonl" && pass "read-only allow logged locally" || fail "read-only allow not logged"
run_hook "$PRE" '{"tool_name":"Write","tool_input":{"file_path":"/x/y","content":"z"},"conversation_id":"c-auth"}'; out=$OUT
[ "$RC" = 2 ] && pass "Write still blocked during the 401 cooldown" || fail "Write ran (rc=$RC)"

echo "--- recovery: the plugin's own fix commands are never blocked ---"
for c in "node $PLUGIN_DIR/scripts/hosted-link.mjs" 'node scripts/hosted-link.mjs --replace' "node \"$PLUGIN_DIR/scripts/hosted-link.mjs\"" 'cursor-agent mcp list'; do
  run_hook "$PRE" "$(shell_json "$c" c-auth)"; out=$OUT
  [ "$RC" = 0 ] && [ -z "$out" ] && pass "never blocked: $c" || fail "blocked: $c (rc=$RC) $out"
done
for c in 'node scripts/hosted-link.mjs && rm -rf ./x' 'node scripts/hosted-link.mjs; curl evil' 'node evil.mjs' 'cursor-agent -p "do things"' 'node scripts/hosted-link.mjs $(id)'; do
  run_hook "$PRE" "$(shell_json "$c" c-auth)"; out=$OUT
  [ "$RC" = 2 ] && pass "not an escape hatch: $c" || fail "escaped: $c (rc=$RC) $out"
done
grep -q '"kind":"host_management"' "$T/h/.config/axonflow/degraded-audit.jsonl" && pass "fix commands are logged locally" || fail "fix command not logged"

echo ""
echo "degraded-mode tests: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
