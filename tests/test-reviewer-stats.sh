#!/usr/bin/env bash
#
# Unit test: bin/reviewer-stats — flagging a reviewer that never dissents.
# The signal is not "approves a lot"; it is "approved an artifact another reviewer BLOCKED".
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RS="$HERE/../bin/reviewer-stats"
rc=0
T="$(mktemp -d "${TMPDIR:-/tmp}/agora_rs.XXXXXX")"; trap 'rm -rf "$T"' EXIT
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }

# mk <round-dir> <reviewer> <verdict> <blockers>
mk() {
  mkdir -p "$T/history/$1"
  printf '## Review\n\nbody\n\nVERDICT: %s\nBLOCKERS: %s\n' "$3" "$4" > "$T/history/$1/review_$2.md"
}

# B dissents, C rubber-stamps across 3 rounds (2 of them where B blocked).
mk round-01 b "NEEDS REVISION" 7 ; mk round-01 c "APPROVED" 0
mk round-02 b "NEEDS REVISION" 2 ; mk round-02 c "APPROVED" 0
mk round-03 b "APPROVED"       0 ; mk round-03 c "APPROVED" 0

out="$("$RS" --feature-dir "$T" 2>&1)"
echo "$out" | grep -q "NON-INFORMATIVE" && ok "flags the never-dissenting reviewer" \
                                        || { fail "should flag C"; echo "$out" | sed 's/^/      /'; }
echo "$out" | grep -qE '^C .*NON-INFORMATIVE' && ok "flags C specifically, not B" || fail "flagged the wrong reviewer"
echo "$out" | grep -q "B raised 7 blocker" && ok "names the divergence rounds" || fail "no divergence detail"

"$RS" --feature-dir "$T" --strict >/dev/null 2>&1
[ $? -eq 5 ] && ok "--strict exits 5 when a reviewer is flagged" || fail "--strict should exit 5"

# A reviewer that approves everything is NOT flagged when nobody else ever blocked:
# clean code is a legitimate reason for unanimous approval.
T2="$(mktemp -d "${TMPDIR:-/tmp}/agora_rs2.XXXXXX")"; trap 'rm -rf "$T" "$T2"' EXIT
for r in 01 02 03; do
  mkdir -p "$T2/history/round-$r"
  printf 'VERDICT: APPROVED\nBLOCKERS: 0\n' > "$T2/history/round-$r/review_b.md"
  printf 'VERDICT: APPROVED\nBLOCKERS: 0\n' > "$T2/history/round-$r/review_c.md"
done
"$RS" --feature-dir "$T2" 2>&1 | grep -q "NON-INFORMATIVE" \
  && fail "must not flag when no reviewer ever blocked (no divergence)" \
  || ok "unanimous approval with no divergence is not flagged"

# Below --min-reviews, do not flag on thin evidence.
T3="$(mktemp -d "${TMPDIR:-/tmp}/agora_rs3.XXXXXX")"; trap 'rm -rf "$T" "$T2" "$T3"' EXIT
mkdir -p "$T3/history/round-01"
printf 'VERDICT: NEEDS REVISION\nBLOCKERS: 4\n' > "$T3/history/round-01/review_b.md"
printf 'VERDICT: APPROVED\nBLOCKERS: 0\n'       > "$T3/history/round-01/review_c.md"
"$RS" --feature-dir "$T3" 2>&1 | grep -q "NON-INFORMATIVE" \
  && fail "one divergence should not flag below --min-reviews" \
  || ok "does not flag on a single review"

# An empty review is not an approval.
T4="$(mktemp -d "${TMPDIR:-/tmp}/agora_rs4.XXXXXX")"; trap 'rm -rf "$T" "$T2" "$T3" "$T4"' EXIT
mkdir -p "$T4/history/round-01"
: > "$T4/history/round-01/review_c.md"
printf 'VERDICT: APPROVED\nBLOCKERS: 0\n' > "$T4/history/round-01/review_b.md"
o4="$("$RS" --feature-dir "$T4" 2>&1)"
echo "$o4" | grep -q "empty/unparseable" && ok "empty review reported, not counted as approval" \
                                         || { fail "empty review must be surfaced"; echo "$o4" | sed 's/^/      /'; }
echo "$o4" | grep -qE '^C +1 +0' && ok "empty review contributes 0 approvals" || fail "empty review counted as an approval"


# NON-GATING vs NON-INFORMATIVE: zero blockers + divergence splits on whether the reviewer made
# real suggestions. A substantive-but-never-blocking reviewer must NOT be called a rubber stamp —
# the remedies differ (replace the model vs. accept/upgrade/widen its blocker definition).
T5="$(mktemp -d "${TMPDIR:-/tmp}/agora_rs5.XXXXXX")"; trap 'rm -rf "$T" "$T2" "$T3" "$T4" "$T5"' EXIT
for r in 01 02 03; do
  mkdir -p "$T5/history/round-$r"
  printf 'VERDICT: NEEDS REVISION\nBLOCKERS: 2\n' > "$T5/history/round-$r/review_b.md"
  printf '### Suggestions (non-blocking)\n- add assertOk before reading json\n- cross-reference FU-4\n\nVERDICT: APPROVED\nBLOCKERS: 0\n' > "$T5/history/round-$r/review_c.md"
done
o5="$("$RS" --feature-dir "$T5" 2>&1)"
echo "$o5" | grep -q "NON-GATING" && ok "suggestions + zero blockers + divergence -> NON-GATING" \
                                   || fail "should flag NON-GATING"
echo "$o5" | grep -q "NON-INFORMATIVE" && fail "substantive reviewer must not be labelled a rubber stamp" \
                                        || ok "NON-GATING is not conflated with NON-INFORMATIVE"
echo "$o5" | grep -q "one gate, not two" && ok "NON-GATING note explains the real risk" || fail "missing NON-GATING guidance"
"$RS" --feature-dir "$T5" --strict >/dev/null 2>&1
[ $? -eq 5 ] && ok "--strict fires for NON-GATING too" || fail "--strict should also fire for NON-GATING"
# A '- None.' placeholder under Suggestions is not a suggestion.
T6="$(mktemp -d "${TMPDIR:-/tmp}/agora_rs6.XXXXXX")"; trap 'rm -rf "$T" "$T2" "$T3" "$T4" "$T5" "$T6"' EXIT
for r in 01 02 03; do
  mkdir -p "$T6/history/round-$r"
  printf 'VERDICT: NEEDS REVISION\nBLOCKERS: 1\n' > "$T6/history/round-$r/review_b.md"
  printf '### Suggestions (non-blocking)\n- None.\n\nVERDICT: APPROVED\nBLOCKERS: 0\n' > "$T6/history/round-$r/review_c.md"
done
"$RS" --feature-dir "$T6" 2>&1 | grep -q "NON-INFORMATIVE" \
  && ok "'- None.' placeholders do not count as suggestions" || fail "None placeholder miscounted as a suggestion"

"$RS" --feature-dir "$T/nope" >/dev/null 2>&1
[ $? -eq 2 ] && ok "missing history exits 2" || fail "missing history should exit 2"

# --- hyphen raw variant is COUNTED (PROJ-57 regression: review_c-raw.md was invisible) ---
T7="$(mktemp -d "${TMPDIR:-/tmp}/agora_rs7.XXXXXX")"
mkdir -p "$T7/history/implement/plan-1/round-01"
cat > "$T7/history/implement/plan-1/round-01/review_b.md" <<'EOF'
## Implementation Review
### Suggestions
- None
VERDICT: APPROVED
BLOCKERS: 0
EOF
cat > "$T7/history/implement/plan-1/round-01/review_c-raw.md" <<'EOF'
## Implementation Review
### Blockers
- [P1] real finding
VERDICT: CHANGES REQUIRED
BLOCKERS: 1
EOF
out=$("$RS" --feature-dir "$T7" 2>&1)
echo "$out" | grep -qE '^C +1 +0 +1' && ok "hyphen raw variant counted as C's review" \
                                     || fail "hyphen raw variant not counted as C's review"
rm -rf "$T7"

# --- non-contract review-like file: warned, and --strict exits 5 ---
T8="$(mktemp -d "${TMPDIR:-/tmp}/agora_rs8.XXXXXX")"
mkdir -p "$T8/history/implement/plan-1/round-01"
cat > "$T8/history/implement/plan-1/round-01/review_b.md" <<'EOF'
VERDICT: APPROVED
BLOCKERS: 0
EOF
cat > "$T8/history/implement/plan-1/round-01/review-c.md" <<'EOF'
VERDICT: CHANGES REQUIRED
BLOCKERS: 2
EOF
out=$("$RS" --feature-dir "$T8" 2>&1)
echo "$out" | grep -q 'unrecognized review-like file' && ok "warns about non-contract review-c.md" \
                                                       || fail "no warning for review-c.md (non-contract name)"
"$RS" --feature-dir "$T8" --strict >/dev/null 2>&1
[ $? -eq 5 ] && ok "--strict exits 5 on unrecognized review-like files" \
             || fail "--strict must exit 5 on unrecognized review-like files"
rm -rf "$T8"

# --- coverage line + per-round gap note ---
T9="$(mktemp -d "${TMPDIR:-/tmp}/agora_rs9.XXXXXX")"
mkdir -p "$T9/history/implement/round-01" "$T9/history/implement/round-02"
for r in b c; do cat > "$T9/history/implement/round-01/review_$r.md" <<'EOF'
VERDICT: APPROVED
BLOCKERS: 0
EOF
done
cat > "$T9/history/implement/round-02/review_b.md" <<'EOF'
VERDICT: APPROVED
BLOCKERS: 0
EOF
out=$("$RS" --feature-dir "$T9" 2>&1)
echo "$out" | grep -qE 'coverage: 3 review files across 2 rounds' && ok "coverage line present" \
                                                                   || fail "coverage line missing/wrong"
echo "$out" | grep -qE 'round-02 has no review from C' && ok "gap note for missing C in round-02" \
                                                        || fail "gap note for missing C in round-02"
rm -rf "$T9"

# --- NEVER-APPROVES note (>=4 reviews, 0 approvals) ---
T10="$(mktemp -d "${TMPDIR:-/tmp}/agora_rs10.XXXXXX")"
for i in 1 2 3 4; do
  mkdir -p "$T10/history/verify/round-0$i"
  cat > "$T10/history/verify/round-0$i/review_a.md" <<'EOF'
VERDICT: CHANGES REQUIRED
BLOCKERS: 1
EOF
done
out=$("$RS" --feature-dir "$T10" 2>&1)
echo "$out" | grep -q 'NEVER-APPROVES' && ok "never-approves tail flagged" \
                                        || fail "never-approves tail not flagged"
"$RS" --feature-dir "$T10" --strict >/dev/null 2>&1
[ $? -eq 0 ] && ok "NEVER-APPROVES is informational (not a strict failure)" \
             || fail "NEVER-APPROVES must be informational (not a strict failure)"
rm -rf "$T10"

# --- THIN-APPROVAL note (approval < 30% of reviewer's median size) ---
T11="$(mktemp -d "${TMPDIR:-/tmp}/agora_rs11.XXXXXX")"
for i in 1 2 3; do mkdir -p "$T11/history/verify/round-0$i"; done
{ echo "## Verify Review"; for j in $(seq 1 40); do echo "- substantive finding line $j"; done
  echo "VERDICT: CHANGES REQUIRED"; echo "BLOCKERS: 1"; } > "$T11/history/verify/round-01/review_b.md"
{ echo "## Verify Review"; for j in $(seq 1 40); do echo "- substantive finding line $j"; done
  echo "VERDICT: CHANGES REQUIRED"; echo "BLOCKERS: 1"; } > "$T11/history/verify/round-02/review_b.md"
printf 'VERDICT: APPROVED\nBLOCKERS: 0\n' > "$T11/history/verify/round-03/review_b.md"
out=$("$RS" --feature-dir "$T11" 2>&1)
echo "$out" | grep -q 'THIN-APPROVAL' && ok "thin approval flagged" \
                                       || fail "thin approval not flagged"
rm -rf "$T11"

# --- all-non-contract round: the unrecognized-file warning must not be swallowed when every
#     review file in the round is non-contract, so `rounds` ends up empty (PROJ-57-shaped gap:
#     review-b.md/review-c.md, hyphen not underscore, never counted and never mentioned) ---
T12="$(mktemp -d "${TMPDIR:-/tmp}/agora_rs12.XXXXXX")"
mkdir -p "$T12/history/round-01"
cat > "$T12/history/round-01/review-b.md" <<'EOF'
VERDICT: APPROVED
BLOCKERS: 0
EOF
out12=$("$RS" --feature-dir "$T12" 2>&1); code12=$?
[ $code12 -eq 2 ] && ok "all-non-contract round: still exits 2 (no reviews found)" \
                   || fail "all-non-contract round: expected exit 2, got $code12"
echo "$out12" | grep -q 'review-b.md' && ok "all-non-contract round: unrecognized file named in the output" \
             || { fail "all-non-contract round: unrecognized file not mentioned"; echo "$out12" | sed 's/^/      /'; }
"$RS" --feature-dir "$T12" --strict >/dev/null 2>&1
[ $? -eq 5 ] && ok "all-non-contract round: --strict exits 5 (not 2)" \
             || fail "all-non-contract round: --strict should exit 5 when unrecognized files exist"
rm -rf "$T12"

# --- clean file + parseable raw variant, same reviewer+round: deterministic winner (exact
#     filename wins) and a WARNING naming both files, instead of a silent, os.walk-order-
#     dependent pick that can drop real blockers ---
T13="$(mktemp -d "${TMPDIR:-/tmp}/agora_rs13.XXXXXX")"
mkdir -p "$T13/history/round-01"
printf 'VERDICT: APPROVED\nBLOCKERS: 0\n' > "$T13/history/round-01/review_c.md"
printf '### Blockers\n- [P1] real finding\n\nVERDICT: CHANGES REQUIRED\nBLOCKERS: 3\n' > "$T13/history/round-01/review_c-raw.md"
out13=$("$RS" --feature-dir "$T13" 2>&1)
echo "$out13" | grep -qE '^C +1 +1 +0' && ok "exact review_c.md wins deterministically (0 blockers counted, not 3)" \
             || { fail "exact filename should win over the raw variant"; echo "$out13" | sed 's/^/      /'; }
echo "$out13" | grep -q 'review_c.md' && echo "$out13" | grep -q 'review_c-raw.md' \
  && ok "conflict warning names both files" \
  || { fail "conflict warning must name both files"; echo "$out13" | sed 's/^/      /'; }
rm -rf "$T13"

# --- reversed content: same pair of filenames, contents swapped -> still deterministic on the
#     filename (review_c.md), never on content or directory-listing order ---
T14="$(mktemp -d "${TMPDIR:-/tmp}/agora_rs14.XXXXXX")"
mkdir -p "$T14/history/round-01"
printf '### Blockers\n- [P1] real finding\n\nVERDICT: CHANGES REQUIRED\nBLOCKERS: 3\n' > "$T14/history/round-01/review_c.md"
printf 'VERDICT: APPROVED\nBLOCKERS: 0\n' > "$T14/history/round-01/review_c-raw.md"
out14=$("$RS" --feature-dir "$T14" 2>&1)
echo "$out14" | grep -qE '^C +1 +0 +3' && ok "exact review_c.md still wins with reversed content (3 blockers counted)" \
             || { fail "exact filename should win regardless of content"; echo "$out14" | sed 's/^/      /'; }
rm -rf "$T14"

exit $rc
