#!/usr/bin/env bash
#
# Unit tests for bin/run-model.sh — no model is invoked (fast, offline).
# Covers preset resolution, the agent-A Claude guard, and error paths.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUN="$HERE/../bin/run-model.sh"
export EUREKA_WORKER_RULES=0   # these tests compare exact bytes; test-worker-rules.sh covers the rules
PRESETS="$HERE/../presets.json"
rc=0

expect_exit() { # <desc> <expected-exit> -- <cmd...>
  local desc="$1" exp="$2"; shift 2
  "$@" >/dev/null 2>&1; local got=$?
  if [ "$got" -eq "$exp" ]; then echo "  ok: $desc"
  else echo "  FAIL: $desc (got exit $got, want $exp)"; rc=1; fi
}

[ -x "$RUN" ] || { echo "  FAIL: run-model.sh not executable ($RUN)"; exit 1; }

expect_exit "require-claude rejects a non-Claude preset (codex)" 4 "$RUN" --preset codex --require-claude --prompt-file /dev/null
expect_exit "unknown preset errors"                              3 "$RUN" --preset __no_such_preset__ --prompt-file /dev/null
expect_exit "missing --preset/--cmd errors"                      2 "$RUN"

# raw --cmd path pipes stdin through the resolved command
out="$(printf 'hi' | "$RUN" --cmd 'tr a-z A-Z')"
if [ "$out" = "HI" ]; then echo "  ok: raw --cmd runs and receives stdin"
else echo "  FAIL: raw --cmd (got '$out', want 'HI')"; rc=1; fi

# --add-dir appends per-directory flags to the resolved command (multi-repo work)
out="$(printf '' | "$RUN" --cmd 'echo claude' --add-dir /repo/a --add-dir /repo/b)"
if [ "$out" = "claude --add-dir /repo/a --add-dir /repo/b" ]; then echo "  ok: --add-dir appends flags to a Claude command"
else echo "  FAIL: --add-dir (got '$out')"; rc=1; fi
out="$(printf '' | "$RUN" --cmd 'echo codex --sandbox read-only' --add-dir /repo/a 2>/dev/null)"
if [ "$out" = "codex --sandbox read-only" ]; then echo "  ok: --add-dir is skipped for a read-only codex"
else echo "  FAIL: --add-dir on a read-only codex (got '$out')"; rc=1; fi
out="$(printf '' | "$RUN" --cmd 'echo codex exec' --add-dir /repo/b 2>/dev/null)"
if [ "$out" = "codex exec --add-dir /repo/b" ]; then echo "  ok: a writing codex still gets --add-dir"
else echo "  FAIL: writing codex lost --add-dir (got '$out')"; rc=1; fi

# presets.json tags Claude presets (drives the agent-A guard)
if python3 -c "import json,sys;d=json.load(open('$PRESETS'))['presets'];sys.exit(0 if d['claude']['claude'] and not d['codex']['claude'] else 1)"; then
  echo "  ok: presets.json tags claude=true / codex=false"
else echo "  FAIL: presets.json claude-flag tagging"; rc=1; fi


# Empty output must be a LOUD failure. `agy --mode plan` exits 0 having produced nothing when a tool
# permission is auto-denied headlessly; a loop trusting the exit code would bank that as an approval.
P="$(mktemp)"; echo hi > "$P"
"$RUN" --cmd 'true' --prompt-file "$P" >/dev/null 2>&1
[ $? -eq 6 ] && echo "  ok: empty model output exits 6" || { echo "  FAIL: empty output must exit 6"; rc=1; }
"$RUN" --cmd 'true' --allow-empty --prompt-file "$P" >/dev/null 2>&1
[ $? -eq 0 ] && echo "  ok: --allow-empty opts out" || { echo "  FAIL: --allow-empty should exit 0"; rc=1; }
out="$("$RUN" --cmd 'cat' --prompt-file "$P" 2>/dev/null)"
[ "$out" = "hi" ] && echo "  ok: non-empty output passes through unchanged" || { echo "  FAIL: output altered"; rc=1; }
"$RUN" --cmd 'echo x; exit 3' --prompt-file "$P" >/dev/null 2>&1
[ $? -eq 3 ] && echo "  ok: model exit code propagated" || { echo "  FAIL: exit code not propagated"; rc=1; }
"$RUN" --cmd 'cat {prompt_file}' --prompt-file "$P" >/dev/null 2>&1
[ $? -eq 0 ] && echo "  ok: {prompt_file} mode still works" || { echo "  FAIL: {prompt_file} mode broken"; rc=1; }
rm -f "$P"


# The timeout must actually fire. It was a silent no-op whenever timeout(1) was absent (stock macOS),
# so long calls ran unbounded until the caller's harness killed them, leaving truncated artifacts.
start=$(date +%s)
"$RUN" --cmd 'sleep 30' --timeout 2 </dev/null >/dev/null 2>&1; got=$?
elapsed=$(( $(date +%s) - start ))
[ "$got" -eq 124 ] && echo "  ok: timeout fires and exits 124" || { echo "  FAIL: timeout should exit 124, got $got"; rc=1; }
[ "$elapsed" -lt 20 ] && echo "  ok: timeout fires promptly (${elapsed}s, not the full 30s)" || { echo "  FAIL: took ${elapsed}s"; rc=1; }
"$RUN" --cmd 'sleep 20 | cat' --timeout 2 </dev/null >/dev/null 2>&1
sleep 1
pgrep -f 'sleep 20' >/dev/null 2>&1 && { echo "  FAIL: piped grandchild orphaned after timeout"; rc=1; } \
                                    || echo "  ok: process tree killed (no orphaned grandchildren)"

# ---- usage limits: stderr, LIMITED-UNTIL, independence, call log (fake presets, offline) ----
T="$(mktemp -d)"; P="$T/prompt.txt"; echo hi > "$P"
cat > "$T/presets.json" <<'JSON'
{"presets": {
  "rev-stderr-limit": {"cmd": "echo \"You've hit your usage limit · resets 3:09pm\" >&2; exit 1", "claude": false},
  "rev-answer-mentions": {"cmd": "echo 'VERDICT: APPROVED'; echo 'usage limit in a log line' >&2", "claude": false},
  "rev-limited-out": {"cmd": "echo 'You have hit your usage limit. resets in 42 minutes'", "claude": false},
  "claude-ok": {"cmd": "echo from-claude", "claude": true},
  "claude-echo-args": {"cmd": "echo from-claude-with", "claude": true},
  "rev-limit-dirs": {"cmd": "echo \"You've hit your usage limit · resets 3:09pm\" >&2; exit 1", "claude": false},
  "claude-limited": {"cmd": "echo 'Claude usage limit reached' >&2; exit 1", "claude": true},
  "argv-limited": {"cmd": "test -f {prompt_file} && echo 'You have hit your usage limit' >&2; exit 1", "claude": false},
  "dispatch-skipped": {"cmd": "echo '[claude-dispatch] company is marked limited until 15:09 — skipping' >&2; echo '[claude-dispatch] every account refused or is marked limited. Last output follows.' >&2; exit 1", "claude": true},
  "empty-ok": {"cmd": "true", "claude": true},
  "needs-credits": {"cmd": "echo 'Fable 5.2 requires usage credits. Switch to another model, or manage usage credits at https://claude.ai/settings/usage'; exit 1", "claude": true},
  "talks-on-stderr": {"cmd": "echo progress-line >&2; echo answer", "claude": true}
 },
 "fallbacks": {
  "rev-stderr-limit": ["claude-ok"],
  "rev-limited-out": ["claude-limited"],
  "argv-limited": ["claude-ok"],
  "rev-limit-dirs": ["claude-echo-args"]
 }}
JSON
export AGORA_PRESETS="$T/presets.json" AGORA_DISPATCH_STATE="$T/no-state.json"

out="$("$RUN" --preset rev-stderr-limit --prompt-file "$P" 2>"$T/err")"; got=$?
[ "$got" -eq 0 ] && [ "$out" = "from-claude" ] && echo "  ok: a limit notice on stderr (empty stdout) triggers the fallback" \
  || { echo "  FAIL: stderr limit not detected (exit $got, out '$out')"; rc=1; }
grep -q "INDEPENDENCE degraded" "$T/err" && echo "  ok: non-Claude reviewer answered by Claude prints INDEPENDENCE degraded" \
  || { echo "  FAIL: no INDEPENDENCE warning"; rc=1; }

out="$("$RUN" --preset rev-limit-dirs --prompt-file "$P" --add-dir /vault/doc 2>/dev/null)"
[ "$out" = "from-claude-with --add-dir /vault/doc" ] && echo "  ok: a fallback to a Claude preset keeps the --add-dir folders" \
  || { echo "  FAIL: fallback lost --add-dir (out '$out')"; rc=1; }

out="$("$RUN" --preset rev-answer-mentions --prompt-file "$P" 2>/dev/null)"; got=$?
[ "$got" -eq 0 ] && [ "$out" = "VERDICT: APPROVED" ] && echo "  ok: a real answer is kept even when stderr mentions a limit" \
  || { echo "  FAIL: real answer discarded (exit $got)"; rc=1; }

AGORA_CALL_LOG="$T/calls.jsonl" AGORA_CALL_ROLE="reviewer B 2" "$RUN" --preset rev-limited-out --prompt-file "$P" >/dev/null 2>"$T/err"; got=$?
[ "$got" -eq 7 ] && echo "  ok: every account limited exits 7" || { echo "  FAIL: want exit 7, got $got"; rc=1; }
grep -qE "LIMITED-UNTIL [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}" "$T/err" && echo "  ok: exit 7 prints LIMITED-UNTIL with a time" \
  || { echo "  FAIL: no LIMITED-UNTIL time: $(grep LIMITED "$T/err")"; rc=1; }
python3 -c "
import json,sys
r=[json.loads(l) for l in open('$T/calls.jsonl')]
assert len(r)==1 and r[0]['exit']==7 and r[0]['role']=='reviewer B 2' and r[0]['preset']=='rev-limited-out' and 'limited_until' in r[0], r
" 2>/dev/null && echo "  ok: AGORA_CALL_LOG gets one JSON line per call" || { echo "  FAIL: call log line wrong: $(cat "$T/calls.jsonl" 2>/dev/null)"; rc=1; }

out="$("$RUN" --preset argv-limited --prompt-file "$P" 2>/dev/null)"; got=$?
[ "$got" -eq 0 ] && [ "$out" = "from-claude" ] && echo "  ok: a {prompt_file} preset falls back on a limit too" \
  || { echo "  FAIL: {prompt_file} preset did not fall back (exit $got, out '$out')"; rc=1; }
"$RUN" --preset dispatch-skipped --prompt-file "$P" >/dev/null 2>"$T/err"; got=$?
[ "$got" -eq 7 ] && echo "  ok: claude-dispatch 'marked limited' with no output exits 7" || { echo "  FAIL: dispatch skip should exit 7, got $got"; rc=1; }
"$RUN" --preset needs-credits --prompt-file "$P" >/dev/null 2>&1; got=$?
[ "$got" -eq 7 ] && echo "  ok: 'requires usage credits' counts as a usage limit (exit 7)" || { echo "  FAIL: credits message should exit 7, got $got"; rc=1; }
AGORA_CALL_LOG="$T/calls3.jsonl" "$RUN" --preset empty-ok --prompt-file "$P" >/dev/null 2>&1
grep -q '"exit": 6' "$T/calls3.jsonl" && echo "  ok: an empty answer is logged with exit 6, the exit the runner returns" || { echo "  FAIL: empty answer logged as $(cat "$T/calls3.jsonl")"; rc=1; }
err="$("$RUN" --preset talks-on-stderr --prompt-file "$P" 2>&1 >/dev/null)"
[ "$err" = "progress-line" ] && echo "  ok: the model's stderr still reaches the caller" || { echo "  FAIL: stderr lost or altered: '$err'"; rc=1; }
out="$(printf 'via-stdin' | "$RUN" --cmd 'cat {prompt_file}')"
[ "$out" = "via-stdin" ] && echo "  ok: {prompt_file} mode reads a prompt given on stdin" || { echo "  FAIL: stdin prompt in {prompt_file} mode: '$out'"; rc=1; }

"$RUN" --preset claude-ok --prompt-file "$P" >/dev/null 2>&1
[ ! -e "$T/calls2.jsonl" ] && echo "  ok: no call log without AGORA_CALL_LOG" || { echo "  FAIL: log written unasked"; rc=1; }
unset AGORA_PRESETS AGORA_DISPATCH_STATE
rm -rf "$T"

exit $rc
