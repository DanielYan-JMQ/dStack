#!/usr/bin/env bash
#
# Unit test: bin/amend — recording amendments to already-approved artifacts.
# The rules that matter: a scope change needs product sign-off, a correction needs evidence,
# and the approved body is never rewritten (only marked + appended to).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AMEND="$HERE/../bin/amend"
rc=0
T="$(mktemp -d "${TMPDIR:-/tmp}/agora_amend.XXXXXX")"; trap 'rm -rf "$T"' EXIT
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }

fresh() { printf '# Requirements\n\n### Story 1.1\n- AC1: the intended URL wins.\n- AC2: other.\n' > "$T/a.md"; }

fresh
"$AMEND" --artifact "$T/a.md" --title t --class scope-change --raised-by r --change c >/dev/null 2>&1
[ $? -eq 3 ] && ok "scope-change without --approved-by is refused (exit 3)" \
             || fail "scope-change must exit 3 without sign-off"

"$AMEND" --artifact "$T/a.md" --title t --class correction --raised-by r --change c >/dev/null 2>&1
[ $? -eq 2 ] && ok "correction without --evidence is refused (exit 2)" \
             || fail "correction must exit 2 without evidence"

grep -q "Amendments" "$T/a.md" && fail "a refused amendment must not modify the artifact" \
                               || ok "refused amendments leave the artifact untouched"

"$AMEND" --artifact "$T/a.md" --title "AC1 premise false" --class correction --raised-by "tech-design r3" \
  --supersedes "- AC1: the intended URL wins." --change "it is never read" \
  --evidence "app/X.php:10" --impact "design; plan-4" --date 2026-01-01 >/dev/null 2>&1 \
  && ok "valid correction recorded" || fail "valid correction should succeed"

grep -q "^- AC1: the intended URL wins.$" "$T/a.md" \
  && ok "original approved text is preserved verbatim" || fail "original text was rewritten"
grep -q "Superseded by Amendment A1" "$T/a.md" \
  && ok "superseded text is marked in place" || fail "no in-place supersede marker"
grep -q "^- \*\*Status:\*\* applied$" "$T/a.md" \
  && ok "correction is recorded as applied" || fail "wrong status for a correction"

"$AMEND" --artifact "$T/a.md" --title "New story" --class scope-change --raised-by "implement plan-0" \
  --change "add Story 4.1" --approved-by "daniel" --date 2026-01-02 >/dev/null 2>&1 \
  && ok "scope-change with --approved-by is accepted" || fail "signed-off scope-change should succeed"
grep -q "approved by daniel" "$T/a.md" \
  && ok "sign-off is recorded in the artifact" || fail "sign-off not recorded"

# Numbering must continue, not restart, and both entries must survive.
[ "$(grep -c '^### A[0-9]' "$T/a.md")" -eq 2 ] && ok "both amendments present" || fail "lost an amendment"
grep -q "^### A2 " "$T/a.md" && ok "amendment numbering increments" || fail "numbering did not increment"
[ "$(grep -c "^## Amendments$" "$T/a.md")" -eq 1 ] \
  && ok "a single Amendments section is reused" || fail "duplicate Amendments sections"

"$AMEND" --artifact "$T/a.md" --list 2>/dev/null | grep -q "A2" \
  && ok "--list shows recorded amendments" || fail "--list did not show amendments"

# A --supersedes that does not match must still record, but must warn rather than fail silently.
out="$("$AMEND" --artifact "$T/a.md" --title "x" --class correction --raised-by r \
        --supersedes "text that is not present" --change c --evidence "f:1" 2>&1)"
echo "$out" | grep -q "warn:" && ok "unmatched --supersedes warns instead of failing silently" \
                              || fail "unmatched --supersedes should warn"

"$AMEND" --artifact "$T/missing.md" --list >/dev/null 2>&1
[ $? -eq 2 ] && ok "missing artifact exits 2" || fail "missing artifact should exit 2"

exit $rc
