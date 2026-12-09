#!/usr/bin/env bash
#
# Claude Code hook → copy the conversation of every session into the record folder.
# eureka-setup links this file into ~/.claude/hooks/ and registers it for:
#   - Stop          → copy the new part of this session (your messages and the AI's visible replies)
#   - SessionEnd    → the same, for the last turn
#   - SessionStart  → sweep every transcript, for sessions where a hook did not run
# The copy runs in the background, so Claude never waits for it. It does nothing when
# EUREKA_RECORD_ROOT is not set, or when EUREKA_RECORD=0. It always exits 0.
# Module doc: modules/record/README.md.

SELF="$(python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "${BASH_SOURCE[0]}" 2>/dev/null)"
python3 "$(dirname "$(dirname "$SELF")")/modules/record/record.py" hook >/dev/null 2>&1
exit 0
