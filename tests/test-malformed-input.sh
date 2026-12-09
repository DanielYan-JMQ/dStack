#!/usr/bin/env bash
#
# Fail-CLOSED on malformed input (from the whole-change review). Every prd gate parses text that a
# model wrote by hand, so small format drift is the normal case. A gate that silently skips what it
# cannot parse passes things it should stop. Each case here was reproduced by the reviewer.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$HERE/../bin"
FX="$HERE/fixtures/prd/feature"
rc=0
T="$(mktemp -d "${TMPDIR:-/tmp}/agora_malformed.XXXXXX")"; trap 'rm -rf "$T"' EXIT
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }

# --- 1. plan-graph: `Depends on:` with a non-comma separator must not drop or retype a dependency ---
D="$T/steps"; mkdir -p "$D"
for i in 1 2 3; do
  deps="None"; [ $i -eq 3 ] && deps="ST-1 and ST-2 (contract-only)"
  printf '### Step %s: s%s\n\n**Repo:** backend\n**Depends on:** %s\n**Delivers:** none\n\n#### Files to Create / Modify\n| File | Action | Key details |\n|---|---|---|\n| `f%s.php` | create | x |\n' "$i" "$i" "$deps" "$i" > "$D/step-$i.md"
done
"$BIN/plan-graph" --plans-dir "$D" --json | python3 -c '
import json,sys
d=json.load(sys.stdin)["steps"]["3"]["deps"]
assert d==[{"id":"1","kind":"hard"},{"id":"2","kind":"contract-only"}], d
' 2>/dev/null && ok "plan-graph: 'ST-1 and ST-2 (contract-only)' → ST-1 hard + ST-2 contract-only" || fail "plan-graph dropped or retyped a dependency: $("$BIN/plan-graph" --plans-dir "$D" --json | python3 -c 'import json,sys;print(json.load(sys.stdin)["steps"]["3"]["deps"])')"
printf '### Step 4: s4\n\n**Repo:** backend\n**Depends on:** ST-1; after the migration\n**Delivers:** none\n\n#### Files to Create / Modify\n| File | Action | Key details |\n|---|---|---|\n| `f4.php` | create | x |\n' > "$D/step-4.md"
out="$("$BIN/plan-graph" --plans-dir "$D" --strict 2>&1)"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'UNPARSED DEPENDENCY: ST-4' && ok "plan-graph --strict: free text in Depends on is UNPARSED (exit 3)" || fail "free text in Depends on accepted (exit $code)"
rm "$D/step-4.md"

# --- 2. qledger: a heading it cannot read must fail the gate, never vanish ---
Q="$T/q.md"
printf '# Q\n\n### Q-1 · Open · blocking · a\n**Question:** x\n**Recommended:** y\n**Answer:** —\n**Answered by:** —\n**Affects:** PRD-1\n\n### Q-2 · opne · blocking · b\n**Question:** x\n**Recommended:** y\n**Answer:** —\n**Affects:** PRD-1\n\n### Q-3 - open - blocking - c\n**Question:** x\n**Recommended:** y\n**Affects:** PRD-1\n' > "$Q"
out="$("$BIN/qledger" --file "$Q" gate)"; code=$?
[ $code -eq 3 ] && ok "qledger gate fails on unreadable / unknown-status headings (exit 3)" || fail "qledger gate passed malformed questions (exit $code): $out"
echo "$out" | grep -q 'BLOCKING open: Q-1' && ok "qledger reads 'Open' case-insensitively as open" || fail "Q-1 (Open) not read: $out"
echo "$out" | grep -q 'MALFORMED: Q-2' && echo "$out" | grep -q 'MALFORMED: Q-3' && ok "qledger names the malformed headings" || fail "malformed headings not named: $out"

# --- 3. ledger: a finding line it cannot parse must be reported (and not silently dropped) ---
L="$T/history/x"; mkdir -p "$L/round-01"
cat > "$L/round-01/review_b.md" <<'EOF'
## PRD Review
- [B-1] [high] Unknown severity word
- [B-2] [Blocker ] Trailing space in the severity
- **[B-3]** [blocker] Bold id
VERDICT: NEEDS REVISION
BLOCKERS: 3
EOF
out="$("$BIN/ledger" --stage-dir "$L" ingest --round 1)"; code=$?
[ $code -eq 5 ] && ok "ledger: malformed finding lines exit 5 (re-run the reviewer once)" || fail "malformed lines exit $code (want 5)"
echo "$out" | grep -q 'total open gating: 3' && ok "ledger keeps all three (bold id parsed; unknown severity counted as blocker)" || fail "malformed findings dropped: $out"
echo "$out" | grep -q 'MALFORMED' && ok "ledger names the malformed lines" || fail "no MALFORMED note"

# plain UNRESOLVED that cites evidence answers an evidence dispute like UNRESOLVED-EVIDENCE (no instant escalation)
M="$T/history/y"; mkdir -p "$M/round-01" "$M/round-02"
printf '## R\n- [C-1] [blocker] x — Where: PRD-1\nVERDICT: NEEDS REVISION\nBLOCKERS: 1\n' > "$M/round-01/review_c.md"
printf '## Changes (Round 2)\n- [C-1] DISPUTED — backend:app/A.php:3 does it\n' > "$M/round-02/changes.md"
printf '## R\n### Prior findings\n- [C-1] UNRESOLVED — backend:app/A.php:9 overrides it\nVERDICT: NEEDS REVISION\nBLOCKERS: 1\n' > "$M/round-02/review_c.md"
out="$("$BIN/ledger" --stage-dir "$M" ingest --round 2)"; code=$?
echo "$out" | grep -q 'ESCALATE' && fail "plain UNRESOLVED with a citation escalated at once" || ok "plain UNRESOLVED with a citation counts as evidence (dispute round 1, no escalation)"
"$BIN/ledger" --stage-dir "$M" packet --for C | grep -q 'UNRESOLVED-EVIDENCE' && ok "reviewer packet header lists the typed verdicts" || fail "packet header still offers the untyped verdicts"
# a reviewer with open findings but no review file this round is reported
mkdir -p "$M/round-03"; printf '## Changes (Round 3)\n- [C-1] FIXED — x\n' > "$M/round-03/changes.md"
out="$("$BIN/ledger" --stage-dir "$M" ingest --round 3)"
echo "$out" | grep -q 'no review from C' && ok "a missing review from a reviewer with open findings is reported" || fail "missing review not reported: $out"

# --- 4. plan-diff --name-only: raw paths (no git quoting), renames as delete + add ---
G="$T/g"; git init -q -b main "$G"; git -C "$G" config user.email a@b; git -C "$G" config user.name a
printf 'a\n' > "$G/old.php"; git -C "$G" add old.php; git -C "$G" commit -qm base
"$BIN/plan-diff" --repo "$G" --mark > "$T/m.json"
printf 'x\n' > "$G/café.php"; mv "$G/old.php" "$G/new.php"   # a plain mv: implementers never touch the index
names="$("$BIN/plan-diff" --repo "$G" --since "$T/m.json" --name-only)"
echo "$names" | grep -qx 'café.php' && ok "plan-diff --name-only prints a non-ASCII path raw (git add can use it)" || fail "non-ASCII path quoted: $names"
echo "$names" | grep -qx 'old.php' && echo "$names" | grep -qx 'new.php' && ok "a rename lists both the old and the new path" || fail "rename not listed as delete + add: $names"
( cd "$G" && git add -A -- $(echo "$names" | tr '\n' ' ') ) 2>/dev/null && ok "the list feeds 'git add -A --' without a pathspec error (deletion staged too)" || fail "git add -A failed on the list"
[ "$(git -C "$G" -c core.quotePath=false status --porcelain | sort | tr '\n' '|')" = "A  café.php|R  old.php -> new.php|" ] && ok "the staged result is exactly the step's change (a rename + a new file)" || fail "staged result wrong: $(git -C "$G" status --porcelain)"

# --null: NUL-separated for `xargs -0 git add -A --` — works in zsh (which does not word-split an
# unquoted $var) and with spaces in paths (found in the real-stack run: the zsh commit failed)
G2="$T/g2"; git init -q -b main "$G2"; git -C "$G2" config user.email a@b; git -C "$G2" config user.name a
printf 'a\n' > "$G2/a.php"; git -C "$G2" add a.php; git -C "$G2" commit -qm base
"$BIN/plan-diff" --repo "$G2" --mark > "$T/m2.json"
mkdir -p "$G2/sub dir"; printf 'x\n' > "$G2/sub dir/b c.php"; printf 'y\n' >> "$G2/a.php"
"$BIN/plan-diff" --repo "$G2" --since "$T/m2.json" --name-only --null | xargs -0 git -C "$G2" add -A -- 2>/dev/null \
  && [ "$(git -C "$G2" diff --cached --name-only | sort | tr '\n' '|')" = "a.php|sub dir/b c.php|" ] \
  && ok "--name-only --null | xargs -0 git add -A -- stages exactly the step's files (spaces too)" || fail "--null staging wrong: $(git -C "$G2" diff --cached --name-only)"

# --- 5. contract-check: nothing escapes with exit 0 ---
E="$T/edd.md"; cp "$FX/outputs/edd.md" "$E"
printf '\n#### API-9: List jobs (GET /api/jobs)\n**Owner:** backend · **Consumers:** frontend\n' >> "$E"
printf '[]' > "$T/r.json"
out="$("$BIN/contract-check" --edd "$E" 2>&1)"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'UNPARSED: API-9' && ok "an API heading without METHOD PATH is UNPARSED (exit 3)" || fail "unparsed API heading passed (exit $code): $out"
"$BIN/contract-check" --edd "$FX/outputs/edd.md" --only API-42 >/dev/null 2>&1; code=$?
[ $code -eq 2 ] && ok "--only with an unknown id exits 2" || fail "--only unknown id exit $code"
out="$("$BIN/contract-check" --edd "$FX/outputs/edd.md" --routes api="$T/r.json" 2>&1)"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'UNCHECKED' && ok "--routes for a label no item is owned by leaves items UNCHECKED (exit 3)" || fail "label mismatch passed (exit $code): $out"

# --- 6. publish-sync record hashes what was SENT (the plan's rendered body), not the current file ---
mkdir -p "$T/docs/agora"; cp -R "$FX" "$T/docs/agora/f"; PF="$T/docs/agora/f"
printf '{"jira":{"project_key":"PROJ"},"confluence":{"space_key":"ENG"}}' > "$T/docs/agora/agora.project.json"
"$BIN/publish-sync" --feature-dir "$PF" plan --target stories >/dev/null
printf -- '- AC-9: edited after the plan, before record\n' >> "$PF/outputs/stories/S-1.md"
"$BIN/publish-sync" --feature-dir "$PF" record --target stories --id S-1 --key PROJ-1 >/dev/null
a="$("$BIN/publish-sync" --feature-dir "$PF" plan --target stories --json | python3 -c "import json,sys;print([i for i in json.load(sys.stdin)['items'] if i['id']=='S-1'][0]['action'])")"
[ "$a" = "update" ] && ok "an edit between plan and record shows as update next time (Jira has the old text)" || fail "edit between plan and record hidden: $a"

exit $rc
