#!/usr/bin/env bash
#
# Unit test: bin/ledger — the round-over-round finding ledger.
# The ledger replaces "append your whole previous review": reviewers get only their OPEN findings,
# and stagnation / disputes / skipped findings are computed instead of judged.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LG="$HERE/../bin/ledger"
rc=0
T="$(mktemp -d "${TMPDIR:-/tmp}/agora_ledger.XXXXXX")"; trap 'rm -rf "$T"' EXIT
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }
S="$T/history/refine"
mkdir -p "$S/round-01" "$S/round-02" "$S/round-03"

# ---- round 1: B raises 2 blockers + 1 suggestion; C raises 1 blocker + 1 question ----
cat > "$S/round-01/review_b.md" <<'EOF'
## PRD Review
### Findings
- [B-1] [blocker] PRD-3 AC-2 not testable — Where: PRD-3 — Proof: L3 quoted — Why: "fast" — Fix: state a limit
- [B-2] [blocker] No failure AC for PRD-4 — Where: PRD-4 — Proof: L3 quoted — Why: missing — Fix: add one
- [B-3] [suggestion] Rename section — Where: §2
VERDICT: NEEDS REVISION
BLOCKERS: 2
EOF
cat > "$S/round-01/review_c.md" <<'EOF'
## PRD Review
### Findings
- [C-1] [blocker] PRD-2 says invitations table exists — Where: PRD-2 — Proof: L3 quoted — Why: scout shows no table — Fix: correct
- [C-2] [question] Can a recruiter invite to a closed job? — Unblocks: PRD-3 scope
VERDICT: NEEDS USER INPUT
BLOCKERS: 1
EOF

out="$("$LG" --stage-dir "$S" ingest --round 1)"; code=$?
[ $code -eq 0 ] && ok "round 1 ingests (exit 0)" || fail "round 1 exit $code"
echo "$out" | grep -q 'total open gating: 3' && ok "counts 3 open gating findings (blockers only)" || fail "wrong gating total: $out"
[ -s "$S/ledger.json" ] && ok "writes ledger.json" || fail "no ledger.json"
echo "$out" | tail -1 | grep -q '^GATE: fail 3 ' && ok "GATE line is last and fails on open gating" || fail "GATE line wrong: $(echo "$out" | tail -1)"

# ---- GATE comes from the counts, never from the VERDICT word (PROJ-316 ST-2: NEEDS REVISION, 0 gating) ----
G="$T/history/gate"; mkdir -p "$G/round-01"
printf '## Code Review\n### Findings\n- [B-1] [P2] Comment wording — Where: app/X.php:3\nVERDICT: NEEDS REVISION\nBLOCKERS: 0\n' > "$G/round-01/review_b.md"
printf '## Code Review\n### Findings\nVERDICT: APPROVED\nBLOCKERS: 0\n' > "$G/round-01/review_c.md"
gout="$("$LG" --stage-dir "$G" ingest --round 1)"
echo "$gout" | tail -1 | grep -qx 'GATE: pass' && ok "NEEDS REVISION with only a P2 open still gives GATE: pass" || fail "GATE should pass: $(echo "$gout" | tail -1)"
"$LG" --stage-dir "$G" status | tail -1 | grep -qx 'GATE: pass' && ok "status ends with the GATE line too" || fail "status has no GATE line"
mkdir -p "$G/round-02"
printf '## Code Review\n### Findings\nVERDICT: APPROVED\n' > "$G/round-02/review_b.md"
printf '## Code Review\n### Findings\nVERDICT: APPROVED\nBLOCKERS: 0\n' > "$G/round-02/review_c.md"
"$LG" --stage-dir "$G" ingest --round 2 | tail -1 | grep -q '^GATE: fail .*missing review or tail' && ok "a review without a BLOCKERS: tail never gives GATE: pass" || fail "missing tail passed the gate"

# ---- round 2: author answers; B resolves B-1, skips B-2 (unverdicted), adds B-4; C keeps C-1 (author disputed) ----
cat > "$S/round-02/changes.md" <<'EOF'
## Changes (Round 2)
- [B-1] FIXED — PRD-3 AC-2 now says 2 seconds
- [C-1] DISPUTED — backend:database/migrations/2024_invitations.php:12 creates it
- [C-2] NEEDS-USER — asked as Q-4
EOF
cat > "$S/round-02/review_b.md" <<'EOF'
## PRD Review
### Prior findings
- [B-1] RESOLVED — PRD-3 AC-2 has a limit now
### Findings
- [B-4] [blocker] PRD-5 duplicates PRD-1 — Where: PRD-5 — Fix: merge
VERDICT: NEEDS REVISION
BLOCKERS: 1
EOF
cat > "$S/round-02/review_c.md" <<'EOF'
## PRD Review
### Prior findings
- [C-1] UNRESOLVED-EVIDENCE — backend:database/migrations/2024_invitations.php:3 creates `invitations_old`, not `invitations`
- [C-2] RESOLVED — answered as Q-4
VERDICT: NEEDS REVISION
BLOCKERS: 1
EOF

out="$("$LG" --stage-dir "$S" ingest --round 2)"; code=$?
echo "$out" | grep -q 'unverdicted: B-2' && ok "flags B-2 as unverdicted (reviewer skipped it)" || fail "missed unverdicted B-2: $out"
echo "$out" | grep -q 'unanswered: B-2' && ok "flags B-2 as unanswered by the author" || fail "missed unanswered B-2"
echo "$out" | grep -q 'total open gating: 3' && ok "B-2 stays open: B-2, B-4, C-1 = 3" || fail "wrong round-2 total: $out"
echo "$out" | grep -q 'tail mismatch: B' && ok "B's BLOCKERS: 1 vs ledger 2 is a tail mismatch" || fail "missed tail mismatch"
echo "$out" | grep -q 'dispute: C-1 (1 round' && ok "C-1 is a dispute (author DISPUTED, reviewer UNRESOLVED)" || fail "missed dispute: $out"

# packets: B sees only B's open items + next id; author sees all open gating + questions
pb="$("$LG" --stage-dir "$S" packet --for B)"
echo "$pb" | grep -q 'B-2' && echo "$pb" | grep -q 'B-4' && ok "packet for B lists B-2 and B-4" || fail "packet B missing items"
echo "$pb" | grep -q 'B-1' && fail "packet for B includes resolved B-1" || ok "packet for B omits resolved B-1"
echo "$pb" | grep -q 'C-1' && fail "packet for B leaks C's finding" || ok "packet for B omits C's findings"
echo "$pb" | grep -q 'Next new id: B-5' && ok "packet gives next free id B-5" || fail "next id wrong: $pb"
echo "$pb" | grep -q 'B-3' && ok "packet keeps the open suggestion B-3 (non-gating)" || fail "suggestion B-3 missing"
pa="$("$LG" --stage-dir "$S" packet --for author)"
echo "$pa" | grep -q 'C-1' && echo "$pa" | grep -q 'DISPUTED' && ok "author packet shows C-1 with its dispute history" || fail "author packet missing C-1 dispute"

# ---- round 3: nothing changes -> stagnation (3 -> 3 -> 3) and C-1 dispute hits 2 rounds ----
cat > "$S/round-03/changes.md" <<'EOF'
## Changes (Round 3)
- [B-2] FIXED — added failure AC
- [B-4] FIXED — merged
- [C-1] DISPUTED — backend:database/migrations/2024_invitations.php:12 is the `invitations` create; line 3 is another migration
EOF
cat > "$S/round-03/review_b.md" <<'EOF'
## PRD Review
### Prior findings
- [B-2] UNRESOLVED — the new AC is happy path
- [B-4] UNRESOLVED — still two entries
### Findings
- [B-5] [blocker] New defect — Where: PRD-6
VERDICT: NEEDS REVISION
BLOCKERS: 3
EOF
cat > "$S/round-03/review_c.md" <<'EOF'
## PRD Review
### Prior findings
- [C-1] UNRESOLVED — different table
VERDICT: NEEDS REVISION
BLOCKERS: 1
EOF
out="$("$LG" --stage-dir "$S" ingest --round 3)"; code=$?
[ $code -eq 4 ] && ok "stagnation / escalated dispute exits 4" || fail "round 3 exit $code (want 4)"
echo "$out" | grep -q 'STAGNATION' && ok "reports STAGNATION (4 >= 3 over 2 rounds)" || fail "no stagnation: $out"
echo "$out" | grep -q 'ESCALATE: C-1' && ok "dispute open 2 rounds is escalated to the user" || fail "no escalation: $out"

# ---- idempotent: re-ingesting round 3 gives the same totals ----
a="$("$LG" --stage-dir "$S" ingest --round 3 --json | python3 -c 'import json,sys;d=json.load(sys.stdin);print(d["rounds"]["3"]["gating_open_total"])')"
b="$("$LG" --stage-dir "$S" ingest --round 3 --json | python3 -c 'import json,sys;d=json.load(sys.stdin);print(d["rounds"]["3"]["gating_open_total"])')"
[ "$a" = "$b" ] && [ "$a" = "4" ] && ok "re-ingest is idempotent (total 4 both times)" || fail "re-ingest drifted: $a vs $b"

# ---- P-severities: weighted score, P2 non-gating ----
I="$T/history/implement/ST-1"; mkdir -p "$I/round-01"
cat > "$I/round-01/review_b.md" <<'EOF'
## Implementation Review
- [B-1] [P0] Missing auth — Where: backend:routes/api.php:10
- [B-2] [P1] Wrong status — Where: backend:app/Http/Controllers/X.php:40
- [B-3] [P2] Naming — Where: backend:app/X.php:3
VERDICT: NEEDS REVISION
BLOCKERS: 2  (P0=1 P1=1 P2=1)
EOF
out="$("$LG" --stage-dir "$I" ingest --round 1 --json)"
echo "$out" | python3 -c '
import json,sys
d=json.load(sys.stdin); r=d["rounds"]["1"]
assert r["gating_open_total"]==2, r
assert r["score"]==111, r
' 2>/dev/null && ok "P0/P1 gate, P2 does not; weighted score 111" || fail "P-severity handling wrong: $out"

# ---- a reviewer that re-lists a prior finding at a LOWER severity is warned (severity is carried) ----
mkdir -p "$I/round-02"
cat > "$I/round-02/review_b.md" <<'EOF'
## Implementation Review
### Prior findings
- [B-2] RESOLVED — fixed
- [B-3] RESOLVED — fixed
- [B-1] [P2] Missing auth — now minor?
VERDICT: APPROVED
BLOCKERS: 0
EOF
out="$("$LG" --stage-dir "$I" ingest --round 2)"
echo "$out" | grep -q 'downgrade: B-1 P0 -> P2' && ok "severity downgrade is flagged; B-1 keeps P0" || fail "no downgrade warning: $out"
echo "$out" | grep -q 'total open gating: 1' && ok "B-1 stays gating at its original P0" || fail "downgrade changed gating: $out"

# ---- evidence rules (research: forced agreement drops real bugs; evidence-typed verdicts fix it) ----
E="$T/history/edd"; mkdir -p "$E/round-01" "$E/round-02"
cat > "$E/round-01/review_b.md" <<'EOF'
## EDD Review
- [B-1] [blocker] API-2 has no 403 case — Where: edd.md API-2
- [B-2] [blocker] DM-1 lacks an index on email — Where: edd.md DM-1
- [B-3] [blocker] ST order wrong — Where: edd.md §11
- [B-4] [blocker] Missing FM for retries — Where: edd.md §9
VERDICT: NEEDS REVISION
BLOCKERS: 4
EOF
cat > "$E/round-02/changes.md" <<'EOF'
## Changes (Round 2)
- [B-1] DISPUTED — backend:app/Policies/JobPolicy.php:20 already returns 403 for other teams
- [B-2] DISPUTED — I think an index is not needed
- [B-3] FIXED — rollout now backend first
- [B-4] FIXED — added FM-3
EOF
cat > "$E/round-02/review_b.md" <<'EOF'
## EDD Review
### Prior findings
- [B-1] UNRESOLVED-CONCERN — still feels risky
- [B-2] WITHDRAWN — ok
- [B-3] RESOLVED — §11 fixed
- [B-4] REFUTED — edd.md:88 FM-3 exists and covers retries
### Findings
- [B-5] [suggestion] Rename DM-1 to candidate_invite — Where: DM-1
- [B-6] [blocker] Rollout forgets the queue worker — no location given
VERDICT: NEEDS REVISION
BLOCKERS: 3
EOF
out="$("$LG" --stage-dir "$E" ingest --round 2)"; code=$?
echo "$out" | grep -q 'ESCALATE: B-1' && ok "evidence-backed dispute answered with a mere concern escalates at once" || fail "concern-vs-evidence not escalated: $out"
[ $code -eq 4 ] && ok "that escalation exits 4" || fail "escalation exit $code"
echo "$out" | grep -q 'no-evidence: B-2 DISPUTED' && ok "a dispute without evidence is flagged" || fail "evidence-free dispute not flagged"
echo "$out" | grep -q 'no-evidence: B-2 WITHDRAWN' && ok "a withdrawal without evidence is flagged (capitulation guard)" || fail "evidence-free withdrawal not flagged"
echo "$out" | grep -q 'late-minor: B-5' && ok "a new round-2 suggestion is late-minor (goes to follow-ups, not to the author)" || fail "late-minor not applied"
echo "$out" | grep -q 'late-no-evidence: B-6' && ok "a new round-2 blocker without a location is flagged" || fail "late blocker without evidence not flagged"
"$LG" --stage-dir "$E" ingest --round 2 --json > "$T/e.json"   # exits 4 (escalation) — capture first, pipefail
python3 - "$T/e.json" <<'PYX' 2>/dev/null && ok "statuses: B-2 stays open, B-4 refuted, B-5 late-minor, B-3 resolved" || fail "evidence statuses wrong"
import json,sys
F=json.load(open(sys.argv[1]))["findings"]
assert F["B-2"]["status"]=="open", F["B-2"]["status"]          # evidence-free withdrawal does not close
assert F["B-4"]["status"]=="refuted", F["B-4"]["status"]
assert F["B-5"]["status"]=="late-minor", F["B-5"]["status"]
assert F["B-3"]["status"]=="resolved"
PYX
pa="$("$LG" --stage-dir "$E" packet --for author)"
echo "$pa" | grep -q 'B-5' && fail "author packet includes the late-minor B-5" || ok "author packet leaves out late-minor B-5"
echo "$pa" | grep -q 'B-4' && fail "author packet includes refuted B-4" || ok "author packet leaves out refuted B-4"

# ---- packets list ids in NUMERIC order (B-2 before B-10) ----
N="$T/history/num"; mkdir -p "$N/round-01"
{ echo "## PRD Review"; for i in 1 2 10 11; do echo "- [B-$i] [blocker] item $i — Where: PRD-$i"; done; echo "VERDICT: NEEDS REVISION"; echo "BLOCKERS: 4"; } > "$N/round-01/review_b.md"
"$LG" --stage-dir "$N" ingest --round 1 >/dev/null
order="$("$LG" --stage-dir "$N" packet --for author | grep -oE '^\- \[B-[0-9]+\]' | tr -d '[]- ' | tr '\n' ' ')"
[ "$order" = "B1 B2 B10 B11 " ] && ok "author packet is in numeric id order" || fail "packet order: $order"

# ---- reviewer packets are COMPACT: title + answer kind + where the full text is (the reviewer wrote it) ----
C="$T/history/compact"; mkdir -p "$C/round-01" "$C/round-02"
cat > "$C/round-01/review_b.md" <<'EOF'
## PRD Review
- [B-1] [blocker] PRD-2 AC-1 is vague — Where: PRD-2 AC-1 — Why: LONGWHYTEXT LONGWHYTEXT LONGWHYTEXT — Fix: LONGFIXTEXT
VERDICT: NEEDS REVISION
BLOCKERS: 1
EOF
printf '## Changes (Round 2)\n- [B-1] FIXED — PRD-2 AC-1 now says "N invites sent"\n' > "$C/round-02/changes.md"
"$LG" --stage-dir "$C" ingest --round 1 >/dev/null
pb="$("$LG" --stage-dir "$C" packet --for B)"
echo "$pb" | grep -q 'LONGWHYTEXT' && fail "reviewer packet repeats the reviewer's own long text" || ok "reviewer packet drops the Why/Fix text (the reviewer can open its review)"
echo "$pb" | grep -q 'PRD-2 AC-1 is vague' && echo "$pb" | grep -q 'round-01/review_b.md' && ok "reviewer packet keeps the title and points to the full text" || fail "compact packet wrong: $pb"
pa="$("$LG" --stage-dir "$C" packet --for author)"
echo "$pa" | grep -q 'LONGFIXTEXT' && ok "author packet keeps the full text (the author needs the Fix)" || fail "author packet lost the fix text"
pi="$("$LG" --stage-dir "$C" packet --for B --inline)"
echo "$pi" | grep -q "LONGWHYTEXT" && ! echo "$pi" | grep -q "full text:" && ok "packet --inline gives the finding text and no file pointer" || fail "inline packet: $pi"

# ---- the reviewer packet for round N must carry the author's round-N answers ----
# (found in the real-stack run: packet was built from ledger.json of round N-1 → "author: no answer yet")
Q="$T/history/seq"; mkdir -p "$Q/round-01" "$Q/round-02"
printf '## R\n- [B-1] [P1] Wrong line numbers — Where: backend:app/X.php:48\nVERDICT: NEEDS REVISION\nBLOCKERS: 1\n' > "$Q/round-01/review_b.md"
"$LG" --stage-dir "$Q" ingest --round 1 >/dev/null
printf '## Changes (Round 2)\n- [B-1] FIXED — backend:app/X.php:45 tracks physical lines\n' > "$Q/round-02/changes.md"
pb="$("$LG" --stage-dir "$Q" packet --for B)"
echo "$pb" | grep -q 'FIXED — backend:app/X.php:45' && ok "packet replays the newest round folder: the author's round-2 answer is in it" || fail "packet is stale (built from the last ingest): $pb"
echo "$pb" | grep -q 'no review from' && fail "packet output carries ingest warnings" || ok "packet shows no ingest warnings"

# ---- non-gating items must not invite contract/scope changes (real run: a P2 "add a size cap"
#      was applied and changed the API contract; the other reviewer then raised a P1) ----
echo "$pa" | grep -q 'apply where cheap' && fail "author packet still says 'apply where cheap' for non-gating items" || ok "author packet no longer invites applying suggestions freely"
pa2="$("$LG" --stage-dir "$S" packet --for author)"
echo "$pa2" | grep -qi 'only when it does not change the contract' && ok "author packet: apply a non-gating item only when it does not change the contract, AC or scope" || fail "non-gating guidance missing: $pa2"

# ---- usage errors ----
"$LG" --stage-dir "$T/nope" ingest --round 1 >/dev/null 2>&1; code=$?
[ $code -eq 2 ] && ok "missing round dir exits 2" || fail "missing round exit $code (want 2)"

# ---- proof levels: a blocker/P1 at L1-L2 is tracked but does not gate; P0 always gates;
#      re-listing at L3+ makes it gate; a missing level counts (fail closed) ----
P="$T/history/proof"; mkdir -p "$P/round-01" "$P/round-02"
cat > "$P/round-01/review_b.md" <<'EOF2'
## R
- [B-1] [P1] Guessed null path — Where: backend:app/X.php:10 — Proof: L1 read the spec only — Fix: guard
- [B-2] [P0] Unauthenticated delete — Where: backend:routes/a.php:3 — Proof: L2 — Fix: add auth
- [B-3] [P1] Missing validation — Where: backend:app/Y.php:7 — Fix: validate
VERDICT: NEEDS REVISION
BLOCKERS: 2
EOF2
out="$("$LG" --stage-dir "$P" ingest --round 1)"
echo "$out" | grep -q 'needs-proof: B-1' && ok "a P1 at L1 is reported needs-proof" || fail "needs-proof missing: $out"
echo "$out" | grep -q 'needs-proof: B-2' && fail "a P0 was demoted by its proof level" || ok "a P0 gates whatever its proof level"
echo "$out" | grep -q 'no-proof: B-3' && ok "a P1 with no level is reported no-proof" || fail "no-proof missing: $out"
echo "$out" | grep -q 'GATE: fail 2 (2 open gating, malformed review)' && ok "GATE counts the P0 and the unlabelled P1, not the L1 P1; a missing level is malformed" || fail "gate wrong: $out"
"$LG" --stage-dir "$P" ingest --round 1 >/dev/null 2>&1; [ $? -eq 5 ] && ok "a gating finding without a level exits 5 (re-run the reviewer)" || fail "missing level did not exit 5"
echo "$out" | grep -q 'tail mismatch' && fail "BLOCKERS tail compared against the wrong count" || ok "the BLOCKERS tail uses the same proof-aware count"
printf '## Changes (Round 2)\n- [B-1] DISPUTED — backend:app/X.php:8 guards null\n- [B-2] FIXED — routes/a.php:3\n- [B-3] FIXED — app/Y.php:7\n' > "$P/round-02/changes.md"
cat > "$P/round-02/review_b.md" <<'EOF2'
## R
### Prior findings
- [B-2] RESOLVED — routes/a.php:3 has auth
- [B-3] RESOLVED — app/Y.php:7 validates
### Findings
- [B-1] [P1] Guessed null path — Where: backend:app/X.php:12 — Proof: L4 ran tests/NullTest.php, it fails — Fix: guard
VERDICT: NEEDS REVISION
BLOCKERS: 1
EOF2
out="$("$LG" --stage-dir "$P" ingest --round 2)"
echo "$out" | grep -q 'GATE: fail 1' && ok "re-listing at L4 makes the finding gate" || fail "re-list at L4 did not gate: $out"
"$LG" --stage-dir "$P" packet --for B | grep -q "\[P1\] (now L4)" && ok "the reviewer packet shows the proof level" || fail "packet lacks the level"

X="$T/history/proofesc"; mkdir -p "$X/round-01" "$X/round-02"
printf '## R\n- [B-1] [P1] Maybe racy — Where: app/Z.php:4 — Proof: L1 guess — Fix: lock\nVERDICT: NEEDS REVISION\nBLOCKERS: 0\n' > "$X/round-01/review_b.md"
printf '## C\n- [B-1] DISPUTED — app/Z.php:2 holds the lock\n' > "$X/round-02/changes.md"
printf '## R\n### Prior findings\n- [B-1] UNRESOLVED-CONCERN — still worried\nVERDICT: APPROVED\nBLOCKERS: 0\n' > "$X/round-02/review_b.md"
"$LG" --stage-dir "$X" ingest --round 1 >/dev/null 2>&1
out="$("$LG" --stage-dir "$X" ingest --round 2)"; code=$?
echo "$out" | grep -q ESCALATE && fail "a needs-proof finding escalated: $out" || ok "a needs-proof finding never escalates"
[ $code -eq 0 ] && echo "$out" | grep -q 'GATE: pass' && ok "and the stage can pass with it open" || fail "exit $code: $out"

# ---- proof parsing fails closed; a verdict can raise the level; promotion is not stagnation ----
V="$T/history/proofparse"; mkdir -p "$V/round-01"
cat > "$V/round-01/review_b.md" <<'EOF2'
## R
- [B-1] [P1] Null passed — Where: app/A.php:3 — Why: there is no proof: 2 callers pass null — Proof: L4 ran phpunit, fails — Fix: guard
- [B-2] [P1] Count off — Where: app/B.php:9 — Proof: 1 test fails — Fix: fix it
- [B-3] [P1] Range — Where: app/C.php:1 — Proof: L2-L3 — Fix: x
VERDICT: NEEDS REVISION
BLOCKERS: 3
EOF2
out="$("$LG" --stage-dir "$V" ingest --round 1)"
echo "$out" | grep -q 'needs-proof' && fail "free text or a malformed level demoted a P1: $out" || ok "a 'proof:' in free text, a bare number or a range never demotes a P1"
echo "$out" | grep -q 'GATE: fail 3' && ok "all three count (fail closed)" || fail "gate: $out"

U="$T/history/proofverdict"; mkdir -p "$U/round-01" "$U/round-02"
printf '## R\n- [B-1] [P1] Lead — Where: app/X.php:10 — Proof: L2 — Fix: y\nVERDICT: APPROVED\nBLOCKERS: 0\n' > "$U/round-01/review_b.md"
printf '## C\n- [B-1] DISPUTED — app/X.php:8 guards it\n' > "$U/round-02/changes.md"
printf '## R\n### Prior findings\n- [B-1] UNRESOLVED-EVIDENCE — Proof: L4 ran tests/T.php, fails at app/X.php:10\nVERDICT: NEEDS REVISION\nBLOCKERS: 1\n' > "$U/round-02/review_b.md"
"$LG" --stage-dir "$U" ingest --round 1 >/dev/null 2>&1
out="$("$LG" --stage-dir "$U" ingest --round 2)"
echo "$out" | grep -q 'GATE: fail 1' && ok "a level raised in an UNRESOLVED verdict makes the finding gate" || fail "verdict level ignored: $out"

Z="$T/history/proofstag"; mkdir -p "$Z/round-01" "$Z/round-02" "$Z/round-03"
printf '## R\n- [B-1] [P1] Lead — Where: app/X.php:1 — Proof: L2 — Fix: a\n- [B-2] [P1] Real — Where: app/Y.php:1 — Proof: L3 read it — Fix: b\nVERDICT: NEEDS REVISION\nBLOCKERS: 1\n' > "$Z/round-01/review_b.md"
printf '## C\n- [B-1] DISPUTED — app/X.php:1 fine\n- [B-2] FIXED — app/Y.php:1\n' > "$Z/round-02/changes.md"
printf '## R\n### Prior findings\n- [B-1] UNRESOLVED-EVIDENCE — Proof: L3 traced app/X.php:1 to the caller\n- [B-2] UNRESOLVED — app/Y.php:1 still wrong\nVERDICT: NEEDS REVISION\nBLOCKERS: 2\n' > "$Z/round-02/review_b.md"
printf '## C\n- [B-1] FIXED — app/X.php:1\n- [B-2] FIXED — app/Y.php:1\n' > "$Z/round-03/changes.md"
printf '## R\n### Prior findings\n- [B-1] UNRESOLVED — app/X.php:1 not yet\n- [B-2] RESOLVED — app/Y.php:1\nVERDICT: NEEDS REVISION\nBLOCKERS: 1\n' > "$Z/round-03/review_b.md"
for r in 1 2; do "$LG" --stage-dir "$Z" ingest --round $r --metric score >/dev/null 2>&1; done
out="$("$LG" --stage-dir "$Z" ingest --round 3 --metric score)"
echo "$out" | grep -q STAGNATION && fail "promoting a lead looked like stagnation: $out" || ok "promoting a lead to L3 is not stagnation"

Y="$T/history/proofup"; mkdir -p "$Y/round-01" "$Y/round-02"
printf '## R\n- [B-1] [P2] Naming — Where: app/X.php:1 — Proof: L1 — Fix: a\nVERDICT: APPROVED\nBLOCKERS: 0\n' > "$Y/round-01/review_b.md"
printf '## C\n- [B-1] FIXED — app/X.php:1\n' > "$Y/round-02/changes.md"
printf '## R\n- [B-1] [P1] Naming breaks the API — Where: app/X.php:1 — Fix: a\nVERDICT: NEEDS REVISION\nBLOCKERS: 1\n' > "$Y/round-02/review_b.md"
"$LG" --stage-dir "$Y" ingest --round 1 >/dev/null 2>&1
out="$("$LG" --stage-dir "$Y" ingest --round 2)"
echo "$out" | grep -q 'needs-proof' && fail "a P2's old level demoted the new P1: $out" || ok "an upgrade into P1 does not inherit the P2's level"

N="$T/history/proofpass"; mkdir -p "$N/round-01" "$N/round-02" "$N/round-03"
printf '## R\n- [B-1] [P1] Lead — Where: app/X.php:1 — Proof: L1 — Fix: a\n- [B-2] [P1] Real — Where: app/Y.php:1 — Proof: L3 read — Fix: b\nVERDICT: NEEDS REVISION\nBLOCKERS: 1\n' > "$N/round-01/review_b.md"
printf '## C\n- [B-1] DISPUTED — app/X.php:1 ok\n- [B-2] FIXED — app/Y.php:1\n' > "$N/round-02/changes.md"
printf '## R\n### Prior findings\n- [B-1] UNRESOLVED — app/X.php:1\n- [B-2] UNRESOLVED — app/Y.php:1\nVERDICT: NEEDS REVISION\nBLOCKERS: 1\n' > "$N/round-02/review_b.md"
printf '## C\n- [B-1] DISPUTED — app/X.php:1 ok\n- [B-2] FIXED — app/Y.php:1\n' > "$N/round-03/changes.md"
printf '## R\n### Prior findings\n- [B-1] UNRESOLVED — app/X.php:1\n- [B-2] RESOLVED — app/Y.php:1\n### Findings\n- [B-3] [P1] Another lead — Where: app/Z.php:2 — Proof: L2 — Fix: c\nVERDICT: APPROVED\nBLOCKERS: 0\n' > "$N/round-03/review_b.md"
for r in 1 2; do "$LG" --stage-dir "$N" ingest --round $r >/dev/null 2>&1; done
out="$("$LG" --stage-dir "$N" ingest --round 3)"; code=$?
[ $code -eq 0 ] && ! echo "$out" | grep -q STAGNATION && ok "leads alone never make a passing round stagnant" || fail "exit $code: $out"
M="$T/history/proofsep"; mkdir -p "$M/round-01"
printf '## R\n- [B-1] [P1] a – Proof: L3 x — Fix: a\n- [B-2] [P1] b -- Proof: L3 x\n- [B-3] [P1] c | Proof: L3 x\n- [B-4] [P1] d — `Proof: L3` x\nVERDICT: NEEDS REVISION\nBLOCKERS: 4\n' > "$M/round-01/review_b.md"
"$LG" --stage-dir "$M" ingest --round 1 >/dev/null 2>&1; code=$?
[ $code -eq 0 ] && ok "en dash, double dash, pipe and backtick separators all give a level" || fail "separator forms exit $code"

# ---- the review module's scale: P3 never gates, a late P3 is a follow-up; a third reviewer D ----
V="$T/history/review3"; mkdir -p "$V/round-01" "$V/round-02"
printf '## R\n- [B-1] [P3] Nit — Where: a.md:2\nVERDICT: APPROVE\nBLOCKERS: 0\n' > "$V/round-01/review_b.md"
printf '## R\n- [C-1] [P1] Gap — Where: a.md:4 — Proof: L3 — Fix: add\nVERDICT: REVISE\nBLOCKERS: 1\n' > "$V/round-01/review_c.md"
printf '## R\n- [D-1] [P0] Leak — Where: a.md:6 — Proof: L3 — Fix: remove\nVERDICT: REVISE\nBLOCKERS: 1\n' > "$V/round-01/review_d.md"
out="$("$LG" --stage-dir "$V" ingest --round 1)"; code=$?
[ $code -eq 0 ] && echo "$out" | grep -q 'total open gating: 2' && ok "P3 does not gate; reviewer D's P0 does (2 gating)" || fail "P3/D: exit $code $out"
"$LG" --stage-dir "$V" packet --for D | grep -q 'D-1' && ok "packet --for D lists D's finding" || fail "packet --for D"
"$LG" --stage-dir "$V" packet --for author | grep -q 'Non-gating.*B-1' && ok "the author packet lists the P3 as non-gating" || fail "P3 not in the author packet"
printf -- '- [C-1] FIXED — a.md:4\n- [D-1] FIXED — a.md:6\n' > "$V/round-02/changes.md"
printf '## R\n- [B-1] RESOLVED — a.md:2\n- [B-2] [P3] Late nit — Where: a.md:8\nVERDICT: APPROVE\nBLOCKERS: 0\n' > "$V/round-02/review_b.md"
printf '## R\n- [C-1] RESOLVED — a.md:4\nVERDICT: APPROVE\nBLOCKERS: 0\n' > "$V/round-02/review_c.md"
printf '## R\n- [D-1] RESOLVED — a.md:6\nVERDICT: APPROVE\nBLOCKERS: 0\n' > "$V/round-02/review_d.md"
out="$("$LG" --stage-dir "$V" ingest --round 2)"
echo "$out" | grep -q 'B-2 → follow-ups' && echo "$out" | tail -1 | grep -qx 'GATE: pass' \
  && ok "a late P3 goes to the follow-ups, and the round passes" || fail "late P3: $out"

# ---- a document dispute may cite a source key with its place ("S2 @ 20:19") ----
W="$T/history/docdispute"; mkdir -p "$W/round-01" "$W/round-02"
printf '## R\n- [B-1] [P1] Wrong date — Where: Guide.md §2 — Proof: L3 — Fix: say 2026-12-03\nVERDICT: REVISE\nBLOCKERS: 1\n' > "$W/round-01/review_b.md"
printf -- '- [B-1] DISPUTED — S2 @ 20:19 states 2026-12-04\n' > "$W/round-02/changes.md"
printf '## R\n- [B-1] UNRESOLVED — still think so\nVERDICT: REVISE\nBLOCKERS: 1\n' > "$W/round-02/review_b.md"
"$LG" --stage-dir "$W" ingest --round 1 >/dev/null
out="$("$LG" --stage-dir "$W" ingest --round 2)"
echo "$out" | grep -q 'ESCALATE' && ok "a dispute citing 'S2 @ 20:19' counts as evidence (escalates)" || fail "source-key dispute: $out"

exit $rc
