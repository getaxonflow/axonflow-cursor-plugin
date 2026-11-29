#!/usr/bin/env bash
# Plugin status — surfaces the client_id, endpoint and mode, and where to
# upgrade to Hosted Starter.
#
# Cursor does not run plugin code in a long-lived process, and the IDE has
# no command palette for plugin output. The natural surface is a script the
# user invokes from a terminal — directly, or via the /axonflow-status skill,
# which guides the agent to run this script in the integrated terminal.
#
# The paid plan is resolved by the server, not by this script. Plugin Pro
# (an `AXON-` licence token sent as X-License-Token) is retired: the plugin no
# longer reads AXONFLOW_LICENSE_TOKEN or ~/.config/axonflow/license-token.
# When either is still present the status block says once that it is retired
# and can be removed. This script never prints the token and never deletes
# user files.
#
# v1.5.0 terminology: the label is `client_id`; on-disk the field is still
# stored as `tenant_id` in ~/.config/axonflow/try-registration.json (kept
# for file-format compat with the installed base). Same value, new
# user-facing name. See CHANGELOG v1.5.0.
#
# Output is human-readable on stdout. The bare client_id is printed on a
# fenced "client_id:" line so callers can grep one value out without
# parsing the whole block.

set -uo pipefail

# Endpoint resolution mirrors pre-tool-check.sh: AXONFLOW_ENDPOINT wins,
# falls back to https://try.getaxonflow.com when neither AXONFLOW_ENDPOINT
# nor AXONFLOW_AUTH is set (community-saas mode).
if [ -z "${AXONFLOW_ENDPOINT:-}" ] && [ -z "${AXONFLOW_AUTH:-}" ]; then
  ENDPOINT="https://try.getaxonflow.com"
  MODE="community-saas"
else
  ENDPOINT="${AXONFLOW_ENDPOINT:-http://localhost:8080}"
  MODE="self-hosted"
fi

# AXONFLOW_CONFIG_DIR is a status-side override only. The rest of the plugin
# (community-saas-bootstrap.sh, recover-credentials.sh, pre-tool-check.sh)
# currently hardcodes ${HOME}/.config/axonflow, so setting AXONFLOW_CONFIG_DIR
# only changes where THIS script looks. Useful for test harnesses and for
# inspecting an alternate-HOME install; not a substitute for the canonical
# location.
CONFIG_DIR="${AXONFLOW_CONFIG_DIR:-${HOME}/.config/axonflow}"
REGISTRATION_FILE="${CONFIG_DIR}/hosted-cursor.json"
[ -e "$REGISTRATION_FILE" ] || REGISTRATION_FILE="${CONFIG_DIR}/try-registration.json"
RETIRED_TOKEN_FILE="${CONFIG_DIR}/license-token"
UPGRADE_URL="${AXONFLOW_UPGRADE_URL:-https://getaxonflow.com/pricing/}"

# client_id from the plugin link or legacy try-registration.json. The JSON field is still
# `tenant_id` on disk (file-format compat with existing installs from
# v1.4.0 and earlier); we read it under its old key but surface it under
# the new label. Falls back to a clear hint when missing so the user
# knows what to do (new installations link through the verified Portal;
# if the file was deleted, recovery re-mints it).
CLIENT_ID=""
TENANT_HINT=""
if [ -f "$REGISTRATION_FILE" ]; then
  if command -v jq >/dev/null 2>&1; then
    CLIENT_ID=$(jq -r '.tenant_id // empty' "$REGISTRATION_FILE" 2>/dev/null || true)
  else
    # jq not on PATH — best-effort grep fallback so status still works in
    # ultra-minimal shells. Returns empty string on no match.
    CLIENT_ID=$(grep -oE '"tenant_id"[[:space:]]*:[[:space:]]*"[^"]+"' "$REGISTRATION_FILE" 2>/dev/null \
      | head -1 | sed 's/.*"tenant_id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/')
  fi
fi
if [ -z "$CLIENT_ID" ]; then
  CLIENT_ID="(not registered)"
  TENANT_HINT="Lost your registration? Open https://portal.try.getaxonflow.com/hosted/start and run scripts/hosted-link.mjs; legacy users can run scripts/recover-credentials.sh"
fi

# Retired Plugin Pro licence token: detect only, never read the value, never
# delete the file.
RETIRED_TOKEN_SOURCES=""
if [ -n "${AXONFLOW_LICENSE_TOKEN:-}" ]; then
  RETIRED_TOKEN_SOURCES="AXONFLOW_LICENSE_TOKEN"
fi
if [ -e "$RETIRED_TOKEN_FILE" ]; then
  RETIRED_TOKEN_SOURCES="${RETIRED_TOKEN_SOURCES:+${RETIRED_TOKEN_SOURCES} and }${RETIRED_TOKEN_FILE}"
fi

cat <<EOF
AxonFlow Cursor plugin — status

  endpoint           ${ENDPOINT}
  mode               ${MODE}
  client_id:         ${CLIENT_ID}  (formerly tenant_id)
  registration file  ${REGISTRATION_FILE}
  tier               resolved by the AxonFlow server (ask the agent to call axonflow_get_tenant_id)
  upgrade            ${UPGRADE_URL}
EOF

if [ -n "$TENANT_HINT" ]; then
  printf '\n  hint: %s\n' "$TENANT_HINT"
fi

cat <<EOF

Hosted Starter is the paid Hosted plan: subscribe in the AxonFlow portal,
then link this installation with scripts/hosted-link.mjs.
EOF

if [ -n "$RETIRED_TOKEN_SOURCES" ]; then
  cat <<EOF

  note: retired licence token at ${RETIRED_TOKEN_SOURCES}
  Plugin Pro licence tokens are retired and are no longer read or sent; you can remove it.
EOF
fi

exit 0
