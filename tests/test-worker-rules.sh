#!/usr/bin/env bash
#
# Offline tests: modules/worker/worker.md reaches every worker, once.
#   - run-model.sh puts it before every CLI worker's prompt
#   - codex-review.sh does the same for the outside reviewer
#   - hooks/worker-rules-hook.sh gives Agent-tool subagents the same text (SubagentStart context)
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
RUN="$ROOT/bin/run-model.sh"
HOOK="$ROOT/hooks/worker-rules-hook.sh"
RULES="$ROOT/modules/worker/worker.md"
MARK="<!-- eureka:worker-rules -->"
rc=0
ok()  { echo "  ok: $1"; }
bad() { echo "  FAIL: $1"; rc=1; }
unset EUREKA_WORKER_RULES EUREKA_WORKER_FILE
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

[ "$(head -n 1 "$RULES")" = "$MARK" ] && ok "worker.md starts with the marker line" || bad "worker.md lost its marker line"

# ---- run-model.sh ----
out="$(printf 'TASK' | "$RUN" --cmd cat)"
[ "$(printf '%s\n' "$out" | head -n 1)" = "$MARK" ] && [ "$(printf '%s\n' "$out" | tail -n 1)" = "TASK" ] \
  && ok "run-model.sh puts the rules before the prompt" || bad "run-model.sh did not prepend the rules"
[ "$(printf '%s\n' "$out" | grep -cF "$MARK")" = "1" ] && ok "the rules appear once" || bad "rules appear more than once"
printf 'TASK' > "$T/p.txt"
out2="$("$RUN" --cmd cat --prompt-file "$T/p.txt")"
[ "$out" = "$out2" ] && ok "stdin and --prompt-file give the same bytes (stable cache prefix)" || bad "stdin and file prompts differ"
[ "$(cat "$T/p.txt")" = "TASK" ] && ok "the caller's prompt file is not changed" || bad "prompt file was rewritten"
out="$(printf 'diff:\n+%s\nTASK' "$MARK" | "$RUN" --cmd cat)"
[ "$(printf '%s\n' "$out" | head -n 1)" = "$MARK" ] && ok "a marker quoted in the body does not turn the rules off" || bad "a quoted marker suppressed the rules"
printf '' | "$RUN" --cmd cat >/dev/null 2>&1; [ $? -eq 1 ] && ok "an empty prompt fails, not a rules-only call" || bad "empty prompt not caught"
out="$(printf '%s\nTASK' "$MARK" | "$RUN" --cmd cat)"
[ "$(printf '%s\n' "$out" | grep -cF "$MARK")" = "1" ] && ok "a prompt that holds the marker is sent unchanged" || bad "rules added twice"
[ "$(printf 'TASK' | "$RUN" --cmd cat --no-worker-rules)" = "TASK" ] && ok "--no-worker-rules skips them" || bad "--no-worker-rules ignored"
[ "$(printf 'TASK' | EUREKA_WORKER_RULES=0 "$RUN" --cmd cat)" = "TASK" ] && ok "EUREKA_WORKER_RULES=0 skips them" || bad "EUREKA_WORKER_RULES=0 ignored"
printf 'TASK' | EUREKA_WORKER_FILE="$T/missing.md" "$RUN" --cmd cat >/dev/null 2>&1
[ $? -eq 1 ] && ok "a missing rules file fails the call" || bad "a missing rules file must fail, not skip"
printf 'no marker\n' > "$T/nomark.md"
printf 'TASK' | EUREKA_WORKER_FILE="$T/nomark.md" "$RUN" --cmd cat >/dev/null 2>&1
[ $? -eq 1 ] && ok "a rules file without the marker fails the call" || bad "a rules file without the marker was sent"
out="$("$RUN" --cmd 'cat {prompt_file}' --prompt-file "$T/p.txt")"
[ "$(printf '%s\n' "$out" | head -n 1)" = "$MARK" ] && ok "{prompt_file} CLIs (agy) get the rules too" || bad "{prompt_file} mode lost the rules"

# A usage-limit fallback re-sends the same prompt: the rules arrive once, on the answering call.
cat > "$T/presets.json" <<'JSON'
{"presets": {"lim": {"cmd": "cat >/dev/null; echo 'You have hit your usage limit'", "claude": false},
             "ok":  {"cmd": "cat", "claude": true}},
 "fallbacks": {"lim": ["ok"]}}
JSON
out="$(printf 'TASK' | AGORA_PRESETS="$T/presets.json" "$RUN" --preset lim 2>/dev/null)"
[ "$(printf '%s\n' "$out" | grep -cF "$MARK")" = "1" ] && [ "$(printf '%s\n' "$out" | head -n 1)" = "$MARK" ] \
  && ok "the fallback call gets the rules once" || bad "fallback lost or doubled the rules"

# ---- codex-review.sh (a fake codex that echoes its stdin) ----
mkdir -p "$T/bin"; printf '#!/bin/sh\ncat\n' > "$T/bin/codex"; chmod +x "$T/bin/codex"
out="$(printf 'REVIEW' | PATH="$T/bin:$PATH" "$ROOT/bin/codex-review")"
[ "$(printf '%s\n' "$out" | head -n 1)" = "$MARK" ] && [ "$(printf '%s\n' "$out" | tail -n 1)" = "REVIEW" ] \
  && ok "codex-review puts the rules before the prompt" || bad "codex-review did not prepend the rules"
out="$(PATH="$T/bin:$PATH" "$ROOT/bin/codex-review" "$T/p.txt")"
[ "$(printf '%s\n' "$out" | grep -cF "$MARK")" = "1" ] && ok "codex-review with a prompt file adds them once" || bad "codex-review file mode wrong"

out="$(printf 'diff:\n+%s\nREVIEW' "$MARK" | PATH="$T/bin:$PATH" "$ROOT/bin/codex-review")"
[ "$(printf '%s\n' "$out" | head -n 1)" = "$MARK" ] && ok "codex-review: a quoted marker does not turn the rules off" || bad "codex-review: quoted marker suppressed the rules"
out="$(printf '%s\nREVIEW' "$MARK" | PATH="$T/bin:$PATH" "$ROOT/bin/codex-review")"
[ "$(printf '%s\n' "$out" | grep -cF "$MARK")" = "1" ] && ok "codex-review: a first-line marker is sent unchanged" || bad "codex-review added the rules twice"
printf '' | PATH="$T/bin:$PATH" "$ROOT/bin/codex-review" >/dev/null 2>&1; [ $? -eq 1 ] && ok "codex-review: an empty prompt fails" || bad "codex-review: empty prompt not caught"

# ---- the SubagentStart hook ----
hook() { printf '%s' "$1" | bash "$HOOK"; }
EV='{"hook_event_name":"SubagentStart","agent_id":"a1","agent_type":"Explore","session_id":"s","cwd":"/tmp"}'
res="$(hook "$EV")"
printf '%s' "$res" | python3 -c '
import json, sys
o = json.load(sys.stdin)
assert set(o) == {"hookSpecificOutput"}, o.keys()
h = o["hookSpecificOutput"]
assert set(h) == {"hookEventName", "additionalContext"}, h.keys()      # no permission decision, no input change
assert h["hookEventName"] == "SubagentStart"
assert h["additionalContext"].startswith("<!-- eureka:worker-rules -->")
' 2>/dev/null && ok "hook returns the rules as SubagentStart additionalContext, and nothing else" || bad "hook output wrong: $res"
ctx="$(printf '%s' "$res" | python3 -c 'import json,sys; print(json.load(sys.stdin)["hookSpecificOutput"]["additionalContext"])')"
[ "$ctx" = "$(cat "$RULES")" ] && ok "the context is worker.md, byte for byte" || bad "the context differs from worker.md"
a="$(printf 'TASK' | "$RUN" --cmd cat)"
[ "${a%%$'\n\n---\n\n'TASK}" = "$ctx" ] && ok "run-model and the hook send the same rules text" || bad "run-model and the hook send different rules"
[ -z "$(hook '{"hook_event_name":"PreToolUse","tool_name":"Agent","tool_input":{"prompt":"x"}}')" ] && ok "hook ignores other events" || bad "hook answered another event"
[ -z "$(printf '%s' "$EV" | EUREKA_WORKER_RULES=0 bash "$HOOK")" ] && ok "hook honours EUREKA_WORKER_RULES=0" || bad "hook ignored EUREKA_WORKER_RULES=0"
printf 'not json' | bash "$HOOK" >/dev/null 2>&1; [ $? -eq 0 ] && ok "hook ignores input it cannot parse" || bad "hook failed on bad input"
printf 'null' | bash "$HOOK" >/dev/null 2>&1; [ $? -eq 0 ] && ok "hook ignores JSON that is not an object" || bad "hook failed on JSON null"
err="$(printf '%s' "$EV" | EUREKA_WORKER_FILE="$T/missing.md" bash "$HOOK" 2>&1 >/dev/null)"; st=$?
[ $st -eq 1 ] && printf '%s' "$err" | grep -q "starts without the worker rules" && ok "a missing rules file is a loud hook error (exit 1, reason on stderr)" || bad "missing rules file: exit $st, stderr '$err'"
out="$(printf '%s' "$EV" | EUREKA_WORKER_FILE="$T/nomark.md" bash "$HOOK" 2>/dev/null)"; st=$?
[ $st -eq 1 ] && [ -z "$out" ] && ok "a rules file without the marker is refused" || bad "a rules file without the marker was used"
python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); e=[h for h in d["hooks"] if h["file"]=="worker-rules-hook.sh"]; assert e and e[0]["events"]==["SubagentStart"] and "matcher" not in e[0]' "$ROOT/hooks/manifest.json" \
  && ok "manifest registers the hook on SubagentStart for every agent type" || bad "manifest entry missing or wrong"

exit $rc
