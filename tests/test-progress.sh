#!/usr/bin/env bash
#
# Unit test: bin/progress and modules/progress/progress_core.py — writing events, run
# resolution (flag > env > session binding), the state view, stuck rules, and the hook.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
P="$HERE/../bin/progress"
rc=0
T="$(mktemp -d "${TMPDIR:-/tmp}/eureka_progress.XXXXXX")"; trap 'rm -rf "$T"' EXIT
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }
export EUREKA_PROGRESS_DIR="$T/p"
unset EUREKA_RUN_ID EUREKA_TASK EUREKA_AGENT
export CLAUDE_CODE_SESSION_ID="sess-A"
J() { python3 -c "import json,sys;d=json.load(sys.stdin);print($1)"; }

# --- run start binds the session; later calls need no run id
run="$("$P" run start "Fix checkbox" --skill orchestrator --key PROJ-123 --tab "tab 3")"
case "$run" in PROJ-123-*) ok "run start prints an id built from the key ($run)";; *) fail "run id '$run'";; esac
[ "$("$P" current)" = "$run" ] && ok "current resolves the run from the session binding" || fail "current: $("$P" current)"
[ "$(EUREKA_RUN_ID=other "$P" current)" = "other" ] && ok "EUREKA_RUN_ID wins over the binding" || fail "env precedence"
[ "$(CLAUDE_CODE_SESSION_ID=sess-B "$P" current)" = "" ] && ok "another tab (session) has no run" || fail "session isolation"

"$P" start edd "Engineering design" --kind stage
"$P" start edd/r1 --kind round
"$P" start edd/r1/review-c "Reviewer C" --kind agent --expect 600 --model opus
"$P" update impl --done 3 --total 7 --unit steps
"$P" metric blockers 4 --task edd/r1
"$P" log "reviewer C started" --task edd/r1/review-c
"$P" end edd/r1/review-c --status done --summary "2 blockers" --output /tmp/review_c.md

s="$("$P" status --json)"
echo "$s" | J "d['status']" | grep -qx running && ok "run status running" || fail "status: $(echo "$s" | J "d['status']")"
echo "$s" | J "[t['id'] for t in d['tasks']]" | grep -q "'impl'" && ok "update on an unknown task creates it" || fail "implicit task"
echo "$s" | J "[t for t in d['tasks'] if t['id']=='edd/r1/review-c'][0]['parent']" | grep -qx "edd/r1" \
  && ok "parent derived from the path" || fail "parent"
echo "$s" | J "[t for t in d['tasks'] if t['id']=='edd/r1'][0]['metrics']['blockers']" | grep -qx 4 \
  && ok "task metric stored as a number" || fail "metric"
echo "$s" | J "[t for t in d['tasks'] if t['id']=='impl'][0]['progress']['total']" | grep -qx 7 \
  && ok "progress done/total stored" || fail "progress"
echo "$s" | J "d['current']" | grep -qx impl && ok "current = the latest running task" || fail "current: $(echo "$s" | J "d['current']")"
echo "$s" | J "d['skill']" | grep -qx orchestrator && ok "run.start meta (skill) in the view" || fail "meta"

echo "$s" | J "d['tab']" | grep -qx "tab 3" && ok "run.start records the tab label" || fail "tab"
echo "$s" | J "[x['id'] for x in d['stages']]" | grep -qx "\['edd', 'impl'\]" \
  && ok "stages = the top-level tasks, in order" || fail "stages: $(echo "$s" | J "d['stages']")"
echo "$s" | J "[x for x in d['stages'] if x['id']=='impl'][0]['progress']['total']" | grep -qx 7 \
  && ok "a stage carries its own progress" || fail "stage progress"
"$P" ls --json | J "[r for r in d if r['id']=='$run'][0]['stages'][0]['title']" | grep -qx "Engineering design" \
  && ok "the summary (ls/api list) includes stages" || fail "summary stages"
[ "$(CLAUDE_CODE_SESSION_ID=sess-T EUREKA_TAB=from-env "$P" run start t --no-bind | xargs -I{} "$P" status {} --json | J "d['tab']")" = "from-env" ] \
  && ok "--tab defaults to EUREKA_TAB" || fail "tab env"

# --- never fails the caller
out="$(CLAUDE_CODE_SESSION_ID=nobody "$P" start x 2>&1)"; code=$?
[ $code -eq 0 ] && echo "$out" | grep -q "no run" && ok "write with no run warns and exits 0" || fail "no-run write exit $code: $out"
"$P" end x --status bogus 2>/dev/null; [ $? -eq 0 ] && ok "a bad flag value still exits 0" || fail "bad value exit"

# --- long text moves to a blob, the line stays atomic-size
long="$(python3 -c "print('x'*6000)")"
"$P" log "$long"
max="$(awk '{ if (length($0) > m) m = length($0) } END { print m }' "$T/p/runs/$run/events.jsonl")"
[ "$max" -lt 4000 ] && ok "every line under 4 KB (longest $max)" || fail "line too long: $max"
ls "$T/p/runs/$run/blobs/"*.txt >/dev/null 2>&1 && ok "long text written to blobs/" || fail "no blob"

# --- a bad line or a half-written last line does not break reading
printf 'not json\n{"v":1,"ts":"2026-12-03T00:00:00.000Z","run":"%s","type":"log","data":{"msg":"half' "$run" >> "$T/p/runs/$run/events.jsonl"
"$P" status >/dev/null 2>&1 && ok "status survives a bad line and a partial line" || fail "status crashed"
printf '"}}\n' >> "$T/p/runs/$run/events.jsonl"

# --- stuck rules (state builder, fixed clock)
python3 - "$HERE/../modules/progress" <<'PY' && ok "silent / overdue / waiting / stale rules" || fail "health rules"
import sys; sys.path.insert(0, sys.argv[1]); import progress_core as pc
def ev(t, typ, task=None, **data):
    e = {"v":1,"ts":t,"run":"r","type":typ,"data":data,"session":"s1"}
    if task: e["task"] = task
    return e
base = pc.parse_ts("2026-12-03T10:00:00.000Z")
s = pc.RunState("r")
s.apply(ev("2026-12-03T10:00:00.000Z","run.start",title="t"))
s.apply(ev("2026-12-03T10:00:00.000Z","task.start","a",expect_s=60))
v = s.view(now=base+30); assert v["status"]=="running" and v["health"]=="ok", v["health"]
v = s.view(now=base+130); assert v["status"]=="silent" and v["health"]=="silent", (v["status"], v["health"])
s.apply(ev("2026-12-03T10:02:05.000Z","heartbeat"))            # session heartbeat keeps task a alive
v = s.view(now=base+130); assert v["health"]=="overdue", v["health"]   # alive but > 2 x 60 s
s.apply(ev("2026-12-03T10:02:06.000Z","wait",on="user",reason="sign-off"))
v = s.view(now=base+400); assert v["status"]=="waiting" and v["health"]=="waiting", v
s.apply(ev("2026-12-03T10:02:10.000Z","resume"))
v = s.view(now=base+4000); assert v["status"]=="stale", v["status"]
s.apply(ev("2026-12-03T10:03:00.000Z","run.end",status="failed"))
v = s.view(now=base+4000); assert v["status"]=="failed" and v["health"]=="ok"
PY

# --- hook: heartbeat throttled, Stop -> wait, prompt -> resume, unbound session ignored
n() { grep -c "\"type\":\"$1\"" "$T/p/runs/$run/events.jsonl"; }
hb0="$(n heartbeat)"
echo '{"session_id":"sess-A","hook_event_name":"PostToolUse"}' | "$P" hook
echo '{"session_id":"sess-A","hook_event_name":"PostToolUse"}' | "$P" hook
[ "$(n heartbeat)" -eq $((hb0 + 1)) ] && ok "PostToolUse writes one heartbeat per 15 s" || fail "heartbeats: $(n heartbeat)"
echo '{"session_id":"sess-A","hook_event_name":"Stop"}' | "$P" hook
"$P" status --json | J "d['status']" | grep -qx waiting && ok "Stop on the owning tab -> waiting on user" || fail "Stop wait"
echo '{"session_id":"sess-A","hook_event_name":"UserPromptSubmit"}' | "$P" hook
"$P" status --json | J "d['status']" | grep -qx running && ok "next prompt -> resume" || fail "resume"
before="$(wc -l < "$T/p/runs/$run/events.jsonl")"
echo '{"session_id":"sess-X","hook_event_name":"Stop"}' | "$P" hook
echo 'garbage' | "$P" hook; code=$?
[ "$(wc -l < "$T/p/runs/$run/events.jsonl")" -eq "$before" ] && [ $code -eq 0 ] \
  && ok "unbound session and bad payload write nothing, exit 0" || fail "hook isolation"
echo '{"session_id":"child-1","hook_event_name":"Stop"}' | EUREKA_RUN_ID="$run" "$P" hook
"$P" status --json | J "d['status']" | grep -qx running && ok "a child's Stop is not a wait" || fail "child stop"

# --- claude-dispatch: a child joins the tab's run; EUREKA_TASK gets start/end (fake claude, fake HOME)
mkdir -p "$T/fake" "$T/home/.claude"
printf '#!/usr/bin/env bash\necho "child says hi, run=$EUREKA_RUN_ID"\n' > "$T/fake/claude"; chmod +x "$T/fake/claude"
out="$(echo prompt | HOME="$T/home" PATH="$T/fake:$PATH" EUREKA_TASK=edd/r1/review-b "$HERE/../bin/claude-dispatch" --model test 2>/dev/null)"
[ "$out" = "child says hi, run=$run" ] && ok "dispatch exports the bound run to the child" || fail "dispatch out: $out"
"$P" status --json | J "[(t['status'],t['account']) for t in d['tasks'] if t['id']=='edd/r1/review-b'][0]" | grep -q "'done', 'company'" \
  && ok "dispatch writes the child task start (with account) and end" || fail "dispatch task events"
echo prompt | HOME="$T/home" PATH="$T/fake:$PATH" EUREKA_TASK=edd/r1/review-d EUREKA_TASK_TITLE="Reviewer D" \
  EUREKA_TASK_EXPECT=300 "$HERE/../bin/claude-dispatch" --model claude-x >/dev/null 2>&1
"$P" status --json | J "[(t['title'],t.get('expect_s'),t.get('model')) for t in d['tasks'] if t['id']=='edd/r1/review-d'][0]" \
  | grep -q "'Reviewer D', 300, 'claude-x'" && ok "dispatch sets the title, expected time and model of the child row" \
  || fail "dispatch row: $("$P" status --json | J "[t for t in d['tasks'] if t['id']=='edd/r1/review-d']")"
"$P" start edd/r1/review-e "Reviewer E" --kind agent --expect 60
echo prompt | HOME="$T/home" PATH="$T/fake:$PATH" EUREKA_TASK=edd/r1/review-e "$HERE/../bin/claude-dispatch" --model t >/dev/null 2>&1
[ "$("$P" status --json | J "[t['title'] for t in d['tasks'] if t['id']=='edd/r1/review-e'][0]")" = "Reviewer E" ] \
  && ok "a second start (by claude-dispatch) keeps the title the caller gave" || fail "title overwritten"
out="$(echo prompt | HOME="$T/home" PATH="$T/fake:$PATH" CLAUDE_CODE_SESSION_ID=nobody "$HERE/../bin/claude-dispatch" --model test 2>/dev/null)"
[ "$out" = "child says hi, run=" ] && ok "with no run, dispatch passes nothing" || fail "dispatch no-run: $out"

# --- second tab, ls, run end unbinds
run2="$(CLAUDE_CODE_SESSION_ID=sess-B "$P" run start "Other tab" --skill prd-edd)"
"$P" ls | grep -q "$run2" && "$P" ls | grep -q "$run" && ok "ls lists runs from both tabs" || fail "ls: $("$P" ls)"
"$P" run end --status done --summary "merged"
[ "$("$P" current)" = "" ] && ok "run end unbinds the session" || fail "still bound"
"$P" ls | grep -q "$run " && fail "ended run still in ls" || ok "ended run leaves the active list"
"$P" ls --all | grep -q "$run" && ok "ls --all keeps it" || fail "ls --all"

# --- a new run start in the same tab ends the tab's open run (one active run per tab)
s1="$(CLAUDE_CODE_SESSION_ID=sess-S "$P" run start "Task one" --skill adhoc)"
s2="$(CLAUDE_CODE_SESSION_ID=sess-S "$P" run start "Task two" --skill adhoc)"
st1="$("$P" status "$s1" --json)"
[ "$(J "d['status']" <<<"$st1")" = "done" ] && ok "a second run start ends the tab's open run" \
  || fail "old run status: $(J "d['status']" <<<"$st1")"
J "d['summary'] or ''" <<<"$st1" | grep -q "Superseded by a new task: Task two" \
  && ok "the old run's summary names the new task" || fail "summary: $(J "d['summary']" <<<"$st1")"
[ "$(CLAUDE_CODE_SESSION_ID=sess-S "$P" current)" = "$s2" ] && ok "the tab is bound to the new run" || fail "binding"
s3="$(CLAUDE_CODE_SESSION_ID=sess-S "$P" run start "Side run" --no-bind)"
[ "$("$P" status "$s2" --json | J "d['status']")" != "done" ] \
  && ok "run start --no-bind leaves the tab's run open" || fail "--no-bind ended the tab's run"
CLAUDE_CODE_SESSION_ID=sess-S "$P" run end --summary ok; "$P" run end --run "$s3" --summary ok
s4="$(CLAUDE_CODE_SESSION_ID=sess-S "$P" run start "Task four")"
[ "$("$P" status "$s2" --json | J "d['summary']")" = "ok" ] \
  && ok "a run that already ended is not ended again" || fail "ended run changed"
"$P" run end --run "$s4" --summary ok
"$P" check "$s1" | grep -q "0 errors" && ok "a superseded run passes check" || fail "check: $("$P" check "$s1")"
mkdir -p "$EUREKA_PROGRESS_DIR/sessions"; echo '{"run":"gone-20260101-000000-aaaa"}' > "$EUREKA_PROGRESS_DIR/sessions/sess-G.json"
s5="$(CLAUDE_CODE_SESSION_ID=sess-G "$P" run start "After a deleted run" 2>/dev/null)"
[ -n "$s5" ] && [ ! -e "$EUREKA_PROGRESS_DIR/runs/gone-20260101-000000-aaaa" ] \
  && ok "a bound run that was deleted does not block run start" || fail "deleted bound run: '$s5'"
"$P" run end --run "$s5" --summary ok

# --- check: lint a run's event log for integration mistakes
g="$("$P" run start "Clean run" --no-bind)"
"$P" start s1 "Stage one" --kind stage --run "$g"
"$P" start s1/a "Agent" --kind agent --expect 60 --run "$g"
"$P" end s1/a --run "$g"; "$P" end s1 --run "$g"
"$P" wait --reason "Approve?" --run "$g"; "$P" resume --run "$g"; "$P" run end --run "$g"
"$P" check "$g" >/dev/null && ok "check passes a clean run (exit 0)" || fail "check on a clean run: $("$P" check "$g")"
[ "$("$P" check "$g" --json | J 'len(d["warnings"])')" = "0" ] && ok "a clean run has no warnings" || fail "warnings on clean run"
b="$("$P" run start "Sloppy run" --no-bind)"
"$P" start x --kind agent --run "$b"; "$P" wait --run "$b"; "$P" start y "Y" --run "$b"
out="$("$P" check "$b")"; code=$?
[ $code -eq 1 ] && ok "check exits 1 when a run has errors" || fail "check exit $code"
for want in "no run.end" "task 'x'" "has no --expect" "no title" "wait without --reason" "still waiting"; do
  grep -q "$want" <<<"$out" && ok "check reports: $want" || fail "check misses: $want"
done
f="$("$P" run start "Hidden failure" --no-bind)"
"$P" start s "Stage" --kind stage --run "$f"; "$P" start s/c "Child" --kind agent --expect 9 --run "$f"
"$P" end s/c --status failed --summary "boom" --run "$f"; "$P" end s --run "$f"; "$P" run end --run "$f"
"$P" check "$f" | grep -q "ended done, but s/c failed" && ok "check warns when a parent ends done over a failed child" \
  || fail "hidden failure not reported"
"$P" check "$b" --open >/dev/null && ok "check --open accepts a run that is still going" || fail "check --open"

exit $rc
