#!/usr/bin/env bash
#
# Unit test: the requirement and codebase module scripts (docs/requirement-module-design.md):
# doc-check, intake-state, route-set, route-signals, code-facts, prior-work, probe-run, and the
# brief standard's skeleton. Offline: no model calls, no network (prior-work gets a fake gh).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$HERE/../bin"
ROOT="$HERE/.."
rc=0
T="$(mktemp -d "${TMPDIR:-/tmp}/agora_req.XXXXXX")"; trap 'rm -rf "$T"' EXIT
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }
json() { python3 -c "import json,sys; d=json.load(open(sys.argv[1])); sys.exit(0 if ($2) else 1)" "$1"; }

# A fake `record` on PATH, so route-set never writes to the real record folder; it logs its arguments.
FAKE="$T/fakebin"; mkdir -p "$FAKE"
printf '#!/bin/sh\necho "$@" >> "%s/record.log"\n[ -n "${RECORD_FAIL:-}" ] && { echo "boom" >&2; exit 1; }\nexit 0\n' "$T" > "$FAKE/record"
chmod +x "$FAKE/record"
export PATH="$FAKE:$PATH"

# --- the brief type ---
[ -f "$ROOT/modules/document/standards/brief/standard.md" ] && ok "brief standard present" || fail "brief standard missing"
"$BIN/doc-check" --type brief --file "$ROOT/modules/document/standards/brief/skeleton.md" >/dev/null \
  && ok "the brief skeleton passes doc-check" || fail "skeleton fails its own check"

# --- doc-check ---
NL="$T/nolabel.md"; grep -v '^Risks:$' "$ROOT/modules/document/standards/brief/skeleton.md" > "$NL"
out="$("$BIN/doc-check" --type brief --file "$NL")"; [ $? -eq 3 ] && echo "$out" | grep -q "^LABEL: section 'current state' has no 'Risks:' line" \
  && ok "doc-check needs the skeleton's label lines (Risks:)" || fail "doc-check label: $out"
SK="$ROOT/modules/document/standards/brief/skeleton.md"; B="$T/requirement.md"
mv_py() { python3 - "$@" <<'PY'
import re, sys
p, mode = sys.argv[1], sys.argv[2]
s = open(p).read()
m = re.search(r"## Goal\n.*?\n\n", s, re.S); goal = m.group(0)
if mode == "extra":   s = s.replace("## Scope\n", "## Extra notes\nfree text\n\n## Scope\n")
if mode == "rename":  s = s.replace("## Done when\n", "## Done-when (typo)\n")
if mode == "move":    s = s.replace(goal, "").replace("## Route\n", goal + "## Route\n")
if mode == "fence":   s = s.replace(goal, "```\n" + goal + "```\n\n")
if mode == "notitle": s = s.split("\n", 1)[1]
if mode == "front":   s = "---\ntitle: x\n---\n" + s
open(p, "w").write(s)
PY
}
cp "$SK" "$B"; mv_py "$B" extra
"$BIN/doc-check" --type brief --file "$B" >/dev/null && ok "an extra section between skeleton sections is allowed" || fail "extra section refused"
cp "$SK" "$B"; mv_py "$B" rename
out="$("$BIN/doc-check" --type brief --file "$B")"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q "^MISSING: section 'done when' is missing" && ok "a missing section fails (exit 3) and is named" || fail "missing: exit $code: $out"
cp "$SK" "$B"; mv_py "$B" move
out="$("$BIN/doc-check" --type brief --file "$B")"; code=$?
[ $code -eq 3 ] && [ "$(echo "$out" | grep -c '^ORDER:')" = 1 ] && echo "$out" | grep -q "^ORDER: section 'goal' is out of order" \
  && ok "a moved section is the only one named out of order" || fail "order: exit $code: $out"
cp "$SK" "$B"; mv_py "$B" fence
out="$("$BIN/doc-check" --type brief --file "$B")"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q "'goal' is missing" && ok "a heading inside a code block does not count" || fail "fence: exit $code: $out"
cp "$SK" "$B"; mv_py "$B" notitle
out="$("$BIN/doc-check" --type brief --file "$B")"; echo "$out" | grep -q "^TITLE:" && ok "a missing title line is named TITLE" || fail "title: $out"
cp "$SK" "$B"; mv_py "$B" front
"$BIN/doc-check" --type brief --file "$B" >/dev/null && ok "YAML frontmatter before the title is skipped" || fail "frontmatter"
cp "$SK" "$B"; mv_py "$B" rename
out="$("$BIN/doc-check" --type brief --file "$B" --json)"; echo "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); sys.exit(0 if not d['ok'] and d['problems'][0]['kind']=='MISSING' else 1)" \
  && ok "--json gives ok and typed problems" || fail "doc-check --json"
"$BIN/doc-check" --type nosuch --file "$B" >/dev/null 2>&1; [ $? -eq 2 ] && ok "an unknown type exits 2" || fail "unknown type exit"

# --- intake-state ---
F="$T/docs/agora/proj-1-invite-expiry"; mkdir -p "$F/outputs"
echo '{"feature": "proj-1-invite-expiry", "suite": "pending", "stage": "intake", "note": "café · 中文"}' > "$F/agora.json"
IS() { "$BIN/intake-state" --feature-dir "$F" "$@"; }
[ "$(IS get)" = "0" ] && ok "a new folder is at step 0" || fail "get on new folder"
IS done 3 >/dev/null && IS done 7 >/dev/null && [ "$(IS get)" = "7" ] && ok "done moves the marker forward" || fail "done"
IS done 5 >/dev/null 2>&1; [ $? -eq 2 ] && ok "done refuses to go back" || fail "done went back"
IS rewind 5 >/dev/null && [ "$(IS get)" = "5" ] && ok "rewind sets the marker back" || fail "rewind"
IS rewind 9 >/dev/null 2>&1; [ $? -eq 2 ] && ok "rewind refuses a step after the marker" || fail "rewind forward allowed"
IS add-round >/dev/null; [ "$(IS add-round)" = "2" ] && [ "$(IS rounds)" = "2" ] && ok "add-round counts rounds; rounds reads them" || fail "rounds"
IS finished; [ $? -eq 1 ] && ok "not finished before step 15" || fail "finished too early"
IS done 16 >/dev/null 2>&1; [ $? -eq 2 ] && ok "step 16 is refused" || fail "step 16"
IS done 15 >/dev/null 2>&1; [ $? -eq 4 ] && ok "step 15 is refused with no brief" || fail "done 15 without brief"
grep -v '^Risks:$' "$SK" > "$F/outputs/requirement.md"; out="$(IS done 15 2>&1)"; [ $? -eq 4 ] && echo "$out" | grep -q "LABEL: section 'current state'" \
  && ok "step 15 is refused while the brief fails doc-check, with the problems" || fail "done 15 bad brief: $out"
cp "$SK" "$F/outputs/requirement.md"
"$BIN/qledger" --file "$F/outputs/questions.md" add --topic t --question "Keep it?" --recommended yes --affects Scope --kind user --group user --blocking >/dev/null
IS done 15 >/dev/null 2>&1; [ $? -eq 4 ] && ok "step 15 is refused while a blocking question is open" || fail "done 15 with open blocking question"
"$BIN/qledger" --file "$F/outputs/questions.md" answer Q-1 --answer yes --by "user (round 1)" >/dev/null
IS done 15 >/dev/null && IS finished && ok "finished at step 15" || fail "finished at 15"
json "$F/agora.json" "d['stage']=='intake' and d['suite']=='pending'" && ok "intake-state leaves stage and suite alone" || fail "stage or suite changed"
grep -q 'café · 中文' "$F/agora.json" && ok "non-ASCII text stays readable in agora.json" || fail "ensure_ascii"
echo '{bad json' > "$T/bad.json"; mkdir -p "$T/badf"; cp "$T/bad.json" "$T/badf/agora.json"
"$BIN/intake-state" --feature-dir "$T/badf" finished 2>/dev/null; [ $? -eq 2 ] && ok "bad JSON exits 2, never 'not finished'" || fail "bad json"
"$BIN/intake-state" --feature-dir "$T/nothere" get 2>/dev/null; [ $? -eq 2 ] && ok "no agora.json exits 2" || fail "no agora"

# --- intake-state size (size first, design section 4.1) ---
[ "$(IS size)" = "none" ] && ok "size prints none before it is set" || fail "size none"
IS size-set small --by "you (size dialog)" >/dev/null && [ "$(IS size)" = "Small · by you (size dialog)" ] \
  && ok "size-set records the size and who chose it (case ignored)" || fail "size-set"
IS size-set Quick --by "agent" >/dev/null 2>&1; [ $? -eq 3 ] && [ "$(IS size)" = "Small · by you (size dialog)" ] \
  && ok "an agent cannot lower the size (exit 3, size kept)" || fail "agent lowered size"
IS size-set Large --by "agent (step 12)" >/dev/null 2>&1; [ $? -eq 3 ] && ok "an agent cannot raise the size either" || fail "agent raised"
IS size-set Bug --by "agent" >/dev/null 2>&1; [ $? -eq 3 ] && ok "an agent cannot switch a feature size to Bug" || fail "agent bug switch"
IS size-set Standard --by "you (growth)" >/dev/null && json "$F/agora.json" "d['size']['tier']=='Standard' and d['size']['previous']=='Small'" \
  && ok "a person may raise the size; the old size is kept as previous" || fail "raise"
mkdir -p "$T/nosize"; echo '{}' > "$T/nosize/agora.json"
"$BIN/intake-state" --feature-dir "$T/nosize" size-set Small --by agent >/dev/null 2>&1; [ $? -eq 3 ] \
  && ok "an agent cannot set the first size" || fail "agent first size"
echo '{"size": "Small"}' > "$T/nosize/agora.json"
"$BIN/intake-state" --feature-dir "$T/nosize" size >/dev/null 2>&1; [ $? -eq 2 ] && ok "a size key that is not an object exits 2" || fail "size not object"
IS size-set Quick --by "you" >/dev/null && [ "$(IS size)" = "Quick · by you" ] && ok "a person may lower the size" || fail "person lower"
IS size-set "Standard + EDD" --by you >/dev/null 2>&1; [ $? -eq 2 ] && ok "a size that is not Quick, Small, Standard, Large or Bug is refused" || fail "bad size"
IS size-set Large --by "  " >/dev/null 2>&1; [ $? -eq 2 ] && ok "an empty --by is refused" || fail "empty by"
json "$F/agora.json" "d['stage']=='intake' and d['intake_step']==15" && ok "size-set leaves the marker and the stage alone" || fail "size-set touched marker"

# --- second-analysis (design section 4.2), with a fake run-model.sh ---
mkdir -p "$T/sa"; SA="$(cd "$T/sa" && pwd -P)"; SF="$SA/repo/docs/agora/f"; mkdir -p "$SF/inputs" "$SF/outputs" "$SA/other"
echo "refactor the x helper" > "$SF/inputs/source-1.md"
cat > "$SA/good.txt" <<'EOF'
Here is my analysis.
```
## Goal
Make x simpler.

## Meanings
None.

## Smallest change
One client.

## Files and callers
- primary · app/x.php:3 · helper · moved

## Facts
- F-1 · primary · app/x.php:3 · x calls y
- F-2 · primary · app/y.php:9 · y holds the demo guard

## Risks
None.

## Scope
In:
- x
Out:
- z

## Done when
1. tests pass · check: composer test

## Questions
- A-1 · Must the XML stay the same? · recommended: yes · callers parse it · blocking

ANALYSIS: 2 facts · 1 questions
```
EOF
cat > "$SA/rm.sh" <<EOF
#!/bin/sh
echo "\$@" >> "$SA/rm.log"
pwd >> "$SA/rm.log"
case "\${FAKE_MODE:-good}" in
  good) sleep 1; cat "$SA/good.txt";;
  count) sed 's/2 facts/3 facts/' "$SA/good.txt";;
  nosec) grep -v '^## Risks' "$SA/good.txt";;
  order) sed 's/^## Risks/## Riskz/' "$SA/good.txt";;
  retry) if [ -f "$SA/tried" ]; then cat "$SA/good.txt"; else touch "$SA/tried"; exit 6; fi;;
  timeout) exit 124;;
  answered) echo "run-model.sh: ANSWERED-BY claude-auto-fable (requested: codex, which was usage-limited)" >&2
            echo "run-model.sh: INDEPENDENCE degraded" >&2; cat "$SA/good.txt";;
  slow) sleep 30; cat "$SA/good.txt";;
  noq) sed 's/ · blocking\$//' "$SA/good.txt";;
  qtail) sed 's/ · blocking\$/ · blocking for billing, not for access/' "$SA/good.txt";;
  limit) echo "LIMITED-UNTIL 2026-12-06T03:00" >&2; exit 7;;
  empty) exit 6;;
  boom) echo "bad flag" >&2; exit 2;;
esac
EOF
chmod +x "$SA/rm.sh"
SAN() { RUN_MODEL="$SA/rm.sh" "$BIN/second-analysis" "$@"; }
[ "$(SAN status --feature-dir "$SF")" = "none" ] && ok "second-analysis: status is none before a start" || fail "sa status none"
SAN start --feature-dir "$SF" >/dev/null 2>&1; [ $? -eq 2 ] && ok "second-analysis: start needs a --repo" || fail "sa no repo"
mkdir -p "$SA/nosrc/outputs"; SAN start --feature-dir "$SA/nosrc" --repo "primary=$SA/repo" >/dev/null 2>&1; [ $? -eq 2 ] \
  && ok "second-analysis: start refuses a folder with no sources" || fail "sa no sources"
out="$(SAN start --feature-dir "$SF" --repo "primary=$SA/repo" --repo "web=$SA/other")"
echo "$out" | grep -q "^STARTED pid [0-9]* · preset codex" && ok "second-analysis: start runs in the background (default preset codex)" || fail "sa start: $out"
out="$(SAN wait --feature-dir "$SF" --timeout 30)"; rc_w=$?
[ $rc_w -eq 0 ] && echo "$out" | grep -q "^ANALYSIS: ok · 2 facts · 1 questions" && head -1 "$SF/outputs/second/analysis.md" | grep -q "^## Goal" \
  && ! grep -q '```' "$SF/outputs/second/analysis.md" && ok "second-analysis: wait returns the cleaned, checked analysis" || fail "sa wait: $out"
grep -q -- "--add-dir $SA/other" "$SA/rm.log" && ! grep -q -- "--add-dir $SF" "$SA/rm.log" && grep -qx "$SA/repo" "$SA/rm.log" \
  && ok "second-analysis: runs from the primary repo; other repos get --add-dir, the folder inside it does not" || fail "sa args: $(cat "$SA/rm.log")"
grep -q "$SF/inputs/source-1.md" "$SF/outputs/second/prompt.md" && ! grep -q "{[A-Z_]*}" "$SF/outputs/second/prompt.md" \
  && grep -q "notes in \`$SF\`" "$SF/outputs/second/prompt.md" && grep -q "outputs/. folder" "$SF/outputs/second/prompt.md" \
  && ! grep -qi "requirement.md\|code_facts" "$SF/outputs/second/prompt.md" \
  && ok "second-analysis: the prompt names the sources, not the lead's brief or facts" || fail "sa prompt"
out="$(SAN start --feature-dir "$SF" --repo "primary=$SA/repo")"; [ $? -eq 0 ] && echo "$out" | grep -q "^ALREADY-DONE" \
  && ok "second-analysis: start after a finished run says ALREADY-DONE and runs nothing" || fail "sa already done: $out"
[ "$(SAN status --feature-dir "$SF")" = "ok" ] && ok "second-analysis: status ok after a valid run" || fail "sa status ok"
echo "a new source" > "$SF/inputs/source-2.md"; : > "$SA/rm.log"
out="$(SAN start --feature-dir "$SF" --repo "primary=$SA/repo")"; echo "$out" | grep -q "^STARTED" && [ ! -f "$SF/outputs/second/analysis.md" ] \
  && grep -q "source-2.md" "$SF/outputs/second/prompt.md" && ok "second-analysis: a new source restarts the analysis" || fail "sa new source: $out"
SAN wait --feature-dir "$SF" --timeout 30 >/dev/null; rm -f "$SF/inputs/source-2.md"
out="$(FAKE_MODE=slow SAN start --feature-dir "$SF" --repo "primary=$SA/repo" --restart)"; echo "$out" | grep -q "^STARTED" || fail "sa restart: $out"
out="$(SAN start --feature-dir "$SF" --repo "primary=$SA/repo")"; echo "$out" | grep -q "^ALREADY-RUNNING" && ok "second-analysis: start while a run is active says ALREADY-RUNNING" || fail "sa already running: $out"
[ "$(SAN status --feature-dir "$SF")" = "running" ] && ok "second-analysis: status running while it runs" || fail "sa status running"
out="$(SAN wait --feature-dir "$SF" --timeout 2)"; [ $? -eq 5 ] && echo "$out" | grep -q "^ANALYSIS: running" && ok "second-analysis: wait exits 5 at its time limit" || fail "sa wait 5: $out"
[ "$(SAN stop --feature-dir "$SF")" = "STOPPED" ] && SAN status --feature-dir "$SF" | grep -q "^failed (stopped)" \
  && ok "second-analysis: stop ends the run and status says failed (stopped)" || fail "sa stop"
[ "$(SAN stop --feature-dir "$SF")" = "NOT-RUNNING" ] && ok "second-analysis: stop with no run says NOT-RUNNING" || fail "sa stop none"
for mode in count qtail nosec order noq limit empty boom timeout retry answered; do
  rm -rf "$SF/outputs/second" "$SA/tried"; : > "$SA/rm.log"
  rm -rf "$SF/outputs/second"
  FAKE_MODE=$mode SAN run --feature-dir "$SF" --repo "primary=$SA/repo"
  out="$(SAN wait --feature-dir "$SF" --timeout 5)"; rc_w=$?
  n="$(grep -c -- '--preset' "$SA/rm.log")"
  case $mode in
    count) [ $rc_w -eq 0 ] && grep -qx "ANALYSIS: 2 facts · 1 questions" "$SF/outputs/second/analysis.md" \
             && ok "second-analysis: a wrong count on the ANALYSIS line is corrected, not refused" || fail "sa count: $out"; continue;;
    qtail) [ $rc_w -eq 0 ] && ok "second-analysis: a blocking field with a note after it is accepted" || fail "sa qtail: $out"; continue;;
    retry) [ $rc_w -eq 0 ] && [ "$n" = "2" ] && [ -f "$SF/outputs/second/analysis.raw.2" ] \
             && ok "second-analysis: an empty first run is retried once, and the retry counts" || fail "sa retry: $out ($n)"; continue;;
    answered) [ $rc_w -eq 0 ] && echo "$out" | grep -q "answered by claude-auto-fable (independence degraded)" \
             && ok "second-analysis: wait names the fallback preset that answered" || fail "sa answered: $out"; continue;;
    nosec) want="sections missing: Risks";; order) want="sections";; noq) want="not in the A-n format";;
    limit) want="limited until 2026-12-06T03:00";; empty) want="empty output.*after one retry";; boom) want="run-model exit 2";;
    timeout) want="timeout";;
  esac
  [ $rc_w -eq 4 ] && echo "$out" | grep -q "^ANALYSIS: failed (.*$want" && [ ! -f "$SF/outputs/second/analysis.md" ] \
    && ok "second-analysis: $mode → failed, no analysis.md" || fail "sa $mode: $out"
  case $mode in limit|timeout|boom) [ "$n" = "1" ] && ok "second-analysis: $mode is not retried" || fail "sa $mode retried ($n)";; esac
done
rm -rf "$SF/outputs/second"; FAKE_MODE=empty SAN run --feature-dir "$SF" --repo "primary=$SA/repo"
[ -f "$SF/outputs/second/analysis.raw" ] && ok "second-analysis: the raw output is kept after a failure" || fail "sa raw kept"
rm -rf "$SF/outputs/second"; RUN_MODEL="$SA/not-there" "$BIN/second-analysis" run --feature-dir "$SF" --repo "primary=$SA/repo"
out="$(SAN wait --feature-dir "$SF" --timeout 5)"; [ $? -eq 4 ] && echo "$out" | grep -q "crashed" \
  && ok "second-analysis: a crash in the run still leaves a result for wait" || fail "sa crash: $out"
OF="$SA/outside-f"; mkdir -p "$OF/inputs" "$OF/outputs"; echo "x" > "$OF/inputs/source-1.md"; : > "$SA/rm.log"
SAN run --feature-dir "$OF" --repo "primary=$SA/repo"; grep -q -- "--add-dir $OF" "$SA/rm.log" \
  && ok "second-analysis: a feature folder outside the primary repo gets --add-dir" || fail "sa outside folder"
rm -rf "$OF/outputs/second"; SAN run --feature-dir "$OF" --repo "primary=$SA/repo" --ask "only the SOAP part"
grep -q "The ask to analyse: only the SOAP part" "$OF/outputs/second/prompt.md" && ok "second-analysis: --ask names the chosen ask in the prompt" || fail "sa ask"
rm -rf "$SF/outputs/second"; mkdir -p "$SF/outputs/second"; echo 999999 > "$SF/outputs/second/run.pid"
out="$(SAN wait --feature-dir "$SF" --timeout 5)"; [ $? -eq 4 ] && echo "$out" | grep -q "ended without a result" \
  && ok "second-analysis: a run that died with no result is a failure" || fail "sa dead run: $out"
[ "$(SAN wait --feature-dir "$SA/nosrc" --timeout 1; echo $?)" != "0" ] && ok "second-analysis: wait with no run fails" || fail "sa wait none"

# --- route-signals ---
cat > "$F/outputs/code_facts.md" <<'EOF'
# Code facts
Repos: backend=/x @ abc1234 (main); frontend=/y @ def5678 (main)
- CF-1 · L2 · repo: backend · path: app/Models/Invite.php:12 · surface: table · invites has no expiry column
- CF-2 · L2 · repo: `Backend` · path: routes/api.php:40 · surface: endpoint · POST /api/invites creates an invite (caller: CF-3) · consumers: frontend, mobile
- CF-3 · L2 · repo: frontend · path: src/api/invites.ts:8 · surface: screen · the invite form posts to /api/invites
- CF-4 · L2 · repo: backend · path: app/Mail/InviteMail.php:20 · surface: event · the mail has no date · consumers: none
- CF-5: this line has no typed fields
- **CF-6** · L2 · repo: backend · path: a.php:1 · surface: page · an unknown surface
- CF-7 · L2 · repo: backend · path: app/Mail/InviteMail.php:9 · surface: event · the mail is queued · consumers: frontend
- CF-8 · L2 · repo: backend · path: app/Mail/InviteMail.php:9 · surface: event · the mail is sent at once; replaces CF-7
EOF
out="$("$BIN/route-signals" --feature-dir "$F")"
python3 - "$out" <<'PY' && ok "route-signals: one parser, case and backticks ignored, consumers none ignored, replaced and untyped facts not counted" || fail "route-signals: $out"
import json,sys; d=json.loads(sys.argv[1])
assert d["facts"]==8, d; assert d["repos"]==["backend","frontend","mobile"], d
assert d["cross_repo_contract_count"]==1 and d["cross_repo_contracts"][0]=={"fact":"CF-2","owner":"backend","consumers":["frontend","mobile"]}, d
assert d["untyped"]==["CF-5","CF-6"], d; assert d["replaced"]==["CF-7"], d
assert d["surfaces_cited"]=={"table":1,"endpoint":1,"screen":1,"event":2}, d
PY
"$BIN/route-signals" --feature-dir "$T/nothere" >/dev/null 2>&1; [ $? -eq 2 ] && ok "route-signals with no file exits 2" || fail "route-signals no file"

# --- code-facts (same file) ---
CF() { "$BIN/code-facts" --feature-dir "$1" "$2"; }
[ "$(CF "$F" next)" = "CF-9" ] && ok "next counts untyped fact lines too" || fail "next: $(CF "$F" next)"
out="$(CF "$F" check)"; code=$?
miss=""
for want in "line 7: the id must be followed by" "line 8: surface must be one of" "repo 'mobile' is not in a 'Repos' header" ; do echo "$out" | grep -qF "$want" || miss="$miss [$want]"; done
[ $code -eq 3 ] && [ -z "$miss" ] && ok "check reports an untyped line, an unknown surface, a consumer missing from the header" || fail "check (exit $code) missing$miss: $out"
G="$T/cf"; mkdir -p "$G/outputs"
[ "$(CF "$G" next)" = "CF-1" ] && ok "next is CF-1 with no file" || fail "next on new"
CF "$G" check >/dev/null 2>&1; [ $? -eq 2 ] && ok "check with no file exits 2" || fail "check no file"
cat > "$G/outputs/code_facts.md" <<'EOF'
# Code facts
Repos: backend=/x @ abc1234 (main)
Repos (from CF-3): frontend=/y @ def5678 (main)
- CF-1 · L2 · repo: backend · path: app/Models/Invite.php:12 · surface: table · invites has no expiry column
- CF-2 · L3 · repo: backend · path: routes/api.php:40-52 · surface: endpoint · routes/api.php:40 → InviteController.php:42 → Invite.php:12: no expiry is set on any path · consumers: frontend · ignored-tail-check
- CF-3 · L2 · repo: frontend · path: src/api/invites.ts:8 · surface: screen · the form posts to /api/invites
- CF-4 · L4 · repo: backend · path: outputs/probes/Q-7.txt:1 · surface: table · 41 207 invites exist (probe of Q-7)
- CF-5 · L2 · repo: backend · path: app/Http/Kernel.php:30 · surface: config · the invite route has no throttle · middleware (a dot in the fact text)
- CF-6 · L2 · repo: backend · path: routes/api.php:40 · surface: endpoint · POST /api/invites is used by the web app (caller: CF-3) · consumers: frontend
- CF-7 · L2 · repo: backend · path: app/Models/Invite.php:12 · surface: table · invites has an expiry column after all; replaces CF-1
EOF
out="$(CF "$G" check)"; code=$?
# CF-2's last field is not consumers, so its consumers text is fact text: valid.
[ $code -eq 0 ] && ok "good lines pass: L3 chain, L4 probe, two Repos lines, '·' in fact text, caller, replaces" || fail "good lines (exit $code): $out"
[ "$("$BIN/route-signals" --feature-dir "$G" | python3 -c 'import json,sys; print(json.load(sys.stdin)["untyped"])')" = "[]" ] \
  && ok "a file that passes check has no untyped fact in route-signals" || fail "cross-check untyped"
cat >> "$G/outputs/code_facts.md" <<'EOF'
- CF-6 · L2 · repo: backend · path: x.php:1 · surface: none · a reused number
- CF-9 · L4 · repo: backend · path: app/x.php · surface: table · ran it
- CF-10 · L4 · repo: backend · path: outputs/probes/Q-8.txt:1 · surface: table · counted rows
- CF-11 · L3 · repo: backend · path: a.php:3 · surface: none · read the whole path
- CF-12 · L2 · repo: backend · path: a.php · surface: none · no line number
- CF-13 · L2 · repo: backend · path: a.php:3 · surface: none ·
- CF-14 · L2 · repo: backend · path: a.php:3
- CF-15 · L2 · repo: · path: a.php:3 · surface: none · blank repo
- CF-16 · L2 · repo: backend · path: a.php:3 · surface: none · empty consumers · consumers:
- CF-17 · L2 · repo: backend · path: a.php:3 · surface: none · fixes a later one; replaces CF-30
- CF-18 · L2 · repo: backend · path: a.php:3 · surface: none · used by the web app · consumers: frontend
- CF-19 · L5 · repo: backend · path: a.php:3 · surface: none · bad level
- CF-20 · L2 · repo: ghost · path: a.php:3 · surface: none · a repo not in the header
EOF
out="$(CF "$G" check)"; code=$?
miss=""
for want in "CF-6 is used twice" "an L4 fact needs 'path: outputs/probes/Q-N.txt:1'" "must name Q-8" "an L3 fact must show the path" \
  "path must be '<file>:<line>'" "the fact text is empty" "needs: CF-N · level" "field repo must be" "'consumers:' with no repo" \
  "'replaces CF-30' must name an earlier fact" "needs '(caller: CF-M)'" "proof level 'L5'" "repo 'ghost' is not in a 'Repos' header"; do
  echo "$out" | grep -qF "$want" || miss="$miss [$want]"; done
[ $code -eq 3 ] && [ -z "$miss" ] && ok "check names each of 13 kinds of bad line" || fail "check problems (exit $code) missing$miss: $out"
cat >> "$G/outputs/code_facts.md" <<'EOF'
- CF-21 · L2 · repo: backend · path: x.php:1 · surface: none · fixes the bad level line; replaces CF-19
- CF-22 · L2 · repo: backend · path: x.php:2 · surface: none · fixes the untyped line; replaces CF-14
- CF-23 · L4 · repo: backend · path: outputs/probes/Q-8-control.txt:1 · surface: table · the table has rows (control probe of Q-8)
EOF
out="$(CF "$G" check)"
! echo "$out" | grep -q "proof level 'L5'" && ! echo "$out" | grep -q "^PROBLEM: line [0-9]*: needs: CF-N" && ! echo "$out" | grep -q "Q-8-control" \
  && ok "a replaced fact no longer fails check, typed or not; an L4 control file is accepted" || fail "replace bad lines: $out"
[ "$(CF "$G" next)" = "CF-24" ] && ok "next follows the highest number, with gaps, repeats and replaced lines" || fail "next gaps"
printf -- '- CF-1 · L2 · repo: backend · path: a.php:3 · surface: none · no header\n' > "$G/outputs/code_facts.md"
out="$(CF "$G" check)"; echo "$out" | grep -q "needs a 'Repos:" && ok "a file with facts and no Repos header fails" || fail "no header"

# --- route-set ---
RS() { "$BIN/route-set" --feature-dir "$F" "$@"; }
RS --tier Standard --by agent >/dev/null 2>&1; [ $? -eq 3 ] && ok "with no proposal, an agent may not set the route" || fail "no proposal, agent allowed"
echo '{"tier": "Small"}' > "$F/outputs/route-proposal.json"
RS --from-proposal --by agent >/dev/null 2>&1; [ $? -eq 3 ] && ok "a proposal with no needs_yes key needs a person" || fail "missing needs_yes"
echo '{"tier": "Standard + EDD", "what_doc": "spec", "how_doc": "edd", "needs_yes": true, "rows": []}' > "$F/outputs/route-proposal.json"
RS --from-proposal --by agent >/dev/null 2>&1; [ $? -eq 3 ] && ok "a proposal that needs a yes is refused without a person" || fail "needs_yes not enforced"
RS --from-proposal --by "user-proxy agent" >/dev/null 2>&1; [ $? -eq 3 ] && ok "'user-proxy agent' is not a person" || fail "prefix match too loose"
RS --tier Huge --by you >/dev/null 2>&1; [ $? -eq 2 ] && ok "an unknown tier is refused" || fail "unknown tier"
RS --by you >/dev/null 2>&1; [ $? -eq 2 ] && ok "no --tier and no --from-proposal exits 2" || fail "no tier"
RS --tier standard --by "you" --reason "no other team uses the API yet" >/dev/null \
  && json "$F/agora.json" "d['suite']=='sdd' and d['stage']=='requirements' and d['route']['tier']=='Standard' and d['route']['how_doc']=='design full' and d['route']['proposed_tier']=='Standard + EDD' and d['route']['confirmed_by']=='you' and d['intake_step']==15" \
  && ok "a person may pick another tier (case ignored); suite, route and first stage are written" || fail "route-set write: $(cat "$F/agora.json")"
grep -q -- "--what route of proj-1-invite-expiry: Standard" "$T/record.log" && grep -q -- "--decided_by you" "$T/record.log" \
  && ok "a decision record is written with the tier and the person" || fail "record call: $(cat "$T/record.log" 2>/dev/null)"
echo '{"tier": "Small", "needs_yes": false}' > "$F/outputs/route-proposal.json"
RS --tier Large --by agent >/dev/null 2>&1; [ $? -eq 3 ] && ok "an agent may not pick a tier other than the proposal" || fail "agent changed tier"
RS --from-proposal --by "agent (no yes needed)" >/dev/null 2>&1; [ $? -eq 2 ] && ok "a second route needs --stage" || fail "second route without --stage"
RS --from-proposal --by "agent (no yes needed)" --stage nonsense >/dev/null 2>&1; [ $? -eq 2 ] && ok "a stage that is not in the suite is refused" || fail "bad stage"
RECORD_FAIL=1 RS --from-proposal --by "agent (no yes needed)" --stage design >"$T/o" 2>"$T/e"; code=$?
[ $code -eq 0 ] && grep -q "decision not recorded (boom)" "$T/e" && grep -q "(was requirements)" "$T/o" \
  && json "$F/agora.json" "d['route']['tier']=='Small' and d['route']['previous_tier']=='Standard' and d['stage']=='design'" \
  && ok "no yes needed: written with the previous tier; a failed record warns and still exits 0" || fail "from-proposal: exit $code $(cat "$T/e")"
RS --tier Bug --by "PM (2026-12-05)" --stage understand >/dev/null && json "$F/agora.json" "d['suite']=='fix' and d['stage']=='understand'" \
  && ok "a PM may confirm; tier Bug goes to suite fix" || fail "Bug / PM"
F2="$T/docs/agora/proj-2"; mkdir -p "$F2/outputs"; echo '{}' > "$F2/agora.json"
"$BIN/route-set" --feature-dir "$F2" --tier Large --by you >/dev/null && json "$F2/agora.json" "d['suite']=='prd' and d['stage']=='refine'" \
  && ok "Large goes to suite prd, stage refine" || fail "Large"
"$BIN/route-set" --tiers | grep -q "^Bug .*first stage understand" && ok "--tiers prints the first stage" || fail "--tiers"
cp "$T/bad.json" "$F2/outputs/route-proposal.json"
"$BIN/route-set" --feature-dir "$F2" --tier Small --by you --stage requirements 2>/dev/null; [ $? -eq 2 ] && ok "a broken proposal file exits 2" || fail "bad proposal json"

# --- prior-work: a temp bin with git, python3 and a fake gh ---
R="$T/repo"; mkdir -p "$R/docs/agora/proj-1-old" "$R/docs/agora/proj-10-other" && touch "$R/docs/agora/proj-1-file.md"
git -C "$R" init -q
for m in "PROJ-1 add invite expiry" "PROJ-10 other work" "PROJ-123 more" "fix [draft] label"; do
  git -C "$R" -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit -q --allow-empty -m "$m"; done
PB="$T/pwbin"; mkdir -p "$PB"; ln -s "$(command -v git)" "$PB/git"; ln -s "$(command -v python3)" "$PB/python3"
printf 'ORIGIN: jira PROJ-1 · Story · status: Done · 2026-12-01\n\nThe status page shows when the import is done.\n' > "$T/source-1.md"
printf 'ORIGIN: jira PROJ-1 · Story · 2026-12-01\n\nstatus: Done is not in the origin line.\n' > "$T/source-2.md"
out="$(PATH="$PB" "$BIN/prior-work" --key PROJ-1 --repo "$R" --sources "$T/source-1.md" "$T/source-2.md" "$T/missing.md" --exclude proj-1-invite --json)"
python3 - "$out" <<'PY' && ok "prior-work: whole-key match, folders only, ORIGIN status only, gh missing and an unreadable source reported" || fail "prior-work: $out"
import json,sys; d=json.loads(sys.argv[1])
assert len(d["commits"])==1 and "PROJ-1 add invite expiry" in d["commits"][0], d
assert d["folders"]==["proj-1-old"], d
assert d["pr_check"]=="not run: gh not installed", d
assert d["ticket_status"]==["source-1.md: Done"], d
assert d["status_check"].startswith("partly run: not readable: missing.md"), d
PY
out="$(PATH="$PB" "$BIN/prior-work" --words "[draft]" --repo "$R")"
echo "$out" | grep -q "^Commits: .*fix \[draft\] label" && echo "$out" | grep -q "^Ticket status: none found (not checked (no --sources))" \
  && ok "--words is a fixed phrase, not a regex; the plain output says what was not checked" || fail "prior-work words: $out"
printf '#!/bin/sh\necho "#7 MERGED PROJ-1 add expiry"\necho "#9 OPEN PROJ-10 other"\n' > "$PB/gh"; chmod +x "$PB/gh"
out="$(PATH="$PB" "$BIN/prior-work" --key PROJ-1 --repo "$R" --json)"
python3 -c "import json,sys; d=json.loads(sys.argv[1]); sys.exit(0 if d['prs']==['#7 MERGED PROJ-1 add expiry'] and d['pr_check']=='ok' else 1)" "$out" \
  && ok "PRs from gh are kept only when they name the whole key" || fail "prior-work gh: $out"
printf '#!/bin/sh\ni=0; while [ $i -lt 200 ]; do echo "#$i OPEN PROJ-1$i other"; i=$((i+1)); done\n' > "$PB/gh"
out="$(PATH="$PB" "$BIN/prior-work" --key PROJ-1 --repo "$R" --json)"
python3 -c "import json,sys; d=json.loads(sys.argv[1]); sys.exit(0 if 'prs' in d['truncated'] else 1)" "$out" \
  && ok "a full raw gh result is marked truncated, even when the key filter leaves few" || fail "gh truncation: $out"
printf '#!/bin/sh\necho "gh: not logged in" >&2\nexit 1\n' > "$PB/gh"
out="$(PATH="$PB" "$BIN/prior-work" --key PROJ-1 --repo "$R" --json)"
python3 -c "import json,sys; d=json.loads(sys.argv[1]); sys.exit(0 if d['pr_check']=='not run: gh: not logged in' else 1)" "$out" \
  && ok "a failing gh is reported, not shown as no PRs" || fail "gh fail: $out"
PATH="$PB" "$BIN/prior-work" --key PROJ-1 --repo "$T/nothere" >/dev/null 2>&1; [ $? -eq 2 ] && ok "a --repo that is not a folder exits 2" || fail "bad repo"
out="$(PATH="$PB" "$BIN/prior-work" --key PROJ-1 --repo "$T" --json)"
python3 -c "import json,sys; d=json.loads(sys.argv[1]); sys.exit(0 if d['commit_check'].startswith('not run') else 1)" "$out" \
  && ok "a folder that is not a git repo: the commit check says not run" || fail "commit_check: $out"
"$BIN/prior-work" >/dev/null 2>&1; [ $? -eq 2 ] && ok "prior-work needs a key or words" || fail "prior-work usage"

# --- probe-run ---
H="$T/probe"; mkdir -p "$H/outputs"
deny_miss=""
while IFS= read -r c; do [ -z "$c" ] && continue
  "$BIN/probe-run" --check --cmd "$c" >/dev/null; [ $? -eq 3 ] || deny_miss="$deny_miss [$c]"
done <<'CMDS'
rm -rf x
echo hi > f.txt
ls &> f.txt
cp a b
touch x
find . -name x -delete
sed -i '' s/a/b/ f
git push
git -C . push origin main
git pull
git add .
mysql -e 'DELETE FROM invites'
mysql -e 'UPDATE app.users SET a=1'
mysql -e 'UPDATE `users` AS u SET a=1'
mysql -e 'INSERT IGNORE INTO t VALUES (1)'
mysql -e 'CREATE TEMPORARY TABLE x (a int)'
mysql app < dump.sql
redis-cli FLUSHALL
php artisan migrate
php artisan test
php artisan key:generate
php artisan tinker --execute 'Invite::destroy(1);'
php artisan tinker --execute 'Cache::flush();'
vendor/bin/phpunit
curl -X POST http://localhost/x
curl -sX POST http://localhost/x
curl --request POST http://localhost/x
curl -d'{"a":1}' http://localhost/x
curl -o out.html http://localhost/
curl https://api.example.com/v1/users
gh pr merge 7
npm install
cat .env
printenv
php artisan config:show database
mysql -e 'SELECT * FROM users'
CMDS
[ -z "$deny_miss" ] && ok "the deny list refuses file, git, database, app, test, network, package and secret commands" || fail "deny list let through:$deny_miss"
read_miss=""
while IFS= read -r c; do [ -z "$c" ] && continue
  "$BIN/probe-run" --check --cmd "$c" >/dev/null || read_miss="$read_miss [$c]"
done <<'CMDS'
grep -c invite app/x.php
wc -l < data.csv
mysql -e 'SELECT COUNT(*) FROM invites WHERE expires_at > NOW()'
mysql -e 'SELECT COUNT(*) FROM users WHERE age >= 18'
mysql -e 'SHOW CREATE TABLE invites'
php artisan tinker --execute 'echo Invite::whereNull("expires_at")->count();'
jq 'select(.a > 1)' data.json
grep -n "->expires" app/Models/Invite.php
git log -1
git tag --list
git stash list
git -C . log --oneline -3
php artisan route:list
php artisan config:show app.timezone
curl -s http://localhost:8000/api/health
ls 2>/dev/null
CMDS
[ -z "$read_miss" ] && ok "the deny list lets plain reads through, also with > or -> inside quotes" || fail "deny list refused reads:$read_miss"
out="$("$BIN/probe-run" --feature-dir "$H" --qid Q-7 --repo "rp=$R" --cmd 'echo 41207; echo "DB_PASSWORD=hunter2"; exit 0')"
f="$H/outputs/probes/Q-7.txt"
head -1 "$f" | grep -q '^PROBE Q-7 · exit 0 · .* · rp @ ' && sed -n 2p "$f" | grep -q '^\$ echo 41207; echo "DB_PASSWORD=\*\*\*' && grep -q '^41207$' "$f" \
  && grep -q 'DB_PASSWORD=\*\*\*' "$f" && ! grep -q hunter2 "$f" && ok "probe-run saves the header, the command and the output, with secrets masked" || fail "probe output: $(cat "$f")"
"$BIN/probe-run" --feature-dir "$H" --qid Q-7 --repo "rp=$R" --cmd 'echo again' >/dev/null 2>&1; [ $? -eq 2 ] && grep -q '^41207$' "$f" \
  && ok "a second run on the same question never overwrites the file" || fail "overwrite"
cat > "$T/secrets.sh" <<'SH'
printf '%s\n' '"password": "s3cret one"' 'DB_PASSWORD="two words"' 'APP_KEY=base64:abc' 'AWS_ACCESS_KEY_ID=AKIA123' \
  'DATABASE_URL=mysql://user:pa55@db/app' 'Authorization: Bearer abc.def' 'mail.password ........ hunter3' 'password_resets: 12'
SH
"$BIN/probe-run" --feature-dir "$H" --qid Q-12 --repo "rp=$R" --cmd "bash $T/secrets.sh" >/dev/null
g="$H/outputs/probes/Q-12.txt"
leak=""; for w in s3cret "two words" abc AKIA123 pa55 abc.def hunter3; do grep -q -- "$w" "$g" && leak="$leak [$w]"; done
[ -z "$leak" ] && grep -q 'password_resets: 12' "$g" && grep -q 'mysql://user:\*\*\*@db/app' "$g" \
  && ok "secrets are masked in JSON, quoted, key, URL, header and dot-leader forms; plain counts stay" || fail "secret leak:$leak $(cat "$g")"
"$BIN/probe-run" --feature-dir "$H" --qid Q-7 --suffix control --repo "rp=$R" --cmd 'echo 99' >/dev/null && grep -q '^99$' "$H/outputs/probes/Q-7-control.txt" \
  && ok "--suffix writes a control probe file next to the main one" || fail "suffix"
"$BIN/probe-run" --feature-dir "$H" --qid Q-7 --suffix "../x" --repo "rp=$R" --cmd 'echo 1' >/dev/null 2>&1; [ $? -eq 2 ] && ok "a suffix with a path is refused" || fail "suffix path"
"$BIN/probe-run" --feature-dir "$H" --qid Q-8 --repo "rp=$R" --cmd 'exit 5' >/dev/null; [ $? -eq 0 ] && head -1 "$H/outputs/probes/Q-8.txt" | grep -q 'exit 5' \
  && ok "a command that fails still ran: exit 0, its code on line 1" || fail "probe failing command"
"$BIN/probe-run" --feature-dir "$H" --qid Q-9 --repo "rp=$R" --cmd 'echo partial; sleep 5' --timeout 1 >/dev/null; [ $? -eq 4 ] \
  && head -1 "$H/outputs/probes/Q-9.txt" | grep -q 'exit stopped' && grep -q '^partial$' "$H/outputs/probes/Q-9.txt" && grep -q 'stopped after 1s' "$H/outputs/probes/Q-9.txt" \
  && ok "the time limit stops a probe: exit 4, partial output kept" || fail "probe timeout: $(cat "$H/outputs/probes/Q-9.txt")"
"$BIN/probe-run" --feature-dir "$H" --qid Q-10 --repo "rp=$R" --cmd "printf 'a\377b\n'" >/dev/null && grep -q 'a.*b' "$H/outputs/probes/Q-10.txt" \
  && ok "output that is not UTF-8 is saved, not a crash" || fail "non-utf8"
"$BIN/probe-run" --feature-dir "$H" --qid 7 --repo "rp=$R" --cmd 'ls' >/dev/null 2>&1; [ $? -eq 2 ] && ok "a bad question id exits 2" || fail "bad qid"
"$BIN/probe-run" --feature-dir "$H" --qid Q-11 --repo "rp=$T/nothere" --cmd 'ls' >/dev/null 2>&1; [ $? -eq 2 ] && ok "a missing repo folder exits 2" || fail "missing repo"
"$BIN/probe-run" --feature-dir "$T/typo" --qid Q-11 --repo "rp=$R" --cmd 'ls' >/dev/null 2>&1; [ $? -eq 2 ] && [ ! -d "$T/typo" ] && ok "a mistyped feature folder is not created" || fail "typo dir"
printf 'APP_ENV=local\nDB_HOST=127.0.0.1\nDB_PASSWORD=x\n' > "$R/.env"
out="$("$BIN/probe-run" --env --repo "rp=$R")"; echo "$out" | grep -q "DB hosts=127.0.0.1 · local$" && ! echo "$out" | grep -q PASSWORD && ok "--env shows only env and host, and says local" || fail "env: $out"
printf 'APP_ENV=production\nDB_HOST=db.prod.example.com\n' > "$R/.env"
"$BIN/probe-run" --env --repo "rp=$R" | grep -q "NOT LOCAL" && ok "--env says NOT LOCAL for a remote host" || fail "env remote"
rm -f "$R/.env"
printf 'APP_ENV=local\nDB_HOST=127.0.0.1\nDB_URL=mysql://u:secretpw@db.remote.example.com:3306/app\n' > "$R/.env"
out="$("$BIN/probe-run" --env --repo "rp=$R")"; echo "$out" | grep -q "NOT LOCAL" && ! echo "$out" | grep -q secretpw && ok "a remote DB_URL makes it NOT LOCAL, and the URL is never printed" || fail "env url: $out"
printf 'APP_NAME=x\n' > "$R/.env"
"$BIN/probe-run" --env --repo "rp=$R" | grep -q "UNKNOWN$" && ok "an .env with no database host says UNKNOWN, not local" || fail "env unknown"
rm -f "$R/.env"; "$BIN/probe-run" --env --repo "rp=$R" | grep -q "UNKNOWN" && ok "no .env says UNKNOWN" || fail "no env"
cat >> "$G/outputs/code_facts.md" <<'XEOF'
- CF-24 · L2 · repo: backend · path: x.php:3 · surface: none · a correction with a wrong target; replaces CF-40
- CF-25 · L2 · repo: backend · path: x.php:3 · surface: none · fixes the bad correction; replaces CF-24
XEOF
out="$(CF "$G" check)"; ! echo "$out" | grep -q "CF-40" && ok "a bad correction line can itself be replaced" || fail "replace a replacer: $out"

# --- source-fetch, workspace-scaffold, route-set, workspace-stage, repo-set: one flow ---
W="$T/ws"; mkdir -p "$W" && W="$(cd "$W" && pwd -P)" && git -C "$W" init -q && git -C "$W" -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit -q --allow-empty -m init
S="$W/docs/agora/.staging/1"
p1="$("$BIN/source-fetch" --out "$S" --text "Invites should expire after 7 days.")"
[ "$p1" = "$S/source-1.md" ] && head -1 "$p1" | grep -q '^ORIGIN: prose · typed in the chat · status: none · ' && grep -q '^Invites should expire after 7 days.$' "$p1" \
  && ok "source-fetch stores prose verbatim under an ORIGIN line" || fail "source-fetch text: $(cat "$p1")"
printf '#!/bin/sh\nprintf "JIRA_TYPE: Story\\n# PROJ-1 — Invite expiry\\n| Field | Value |\\n|---|---|\\n| Status | In Progress |\\n## Description\\nAdd an expiry.\\n"\n' > "$FAKE/fetch-jira"; chmod +x "$FAKE/fetch-jira"
p2="$("$BIN/source-fetch" --out "$S" --jira PROJ-1)"
head -1 "$p2" | grep -q '^ORIGIN: jira PROJ-1 · Story · status: In Progress · ' && ok "source-fetch stores a Jira ticket with its type and status" || fail "jira: $(head -1 "$p2")"
printf '#!/bin/sh\necho "not logged in" >&2\nexit 1\n' > "$FAKE/fetch-jira"
"$BIN/source-fetch" --out "$S" --jira PROJ-2 >/dev/null 2>&1; [ $? -eq 4 ] && [ ! -f "$S/source-3.md" ] && ok "a failed fetch exits 4 and writes nothing" || fail "jira fail"
rm -f "$FAKE/fetch-jira"
"$BIN/source-fetch" --out "$S" --ado "https://dev.azure.com/x/_workitems/edit/9" >/dev/null; [ $? -eq 5 ] && ok "an Azure DevOps item asks for a paste (exit 5)" || fail "ado"
WS() { "$BIN/workspace-scaffold" --root "$W" --slug invite-expiry --key PROJ-1 --staging "$S" --kind feature --source-type ticket "$@"; }
out="$(WS)"; FD="$W/docs/agora/proj-1-invite-expiry"
echo "$out" | grep -q "^CREATED $FD" && [ -f "$FD/inputs/source-1.md" ] && [ -f "$FD/inputs/source-2.md" ] && [ ! -d "$S" ] \
  && json "$FD/agora.json" "d['suite']=='pending' and d['stage']=='intake' and d['source_key']=='PROJ-1' and d['kind']=='feature' and d['intake_step']==0" \
  && ok "workspace-scaffold creates the neutral folder and moves the sources in" || fail "scaffold: $out"
echo "$out" | grep -q "^GITIGNORE: " && ok "it says when the staging folder is not git-ignored" || fail "gitignore line"
"$BIN/intake-state" --feature-dir "$FD" done 9 >/dev/null
mkdir -p "$S"; python3 -c "import re,sys; t=open(sys.argv[1]).read(); open(sys.argv[2],'w').write(re.sub(r'\d{4}-\d{2}-\d{2}', '1999-01-01', t, count=1))" "$FD/inputs/source-1.md" "$S/source-1.md"
cmp -s "$FD/inputs/source-1.md" "$S/source-1.md" && fail "the restaged source should differ in its ORIGIN date"
out="$(WS)"; echo "$out" | grep -q "^RESUMED .* · step 9$" && [ ! -f "$FD/inputs/source-3.md" ] && ok "the same source again resumes at the marker, with no copy" || fail "resume same: $out"
mkdir -p "$S"; "$BIN/source-fetch" --out "$S" --text "Also send a reminder a day before." >/dev/null
"$BIN/intake-state" --feature-dir "$FD" add-round >/dev/null
out="$(WS)"; echo "$out" | grep -q "new sources: 1" && [ -f "$FD/inputs/source-3.md" ] && [ "$("$BIN/intake-state" --feature-dir "$FD" get)" = "5" ] \
  && [ "$("$BIN/intake-state" --feature-dir "$FD" rounds)" = "0" ] \
  && ok "a new source is added as the next source-N; the marker goes back to step 5 and the rounds to 0" || fail "resume new: $out"
mkdir -p "$S"; "$BIN/source-fetch" --out "$S" --text "the same ticket, other slug" >/dev/null
out="$("$BIN/workspace-scaffold" --root "$W" --slug other-words --key proj-1 --key PROJ-7 --staging "$S")"
echo "$out" | grep -q "^RESUMED $FD" && [ ! -d "$W/docs/agora/proj-1-other-words" ] && json "$FD/agora.json" "d['source_keys']==['PROJ-1','PROJ-7']" \
  && ok "a folder is found by its key whatever the slug; a second key is recorded" || fail "find by key: $out"
mkdir -p "$S"; "$BIN/source-fetch" --out "$S" --text "second ticket" >/dev/null
out="$("$BIN/workspace-scaffold" --root "$W" --slug x --key PROJ-7 --staging "$S")"; echo "$out" | grep -q "^RESUMED $FD" && json "$FD/agora.json" "d['source_keys']==['PROJ-1','PROJ-7'] and d['source_key']=='PROJ-1'" \
  && ok "resume matches any recorded key and keeps the key order" || fail "second key: $out"
mkdir -p "$W/notstaging"; "$BIN/source-fetch" --out "$W/notstaging" --text "x" >/dev/null
"$BIN/workspace-scaffold" --root "$W" --slug y --staging "$W/notstaging" >/dev/null 2>&1; [ $? -eq 2 ] && [ -f "$W/notstaging/source-1.md" ] \
  && ok "a staging folder outside docs/agora/.staging/ is refused and left alone" || fail "staging guard"
mkdir -p "$S"; "$BIN/source-fetch" --out "$S" --text "x" >/dev/null
"$BIN/workspace-scaffold" --root "$W" --slug invite-expiry --key PROJ-9 --staging "$S" >/dev/null 2>&1; [ $? -eq 0 ] || fail "other key, other folder"
mkdir -p "$S"; "$BIN/source-fetch" --out "$S" --text "x" >/dev/null
mkdir -p "$W/docs/agora/invite-expiry"; "$BIN/workspace-scaffold" --root "$W" --slug invite-expiry --staging "$S" >/dev/null 2>&1; [ $? -eq 10 ] \
  && ok "an existing folder with no matching key exits 10" || fail "exit 10"
out="$("$BIN/workspace-scaffold" --root "$W" --slug invite-expiry --staging "$S" --reuse)"; echo "$out" | grep -q "^RESUMED $W/docs/agora/invite-expiry · step 0 · new sources: 1" \
  && json "$W/docs/agora/invite-expiry/agora.json" "d['suite']=='pending' and d['stage']=='intake'" && ok "--reuse adopts an existing folder with no key" || fail "reuse: $out"
mkdir -p "$S"; "$BIN/source-fetch" --out "$S" --text "x" >/dev/null
git -C "$W" branch -q base; git -C "$W" checkout -q -b old HEAD; for i in $(seq 1 30); do git -C "$W" -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit -q --allow-empty -m "c$i"; done 2>/dev/null
git -C "$W" checkout -q base 2>/dev/null; git -C "$W" branch -q -f newbase old; git -C "$W" checkout -q base
"$BIN/workspace-scaffold" --root "$W" --slug other-work --staging "$S" --base newbase >/dev/null 2>&1; [ $? -eq 11 ] && ok "30 commits behind the base exits 11" || fail "exit 11"
out="$("$BIN/workspace-scaffold" --root "$W" --slug other-work --staging "$S" --base newbase --accept-behind)"; echo "$out" | grep -q "^BEHIND: 30 of newbase" \
  && ok "--accept-behind passes the gate and reports the count" || fail "accept-behind: $out"
"$BIN/repo-set" --feature-dir "$FD" --label backend --path "$W" >/dev/null && "$BIN/repo-set" --feature-dir "$FD" --label web --path "$T/nothere" >/dev/null 2>&1; [ $? -eq 3 ] \
  && json "$FD/agora.json" "d['repos']==[{'label':'backend','path':'$W','base_ref':''}]" && ok "repo-set records a git repo and refuses a missing one" || fail "repo-set"
"$BIN/repo-set" --feature-dir "$FD" --label backend --path "$W" --base nosuchref >/dev/null 2>&1; [ $? -eq 3 ] && ok "repo-set refuses a base ref that does not exist" || fail "repo-set base"
"$BIN/workspace-stage" --feature-dir "$FD" >/dev/null 2>&1; [ $? -eq 2 ] && ok "workspace-stage refuses a pending suite" || fail "stage pending"
"$BIN/route-set" --feature-dir "$FD" --tier Standard --by you >/dev/null && out="$("$BIN/workspace-stage" --feature-dir "$FD")"
[ -f "$FD/inputs/requirements.md" ] && grep -q '^## Source 3$' "$FD/inputs/requirements.md" && grep -q 'Also send a reminder' "$FD/inputs/requirements.md" \
  && [ -f "$FD/inputs/design.md" ] && [ -f "$FD/README.md" ] \
  && json "$FD/agora.json" "d['suite']=='sdd' and d['stage']=='requirements' and d['route']['tier']=='Standard' and d['repos'][0]['label']=='backend' and 'agent_b_cmd' in d and d['intake_step']==5" \
  && ok "workspace-stage adds the sdd files and inputs/requirements.md, and keeps every key already set" || fail "stage sdd: $out $(cat "$FD/agora.json")"
"$BIN/workspace-stage" --feature-dir "$FD" | grep -q "added nothing" && ok "a second workspace-stage changes nothing" || fail "stage twice"
mkdir -p "$S"; "$BIN/source-fetch" --out "$S" --text "late info after the route" >/dev/null
out="$(WS)"; echo "$out" | grep -q "step 5 · route set" && [ "$("$BIN/intake-state" --feature-dir "$FD" get)" = "5" ] && ! grep -rq "late info" "$FD/inputs" \
  && ok "after the route is set, a rerun adds nothing and names the step" || fail "route set: $out"
mkdir -p "$FD/outputs"; cp "$SK" "$FD/outputs/requirement.md"; "$BIN/intake-state" --feature-dir "$FD" done 15 >/dev/null
mkdir -p "$S"; "$BIN/source-fetch" --out "$S" --text "late info after the route" >/dev/null
out="$(WS)"; echo "$out" | grep -q "intake finished" && ! grep -rq "late info" "$FD/inputs" \
  && ok "after step 15, a rerun says the intake finished" || fail "finished: $out"
cp "$FD/inputs/source-3.md" "$FD/inputs/source-6.md"; echo "extra line" >> "$FD/inputs/source-6.md"
"$BIN/workspace-stage" --feature-dir "$FD" >/dev/null && grep -q '^## Source 6$' "$FD/inputs/requirements.md" && [ "$(grep -c '^## Source 3$' "$FD/inputs/requirements.md")" = 1 ] \
  && ok "workspace-stage appends a source the input file does not hold yet" || fail "append source"
SF="$T/sf"; mkdir -p "$SF"
printf 'rename `getUser` to $(whoami) and $HOME\n' > "$T/prose.txt"
p="$("$BIN/source-fetch" --out "$SF" --text-file "$T/prose.txt")"; grep -qF 'rename `getUser` to $(whoami) and $HOME' "$p" && head -1 "$p" | grep -q "^ORIGIN: prose" \
  && ok "--text-file stores prose with backticks and \$ verbatim" || fail "text-file: $(cat "$p")"
printf '# PRD\nGoal.\n' > "$T/prd.md"; p="$("$BIN/source-fetch" --out "$SF" --file "$T/prd.md")"; head -1 "$p" | grep -q "^ORIGIN: file prd.md · document" \
  && ok "--file alone stores a document" || fail "file alone"
printf 'a\0b' > "$T/bin.docx"; "$BIN/source-fetch" --out "$SF" --file "$T/bin.docx" >/dev/null 2>&1; [ $? -eq 2 ] && ok "a binary file is refused" || fail "binary"
p="$("$BIN/source-fetch" --out "$SF" --ado "https://dev.azure.com/x/9" --file "$T/prd.md")"; head -1 "$p" | grep -q "^ORIGIN: ado https://dev.azure.com/x/9 · pasted" && ok "--ado with --file stores the pasted text" || fail "ado file"
"$BIN/source-fetch" --out "$SF" --text a --jira PROJ-1 >/dev/null 2>&1; [ $? -eq 2 ] && ok "two kinds of source at once are refused" || fail "two kinds"
"$BIN/source-fetch" --out "$SF" --jira "" >/dev/null 2>&1; [ $? -eq 2 ] && ok "an empty value is refused" || fail "empty value"

# --- req-prep: staging and the feature folder in two calls ---
RP="$T/rp"; mkdir -p "$RP"; (cd "$RP" && git init -q -b main && echo "docs/agora/.staging/" > .gitignore && git add -A && git -c user.name=t -c user.email=t@t commit -qm init)
printf 'Add a CSV export to the users page.\n' > "$T/rp-ticket.txt"
out="$(cd "$RP" && "$BIN/req-prep" stage --text-file "$T/rp-ticket.txt")"
st="$(echo "$out" | sed -n 's/^STAGED //p')"
[ -d "$st" ] && echo "$out" | grep -q "^SOURCE $st/source-1.md$" && ok "req-prep stage prints the staging folder and its source" || fail "req-prep stage: $out"
(cd "$RP" && "$BIN/req-prep" stage >/dev/null 2>&1); [ $? -eq 2 ] && ok "req-prep stage with no source is a usage error" || fail "req-prep stage usage"
out="$(cd "$RP" && "$BIN/req-prep" open --staging "$st" --slug csv-export --kind feature --size Small --size-by user --second off 2>&1)"; c=$?
F="$(cd "$RP" && pwd -P)/docs/agora/csv-export"
[ $c -eq 0 ] && echo "$out" | grep -q "^FOLDER $F$" && echo "$out" | grep -q "^SECOND off$" && [ -f "$F/inputs/source-1.md" ] \
  && ok "req-prep open makes the folder" || fail "req-prep open: $out"
[ "$("$BIN/intake-state" --feature-dir "$F" get)" = 5 ] && "$BIN/intake-state" --feature-dir "$F" size | grep -q "^Small" \
  && ok "req-prep open records the size and marks step 5" || fail "req-prep size or marker"
echo "$out" | grep -q "^NOTE primary: no origin/main" && ok "req-prep open goes on without a remote base" || fail "req-prep no base"
(cd "$RP" && "$BIN/req-prep" open --staging "$st" --slug x --kind feature --size Huge --size-by user >/dev/null 2>&1); [ $? -eq 2 ] \
  && ok "req-prep open refuses an unknown size" || fail "req-prep size check"
(cd "$RP" && "$BIN/req-prep" open --staging "$st" --slug y --kind feature --size Small --size-by kind >/dev/null 2>&1); [ $? -eq 2 ] \
  && ok "req-prep open refuses --size-by kind for a feature" || fail "req-prep size-by kind"
(cd "$RP" && "$BIN/req-prep" open --staging "$st" --slug z --kind bug --size Small --size-by user >/dev/null 2>&1); [ $? -eq 2 ] \
  && ok "req-prep open refuses kind bug with a size other than Bug" || fail "req-prep bug size"
out="$("$BIN/req-prep" commands --feature-dir "$F")"; echo "$out" | grep -q "intake-state --feature-dir $F done 15" && echo "$out" | grep -q "standards/brief/skeleton.md" \
  && ok "req-prep commands prints the later commands and the skeleton path" || fail "req-prep commands: $out"
BB="$T/bugbrief.md"; python3 - "$ROOT/modules/document/standards/brief/skeleton.md" "$BB" <<'PY2'
import sys
s = open(sys.argv[1]).read()
a, b = s.index("## Scope\n"), s.index("<Bug: Not used for a bug.>")
s = s[:a] + "## Scope\nNot used for a bug.\n" + s[b + len("<Bug: Not used for a bug.>"):]
open(sys.argv[2], "w").write(s)
PY2
"$BIN/doc-check" --type brief --file "$BB" >/dev/null && ok "a bug brief needs only Files: in Scope" || fail "bug brief labels: $("$BIN/doc-check" --type brief --file "$BB")"
grep -v '^Not used for a bug.$' "$BB" > "$BB.3"; "$BIN/doc-check" --type brief --file "$BB.3" >/dev/null && ok "a bug brief may leave out the Not used line" || fail "bug brief without Not used"
grep -v '^Out:$' "$SK" > "$BB.4"; "$BIN/doc-check" --type brief --file "$BB.4" >/dev/null; [ $? -eq 3 ] && ok "a feature brief with In: and no Out: fails" || fail "In without Out"
grep -v '^Files:$' "$BB" > "$BB.2"; "$BIN/doc-check" --type brief --file "$BB.2" >/dev/null; [ $? -eq 3 ] && ok "a bug brief still needs Files:" || fail "bug brief Files"

exit $rc
