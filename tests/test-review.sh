#!/usr/bin/env bash
# Offline tests for the review module's script, bin/review-run: reviewers start at the same time, each
# status of review-round's table, one retry (none for limited), the ledger and gaps tails, --rerun,
# --background/--wait, and that a lens template refuses an unfilled slot. Fake reviewers are shell
# commands named in a temporary reviewers file (EUREKA_REVIEWERS); no model runs.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
RR="$ROOT/bin/review-run"
export EUREKA_WORKER_RULES=0
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; failn=0
ok()  { echo "  ok   $1"; pass=$((pass+1)); }
bad() { echo "  FAIL $1"; failn=$((failn+1)); }
j() { python3 -c "import json,sys; d=json.load(sys.stdin); print($1)"; }

mk() { # mk <name> <script body>: a fake reviewer command
  printf '#!/usr/bin/env bash\ncat >/dev/null\n%s\n' "$2" > "$T/$1.sh"; chmod +x "$T/$1.sh"
}
mk good  'sleep 4; printf "## Review\n- [B-1] [P2] Wording — Where: a.md:3\nVERDICT: APPROVE\nBLOCKERS: 0\n"'
mk good2 'sleep 4; f=$(printf "\\x60\\x60\\x60"); printf "%s\n- [C-1] [P1] Missing AC — Where: a.md:9 — Proof: L3 — Fix: add\nVERDICT: REVISE\nBLOCKERS: 1\n%s\n" "$f" "$f"'
mk noisy 'printf "Permission allow rule (.claude/settings.local.json): Bash(x *) has a wildcard\nVERDICT: APPROVE\nBLOCKERS: 0\n"'
mk notail 'echo "I looked at it and it is fine"'
mk liar  'printf -- "- [B-1] [P0] Data loss — Where: x.php:1 — Proof: L3\nVERDICT: APPROVE\nBLOCKERS: 0\n"'
mk lowp1 'printf -- "- [B-1] [P1] Maybe slow — Where: x.php:1 — Proof: L2\nVERDICT: APPROVE\nBLOCKERS: 0\n"'
mk boom  'exit 3'
mk limit 'echo "limited"; echo "run-model.sh: LIMITED-UNTIL 2026-12-06T18:00" >&2; exit 7'
mk flaky 'f="$(dirname "$0")/flaky.seen"; if [ -e "$f" ]; then printf "VERDICT: APPROVE\nBLOCKERS: 0\n"; else touch "$f"; echo nope; fi'
mk gaps  'printf "### Coverage\n- Goal and scope: Clear\n### Questions\n- G-1 · Data · S-2 · Which table holds it? · two tables fit\nGAPS: 1\n"'
mk gapsbad 'printf "### Coverage\n### Questions\n- G-1 · Data · S-2 · Which table holds it? · two tables fit\nGAPS: 3\n"'
python3 - "$T" <<'PY'
import json, sys
t = sys.argv[1]
names = ["good", "good2", "noisy", "notail", "liar", "lowp1", "boom", "limit", "flaky", "gaps", "gapsbad"]
json.dump({"reviewers": {n: {"cmd": "%s/%s.sh" % (t, n)} for n in names}, "default_pair": ["good", "good2"]},
          open(t + "/reviewers.json", "w"))
PY
export EUREKA_REVIEWERS="$T/reviewers.json"
round() { local d="$T/r$1"; mkdir -p "$d"; shift; for l in "$@"; do echo "review it" > "$d/brief_$l.md"; done; echo "$d"; }

echo "== review-run =="
R="$(round 1 B C)"
t0=$(date +%s); out="$("$RR" --round-dir "$R" --reviewer B=good --reviewer C=good2)"; rc=$?; t1=$(date +%s)
[ $rc -eq 0 ] && [ "$(echo "$out" | j 'd["all_ok"]')" = "True" ] && ok "two good reviewers: exit 0, all_ok" || bad "good pair rc=$rc $out"
[ $((t1 - t0)) -lt 7 ] && ok "reviewers run at the same time ($((t1 - t0)) s for two 4 s reviewers)" || bad "took $((t1 - t0)) s"
grep -q '```' "$R/review_c.md" && bad "code fences kept in review_c.md" || ok "the cleaned review drops code fences"
grep -q '```' "$R/review_c_raw.md" && ok "the raw output is kept whole" || bad "raw output changed"
[ "$(echo "$out" | j 'd["reviewers"][1]["counts"]["P1"]')" = "1" ] && ok "counts per severity" || bad "counts: $out"
[ -f "$R/status.json" ] && ok "status.json written" || bad "no status.json"
"$RR" --round-dir "$R" --reviewer B=good >/dev/null 2>&1; [ $? -eq 2 ] && ok "a round that ran is refused without --rerun" || bad "second run allowed"

st() { echo "$1" | j "d['reviewers'][0]['$2']"; }
R="$(round 1n B)"; "$RR" --round-dir "$R" --reviewer B=noisy >/dev/null
grep -q "^Permission allow rule" "$R/review_b.md" && bad "CLI warning line kept in review_b.md" || ok "the cleaned review drops the CLI's permission-rule warning"
R="$(round 2 B)"; out="$("$RR" --round-dir "$R" --reviewer B=notail)"; rc=$?
[ $rc -eq 1 ] && [ "$(st "$out" status)" = "no verdict" ] && [ "$(st "$out" tries)" = "2" ] && ok "no tail: 'no verdict' after one retry" || bad "notail: $out"
ls "$R"/review_b_raw.md.try1 >/dev/null 2>&1 && ok "the first try's output is kept as .try1" || bad "try1 missing: $(ls "$R")"
R="$(round 3 B)"; out="$("$RR" --round-dir "$R" --reviewer B=liar)"
[ "$(st "$out" status)" = "invalid verdict" ] && ok "APPROVE while listing a P0 is 'invalid verdict'" || bad "liar: $out"
R="$(round 3b B)"; out="$("$RR" --round-dir "$R" --reviewer B=lowp1)"
[ "$(st "$out" status)" = "ok" ] && ok "APPROVE with only a P1 at L2 (not gating) is ok" || bad "lowp1: $out"
R="$(round 4 B)"; out="$("$RR" --round-dir "$R" --reviewer B=boom)"
[ "$(st "$out" status)" = "failed" ] && [ "$(st "$out" tries)" = "2" ] && ok "a non-zero exit is 'failed', retried once" || bad "boom: $out"
# run-model.sh gives exit 7 only for a preset whose whole fallback chain is limited; stand in for it
printf '#!/usr/bin/env bash\necho "run-model.sh: LIMITED-UNTIL 2026-12-06T18:00" >&2\nexit 7\n' > "$T/rm7.sh"; chmod +x "$T/rm7.sh"
R="$(round 5 B)"; out="$(EUREKA_RUN_MODEL="$T/rm7.sh" "$RR" --round-dir "$R" --reviewer B=limit)"
[ "$(st "$out" status)" = "limited (until 2026-12-06T18:00)" ] && [ "$(st "$out" tries)" = "1" ] && ok "exit 7 is 'limited (until …)', never retried" || bad "limit: $out"
R="$(round 6 B)"; rm -f "$T/flaky.seen"; out="$("$RR" --round-dir "$R" --reviewer B=flaky)"
[ "$(st "$out" status)" = "ok" ] && [ "$(st "$out" tries)" = "2" ] && ok "a reviewer that passes on its retry is ok" || bad "flaky: $out"

echo "== tails, options, rerun, background =="
R="$(round 7 B)"; out="$("$RR" --round-dir "$R" --reviewer B=gaps --tail gaps)"
[ "$(st "$out" status)" = "ok" ] && [ -s "$R/gaps_b.md" ] && ok "--tail gaps accepts a matching GAPS count and writes gaps_b.md" || bad "gaps: $out"
R="$(round 8 B)"; out="$("$RR" --round-dir "$R" --reviewer B=gapsbad --tail gaps)"
[ "$(st "$out" status)" = "invalid verdict" ] && ok "a GAPS count that does not match the questions is invalid" || bad "gapsbad: $out"
R="$(round 9 B)"; "$RR" --round-dir "$R" --reviewer B=nobody >/dev/null 2>&1; [ $? -eq 2 ] && ok "an unknown reviewer exits 2" || bad "unknown reviewer"
"$RR" --round-dir "$R" --reviewer A=good >/dev/null 2>&1; [ $? -eq 2 ] && ok "letter A (the author) is refused" || bad "letter A"
"$RR" --round-dir "$R" --reviewer B=good --reviewer C=good >/dev/null 2>&1; [ $? -eq 2 ] && ok "a reviewer named twice exits 2" || bad "duplicate"
"$RR" --round-dir "$R" --reviewer C=good >/dev/null 2>&1; [ $? -eq 2 ] && ok "a missing brief_<letter>.md exits 2" || bad "missing brief"
R="$(round 10 B C)"; "$RR" --round-dir "$R" --reviewer B=good --reviewer C=notail >/dev/null
out="$("$RR" --round-dir "$R" --rerun --reviewer C=good2)"; rc=$?
[ "$(echo "$out" | j 'len(d["reviewers"])')" = "2" ] && [ "$(echo "$out" | j 'd["reviewers"][1]["status"]')" = "ok" ] \
  && [ "$(echo "$out" | j 'd["reviewers"][0]["reviewer"]')" = "good" ] && ok "--rerun replaces one reviewer's entry and keeps the other" || bad "rerun: $out"
R="$(round 11 B)"; "$RR" --round-dir "$R" --reviewer B=good --background >/dev/null
[ -f "$R/run.json" ] && ok "--background returns at once and writes run.json" || bad "no run.json"
out="$("$RR" --round-dir "$R" --wait --max 30)"; rc=$?
[ $rc -eq 0 ] && [ "$(st "$out" status)" = "ok" ] && ok "--wait returns the status when the round ends" || bad "wait rc=$rc $out"
R="$(round 12 B)"; "$RR" --round-dir "$R" --wait --max 1 >/dev/null 2>&1; [ $? -eq 4 ] && ok "--wait exits 4 while nothing has finished" || bad "wait on empty round"

echo "== stderr and folders =="
mk noisy 'for i in $(seq 1 300); do echo trace-$i >&2; done; echo "run-model.sh: ANSWERED-BY x" >&2; printf "VERDICT: APPROVE\nBLOCKERS: 0\n"'
mk args 'printf "%s\n" "$@"; printf "VERDICT: APPROVE\nBLOCKERS: 0\n"'
python3 - "$T" <<'PY2'
import json, sys
t = sys.argv[1]; f = t + "/reviewers.json"; d = json.load(open(f))
d["reviewers"]["noisy"] = {"cmd": t + "/noisy.sh"}
d["reviewers"]["claudeish"] = {"cmd": t + "/args.sh", "claude": True}
json.dump(d, open(f, "w"))
PY2
R="$(round 13 B)"; out="$("$RR" --round-dir "$R" --reviewer B=noisy)"
e="$(st "$out" stderr)"
[ "$(wc -l < "$e" | tr -d ' ')" -le 102 ] && grep -q "trace-300" "$e" && grep -q "ANSWERED-BY" "$e" && ! grep -q "trace-1$" "$e" \
  && [ "$(echo "$out" | j 'len(d["reviewers"][0]["notes"])')" = "1" ] && ok "a long stderr keeps its tail and the notes" || bad "stderr trim: $out"
mkdir -p "$T/ctx"; R="$(round 14 B)"; out="$("$RR" --round-dir "$R" --reviewer B=claudeish --add-dir "$T/ctx")"
grep -qF -- "--add-dir" "$R/review_b_raw.md" && grep -qF -- "$T/ctx" "$R/review_b_raw.md" \
  && ok "a Claude reviewer gets each --add-dir folder" || bad "add-dir: $(cat "$R/review_b_raw.md")"
[ -d "$R/work_b" ] && ok "each reviewer runs in its own scratch folder" || bad "no work_b"

L="$ROOT/modules/review/lenses"
echo "== timeout, stop, background rerun, dead run, bold tail, merge =="
printf '#!/usr/bin/env bash\necho partial\nexit 124\n' > "$T/rm124.sh"; chmod +x "$T/rm124.sh"
R="$(round 15 B)"; out="$(EUREKA_RUN_MODEL="$T/rm124.sh" "$RR" --round-dir "$R" --reviewer B=good)"
[ "$(st "$out" status)" = "timeout" ] && [ "$(st "$out" tries)" = "1" ] && ok "exit 124 is 'timeout', not retried" || bad "timeout: $out"
mk slow 'sleep 30; printf "VERDICT: APPROVE\nBLOCKERS: 0\n"'
mk quick 'printf "VERDICT: APPROVE\nBLOCKERS: 0\n"'
python3 - "$T" <<'PY2'
import json, sys
t = sys.argv[1]; f = t + "/reviewers.json"; d = json.load(open(f))
for n in ("slow", "quick", "bold"):
    d["reviewers"][n] = {"cmd": "%s/%s.sh" % (t, n)}
json.dump(d, open(f, "w"))
PY2
R="$(round 16 B C)"; "$RR" --round-dir "$R" --reviewer B=quick --reviewer C=slow --background >/dev/null
sleep 3; kill -TERM "$(j 'd["pid"]' < "$R/run.json")"; out="$("$RR" --round-dir "$R" --wait --max 20)"
[ "$(echo "$out" | j 'd["reviewers"][0]["status"]')" = "ok" ] && [ "$(echo "$out" | j 'd["reviewers"][1]["status"]')" = "stopped" ] \
  && ok "a stop keeps a finished reviewer's result and marks only the running one 'stopped'" || bad "stop: $out"
R="$(round 17 B C)"; "$RR" --round-dir "$R" --reviewer B=good --reviewer C=notail >/dev/null
"$RR" --round-dir "$R" --rerun --reviewer C=good2 --background >/dev/null; out="$("$RR" --round-dir "$R" --wait --max 30)"; rc=$?
[ $rc -eq 0 ] && [ "$(echo "$out" | j 'len(d["reviewers"])')" = "2" ] && [ "$(echo "$out" | j 'd["reviewers"][1]["status"]')" = "ok" ] \
  && ok "--rerun works with --background" || bad "rerun background rc=$rc: $out"
R="$(round 18 B)"; echo '{"pid": 999999}' > "$R/run.json"; echo "boom" > "$R/run.log"
"$RR" --round-dir "$R" --wait --max 10 >/dev/null 2>&1; rc=$?
[ $rc -eq 1 ] && ok "--wait reports a background run that died without a status (exit 1, not 4)" || bad "dead run rc=$rc"
R="$(round 19 B)"; "$RR" --round-dir "$R" --reviewer B=nobody --background >/dev/null 2>&1; rc=$?
[ $rc -eq 2 ] && [ ! -f "$R/run.json" ] && ok "--background checks the reviewers before it starts anything" || bad "background validation rc=$rc"
mk bold 'printf -- "- [B-1] [P2] x — Where: a.md:1\n**VERDICT: APPROVE**\n**BLOCKERS: 0**\n"'
R="$(round 20 B)"; out="$("$RR" --round-dir "$R" --reviewer B=bold)"
mkdir -p "$T/st/round-01"; cp "$R/review_b.md" "$T/st/round-01/review_b.md"
"$ROOT/bin/ledger" --stage-dir "$T/st" ingest --round 1 | tail -1 | grep -qx 'GATE: pass' \
  && ok "a bold tail is cleaned so the ledger reads it (GATE: pass)" || bad "bold tail: $(cat "$R/review_b.md")"
R="$(round 21)"
printf '### Coverage\n- Goal and scope: Clear\n- Data: Partial\n### Questions\n- G-1 · Data · S-2 · Which table holds it? · two fit\n- G-2 · Done · S-4 · How is it checked? · no test\nGAPS: 2\n' > "$R/gaps_b.md"
printf '### Coverage\n- Goal and scope: Partial\n- Data: Clear\n### Questions\n- G-1 · Data · S-2 · Which table holds it ? · two fit\n- G-2 · Words · S-1 · What is fast? · no number\nGAPS: 2\n' > "$R/gaps_c.md"
"$RR" --round-dir "$R" --merge-gaps "$R/gaps-1.md" >/dev/null
[ "$(tail -1 "$R/gaps-1.md")" = "GAPS: 3" ] && grep -q "^- Goal and scope: Partial" "$R/gaps-1.md" && grep -q "^- Data: Partial" "$R/gaps-1.md" \
  && grep -q "^- G-3 · Words" "$R/gaps-1.md" && ok "--merge-gaps joins two lists, keeps a repeated question once, takes the weaker mark" || bad "merge: $(cat "$R/gaps-1.md")"

echo "== lens templates =="
L="$ROOT/modules/review/lenses"
cat "$L/standard.md" "$L/_findings.md" > "$T/tpl.md"
"$ROOT/bin/brief" --template "$T/tpl.md" --set LETTER=B --out "$T/b.md" >/dev/null 2>&1; [ $? -eq 3 ] && ok "brief refuses a lens template with unfilled slots" || bad "brief did not refuse"
args=(); for s in $(grep -o '{[A-Z_]*}' "$T/tpl.md" | sort -u | tr -d '{}'); do args+=(--set "$s=x"); done
"$ROOT/bin/brief" --template "$T/tpl.md" "${args[@]}" --out "$T/b.md" >/dev/null && ok "standard + findings template fills with every slot set" || bad "fill failed"
for lens in focus security design; do
  cat "$L/$lens.md" "$L/_findings.md" > "$T/tpl.md"; args=()
  for s in $(grep -o '{[A-Z_]*}' "$T/tpl.md" | sort -u | tr -d '{}'); do args+=(--set "$s=x"); done
  "$ROOT/bin/brief" --template "$T/tpl.md" "${args[@]}" --out "$T/b.md" >/dev/null && ok "$lens template fills" || bad "$lens fill failed"
done
cat "$L/design.md" "$L/_findings.md" > "$T/tpl.md"; args=()
printf -- '- [B-1] [P1] UNIQUE_PACKET_MARKER — Where: src/a.ts:1\n' > "$T/pkt.md"
for s in $(grep -o '{[A-Z_]*}' "$T/tpl.md" | sort -u | tr -d '{}'); do
  if [ "$s" = "SEVERITY" ]; then args+=(--set-file "SEVERITY=$ROOT/modules/review/severity.md")
  elif [ "$s" = "PACKET" ]; then args+=(--set-file "PACKET=$T/pkt.md")
  else args+=(--set "$s=x"); fi
done
"$ROOT/bin/brief" --template "$T/tpl.md" "${args[@]}" --out "$T/b.md" >/dev/null \
  && grep -q "Borderline P1 vs. P2" "$T/b.md" \
  && [ "$(grep -c 'UNIQUE_PACKET_MARKER' "$T/b.md")" -eq 1 ] \
  && ! grep -qE '\{[A-Z_]+\}' "$T/b.md" \
  && ok "design template embeds severity.md, expands PACKET once, leaves no raw {SLOT}" \
  || bad "design template assembly failed: $(grep -oE '\{[A-Z_]+\}' "$T/b.md" || true)"

cat "$L/code.md" "$L/_findings.md" > "$T/tmpl_code.md"
"$ROOT/bin/brief" --template "$T/tmpl_code.md" \
  --set LETTER=B --set ROUND=1 --set TARGET=diff.md --set PURPOSE=impl --set LANGUAGES=Python \
  --set STANDARD=design.md --set CONTEXT=none --set REPOS=. --set DECISIONS=none \
  --set ALREADY_CHECKED=none --set DELTA=none --set CHANGES=none --set NEXT_ID=B-1 \
  --set PACKET=UNIQUE_CODE_PACKET_MARKER \
  --set-file SEVERITY="$ROOT/modules/review/severity.md" \
  --set-file PROOF_LEVELS="$L/proof-code.md" \
  --out "$T/b_code.md" >/dev/null \
  && [ "$(grep -c 'UNIQUE_CODE_PACKET_MARKER' "$T/b_code.md")" -eq 1 ] \
  && grep -q 'P0' "$T/b_code.md" \
  && grep -q 'reproduced it in the running app' "$T/b_code.md" \
  && ! grep -qE '\{[A-Z_]+\}' "$T/b_code.md" \
  && ok "code template embeds severity.md + proof-code.md, expands PACKET once, leaves no raw {SLOT}" \
  || bad "code template assembly failed"

mk boldgaps 'printf "### Coverage\n- Data: Partial\n### Questions\n- G-1 · Data · S-2 · Which table? · two fit\n**GAPS: 1**\n"'
python3 - "$T" <<'PY2'
import json, sys
t = sys.argv[1]; f = t + "/reviewers.json"; d = json.load(open(f)); d["reviewers"]["boldgaps"] = {"cmd": t + "/boldgaps.sh"}
json.dump(d, open(f, "w"))
PY2
R="$(round 22 B)"; out="$("$RR" --round-dir "$R" --reviewer B=boldgaps --tail gaps)"
"$RR" --round-dir "$R" --merge-gaps "$R/gaps-1.md" >/dev/null
[ "$(st "$out" status)" = "ok" ] && [ "$(tail -1 "$R/gaps_b.md")" = "GAPS: 1" ] && [ "$(tail -1 "$R/gaps-1.md")" = "GAPS: 1" ] \
  && ok "a bold GAPS line is kept (bare) and the merge keeps its question" || bad "bold gaps: $(cat "$R/gaps_b.md")"
R="$(round 23)"; echo "no coverage here" > "$R/gaps_b.md"
"$RR" --round-dir "$R" --merge-gaps "$R/gaps-1.md" >/dev/null 2>&1; [ $? -eq 1 ] && ok "--merge-gaps refuses a list with no Coverage section" || bad "merge accepted a broken list"
args=(); for sl in $(grep -o '{[A-Z_]*}' "$L/builder.md" 2>/dev/null | sort -u | tr -d '{}'); do args+=(--set "$sl=x"); done
"$ROOT/bin/brief" --template "$L/builder.md" "${args[@]}" --out "$T/b.md" >/dev/null && ok "builder template fills" || bad "builder fill failed"
echo "== review-prep =="
RP="$ROOT/bin/review-prep"; S="$T/stage"; mkdir -p "$T/src"
printf "# Doc\nThe API returns 200.\n" > "$T/src/doc.md"; printf "W1 short sentences\n" > "$T/src/std.md"
printf "key sk-abc123def456ghi789jkl012mno345\n" > "$T/src/ctx.md"
out="$("$RP" --stage-dir "$S" --target "doc:$T/src/missing.md" --lens standard)"; rc=$?
[ $rc -eq 2 ] && echo "$out" | grep -q "no such file" && echo "$out" | grep -q "purpose" && echo "$out" | grep -q "standard" \
  && ok "review-prep: missing inputs exit 2, one line each" || bad "prep needs-input rc=$rc $out"
out="$("$RP" --stage-dir "$S" --target "doc:$T/src/doc.md" --lens break --purpose p)"; [ $? -eq 2 ] && ok "review-prep: lens break is not built" || bad "break: $out"
out="$("$RP" --stage-dir "$S" --target "doc:$T/src/doc.md" --purpose "Devs read it" --standard "$T/src/std.md" --context "$T/src/ctx.md")"; rc=$?
R1="$(echo "$out" | j 'd["round_dir"]')"
[ $rc -eq 0 ] && [ -f "$R1/target/doc.md" ] && [ -f "$R1/read/standard/std.md" ] && ok "review-prep: snapshot and standard copy" || bad "prep rc=$rc $out"
[ "$(echo "$out" | j 'd["redacted"]')" = "1" ] && ! grep -q sk-abc "$S/ctx/ctx.md" && ok "review-prep: context copied redacted" || bad "redact: $out"
[ "$(echo "$out" | j 'd["letters"]')" = "{'B': 'good', 'C': 'good2'}" ] && [ -f "$S/letters.json" ] && ok "review-prep: default pair gets letters B, C" || bad "letters: $out"
grep -q '{[A-Z_]*}' "$R1/brief_B.md" && bad "unfilled slot in brief_B.md" || ok "review-prep: every slot filled"
grep -q "none (round 1)" "$R1/brief_C.md" && grep -q "$R1/target/doc.md" "$R1/brief_C.md" && ok "review-prep: brief points at the snapshot" || bad "brief content"
echo "$out" | j 'd["review_run"]' | grep -q -- "--reviewer B=good --reviewer C=good2 --tail ledger" && ok "review-prep: prints the review-run command" || bad "cmd: $out"
cmd="$(echo "$out" | j 'd["review_run"]')"; eval "$cmd" >/dev/null; [ $? -eq 1 ] || [ $? -eq 0 ]; [ -f "$R1/status.json" ] && ok "review-prep: the printed command runs the round" || bad "printed command did not run"
"$RP" --stage-dir "$S" --target "doc:$T/src/doc.md" --purpose p --standard "$T/src/std.md" >/dev/null; [ $? -eq 3 ] && ok "review-prep: a round that ran exits 3" || bad "rerun not refused"
out="$("$RP" --stage-dir "$S" --round 2 --target "doc:$T/src/doc.md" --purpose p --reviewers good2,notail --lens "good2=standard,notail=focus:is it short" --standard "$T/src/std.md")"
[ "$(echo "$out" | j 'd["letters"]')" = "{'C': 'good2', 'D': 'notail'}" ] && ok "review-prep: round 2 keeps C, a new reviewer takes D" || bad "letters r2: $out"
grep -q "is it short" "$S/round-02/brief_D.md" && ok "review-prep: per-reviewer focus question reaches its brief" || bad "focus slot"
out="$("$RP" --stage-dir "$T/stage-b" --target "doc:$T/src/doc.md" --lens builder --purpose p --author-preset "$T/sonnet.sh")"
echo "$out" | j 'd["tail"]' | grep -qx gaps && [ -f "$T/stage-b/gaps-1/brief_B.md" ] && ok "review-prep: builder uses gaps-1 and tail gaps" || bad "builder: $out"
# ---- default reviewers: EUREKA_REVIEWERS_DEFAULT from the environment, then the project .env ----
PJ="$T/proj"; mkdir -p "$PJ"; git -C "$PJ" init -q
printf 'EUREKA_REVIEWERS_DEFAULT=good2,notail  # project pair\n' > "$PJ/.env"
out="$(cd "$PJ" && "$RP" --stage-dir "$T/stage-d" --show-defaults)"
echo "$out" | grep -q '"default_reviewers": \["good2", "notail"\]' && echo "$out" | grep -q "project .env" && ok "review-prep: the project .env sets the default reviewers" || bad "project default: $out"
out="$(cd "$PJ" && EUREKA_REVIEWERS_DEFAULT=good "$RP" --stage-dir "$T/stage-d" --show-defaults)"
echo "$out" | grep -q '"default_reviewers": \["good"\]' && ok "review-prep: the environment wins over the project .env" || bad "env default: $out"
out="$(cd "$PJ" && "$RP" --stage-dir "$T/stage-d" --target "doc:$T/src/doc.md" --purpose p --lens "focus:short?")"
[ "$(echo "$out" | j 'd["letters"]')" = "{'B': 'good2', 'C': 'notail'}" ] && ok "review-prep: a round uses the project's default reviewers" || bad "project round: $out"
out="$(EUREKA_REVIEWERS_DEFAULT=nosuch "$RP" --stage-dir "$T/stage-e" --target "doc:$T/src/doc.md" --purpose p --lens "focus:short?")"; rc=$?
[ "$rc" -eq 2 ] && echo "$out" | grep -q "unknown nosuch" && ok "review-prep: an unknown default reviewer is refused (exit 2)" || bad "unknown default: rc=$rc $out"

# ---- round 2+: only reviewers with an open finding to check run again ----
SF="$T/stage-f"
out="$("$RP" --stage-dir "$SF" --target "doc:$T/src/doc.md" --purpose p --lens "focus:short?" --reviewers good,good2)"
eval "$(echo "$out" | j 'd["review_run"]')" >/dev/null 2>&1
"$ROOT/bin/ledger" --stage-dir "$SF" ingest --round 1 >/dev/null 2>&1
out="$("$RP" --stage-dir "$SF" --round 2 --target "doc:$T/src/doc.md" --purpose p --lens "focus:short?" --reviewers good,good2)"
[ "$(echo "$out" | j 'd["letters"]')" = "{'C': 'good2'}" ] && [ "$(echo "$out" | j 'd["skipped"]')" = "{'B': 'good'}" ] \
  && ok "review-prep: round 2 skips a reviewer with only a P2 open, keeps the one with a P1" || bad "skip: $out"
out="$("$RP" --stage-dir "$SF" --round 2 --target "doc:$T/src/doc.md" --purpose p --lens "focus:short?" --reviewers good,good2 --all-reviewers)"
[ "$(echo "$out" | j 'd["letters"]')" = "{'B': 'good', 'C': 'good2'}" ] && ok "review-prep: --all-reviewers keeps every reviewer" || bad "all: $out"

echo "review: $pass passed, $failn failed"
[ "$failn" -eq 0 ]
