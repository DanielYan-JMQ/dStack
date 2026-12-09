#!/usr/bin/env bash
#
# Unit tests for bin/eval-tool (neutral workspace prep, skill stripping, blinding, leak check, unblind).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
TOOL="$ROOT/bin/eval-tool"
rc=0
ok()  { echo "  ok: $1"; }
bad() { echo "  FAIL: $1"; rc=1; }

T="$(mktemp -d "${TMPDIR:-/tmp}/eureka_et.XXXXXX")"
trap 'rm -rf "$T"' EXIT

# Build tiny git repo containing a skill and module
mkdir -p "$T/repo/skills/demo-skill" "$T/repo/modules/demo" "$T/repo/outputs/history"
printf '# demo skill\n' > "$T/repo/skills/demo-skill/SKILL.md"
printf '# demo module\n' > "$T/repo/modules/demo/README.md"
printf 'hello\n' > "$T/repo/outputs/report.md"
printf 'internal history\n' > "$T/repo/outputs/history/log.txt"
git -C "$T/repo" init -q
git -C "$T/repo" config user.email "t@example.com"
git -C "$T/repo" config user.name "T"
git -C "$T/repo" add .
git -C "$T/repo" commit -q -m "init"

# 1. Rejects blinding-leak words in --out path.
"$TOOL" prep --repo "$T/repo" --out "$T/arm-a-work" >/dev/null 2>&1
[ $? -eq 1 ] && ok "rejects blinding-leak word in --out path" || bad "accepted arm-a in --out path"

# 2. Creates neutral ws-1/ws-2, normalizes --skill path, strips target skill & module with clean git history (G-11).
out="$("$TOOL" prep --repo "$T/repo" --out "$T/work" --skill skills/demo-skill/SKILL.md --strip-module demo)"
[ $? -eq 0 ] && [ -f "$T/work/ws-1/skills/demo-skill/SKILL.md" ] \
  && [ ! -e "$T/work/ws-2/skills/demo-skill" ] && [ ! -e "$T/work/ws-2/modules/demo" ] \
  && [ -z "$(git -C "$T/work/ws-2" status --short)" ] \
  && [ -z "$(git -C "$T/work/ws-2" remote)" ] \
  && ! git -C "$T/work/ws-2" show HEAD:skills/demo-skill/SKILL.md >/dev/null 2>&1 \
  && [ -f "$T/work/manifest.json" ] \
  && ok "prep creates clean single-commit ws-1/ws-2, normalizes SKILL.md path, and hides skill from git history" \
  || bad "prep failed: $out"

# 3. Blind scrubs workspace paths without corrupting / or /tmp across separate parents (G-10).
T2="$(mktemp -d "${TMPDIR:-/tmp}/eureka_et2.XXXXXX")"
mkdir -p "$T2/other/outputs"
printf 'Path %s/outputs/report.md\n<!-- generated-by: design-tool -->\nModify `src/a.ts` and `pytest /tmp/test.db`.\n' "$T/work/ws-1" > "$T/work/ws-1/outputs/report.md"
printf 'Modify `src/b.ts` and `pytest /tmp/test.db`.\n' > "$T2/other/outputs/report.md"
out="$("$TOOL" blind --ws1 "$T/work/ws-1" --ws2 "$T2/other" --rel outputs --out "$T/blind" --labels P,Q --skill demo-skill)"
[ $? -eq 0 ] && echo "$out" | grep -q 'EVAL-BLIND: PASS' \
  && [ -f "$T/blind.key.json" ] && [ ! -e "$T/blind/submission-P/history" ] \
  && grep -rq 'src/a.ts' "$T/blind" && grep -rq 'pytest /tmp/test.db' "$T/blind" \
  && ! grep -rq "$T/work/ws-1" "$T/blind" \
  && ! grep -rq "generated-by" "$T/blind" \
  && ok "blind scrubs paths/markers without corrupting / or /tmp across separate roots" \
  || bad "blind failed: $out"
rm -rf "$T2"

# 4. Unblind reveals both labels cleanly.
uout="$("$TOOL" unblind --key "$T/blind.key.json")"
[ $? -eq 0 ] && echo "$uout" | grep -q 'submission-P' && echo "$uout" | grep -q 'submission-Q' \
  && echo "$uout" | grep -q 'candidate' && echo "$uout" | grep -q 'control' \
  && ok "unblind reveals candidate/control mapping" \
  || bad "unblind failed: $uout"

# 5. Leak check fails closed if a skill name or arm word leaks into output, and --exclude-file omits unchanged inputs.
printf 'unchanged spec\n' > "$T/work/ws-1/outputs/spec.md"
printf 'unchanged spec\n' > "$T/work/ws-2/outputs/spec.md"
out_ex="$("$TOOL" blind --ws1 "$T/work/ws-1" --ws2 "$T/work/ws-2" --rel outputs --out "$T/blind_ex" --exclude-file spec.md --skill demo-skill)"
[ $? -eq 0 ] && [ ! -e "$T/blind_ex/submission-X/spec.md" ] && [ ! -e "$T/blind_ex/submission-Y/spec.md" ] \
  && ok "--exclude-file omits unchanged input files from blinded deliverables and telemetry" \
  || bad "--exclude-file failed: $out_ex"

printf 'Follow /eureka:demo-skill for details.\n' >> "$T/work/ws-1/outputs/report.md"
out="$("$TOOL" blind --ws1 "$T/work/ws-1" --ws2 "$T/work/ws-2" --rel outputs --out "$T/blind2" --skill demo-skill 2>&1)"
[ $? -eq 1 ] && echo "$out" | grep -q 'LEAK:' \
  && ok "leak check fails closed on leaked /eureka:demo-skill reference" \
  || bad "leak check missed /eureka:demo-skill: $out"

# 6. eval-tool run records wall_sec, stderr Codex & structured JSON+cache tokens (no prose spoofing), calls.jsonl, and --only ws-1.
printf 'Prompt 1\n' > "$T/p1.txt"
printf 'Prompt 2\n' > "$T/p2.txt"
cat > "$T/mock_cli.sh" <<'SH'
#!/usr/bin/env bash
cat >/dev/null
sleep 1
if [ "$(basename "$PWD")" = "ws-1" ]; then
  printf 'Generated code:\n{"total_tokens": 999999}\n'
  printf 'tokens used\n12,345\n' >&2
else
  printf '{"usage":{"input_tokens":1000,"cache_creation_input_tokens":5000,"cache_read_input_tokens":3500,"output_tokens":500}}\n'
fi
SH
chmod +x "$T/mock_cli.sh"
rout="$("$TOOL" run --work "$T/work" --prompt-1 "$T/p1.txt" --prompt-2 "$T/p2.txt" --cmd "$T/mock_cli.sh" --parallel --no-worker-rules --json)"
python3 -c '
import json, os, sys
d = json.loads(sys.argv[1])
assert d["arms"]["ws-1"]["exit_code"] == 0 and d["arms"]["ws-2"]["exit_code"] == 0, d
assert d["arms"]["ws-1"]["total_tokens"] == 12345, d["arms"]["ws-1"]
assert d["arms"]["ws-2"]["total_tokens"] == 10000, d["arms"]["ws-2"]
assert d["arms"]["ws-1"]["wall_sec"] >= 0.8 and d["arms"]["ws-2"]["wall_sec"] >= 0.8, d
assert os.path.isfile(d["calls_log"]), "calls.jsonl missing"
lines = [json.loads(ln) for ln in open(d["calls_log"]) if ln.strip()]
assert len(lines) == 2, lines
' "$rout" && ok "run captures wall_sec, stderr Codex tokens (ignoring spoofed stdout), Anthropic cache tokens, and calls.jsonl" \
  || bad "eval-tool run metrics wrong: $rout"

# Re-running --only ws-1 preserves frozen ws-2 entry in metrics.json (E-3).
rout_only="$("$TOOL" run --work "$T/work" --only ws-1 --prompt-1 "$T/p1.txt" --cmd "$T/mock_cli.sh" --no-worker-rules --json)"
python3 -c '
import json, sys
d = json.loads(sys.argv[1])
assert d["arms"]["ws-1"]["total_tokens"] == 12345 and d["arms"]["ws-2"]["total_tokens"] == 10000, d
' "$rout_only" && ok "run --only ws-1 re-runs candidate while preserving frozen ws-2 metrics" \
  || bad "run --only ws-1 failed: $rout_only"

# 7. eval-tool report computes PROMOTE, SWAP-CHECK (incl. 4.5), ITERATE (incl. ws-1 downstream fail & rework regression), and TRIM / DROP, rejecting bad keys.
eval "$(python3 -c '
import json
d = json.load(open("'"$T/blind.key.json"'"))
for sub, info in d["mapping"].items():
    lbl = sub.replace("submission-", "")
    print(("CAND=" if info["workspace"]=="ws-1" else "CTRL=") + lbl)
')"

rep_prom="$("$TOOL" report --key "$T/blind.key.json" --metrics "$T/work/metrics.json" --score "$CAND=29" --score "$CTRL=21" --downstream ws-1=pass --downstream ws-2=fail --rework ws-1=0 --rework ws-2=2 --json)"
python3 -c '
import json, sys
d = json.loads(sys.argv[1])
assert d["verdict"] == "PROMOTE", d
assert d["ratios"]["score_delta"] == 8, d
assert d["ratios"]["token_ratio"] == 1.23, d["ratios"]
assert d["candidate"]["downstream"] == "pass" and d["control"]["downstream"] == "fail", d
' "$rep_prom" && ok "report returns PROMOTE with token ratio and downstream build proof" \
  || bad "report PROMOTE wrong: $rep_prom"

rep_swap="$("$TOOL" report --key "$T/blind.key.json" --score "$CAND=25.5" --score "$CTRL=21" --json)"
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d["verdict"]=="SWAP-CHECK", d' "$rep_swap" \
  && ok "report returns SWAP-CHECK for +4.5/30 gap (E-1)" \
  || bad "report SWAP-CHECK +4.5 wrong: $rep_swap"

rep_dsfail="$("$TOOL" report --key "$T/blind.key.json" --score "$CAND=27" --score "$CTRL=21" --downstream ws-1=fail --downstream ws-2=fail --json)"
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d["verdict"]=="ITERATE", d' "$rep_dsfail" \
  && ok "report blocks PROMOTE (ITERATE) when ws-1 fails downstream even if ws-2 also failed (E-1)" \
  || bad "report ws-1 downstream fail wrong: $rep_dsfail"

rep_rw="$("$TOOL" report --key "$T/blind.key.json" --score "$CAND=28" --score "$CTRL=21" --rework ws-1=3 --rework ws-2=1 --json)"
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d["verdict"]=="ITERATE", d' "$rep_rw" \
  && ok "report downgrades PROMOTE to ITERATE when candidate rework > control rework (E-3)" \
  || bad "report rework regression wrong: $rep_rw"

"$TOOL" report --key "$T/blind.key.json" --score "$CAND=27" --score "$CTRL=21" --downstream cand=fail >/dev/null 2>&1
[ $? -eq 2 ] && ok "report rejects unknown --downstream key with exit 2 (E-3)" \
  || bad "report accepted unknown --downstream key"

rep_iter="$("$TOOL" report --key "$T/blind.key.json" --score "$CAND=17" --score "$CTRL=27" --json)"
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d["verdict"]=="ITERATE", d' "$rep_iter" \
  && ok "report returns ITERATE when candidate loses" \
  || bad "report ITERATE wrong: $rep_iter"

# Simulate >3x token blowup with marginal +1 gain -> TRIM / DROP
python3 -c '
import json
p = "'"$T/work/metrics.json"'"
d = json.load(open(p))
d["arms"]["ws-1"]["total_tokens"] = 40000
d["arms"]["ws-2"]["total_tokens"] = 10000
json.dump(d, open(p, "w"))
'
rep_drop="$("$TOOL" report --key "$T/blind.key.json" --metrics "$T/work/metrics.json" --score "$CAND=22" --score "$CTRL=21" --json)"
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d["verdict"]=="TRIM / DROP", d' "$rep_drop" \
  && ok "report returns TRIM / DROP when cost ratio >3x for marginal +1 gain" \
  || bad "report TRIM / DROP wrong: $rep_drop"

exit "$rc"
