#!/usr/bin/env bash
#
# Regression tests for the tool-side findings of the skills review (C1, C2, I3, I4, I5, I7, I12).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$HERE/../bin"
FX="$HERE/fixtures/prd/feature"
rc=0
T="$(mktemp -d "${TMPDIR:-/tmp}/agora_srf.XXXXXX")"; trap 'rm -rf "$T"' EXIT
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }

# --- C1: a round with no review (Q&A pass, mechanical bounce) must not fake "later round" or stagnation ---
L="$T/h/refine"; mkdir -p "$L/round-01" "$L/round-02" "$L/round-03"
printf '## Changes (Round 1)\nInitial draft\n' > "$L/round-01/changes.md"          # no review in round 1
{ echo "## PRD Review"; for i in 1 2 3 4 5; do echo "- [B-$i] [blocker] d$i — Where: PRD-$i"; done
  echo "- [B-6] [suggestion] s — Where: PRD-1"; echo "VERDICT: NEEDS REVISION"; echo "BLOCKERS: 5"; } > "$L/round-02/review_b.md"
printf '## Changes (Round 3)\n- [B-1] FIXED — PRD-1\n- [B-2] FIXED — PRD-2\n- [B-3] FIXED — PRD-3\n- [B-4] FIXED — PRD-4\n- [B-5] FIXED — PRD-5\n' > "$L/round-03/changes.md"
{ echo "## PRD Review"; echo "### Prior findings"; for i in 1 2 3 4; do echo "- [B-$i] RESOLVED — PRD-$i"; done
  echo "- [B-5] UNRESOLVED-EVIDENCE — PRD-5 still vague"; echo "VERDICT: NEEDS REVISION"; echo "BLOCKERS: 1"; } > "$L/round-03/review_b.md"
out="$("$BIN/ledger" --stage-dir "$L" ingest --round 2)"
echo "$out" | grep -q 'late-minor' && fail "C1: B's first review (round 2) marked its suggestion late-minor" || ok "C1: a reviewer's first review is never 'late', whatever the round number"
out="$("$BIN/ledger" --stage-dir "$L" ingest --round 3)"; code=$?
[ $code -eq 0 ] && ! echo "$out" | grep -q STAGNATION && ok "C1: 5 → 1 with an empty round before is not stagnation" || fail "C1: false stagnation (exit $code): $out"

# --- C2: a REFUTED new finding stays in the ledger (closed) ---
R2="$T/h/edd"; mkdir -p "$R2/round-01"
cat > "$R2/round-01/review_b.md" <<'EOF'
## EDD Review
### Findings
- [B-1] [blocker] API-2 lacks 403 — Where: edd.md API-2
- [B-2] [blocker] DM-1 has no index — Where: edd.md DM-1
### Prior findings
- [B-2] REFUTED — edd.md:61 DM-1 lists the unique index (refuted by the cli wrapper)
VERDICT: NEEDS REVISION
BLOCKERS: 1
EOF
"$BIN/ledger" --stage-dir "$R2" ingest --round 1 --json > "$T/c2.json"
python3 - "$T/c2.json" <<'PY' 2>/dev/null && ok "C2: a refuted same-round finding is kept as 'refuted' and the tail matches" || fail "C2: refuted finding dropped or tail mismatch"
import json,sys
d=json.load(open(sys.argv[1])); F=d["findings"]; r=d["rounds"]["1"]
assert F["B-2"]["status"]=="refuted", F.get("B-2")
assert r["gating_open_total"]==1, r
assert not r["notes"]["tail_mismatch"], r["notes"]
PY

# --- I7: a user decision closes (or keeps) a disputed finding, and stops re-escalation ---
D="$T/h/dec"; mkdir -p "$D/round-01" "$D/round-02" "$D/round-03"
printf '## R\n- [C-1] [blocker] x — Where: PRD-1\nVERDICT: NEEDS REVISION\nBLOCKERS: 1\n' > "$D/round-01/review_c.md"
printf '## Changes (Round 2)\n- [C-1] DISPUTED — backend:app/A.php:3 does it\n' > "$D/round-02/changes.md"
printf '## R\n### Prior findings\n- [C-1] UNRESOLVED-CONCERN — still risky\nVERDICT: NEEDS REVISION\nBLOCKERS: 1\n' > "$D/round-02/review_c.md"
"$BIN/ledger" --stage-dir "$D" ingest --round 2 >/dev/null; [ $? -eq 4 ] && ok "I7 setup: concern-vs-evidence escalates" || fail "I7 setup did not escalate"
printf '# Decisions (round 2)\n- [C-1] USER-WITHDRAWN — the user sides with the author: A.php:3 handles it\n' > "$D/round-02/decisions.md"
out="$("$BIN/ledger" --stage-dir "$D" ingest --round 2)"; code=$?
[ $code -eq 0 ] && ok "I7: after the user's decision the round no longer escalates" || fail "I7: still exit $code after the decision: $out"
"$BIN/ledger" --stage-dir "$D" ingest --round 2 --json | python3 -c 'import json,sys;d=json.load(sys.stdin);assert d["findings"]["C-1"]["status"]=="user-closed"' 2>/dev/null \
  && ok "I7: USER-WITHDRAWN closes the finding as user-closed" || fail "I7: finding not closed by the user decision"
"$BIN/ledger" --stage-dir "$D" packet --for C | grep -q 'C-1' && fail "I7: the closed finding is still in C's packet" || ok "I7: C's next packet no longer asks about C-1"

# --- I3: an earlier step's untracked file edited by a later step is visible (commit_mode off) ---
G="$T/g"; git init -q -b main "$G"; git -C "$G" config user.email a@b; git -C "$G" config user.name a
printf 'a\n' > "$G/a.php"; git -C "$G" add a.php; git -C "$G" commit -qm base
printf 'v1\n' > "$G/shared.ts"                                   # created by ST-2, never committed
"$BIN/plan-diff" --repo "$G" --mark > "$T/m5.json"               # marker for ST-5
printf 'v2 from ST-5\n' >> "$G/shared.ts"
names="$("$BIN/plan-diff" --repo "$G" --since "$T/m5.json" --name-only)"
echo "$names" | grep -qx 'shared.ts' && ok "I3: a pre-existing untracked file changed by this step is listed" || fail "I3: the change is invisible: '$names'"
"$BIN/plan-diff" --repo "$G" --since "$T/m5.json" | grep -q 'v2 from ST-5' && ok "I3: and its change is in the review diff" || fail "I3: change missing from the diff"
printf 'untouched\n' > "$G/other.ts"; "$BIN/plan-diff" --repo "$G" --mark > "$T/m6.json"
[ -z "$("$BIN/plan-diff" --repo "$G" --since "$T/m6.json" --name-only)" ] && ok "I3: an unchanged pre-existing untracked file stays out" || fail "I3: unchanged file listed"

# --- I4: --merge-base diffs against the merge base (base moved on after the branch was cut) ---
H="$T/mb"; git init -q -b main "$H"; git -C "$H" config user.email a@b; git -C "$H" config user.name a
printf 'base\n' > "$H/x.txt"; git -C "$H" add x.txt; git -C "$H" commit -qm base
git -C "$H" switch -q -c feature; printf 'feature\n' > "$H/f.txt"; git -C "$H" add f.txt; git -C "$H" commit -qm feat
git -C "$H" switch -q main; printf 'upstream\n' > "$H/u.txt"; git -C "$H" add u.txt; git -C "$H" commit -qm up; git -C "$H" switch -q feature
names="$("$BIN/plan-diff" --repo "$H" --base main --merge-base --name-only)"
[ "$names" = "f.txt" ] && ok "I4: --merge-base shows only the feature's own change" || fail "I4: merge-base diff wrong: '$names'"
"$BIN/plan-diff" --repo "$H" --base main --name-only | grep -q u.txt && ok "I4: (a plain --base diff still includes the upstream change, as before)" || fail "I4: plain --base behaviour changed"

# --- I5: withdrawn steps and stories are skipped ---
F="$T/f"; cp -R "$FX" "$F"
printf '### Step 8: Old idea (withdrawn)\n\n**Repo:** backend\n**Depends on:** None\n**Delivers:** none\n**Implements:** none\n**Consumes:** none\n' > "$F/outputs/plan/step-8.md"
"$BIN/plan-graph" --plans-dir "$F/outputs/plan" --strict --repos backend,frontend >/dev/null; code=$?
[ $code -eq 0 ] && ok "I5: plan-graph --strict ignores a withdrawn step" || fail "I5: withdrawn step fails --strict (exit $code)"
"$BIN/prd-state" --feature-dir "$F" next --all | grep -q 'ST-8' && fail "I5: prd-state offers the withdrawn ST-8" || ok "I5: prd-state never picks a withdrawn step"
printf '# S-9: Old idea (withdrawn)\n\n**Covers:** PRD-1\n**Jira:** unpublished\n\n## Acceptance criteria\n- AC-1: x\n- AC-2: y\n' > "$F/outputs/stories/S-9.md"
mkdir -p "$T/docs/agora"; mv "$F" "$T/docs/agora/f"; F="$T/docs/agora/f"
printf '{"jira":{"project_key":"PROJ"}}' > "$T/docs/agora/agora.project.json"
"$BIN/publish-sync" --feature-dir "$F" plan --target stories --json | python3 -c 'import json,sys;ids=[i["id"] for i in json.load(sys.stdin)["items"]];assert "S-9" not in ids, ids' 2>/dev/null \
  && ok "I5: publish-sync never creates a withdrawn story in Jira" || fail "I5: withdrawn story would be published"

# --- I12: qledger on a missing questions.md behaves as an empty ledger ---
[ "$("$BIN/qledger" --file "$T/none/questions.md" next-id 2>/dev/null)" = "Q-1" ] && ok "I12: next-id on a missing ledger is Q-1" || fail "I12: next-id fails on a missing file"
"$BIN/qledger" --file "$T/none/questions.md" gate >/dev/null 2>&1; [ $? -eq 0 ] && ok "I12: gate on a missing ledger passes (no questions)" || fail "I12: gate fails on a missing file"

exit $rc
