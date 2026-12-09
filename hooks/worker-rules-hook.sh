#!/usr/bin/env bash
#
# Claude Code SubagentStart hook → give every in-process subagent the worker rules.
#
# run-model.sh adds modules/worker/worker.md to every CLI worker (codex, agy, claude -p). Subagents
# that a session starts with the Agent tool never go through it. This hook returns worker.md as
# additionalContext, which Claude Code adds to the subagent's own context before its first prompt.
#
# Why SubagentStart and not PreToolUse: a PreToolUse hook that changes the Agent call's prompt is
# refused in auto mode ("a hook changed this call's input after auto mode reviewed it"), unless the
# hook also approves the call itself. SubagentStart changes no tool input, so auto mode has nothing
# to refuse, and no permission decision is made here.
#
# It cannot block a subagent (Claude Code does not allow that for this event). When worker.md is
# missing or does not start with the marker, it exits 1 with the reason on stderr, which Claude Code
# shows as a hook error, and the subagent starts without the rules. EUREKA_WORKER_RULES=0 turns it off.

[ "${EUREKA_WORKER_RULES:-1}" = "0" ] && exit 0
SELF="$(python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "${BASH_SOURCE[0]}" 2>/dev/null)"
[ -n "$SELF" ] || { echo "eureka worker-rules hook: cannot find its own path" >&2; exit 1; }
WORKER_FILE="${EUREKA_WORKER_FILE:-$(dirname "$(dirname "$SELF")")/modules/worker/worker.md}"
EUREKA_WORKER_FILE="$WORKER_FILE" python3 -c '
import json, os, sys
MARK = "<!-- eureka:worker-rules -->"
try:
    event = json.load(sys.stdin)
except Exception:
    sys.exit(0)                      # input it cannot parse: do nothing
if not isinstance(event, dict) or event.get("hook_event_name", "SubagentStart") != "SubagentStart":
    sys.exit(0)
path = os.environ["EUREKA_WORKER_FILE"]
try:
    rules = open(path, encoding="utf-8").read().rstrip("\n")
    if rules.split("\n", 1)[0] != MARK:
        raise ValueError("its first line is not the marker")
except Exception as exc:
    sys.stderr.write("eureka worker-rules hook: cannot use %s (%s). This subagent starts without the "
                     "worker rules. Fix the eureka repo path, or set EUREKA_WORKER_RULES=0.\n" % (path, exc))
    sys.exit(1)
print(json.dumps({"hookSpecificOutput": {
    "hookEventName": "SubagentStart",
    "additionalContext": rules,
}}))
'
