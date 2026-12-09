#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOL="$ROOT/bin/req-tool"

pass=0
fail=0
ok()  { pass=$((pass + 1)); echo "  ok: $1"; }
bad() { fail=$((fail + 1)); echo "FAIL: $1" >&2; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

R="$TMP/repo"
mkdir -p "$R/src"
cat > "$R/src/app.py" <<'PY'
def charge(cents: int) -> int:
    if cents <= 0:
        raise ValueError("bad")
    return cents
PY
echo "Add promo codes without breaking existing callers." > "$R/req.txt"
git -C "$R" init -q -b main
git -C "$R" config user.email "t@example.com"
git -C "$R" config user.name "Test"
git -C "$R" add .
git -C "$R" commit -q -m "init"

F="$R/docs/agora/promos"

echo "test-req-tool"

# 1. prep scaffolds inputs/outputs and copies raw source verbatim
"$TOOL" prep --feature-dir "$F" --repo "$R" --source "$R/req.txt" >/dev/null
[ -f "$F/inputs/source-1.md" ] && grep -q "promo codes" "$F/inputs/source-1.md" \
  && ok "prep scaffolds folder and copies raw source verbatim" || bad "prep failed"

# 2. valid requirement.md + questions.md passes cleanly and hands off REQ-N to design-tool
cat > "$F/outputs/requirement.md" <<'MD'
# Requirement Brief: Promo Codes

## Goal
Support invoice promo codes that reduce billed amounts while keeping refunds safe and existing callers intact.

## Current behavior
- `src/app.py:1-4`: `charge(cents)` validates `cents > 0` and returns the billed amount.

## Risks and edge cases
- **R-1 (Over-refund):** capping against pre-discount total would allow refunding more than paid (`src/app.py:1-4`).

## Scope
- **In (ADDED):** promo code discount applied before charging *(assumes Q-1 = a)*.
- **Out:** multi-code stacking.
- **Affected files:** `src/app.py`.

## Done when
1. **REQ-1:** Applying a 500-cent promo to a 5000-cent charge bills 4500 cents *(assumes Q-1 = a)* — check: `python3 -m unittest`.

## Constraints
- Existing callers of `charge(cents)` must continue working unchanged.

## Open decisions
- See `outputs/questions.md` (1 blocking decision: `Q-1`).
MD

cat > "$F/outputs/questions.md" <<'MD'
# Open Decisions

Reply `Accept all` to confirm all recommendations, or `Change Q-N` to adjust one.

### Q-1: What does a promo code do to the billed amount?
- **(a) Fixed or percentage discount (Recommended):** reduces the amount billed and the refund cap.
- **(b) Tracking tag only:** records the code with zero price change.
- **If wrong:** shipping a tag-only code fails the expected discount behavior.
MD

"$TOOL" check --feature-dir "$F" --repo "$R" | grep -q "0 errors, 0 warnings" \
  && ok "check passes clean requirement.md + questions.md with 0 warnings on untracked docs/agora" || bad "valid brief failed check or emitted warning"

# Verify design-tool prep extracts REQ-1 automatically!
"$ROOT/bin/design-tool" prep --feature-dir "$F" --repo "$R" | grep -q "REQ-1" \
  && ok "design-tool prep extracts REQ-1 directly from req-run output" || bad "design-tool prep missed REQ-1"

# 3. Rejects out-of-bounds line citation
sed 's|src/app.py:1-4|src/app.py:1-99|' "$F/outputs/requirement.md" > "$F/outputs/requirement.md.tmp"
mv "$F/outputs/requirement.md.tmp" "$F/outputs/requirement.md"
if "$TOOL" check --feature-dir "$F" --repo "$R" >/dev/null 2>&1; then
  bad "check should reject out-of-bounds citation src/app.py:1-99"
else
  ok "check rejects out-of-bounds line citation"
fi
sed 's|src/app.py:1-99|src/app.py:1-4|' "$F/outputs/requirement.md" > "$F/outputs/requirement.md.tmp"
mv "$F/outputs/requirement.md.tmp" "$F/outputs/requirement.md"

# 4. Rejects leaked CF-N / Origin: jargon in questions.md
echo "- Details: see CF-2 and Origin: user" >> "$F/outputs/questions.md"
if "$TOOL" check --feature-dir "$F" --repo "$R" >/dev/null 2>&1; then
  bad "check should reject internal CF-N jargon in questions.md"
else
  ok "check rejects internal CF-N / Origin jargon in questions.md"
fi
sed '/CF-2/d' "$F/outputs/questions.md" > "$F/outputs/questions.md.tmp"
mv "$F/outputs/questions.md.tmp" "$F/outputs/questions.md"

# 5. Rejects single-line pipe-crammed Options in questions.md
echo "Options: a | b | c" >> "$F/outputs/questions.md"
if "$TOOL" check --feature-dir "$F" --repo "$R" >/dev/null 2>&1; then
  bad "check should reject pipe-crammed Options line"
else
  ok "check rejects single-line pipe-crammed Options"
fi
sed '/Options:/d' "$F/outputs/questions.md" > "$F/outputs/questions.md.tmp"
mv "$F/outputs/questions.md.tmp" "$F/outputs/questions.md"

# 6. Rejects dangling `assumes Q-9` reference
sed 's|assumes Q-1 = a|assumes Q-9 = a|' "$F/outputs/requirement.md" > "$F/outputs/requirement.md.tmp"
mv "$F/outputs/requirement.md.tmp" "$F/outputs/requirement.md"
if "$TOOL" check --feature-dir "$F" --repo "$R" >/dev/null 2>&1; then
  bad "check should reject dangling assumes Q-9"
else
  ok "check rejects dangling assumes Q-9 reference"
fi

# 7. Rejects inverted `assumes Q-1 = b` that contradicts Q-1's recommended option (a)
sed 's|assumes Q-9 = a|assumes Q-1 = b|' "$F/outputs/requirement.md" > "$F/outputs/requirement.md.tmp"
mv "$F/outputs/requirement.md.tmp" "$F/outputs/requirement.md"
if "$TOOL" check --feature-dir "$F" --repo "$R" >/dev/null 2>&1; then
  bad "check should reject assumes Q-1 = b contradicting recommended (a)"
else
  ok "check rejects assumes Q-1 = b contradicting recommended option (a)"
fi

echo "PASS: $pass  FAIL: $fail"
[ "$fail" -eq 0 ]
