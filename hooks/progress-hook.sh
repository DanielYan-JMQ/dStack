#!/usr/bin/env bash
#
# Claude Code hook → eureka live progress (global; costs one file lookup when no run is active).
# eureka-setup links this file into ~/.claude/hooks/ and registers it for:
#   - PostToolUse      → heartbeat for the run (at most one per 15 s per session)
#   - UserPromptSubmit → resume, when the run was waiting on the user
#   - Stop             → wait on user (the tab that owns the run finished its turn)
#   - Notification     → wait on user (permission prompt or question)
# It acts only for a session bound by `progress run start`, or a child with EUREKA_RUN_ID set.
# Never blocks Claude: it always exits 0. Protocol: modules/progress/PROTOCOL.md.

SELF="$(python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "${BASH_SOURCE[0]}" 2>/dev/null)"
python3 "$(dirname "$(dirname "$SELF")")/bin/progress" hook >/dev/null 2>&1
exit 0
