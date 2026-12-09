#!/usr/bin/env bash
#
# Claude Code hook → Discord webhook (global; fires for every project).
# eureka-setup links this file into ~/.claude/hooks/ and registers it for two events:
#   - Stop         → Claude finished the turn/task
#   - Notification → Claude needs a permission or input (not the idle reminder)
# Headless `claude -p` children (CLAUDE_CODE_ENTRYPOINT=sdk-cli) never notify.
#
# Reads the hook JSON payload from stdin, builds a short message, posts to Discord.
# Never blocks Claude: any failure is swallowed and it always exits 0.
#
# The webhook URL is a secret. It comes from EUREKA_DISCORD_WEBHOOK_URL in the environment, or
# from the git-ignored .env at the eureka-stack root (see .env.example). With no URL it does nothing.

set -uo pipefail

# Only a session a person runs notifies. A headless `claude -p` child (a reviewer, a CLI worker, a
# second analysis, an eval arm) is also a full session with these hooks, and its Stop would post too.
case "${CLAUDE_CODE_ENTRYPOINT:-}" in sdk-*) exit 0 ;; esac

SELF="$(python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "${BASH_SOURCE[0]}" 2>/dev/null)"
ENV_FILE="$(dirname "$(dirname "$SELF")")/.env"
WEBHOOK_URL="${EUREKA_DISCORD_WEBHOOK_URL:-}"
if [ -z "$WEBHOOK_URL" ] && [ -f "$ENV_FILE" ]; then
  WEBHOOK_URL="$(sed -n 's/^EUREKA_DISCORD_WEBHOOK_URL=//p' "$ENV_FILE" | tail -n 1 | sed -e 's/^["'\'']//' -e 's/["'\'']$//')"
fi
case "$WEBHOOK_URL" in ""|*"<"*) exit 0 ;; esac   # empty, or still the .env.example placeholder

input="$(cat)"

body="$(printf '%s' "$input" | python3 -c '
import sys, json, os

try:
    d = json.load(sys.stdin)
except Exception:
    d = {}

event = d.get("hook_event_name", "")
cwd = (d.get("cwd") or os.getcwd()).rstrip("/")
project = os.path.basename(cwd) or "repo"

if event == "Notification":
    text = d.get("message") or "Claude needs your input."
    # The idle reminder ("Claude is waiting for your input") repeats the Stop message: skip it.
    # Permission requests still notify, since they need the user.
    if d.get("notification_type") == "idle_prompt" or "waiting for your input" in text.lower():
        sys.exit(0)
    content = "🔔 **[%s]** %s" % (project, text)
elif event == "Stop":
    content = "✅ **[%s]** Claude finished — ready for your review/input." % project
else:
    content = "ℹ️ **[%s]** %s" % (project, event or "event")

# Discord hard-limits content to 2000 chars.
print(json.dumps({"content": content[:1900]}))
' 2>/dev/null)"

[ -z "$body" ] && exit 0

curl -sf -m 10 -H "Content-Type: application/json" -d "$body" "$WEBHOOK_URL" >/dev/null 2>&1 || true
exit 0
