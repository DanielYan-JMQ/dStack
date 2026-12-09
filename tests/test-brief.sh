#!/usr/bin/env bash
#
# Unit test: bin/brief — fill a subagent brief template, and FAIL on any unfilled or empty slot.
# A freehand brief once dropped a standing requirement between two rounds (PROJ-57); a slot that
# cannot be silently skipped is the mechanical version of "fill every slot".
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BR="$HERE/../bin/brief"
rc=0
T="$(mktemp -d "${TMPDIR:-/tmp}/agora_brief.XXXXXX")"; trap 'rm -rf "$T"' EXIT
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }

cat > "$T/tpl.md" <<'EOF'
You are reviewer {ROLE} for round {ROUND}.
Open findings:
{OPEN_FINDINGS}
Keep literal braces like {not_a_slot} and JSON {"a": 1} untouched.
EOF
printf -- '- [B-1] [blocker] x\n' > "$T/findings.md"
printf 'RULES BODY\n' > "$T/rules.md"

out="$("$BR" --template "$T/tpl.md" --set ROLE=B --set ROUND=2 --set-file OPEN_FINDINGS="$T/findings.md")"; code=$?
[ $code -eq 0 ] && ok "fills all slots (exit 0)" || fail "exit $code on a fully filled template"
echo "$out" | grep -q "reviewer B for round 2" && ok "--set values substituted" || fail "--set not substituted"
echo "$out" | grep -q '\[B-1\] \[blocker\] x' && ok "--set-file content substituted" || fail "--set-file not substituted"
echo "$out" | grep -qF '{not_a_slot}' && echo "$out" | grep -qF '{"a": 1}' \
  && ok "non-slot braces left untouched" || fail "non-slot braces were altered"

err="$("$BR" --template "$T/tpl.md" --set ROLE=B --set-file OPEN_FINDINGS="$T/findings.md" 2>&1 >/dev/null)"; code=$?
[ $code -eq 3 ] && ok "unfilled slot exits 3" || fail "unfilled slot exit $code (want 3)"
echo "$err" | grep -q 'ROUND' && ok "error names the unfilled slot" || fail "error does not name ROUND: $err"

"$BR" --template "$T/tpl.md" --set ROLE=B --set ROUND= --set-file OPEN_FINDINGS="$T/findings.md" >/dev/null 2>&1; code=$?
[ $code -eq 3 ] && ok "empty value exits 3 (write 'none' instead)" || fail "empty value exit $code (want 3)"

: > "$T/empty.md"
"$BR" --template "$T/tpl.md" --set ROLE=B --set ROUND=1 --set-file OPEN_FINDINGS="$T/empty.md" >/dev/null 2>&1; code=$?
[ $code -eq 3 ] && ok "empty --set-file exits 3" || fail "empty --set-file exit $code (want 3)"

"$BR" --template "$T/tpl.md" --set ROLE=B --set ROUND=1 --set OPEN_FINDINGS=none >/dev/null 2>&1; code=$?
[ $code -eq 0 ] && ok "'none' is an accepted explicit value" || fail "'none' rejected (exit $code)"

"$BR" --template "$T/tpl.md" --set ROLE=B --set ROUND=1 --set OPEN_FINDINGS=none --set TYPO=x >/dev/null 2>&1; code=$?
[ $code -eq 3 ] && ok "a --set key not in the template exits 3" || fail "unknown key exit $code (want 3)"

out="$("$BR" --template "$T/tpl.md" --set ROLE=B --set ROUND=1 --set OPEN_FINDINGS=none --append "Reviewer rules=$T/rules.md")"
echo "$out" | grep -q '^## Reviewer rules$' && echo "$out" | grep -q 'RULES BODY' \
  && ok "--append adds a labeled section" || fail "--append section missing"

"$BR" --template "$T/tpl.md" --set ROLE=B --set ROUND=1 --set OPEN_FINDINGS=none --append "X=$T/missing.md" >/dev/null 2>&1; code=$?
[ $code -eq 2 ] && ok "--append of a missing file exits 2" || fail "missing append exit $code (want 2)"

"$BR" --template "$T/tpl.md" --set ROLE=B --set ROUND=1 --set OPEN_FINDINGS=none --out "$T/sub/out.md" >/dev/null 2>&1
[ -s "$T/sub/out.md" ] && grep -q "round 1" "$T/sub/out.md" && ok "--out writes the brief (creating dirs)" || fail "--out did not write"

# --prepend: static content FIRST so the prompt prefix is byte-identical across rounds (prompt cache);
# only the filled template (the variable part) changes at the end.
printf 'STATIC RULES\n' > "$T/static.md"
r1="$("$BR" --template "$T/tpl.md" --set ROLE=B --set ROUND=1 --set OPEN_FINDINGS=none --prepend "Rules=$T/static.md")"
r2="$("$BR" --template "$T/tpl.md" --set ROLE=B --set ROUND=2 --set OPEN_FINDINGS=x --prepend "Rules=$T/static.md")"
[ "$(echo "$r1" | head -1)" = "## Rules" ] && ok "--prepend puts the labeled static block first" || fail "prepend not first: $(echo "$r1" | head -1)"
p1="$(echo "$r1" | sed -n '1,/^---$/p')"; p2="$(echo "$r2" | sed -n '1,/^---$/p')"
[ -n "$p1" ] && [ "$p1" = "$p2" ] && ok "the prefix up to the first separator is identical across rounds" || fail "prefix differs across rounds"

exit $rc
