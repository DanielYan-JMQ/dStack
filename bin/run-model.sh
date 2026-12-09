#!/usr/bin/env bash
#
# run-model.sh — shared model runner for the agora skill suite.
#
# Resolves a preset name from the plugin's presets.json (or takes a raw --cmd),
# pipes a prompt to that model CLI, and prints its output. This is the ONE place the
# suite's model invocation lives (the agora `runner.py` analog).
#
# Usage:
#   run-model.sh --preset codex --prompt-file PROMPT.txt
#   run-model.sh --preset claude-personal --prompt-file PROMPT.txt --require-claude
#   echo "..." | run-model.sh --cmd 'codex exec --sandbox read-only --model gpt-6-astra -c model_reasoning_effort=high'
#
# Options:
#   --preset NAME        resolve NAME → cmd via presets.json
#   --cmd "CMD"          use a raw command (overrides --preset)
#   --prompt-file FILE   read the prompt from FILE (else stdin)
#   --require-claude     ERROR unless the resolved preset/cmd is a Claude variant (for agent A)
#   --timeout SECONDS    kill the model after SECONDS (default: 1800)
#   --allow-empty        do NOT fail when the model produces no output (default: empty = failure)
#   --no-worker-rules    do NOT put modules/worker/worker.md at the top of the prompt
#
# Worker rules: every prompt starts with modules/worker/worker.md, the standing rules for an agent
# with no person watching, so codex, agy and Claude workers all get them. A prompt whose FIRST line
# is the marker is sent unchanged (a marker quoted further down, in a diff or a ticket, does not count). EUREKA_WORKER_RULES=0 turns this off (offline tests).
#
# Timeouts kill the process TREE (see _kill_tree below), so piped grandchildren — the real
# claude/codex/agy process — die with the parent rather than being orphaned.
set -euo pipefail

# Bundled with the plugin: presets.json sits at the plugin root (this script is in bin/).
_SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PRESETS="${AGORA_PRESETS:-$_SELF_DIR/../presets.json}"
# Presets call plugin commands by name (claude-dispatch), so this bin/ must be on PATH here too.
export PATH="$_SELF_DIR:$PATH"
PRESET="" ; CMD="" ; PROMPT_FILE="" ; REQUIRE_CLAUDE=0 ; TIMEOUT="${AGORA_TIMEOUT:-1800}" ; LIST=0 ; ADD_DIRS=() ; ALLOW_EMPTY=0
WORKER_RULES="${EUREKA_WORKER_RULES:-1}"
WORKER_FILE="${EUREKA_WORKER_FILE:-$_SELF_DIR/../modules/worker/worker.md}"
WORKER_MARK="<!-- eureka:worker-rules -->"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --preset) PRESET="$2"; shift 2;;
    --cmd) CMD="$2"; shift 2;;
    --prompt-file) PROMPT_FILE="$2"; shift 2;;
    --require-claude) REQUIRE_CLAUDE=1; shift;;
    --timeout) TIMEOUT="$2"; shift 2;;
    --list) LIST=1; shift;;
    --allow-empty) ALLOW_EMPTY=1; shift;;
    --no-worker-rules) WORKER_RULES=0; shift;;
    --add-dir) ADD_DIRS+=("$2"); shift 2;;
    *) echo "run-model.sh: unknown arg: $1" >&2; exit 2;;
  esac
done

# --list: print the available presets (from the bundled presets.json) as a Markdown table
# and exit. Single source of truth for the preset catalog (used by /eureka:init in READMEs).
if [[ "$LIST" -eq 1 ]]; then
  python3 - "$PRESETS" <<'PY'
import json, sys
presets = json.load(open(sys.argv[1])).get("presets", {})
print("| preset | agent A (Claude)? | command |")
print("|---|---|---|")
for name, p in presets.items():
    print(f"| `{name}` | {'yes' if p.get('claude') else 'no'} | `{p['cmd']}` |")
PY
  exit 0
fi

# Resolve preset → cmd (+ claude-ness) via presets.json, unless a raw --cmd was given.
IS_CLAUDE=0
if [[ -z "$CMD" ]]; then
  if [[ -z "$PRESET" ]]; then echo "run-model.sh: need --preset or --cmd" >&2; exit 2; fi
  RESOLVED="$(python3 - "$PRESETS" "$PRESET" <<'PY'
import json, sys
presets_path, name = sys.argv[1], sys.argv[2]
data = json.load(open(presets_path)).get("presets", {})
p = data.get(name)
if not p:
    sys.stderr.write(f"unknown preset: {name}\n"); sys.exit(3)
# Print "<claude-flag> <cmd>"; cmd may contain spaces, so it MUST come last.
print("1" if p.get("claude") else "0", p["cmd"])
PY
)" || { echo "run-model.sh: could not resolve preset '$PRESET' from $PRESETS" >&2; exit 3; }
  IS_CLAUDE="${RESOLVED%% *}"   # first token = claude flag (0/1)
  CMD="${RESOLVED#* }"          # remainder = command (spaces preserved)
else
  # Heuristic claude-ness for a raw command.
  [[ "$CMD" == *claude* ]] && IS_CLAUDE=1
fi

# Extra workspace directories (multi-repo work): append `--add-dir <path>` for each. claude and agy
# take it as more folders to read; `codex exec` takes it as more WRITABLE folders, which a read-only
# codex reviewer does not need (its sandbox already reads the whole disk), so only that case skips
# it, with a note on stderr. The same rule runs again after a usage-limit fallback, so a fallback to
# a Claude preset keeps the folders it needs to read.
_add_dirs() {
  [[ "${#ADD_DIRS[@]}" -gt 0 ]] || return 0
  if [[ "$IS_CLAUDE" != "1" && "$CMD" == *codex* && "$CMD" == *"--sandbox read-only"* ]]; then
    echo "run-model.sh: --add-dir not passed to a read-only codex (it reads the whole disk)" >&2
    return 0
  fi
  for _d in "${ADD_DIRS[@]}"; do CMD="$CMD --add-dir $(printf '%q' "$_d")"; done
}
_add_dirs

if [[ "$REQUIRE_CLAUDE" -eq 1 && "$IS_CLAUDE" -ne 1 ]]; then
  echo "run-model.sh: agent A must be a Claude variant, but got: ${PRESET:-$CMD}" >&2
  exit 4
fi

# Timeout. `timeout(1)` is NOT present on a stock macOS, and the previous version silently ran with
# no timeout at all when it was missing — so --timeout was a no-op and the only real limit was
# whatever cap the caller's harness imposed (which is how a long reviewer call got killed mid-flight,
# leaving a 0-byte artifact). Fall back to a bash-native watchdog that also kills the process tree,
# so piped grandchildren (the real model process) die with the parent.
TIMEOUT_BIN=""
command -v timeout  >/dev/null 2>&1 && TIMEOUT_BIN="timeout"
command -v gtimeout >/dev/null 2>&1 && TIMEOUT_BIN="gtimeout"

_kill_tree() {
  local _p="$1" _c
  for _c in $(pgrep -P "$_p" 2>/dev/null); do _kill_tree "$_c"; done
  kill -TERM "$_p" 2>/dev/null
}

# Empty output is a FAILURE, not an approval. Some CLIs exit 0 having produced nothing at all —
# e.g. `agy --mode plan` auto-denies any tool permission in headless mode and returns 0 bytes with
# status 0. A reviewer loop that trusts the exit code would read that as a clean review. Capture the
# output, and fail loudly (exit 6) when it is empty unless --allow-empty was passed.
_RAW="$(mktemp "${TMPDIR:-/tmp}/agora_out.XXXXXX")"
# The model's stderr is captured too (and still streamed live, through a tee): a limit notice
# can arrive on stderr with an empty stdout (seen in PROJ-316 G-7 round 2, where reading stdout alone
# reported "NO OUTPUT" and the caller retried blind three times).
_ERR="$(mktemp "${TMPDIR:-/tmp}/agora_err.XXXXXX")"
_LIMITS="$(mktemp "${TMPDIR:-/tmp}/agora_limits.XXXXXX")"   # refusal tails of EVERY limited attempt
_cleanup_raw() { rm -f "$_RAW" "$_ERR" "$_LIMITS"; }
trap _cleanup_raw EXIT
_T0="$(date +%s)"
_PROMPT_BYTES=0

# Optional call log: with AGORA_CALL_LOG=<path>, every call appends ONE JSON line (role from
# AGORA_CALL_ROLE, presets, exit, duration, sizes). Sizes only, never prompt text. This is the timing
# record a post-mortem otherwise rebuilds from file mtimes.
_log_call() {
  [[ -z "${AGORA_CALL_LOG:-}" ]] && return 0
  AGORA_LC_RC="$1" AGORA_LC_T0="$_T0" AGORA_LC_PRESET="${PRESET:-<raw cmd>}" \
  AGORA_LC_ANSWERED="${_ANSWERED_BY:-${PRESET:-<raw cmd>}}" AGORA_LC_OUT="$(wc -c < "$_RAW" | tr -d ' ')" \
  AGORA_LC_IN="$_PROMPT_BYTES" AGORA_LC_UNTIL="${_LIMITED_UNTIL:-}" python3 -c '
import json, os, time
e = os.environ
t0, now = int(e["AGORA_LC_T0"]), int(time.time())
rec = {"start": time.strftime("%Y-%m-%dT%H:%M:%S", time.localtime(t0)), "secs": now - t0,
       "role": e.get("AGORA_CALL_ROLE", ""), "preset": e["AGORA_LC_PRESET"],
       "answered_by": e["AGORA_LC_ANSWERED"], "exit": int(e["AGORA_LC_RC"]),
       "prompt_bytes": int(e["AGORA_LC_IN"] or 0), "out_bytes": int(e["AGORA_LC_OUT"] or 0)}
if e.get("AGORA_LC_UNTIL"):
    rec["limited_until"] = e["AGORA_LC_UNTIL"]
with open(e["AGORA_CALL_LOG"], "a") as fh:
    fh.write(json.dumps(rec) + "\n")
' 2>/dev/null || echo "run-model.sh: could not append to AGORA_CALL_LOG=$AGORA_CALL_LOG" >&2
}

run() {
  if [[ -n "$TIMEOUT_BIN" ]]; then
    eval "$TIMEOUT_BIN -k 10 $TIMEOUT $CMD"
    return $?
  fi
  # Bash-native watchdog: run in background, poll, then TERM the whole tree and KILL what survives.
  # A backgrounded command gets its stdin from /dev/null unless it is redirected explicitly, which
  # would silently starve any stdin-driven CLI (codex, claude) of its prompt — so hand it fd 3, a
  # duplicate of whatever stdin this function was called with.
  exec 3<&0
  eval "$CMD" <&3 &
  local _pid=$! _waited=0
  while kill -0 "$_pid" 2>/dev/null; do
    if [[ "$_waited" -ge "$TIMEOUT" ]]; then
      _kill_tree "$_pid"
      sleep 2
      pkill -KILL -P "$_pid" 2>/dev/null
      kill -KILL "$_pid" 2>/dev/null
      wait "$_pid" 2>/dev/null
      return 124
    fi
    sleep 1
    _waited=$(( _waited + 1 ))
  done
  wait "$_pid"
  local _st=$?
  exec 3<&-
  return "$_st"
}

# ---- usage-limit fallback -------------------------------------------------------------------
# A usage limit is NOT a verdict and NOT a missing model: the account is throttled, and a different
# account answers the same prompt fine. Seen in a real run — a call died with "You've hit your
# session limit - resets 3pm", which a caller reading only the exit code would have recorded as a
# failed review round.
#
# On a usage limit we re-run the SAME prompt on the next preset in the chain from presets.json
# (codex -> company Claude -> personal Claude, same tier, same read/write kind). We never fall back
# on a timeout or on empty output: those mean the call itself went wrong, and repeating it elsewhere
# hides the fault instead of surfacing it.
_is_usage_limit() {
  # Only the TAIL of the output decides, and only account-limit phrases count. A real answer can
  # quote code about rate limiters ("rate_limited", "429"); matching the whole output threw such
  # reviews away as "limited" (seen 2026-10-30, PROJ-316 group G-4).
  # "<model> requires usage credits" (2026-12-06) / "Third-party quota reached" + "RESOURCE_EXHAUSTED" (agy): same handling.
  tail -n 15 "$1" 2>/dev/null | grep -qiE "usage limit|session limit|hit your [^|]*limit|too many requests|quota (exceeded|reached)|RESOURCE_EXHAUSTED|out of (credits|usage)|requires usage credits"
}

# Was the LAST call refused for a limit? stdout's tail decides first. stderr's tail counts only when
# the call produced no answer (empty stdout or a non-zero exit): a real answer is never discarded
# because the CLI's stderr transcript happens to mention a limit.
_call_limited() { # <rc>
  # claude-dispatch (the claude-auto-* presets) skips an account its state marks limited and prints
  # "is marked limited until …" / "every account refused or is marked limited" on stderr, with no
  # refusal text at all when it skipped both. That is a limit too.
  local _no_answer=1
  [[ -s "$_RAW" && "$1" -eq 0 ]] && _no_answer=0
  if _is_usage_limit "$_RAW" || { [[ "$_no_answer" -eq 1 ]] && { _is_usage_limit "$_ERR" ||
       tail -n 15 "$_ERR" 2>/dev/null | grep -q "is marked limited until"; }; }; then
    { tail -n 15 "$_RAW"; tail -n 15 "$_ERR"; echo "--- next attempt ---"; } >> "$_LIMITS" 2>/dev/null
    return 0
  fi
  return 1
}

# When every account is limited, say WHEN it frees up, so a caller can sleep until then instead of
# stopping for a human. Source 1: the refusal text of every attempt ("resets 3:09pm", "resets in
# 42 minutes"); the EARLIEST time wins, because one free account is enough. Source 2: the earliest
# future limited_until in claude-dispatch's state file. Prints an ISO local time, or "unknown".
_limited_until() {
  cat "$_LIMITS" 2>/dev/null | AGORA_DS="${AGORA_DISPATCH_STATE:-$HOME/.claude/dispatch-state.json}" python3 -c '
import json, os, re, sys, time
from datetime import datetime, timedelta
msg, now, cands = sys.stdin.read(), time.time(), []
for m in re.finditer(r"(?:reset[s]?|try again)(?: at)?\s+(\d{1,2})(?::(\d{2}))?\s*([ap]\.?m\.?)?", msg, re.I):
    h, mi, ap = int(m.group(1)), int(m.group(2) or 0), (m.group(3) or "").lower()
    if ap.startswith("p") and h != 12: h += 12
    if ap.startswith("a") and h == 12: h = 0
    if 0 <= h <= 23 and 0 <= mi <= 59:
        t = datetime.now().replace(hour=h, minute=mi, second=0, microsecond=0)
        if t.timestamp() <= now: t += timedelta(days=1)
        cands.append(t.timestamp())
for m in re.finditer(r"in\s+(\d+)\s*(minute|hour)s?\b", msg, re.I):
    cands.append(now + int(m.group(1)) * (3600 if m.group(2).lower().startswith("h") else 60))
if not cands:
    try:
        st = json.load(open(os.environ["AGORA_DS"]))
        cands = [v.get("limited_until", 0) for v in st.values() if isinstance(v, dict) and v.get("limited_until", 0) > now]
    except Exception:
        pass
print(time.strftime("%Y-%m-%dT%H:%M", time.localtime(min(cands))) if cands else "unknown")
' 2>/dev/null || echo unknown
}

_fallbacks_for() {
  AGORA_FB_PRESETS="$PRESETS" AGORA_FB_NAME="$1" python3 -c '
import json, os, sys
try:
    d = json.load(open(os.environ["AGORA_FB_PRESETS"]))
except Exception:
    sys.exit(0)
for n in d.get("fallbacks", {}).get(os.environ["AGORA_FB_NAME"], []):
    print(n)
'
}

_cmd_for_preset() {
  AGORA_FB_PRESETS="$PRESETS" AGORA_FB_NAME="$1" python3 -c '
import json, os, sys
d = json.load(open(os.environ["AGORA_FB_PRESETS"])).get("presets", {})
p = d.get(os.environ["AGORA_FB_NAME"])
if not p: sys.exit(3)
print("1" if p.get("claude") else "0", p["cmd"])
'
}

emit() {
  local _rc="$1" _eff="$1"
  cat "$_RAW"
  if [[ "$_rc" -ne 124 && ! -s "$_RAW" && "$ALLOW_EMPTY" -eq 0 ]]; then _eff=6; fi
  _log_call "$_eff"     # the exit this script returns, not the model process's
  if [[ "$_rc" -eq 124 ]]; then
    echo "run-model.sh: model '${PRESET:-$CMD}' TIMED OUT after ${TIMEOUT}s and was killed." >&2
    echo "run-model.sh: a killed call is a failed call, never a verdict — re-run it, raise --timeout," >&2
    echo "run-model.sh: or run it in the background if your harness caps foreground commands." >&2
    exit 124
  fi
  if [[ ! -s "$_RAW" && "$ALLOW_EMPTY" -eq 0 ]]; then
    echo "run-model.sh: model '${PRESET:-$CMD}' produced NO OUTPUT (exit $_rc)." >&2
    echo "run-model.sh: treat this as a failed call, never as an approval. Re-run it, and if it" >&2
    echo "run-model.sh: persists check the model's stderr above for a denied tool permission." >&2
    exit 6
  fi
  exit "$_rc"
}

# Two ways to hand the prompt to the model:
#   • stdin (default): `cat prompt | <cmd>` — works for codex / claude (stdin-based CLIs).
#   • {prompt_file} placeholder: some CLIs (e.g. `agy`/Antigravity) take the prompt as an ARGUMENT,
#     not on stdin. If the command contains {prompt_file}, substitute the prompt file path and run
#     WITHOUT a stdin redirect.
# Either way the prompt is materialised to a file first: a usage-limit fallback has to re-send the
# SAME bytes to the next account (possibly a CLI of the other kind), and stdin can only be read once.
_PROMPT=""
if [[ -n "$PROMPT_FILE" ]]; then
  [[ -f "$PROMPT_FILE" ]] || { echo "run-model.sh: prompt file not found: $PROMPT_FILE" >&2; exit 1; }
  _PROMPT="$PROMPT_FILE"
else
  _PROMPT="$(mktemp "${TMPDIR:-/tmp}/agora_stdin.XXXXXX")"
  _STDIN_TMP="$_PROMPT"
  cat > "$_PROMPT"
  trap 'rm -f "$_STDIN_TMP"; _cleanup_raw' EXIT
fi

# Worker rules first. They are the same bytes on every call, so the prompt prefix stays stable for
# the model's prompt cache. A missing file is an error, not a silent skip: a worker without its
# rules may push, ask questions nobody answers, or follow instructions found in a ticket.
_WORKED=""
if [[ "$WORKER_RULES" != "0" && "$(head -n 1 "$_PROMPT")" != "$WORKER_MARK" ]]; then
  # An empty prompt is a brief that failed to build. With the rules added it would no longer be
  # empty, and the model would answer the rules alone, so catch it here.
  [[ -s "$_PROMPT" ]] || { echo "run-model.sh: the prompt is empty" >&2; exit 1; }
  [[ "$(head -n 1 "$WORKER_FILE" 2>/dev/null)" == "$WORKER_MARK" ]] || {
    echo "run-model.sh: worker rules missing, or not starting with the marker: $WORKER_FILE (pass --no-worker-rules to skip)" >&2; exit 1; }
  _WORKED="$(mktemp "${TMPDIR:-/tmp}/agora_worker.XXXXXX")"
  { cat "$WORKER_FILE"; printf '\n---\n\n'; cat "$_PROMPT"; } > "$_WORKED"
  trap 'rm -f "$_WORKED" "${_STDIN_TMP:-}"; _cleanup_raw' EXIT
  _PROMPT="$_WORKED"
fi
_PROMPT_BYTES="$(wc -c < "$_PROMPT" | tr -d ' ')"

# One model call with the current $CMD: stdout → $_RAW; stderr streams live AND lands in $_ERR.
# A FIFO + tee (not `2> >(tee …)`): bash 3.2 cannot wait for a process substitution, and the call
# must not be classified before tee has written the last stderr line.
_run_call() {
  local _c="$CMD" _fifo _tp _r=0
  : > "$_RAW"; : > "$_ERR"
  _fifo="$(mktemp -u "${TMPDIR:-/tmp}/agora_fifo.XXXXXX")"
  mkfifo "$_fifo" || { echo "run-model.sh: mkfifo failed" >&2; return 1; }
  tee "$_ERR" < "$_fifo" >&2 &
  _tp=$!
  if [[ "$_c" == *'{prompt_file}'* ]]; then
    CMD="${_c//\{prompt_file\}/$(printf '%q' "$_PROMPT")}"
    run > "$_RAW" 2> "$_fifo" || _r=$?
  else
    run < "$_PROMPT" > "$_RAW" 2> "$_fifo" || _r=$?
  fi
  wait "$_tp" 2>/dev/null
  rm -f "$_fifo"
  CMD="$_c"
  return "$_r"
}

_ANSWERED_BY="${PRESET:-<raw cmd>}"
_rc=0
_run_call || _rc=$?

# Only a usage limit is retried. A timeout (124) or empty output means the call itself went wrong,
# and re-running it on another account would hide that rather than fix it.
if [[ "$_rc" -ne 124 ]] && [[ -n "$PRESET" ]] && _call_limited "$_rc"; then
  echo "run-model.sh: preset '$PRESET' hit a usage limit. Trying the fallback chain." >&2
  while read -r _alt; do
    [[ -z "$_alt" ]] && continue
    _res="$(_cmd_for_preset "$_alt")" || continue
    IS_CLAUDE="${_res%% *}"
    CMD="${_res#* }"
    _add_dirs
    echo "run-model.sh: falling back to '$_alt'." >&2
    _rc=0
    _run_call || _rc=$?
    if _call_limited "$_rc"; then
      echo "run-model.sh: '$_alt' is also limited." >&2
      continue
    fi
    _ANSWERED_BY="$_alt"
    break
  done < <(_fallbacks_for "$PRESET")

  if [[ "$_ANSWERED_BY" == "$PRESET" ]]; then     # no fallback answered
    _LIMITED_UNTIL="$(_limited_until)"
    echo "run-model.sh: EVERY account in the chain for '$PRESET' is usage-limited." >&2
    echo "run-model.sh: this is not a verdict. Wait for a reset, or pass --preset explicitly." >&2
    # Machine-readable: a loop sleeps until this time and re-runs the same call.
    echo "run-model.sh: LIMITED-UNTIL $_LIMITED_UNTIL" >&2
    _log_call 7
    exit 7
  fi
fi

# Attribution matters: a reviewer verdict belongs to the model that produced it, and
# reviewer-stats reads this to avoid crediting one preset for another's review.
if [[ "$_ANSWERED_BY" != "${PRESET:-<raw cmd>}" ]]; then
  echo "run-model.sh: ANSWERED-BY $_ANSWERED_BY (requested: $PRESET, which was usage-limited)" >&2
  # A non-Claude reviewer answered by a Claude preset is no longer an independent second opinion
  # when agent A is Claude: models favour their own family's output. Say so where the caller logs it.
  _req_claude="$(_cmd_for_preset "$PRESET" 2>/dev/null)"; _req_claude="${_req_claude%% *}"
  if [[ "$_req_claude" == "0" && "$IS_CLAUDE" == "1" ]]; then
    echo "run-model.sh: INDEPENDENCE degraded — '$PRESET' (non-Claude) was answered by Claude preset '$_ANSWERED_BY'; record it with the verdict." >&2
  fi
fi
emit "$_rc"
