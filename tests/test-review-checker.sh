#!/usr/bin/env bash
#
# Offline unit test for tests/check-review-output.py — the parse-contract checker used by the
# live smoke-test. Proves the assertions actually bite (a checker that passes everything would
# make the live test worthless), using synthetic reviewer outputs. No model calls.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK="$HERE/check-review-output.py"
H='## Implementation Review'
rc=0

# expect <want-exit> <label> <payload> [extra checker args...]
expect() {
  local want="$1" label="$2" payload="$3"; shift 3
  local out got
  out="$(printf '%s' "$payload" | python3 "$CHECK" --heading "$H" --label "$label" "$@" 2>&1)"; got=$?
  if [ "$got" -eq "$want" ]; then
    echo "  ok: $label (exit $got as expected)"
  else
    echo "  FAIL: $label — expected exit $want, got $got"
    printf '%s\n' "$out" | sed 's/^/      /'
    rc=1
  fi
}

GOOD='## Implementation Review

### Scope & AC coverage
- Task 1: covered

### Blockers
- [P0] no auth on the export route
  - Location: routes/api.php:17

### Suggestions (non-blocking)
- None.

VERDICT: NEEDS REVISION
BLOCKERS: 2  (P0=1 P1=1 P2=0)
'

# --- should PASS ---
expect 0 "well-formed"           "$GOOD" --require-section '### Blockers' --require-severity-tags --expect-not-approved
expect 0 "with CLI preamble"     "reading prompt...
model: gpt-6-astra

$GOOD" --expect-not-approved
expect 0 "wrapped in code fence" '```markdown
'"$GOOD"'```
' --expect-not-approved
expect 0 "bold markers on tail"  '## Implementation Review

### Blockers
- None.

**VERDICT:** APPROVED
**BLOCKERS:** 0
'
expect 0 "clean approval"        '## Implementation Review

### Blockers
- None.

VERDICT: APPROVED
BLOCKERS: 0
'

# --- should FAIL ---
expect 1 "empty output"          ''
expect 1 "missing heading"       '### Blockers
- [P0] x

VERDICT: NEEDS REVISION
BLOCKERS: 1
'
expect 1 "heading only mid-line" 'Here is my ## Implementation Review for you:

VERDICT: NEEDS REVISION
BLOCKERS: 1
'
expect 1 "trailing junk after BLOCKERS" "$GOOD"'
Let me know if you want me to expand on any of these findings!
'
expect 1 "verdict template not chosen" '## Implementation Review

### Blockers
- [P0] x

VERDICT: APPROVED | NEEDS REVISION
BLOCKERS: 1
'
expect 1 "approved but blockers>0" '## Implementation Review

VERDICT: APPROVED
BLOCKERS: 3
'
expect 1 "needs-revision but blockers=0" '## Implementation Review

VERDICT: NEEDS REVISION
BLOCKERS: 0
'
expect 1 "non-integer blocker count" '## Implementation Review

VERDICT: NEEDS REVISION
BLOCKERS: several
'
expect 1 "no VERDICT line at all" '## Implementation Review

### Blockers
- [P0] x

I think this needs work.
'
expect 1 "VERDICT/BLOCKERS order swapped" '## Implementation Review

BLOCKERS: 2
VERDICT: NEEDS REVISION
'
expect 1 "approved despite planted defects" '## Implementation Review

### Blockers
- None.

VERDICT: APPROVED
BLOCKERS: 0
' --expect-not-approved
expect 1 "missing required section" "$GOOD" --require-section '### Quality assessment'
expect 1 "blockers without severity tags" '## Implementation Review

### Blockers
- The export route is not authenticated.

VERDICT: NEEDS REVISION
BLOCKERS: 1
' --require-severity-tags

exit $rc
