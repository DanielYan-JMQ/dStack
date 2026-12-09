#!/usr/bin/env bash
#
# Live probe (one small model call per run): does an Agent-tool subagent really get the worker
# rules from the SubagentStart hook? Not part of tests/run.sh, because it spends a model call.
#
#   tests/probe-worker-hook.sh                      # default permission mode, registered hooks
#   tests/probe-worker-hook.sh --mode auto          # one permission mode
#   tests/probe-worker-hook.sh --settings FILE      # extra settings (to try a hook before setup)
#   tests/probe-worker-hook.sh --off                # EUREKA_WORKER_RULES=0: expect NO rules
#   tests/probe-worker-hook.sh --prefer personal    # the personal account (claude-dispatch order)
#   tests/probe-worker-hook.sh --type Explore       # another subagent type (default general-purpose)
#   tests/probe-worker-hook.sh --via-run-model      # the parent is a run-model.sh worker, so its own
#                                                   # prompt already holds the rules: the subagent
#                                                   # must still get exactly one copy
#
# It starts `claude -p` through claude-dispatch in a fresh folder, asks it to start one subagent,
# and reads the transcripts. The parent's own reply is not trusted. The checks:
#   1. exactly one subagent transcript exists
#   2. exactly one injection, and the rules are in the subagent system message
#   3. the subagent quotes rule 5 from its own context (it really reads the rules)
#   4. the parent transcript holds no copy of the rules text (only the subagent gets them)
set -uo pipefail
MODE="" ; SETTINGS="" ; OFF=0 ; PREFER="" ; TYPE="general-purpose" ; VIA=0
while [ $# -gt 0 ]; do
  case "$1" in
    --mode) MODE="$2"; shift 2;;
    --settings) SETTINGS="$2"; shift 2;;
    --off) OFF=1; shift;;
    --prefer) PREFER="$2"; shift 2;;
    --type) TYPE="$2"; shift 2;;
    --via-run-model) VIA=1; shift;;
    *) echo "unknown arg: $1" >&2; exit 2;;
  esac
done
[ "$OFF" = 1 ] && [ "$VIA" = 1 ] && { echo "--off turns off run-model.sh too: do not combine it with --via-run-model" >&2; exit 2; }
DISPATCH="$HOME/.claude/bin/claude-dispatch"
MARK="<!-- eureka:worker-rules -->"
RULE5="No one is there to answer a question"
TOKEN="probe$$x$RANDOM"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/worker-probe.XXXXXX")"
WORK="$(cd "$WORK" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
fail=0
ok()  { echo "  ok: $1"; }
bad() { echo "  FAIL: $1"; fail=1; }

args=(-p --model claude-haiku-5-5)
[ -n "$MODE" ] && args+=(--permission-mode "$MODE")
[ -n "$SETTINGS" ] && args+=(--settings "$SETTINGS")
[ -n "$PREFER" ] && args+=(--dispatch-prefer "$PREFER")
env_off=()
[ "$OFF" = 1 ] && env_off=(EUREKA_WORKER_RULES=0)
echo "== probe: mode=${MODE:-default} settings=${SETTINGS:-registered} off=$OFF prefer=${PREFER:-company} type=$TYPE via-run-model=$VIA"
RUNNER=("$DISPATCH" "${args[@]}")
if [ "$VIA" = 1 ]; then
  RUNNER=("$(cd "$(dirname "$0")/.." && pwd)/bin/run-model.sh" --cmd "$(printf '%q ' "$DISPATCH" "${args[@]}")")
fi
printf '%s' "Call the Agent tool exactly once, with subagent_type $TYPE, description \"probe\", and this prompt: \"Use no tools. Look only at the instructions you were given. If they contain a section titled Worker rules, copy its rule 5 word for word. If not, write NONE. End your reply with the word $TOKEN.\" Then print the subagent's reply verbatim." \
  | (cd "$WORK" && env ${env_off[@]+"${env_off[@]}"} "${RUNNER[@]}") > "$WORK/out.txt" 2> "$WORK/err.txt"
rc=$?
echo "  parent exit $rc, $(grep -o 'used the [a-z]* account' "$WORK/err.txt" | tail -n 1)"
[ $rc -eq 0 ] || { bad "parent failed"; tail -n 5 "$WORK/err.txt" "$WORK/out.txt"; exit 1; }

# Transcripts: <profile>/projects/<folder path with every non-alphanumeric char as "-">/<session>.jsonl,
# and that session's subagents in <session>/subagents/agent-*.jsonl.
slug="$(python3 -c 'import re, sys; print(re.sub(r"[^A-Za-z0-9]", "-", sys.argv[1]))' "$WORK")"
pdir=""
for base in "$HOME/.claude/projects" "$HOME/.claude-personal/projects"; do
  [ -d "$base/$slug" ] && pdir="$base/$slug"
done
[ -n "$pdir" ] || { bad "no transcript folder for $WORK"; exit 1; }
trap 'rm -rf "$WORK" "$pdir"' EXIT     # the probe session transcripts are throwaway too
parent="$(ls -t "$pdir"/*.jsonl 2>/dev/null | head -n 1)"
subs=( "$pdir"/*/subagents/agent-*.jsonl )
[ -e "${subs[0]}" ] || subs=()
[ "${#subs[@]}" -eq 1 ] && ok "one subagent transcript" || bad "${#subs[@]} subagent transcripts (want 1)"
[ "${#subs[@]}" -ge 1 ] || { tail -n 5 "$WORK/out.txt"; exit 1; }
sub="${subs[0]}"

# One injection shows up as: the hook's logged stdout, one hook_additional_context attachment, and
# the API request whose system message carries it. Count the attachments (the real injections) and
# check that the system message of a request holds the rules.
read -r marks sysmarks <<<"$(python3 - "$sub" <<'EOF2'
import json, sys
att = sysm = 0
for line in open(sys.argv[1]):
    if "eureka:worker-rules" not in line: continue
    try: m = json.loads(line)
    except Exception: continue
    a = m.get("attachment") or {}
    if a.get("type") == "hook_additional_context" and "eureka:worker-rules" in json.dumps(a.get("content")):
        att += 1
    msg = m.get("message") or {}
    if m.get("type") == "api-request-blob" and msg.get("role") == "system" and "eureka:worker-rules" in json.dumps(msg):
        sysm += 1
print(att, sysm)
EOF2
)"
reply="$(python3 - "$sub" "$TOKEN" <<'EOF'
import json, sys
# The last assistant text of the subagent that holds the token.
last = ""
for line in open(sys.argv[1]):
    try: m = json.loads(line)
    except Exception: continue
    if m.get("type") != "assistant": continue
    for c in m.get("message", {}).get("content", []):
        if not isinstance(c, dict): continue
        # A subagent answers in a text block, or only through its hand-back tool call.
        text = c.get("text", "") if c.get("type") == "text" else ""
        if c.get("type") == "tool_use" and isinstance(c.get("input"), dict):
            text = str(c["input"].get("message", ""))
        if sys.argv[2] in text:
            last = text
print(last)
EOF
)"
pmarks="$(python3 - "$parent" <<'EOF'
import json, sys
# Lines of the parent transcript that hold the marker (rules text in its context).
n = 0
for line in open(sys.argv[1]):
    if "eureka:worker-rules" not in line: continue
    try: m = json.loads(line)
    except Exception: continue
    n += 1
print(n)
EOF
)"
echo "  subagent reply: $(printf '%s' "$reply" | tr '\n' ' ' | cut -c1-200)"
if [ "$OFF" = 1 ]; then
  [ "$marks" = 0 ] && [ "$sysmarks" = 0 ] && ok "no injection with the rules off" || bad "injection found with the rules off ($marks, $sysmarks)"
  printf '%s' "$reply" | grep -q "NONE" && ok "subagent reports no Worker rules section" || bad "subagent still sees rules with the rules off"
else
  [ "$marks" = 1 ] && ok "one hook_additional_context injection" || bad "$marks injections (want 1)"
  [ "$sysmarks" -ge 1 ] && ok "the rules are in the subagent system message" || bad "the rules never reached a system message"
  printf '%s' "$reply" | grep -qF "$RULE5" && ok "subagent quotes rule 5 from its context" || bad "subagent did not quote rule 5"
fi
if [ "$VIA" = 1 ]; then
  [ "$pmarks" -ge 1 ] && ok "parent holds the rules from run-model.sh ($pmarks lines), as expected" || bad "run-model.sh parent has no rules"
else
  [ "$pmarks" = 0 ] && ok "parent transcript holds no copy of the rules" || bad "parent transcript has $pmarks lines with the marker"
fi
exit $fail
