#!/usr/bin/env bash
#
# Unit test: bin/qledger — the question ledger (outputs/questions.md) of prd-refine.
# Questions outlive a session (some wait for the PM), so their status must be machine-readable:
# open | answered | ask-pm | assumed, and blocking | non-blocking.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
QL="$HERE/../bin/qledger"
rc=0
T="$(mktemp -d "${TMPDIR:-/tmp}/agora_q.XXXXXX")"; trap 'rm -rf "$T"' EXIT
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }
Q="$T/questions.md"
cat > "$Q" <<'EOF'
# Questions — bulk-invite

### Q-1 · answered · blocking · Flow
**Question:** Preview before send?
**Recommended:** Yes — avoids bad sends.
**Answer:** Yes.
**Answered by:** user (round 1)
**Affects:** PRD-1

### Q-2 · open · blocking · Data
**Question:** Which CSV columns?
**Why it matters:** decides validation in PRD-1.
**Recommended:** `name,email` — matches the existing candidate import (backend:app/Imports/CandidateImport.php:14).
**Options:** name,email (recommended) | name,email,phone
**Answer:** —
**Answered by:** —
**Affects:** PRD-1

### Q-3 · open · non-blocking · Copy
**Question:** Exact text of the success message?
**Recommended:** "N invites sent"
**Answer:** —
**Answered by:** —
**Affects:** PRD-2

### Q-4 · open · blocking · Rules
**Question:** Is a duplicate the same email, or same email + job?
**Recommended:** email + job.
**Answer:** —
**Answered by:** —
**Affects:** PRD-2
EOF

out="$("$QL" --file "$Q" list --status open --blocking)"
[ "$(echo "$out" | awk '{print $1}' | tr '\n' ' ')" = "Q-2 Q-4 " ] && ok "list open blocking = Q-2 Q-4" || fail "open blocking: $out"
[ "$("$QL" --file "$Q" next-id)" = "Q-5" ] && ok "next-id = Q-5" || fail "next-id wrong"

"$QL" --file "$Q" answer Q-2 --answer "name,email" --by "user (round 2)" >/dev/null || fail "answer failed"
grep -q '^### Q-2 · answered · blocking · Data$' "$Q" && ok "answer flips the status in the heading" || fail "Q-2 heading not updated: $(grep '^### Q-2' "$Q")"
grep -A6 '^### Q-2' "$Q" | grep -q '^\*\*Answer:\*\* name,email$' && ok "answer text recorded" || fail "answer text missing"
grep -A7 '^### Q-2' "$Q" | grep -q '^\*\*Answered by:\*\* user (round 2)$' && ok "answered-by recorded" || fail "answered-by missing"
grep -q 'CandidateImport.php:14' "$Q" && ok "other fields untouched" || fail "recommendation text lost"

"$QL" --file "$Q" ask-pm Q-4 >/dev/null || fail "ask-pm failed"
grep -q '^### Q-4 · ask-pm · blocking · Rules$' "$Q" && ok "ask-pm status set" || fail "ask-pm not set"
out="$("$QL" --file "$Q" gate)"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'Q-4' && ok "gate fails while a blocking question is ask-pm (exit 3)" || fail "gate exit $code: $out"

"$QL" --file "$Q" render-pm --out "$T/pm.md" >/dev/null
grep -q 'Is a duplicate the same email' "$T/pm.md" && grep -q 'Recommended' "$T/pm.md" && ! grep -q 'Which CSV columns' "$T/pm.md" \
  && ok "render-pm lists only ask-pm questions, with the recommendation" || fail "render-pm content wrong"

"$QL" --file "$Q" assume Q-4 --answer "email + job (assumed; PM to confirm)" >/dev/null
grep -q '^### Q-4 · assumed · blocking · Rules$' "$Q" && ok "assume sets status assumed" || fail "assume failed"
out="$("$QL" --file "$Q" gate)"; code=$?
[ $code -eq 0 ] && ok "gate passes: no open/ask-pm blocking questions left (assumed counts as settled)" || fail "gate exit $code: $out"
echo "$out" | grep -q 'assumed: Q-4' && ok "gate reports assumptions (they must reach the PRD Assumptions section)" || fail "assumption not reported"

# add: a reviewer's [question] finding becomes a ledger question (with its origin)
id="$("$QL" --file "$Q" add --topic Scope --question "May a recruiter invite to a closed job?" \
      --recommended "No — closed jobs reject applications (backend:app/Models/Job.php:88)" \
      --options "No (recommended) | Yes" --affects PRD-3 --blocking --origin C-2)"
[ "$id" = "Q-5" ] && ok "add prints the new id Q-5" || fail "add id: $id"
grep -q '^### Q-5 · open · blocking · Scope$' "$Q" && grep -q '^\*\*Origin:\*\* C-2$' "$Q" && ok "added block has the heading and its origin finding" || fail "added block wrong"
"$QL" --file "$Q" add --topic X --question "" --recommended r --affects PRD-1 >/dev/null 2>&1; code=$?
[ $code -eq 2 ] && ok "add refuses an empty question" || fail "empty add exit $code"

"$QL" --file "$Q" answer Q-9 --answer x --by u >/dev/null 2>&1; code=$?
[ $code -eq 2 ] && ok "answering an unknown question exits 2" || fail "unknown Q exit $code"
"$QL" --file "$Q" answer Q-3 --answer "" --by u >/dev/null 2>&1; code=$?
[ $code -eq 2 ] && ok "an empty answer is refused" || fail "empty answer exit $code"

# --- requirement module: kind, group, probe, sort, assume --by, gate prints assumptions in full ---
id="$("$QL" --file "$Q" add --topic Data --question "Is there an expiry column on invites?" \
      --recommended "" --affects brief:6 --kind code --group code)"
[ "$id" = "Q-6" ] && ok "a code question may have no recommendation" || fail "code add: $id"
grep -A12 '^### Q-6' "$Q" | grep -q '^\*\*Kind:\*\* code$' && ok "kind recorded" || fail "kind missing"
"$QL" --file "$Q" add --topic X --question "Pick one?" --recommended "" --affects brief:7 >/dev/null 2>&1; code=$?
[ $code -eq 2 ] && ok "a user question still needs a recommendation" || fail "user add without recommendation exit $code"
"$QL" --file "$Q" add --topic X --question "Q?" --recommended r --affects brief:7 --probe "ls" >/dev/null 2>&1; code=$?
[ $code -eq 2 ] && ok "--probe is refused for a non-run question" || fail "probe on user question exit $code"
id="$("$QL" --file "$Q" add --topic Timezone --question "Which time zone for the expiry date?" \
      --recommended "the company time zone, as everywhere else" --affects brief:8)"
"$QL" --file "$Q" sort "$id" --kind run --group run --probe "php artisan tinker --execute='echo config(\"app.timezone\");'" --blocking >/dev/null \
  && grep -q "^### $id · open · blocking · Timezone$" "$Q" && grep -A12 "^### $id" "$Q" | grep -q '^\*\*Probe:\*\* ' \
  && ok "sort sets kind, group, probe and weight; status stays open" || fail "sort failed: $(grep -A12 "^### $id" "$Q")"
out="$("$QL" --file "$Q" list --kind run)"; echo "$out" | grep -q "^$id " && ! echo "$out" | grep -q '^Q-6 ' \
  && ok "list --kind filters" || fail "list --kind: $out"
out="$("$QL" --file "$Q" list --group code)"; echo "$out" | grep -q '^Q-6 ' && ok "list --group filters" || fail "list --group: $out"
"$QL" --file "$Q" sort Q-1 --group agent >/dev/null 2>&1; code=$?
[ $code -eq 2 ] && ok "sort refuses an answered question" || fail "sort answered exit $code"
"$QL" --file "$Q" sort "$id" --kind user --group agent >/dev/null
"$QL" --file "$Q" assume "$id" --answer "company time zone" --by "agent (lead)" >/dev/null
grep -A12 "^### $id" "$Q" | grep -q '^\*\*Answered by:\*\* agent (lead)$' && ok "assume --by recorded" || fail "assume --by missing"
"$QL" --file "$Q" answer Q-6 --answer "no expiry column" --by "CF-3" >/dev/null
"$QL" --file "$Q" answer Q-3 --answer x --by u >/dev/null; "$QL" --file "$Q" answer Q-5 --answer No --by "user (qa-02)" >/dev/null
out="$("$QL" --file "$Q" gate)"; code=$?
[ $code -eq 0 ] && echo "$out" | grep -q '^ASSUMED by agent:$' && echo "$out" | grep -q "  $id: Which time zone for the expiry date? → company time zone (by agent (lead); affects brief:8)" \
  && echo "$out" | grep -q '^ASSUMED by you:$' \
  && ok "gate prints each assumption in full, grouped by who decided" || fail "gate output: $out"
grep -q 'before we finalize the document' "$T/pm.md" && ! grep -q 'PRD' "$T/pm.md" \
  && ok "render-pm greets without naming the PRD" || fail "render-pm greeting: $(head -1 "$T/pm.md")"

# --- review round 1 (fable): sort and retarget edge cases, by-groups, the assume default ---
"$QL" --file "$Q" sort Q-99 --group agent >/dev/null 2>&1; [ $? -eq 2 ] && ok "sort on an unknown id exits 2" || fail "sort unknown id"
id2="$("$QL" --file "$Q" add --topic Probe --question "How many invites exist today?" --affects brief:6 --kind run --group run --probe "echo count")"
"$QL" --file "$Q" sort "$id2" >/dev/null 2>&1; [ $? -eq 2 ] && ok "sort with nothing to set exits 2" || fail "empty sort accepted"
"$QL" --file "$Q" sort "$id2" --group code >/dev/null 2>&1; [ $? -eq 2 ] && ok "group code with kind run is refused" || fail "bad pair accepted"
"$QL" --file "$Q" sort "$id2" --kind user --group user >/dev/null 2>&1; [ $? -eq 2 ] && ok "a user question with no recommendation is refused" || fail "user without recommendation accepted"
"$QL" --file "$Q" sort "$id2" --kind user --group user --recommended "about 40 000 (CF-9)" --non-blocking >/dev/null \
  && ! grep -A14 "^### $id2" "$Q" | grep -q '^\*\*Probe:\*\*' && ! grep -A14 "^### $id2" "$Q" | grep -q '^\*\*Kind:\*\*' \
  && grep -q "^### $id2 · open · non-blocking · Probe$" "$Q" \
  && ok "leaving kind run drops the probe and the Kind line; --non-blocking sets the weight" || fail "kind change: $(grep -A14 "^### $id2" "$Q")"
"$QL" --file "$Q" sort "$id2" --probe "ls" >/dev/null 2>&1; [ $? -eq 2 ] && ok "sort --probe is refused on a non-run question" || fail "probe on user"
"$QL" --file "$Q" sort "$id2" --blocking --non-blocking >/dev/null 2>&1; [ $? -eq 2 ] && ok "--blocking with --non-blocking is refused" || fail "both weights accepted"
"$QL" --file "$Q" sort "$id2" --affects "brief:7" >/dev/null && grep -A14 "^### $id2" "$Q" | grep -q '^\*\*Affects:\*\* brief:7$' \
  && ok "sort --affects" || fail "sort --affects"
out="$("$QL" --file "$Q" list --kind user)"; echo "$out" | grep -q '^Q-1 ' && ok "list --kind user includes old blocks with no Kind line" || fail "list --kind user: $out"
"$QL" --file "$Q" retarget Q-4 --affects PRD-2,PRD-5 >/dev/null && grep -A8 '^### Q-4' "$Q" | grep -q '^\*\*Affects:\*\* PRD-2,PRD-5$' \
  && ok "retarget changes Affects on an assumed question" || fail "retarget"
"$QL" --file "$Q" assume "$id2" --answer "about 40 000" >/dev/null
grep -A14 "^### $id2" "$Q" | grep -q '^\*\*Answered by:\*\* you — PM not yet confirmed$' && ok "assume with no --by names no PM decision" || fail "assume default"
for who in "you" "PM (2026-12-05)" "source" "CF-4" "someone"; do
  q="$("$QL" --file "$Q" add --topic G --question "Group $who?" --recommended r --affects brief:5)"
  "$QL" --file "$Q" assume "$q" --answer x --by "$who" >/dev/null
done
out="$("$QL" --file "$Q" gate)"; miss=""
for g in you PM source "code fact" other; do echo "$out" | grep -q "^ASSUMED by $g:$" || miss="$miss $g"; done
[ -z "$miss" ] && ok "gate groups assumptions by you, PM, source, code fact, other" || fail "groups missing:$miss in: $out"
cp "$Q" "$T/bad.md"; printf '\n### Q-50 · open · non-blocking · Odd\n**Question:** Odd?\n**Recommended:** r\n**Kind:** Code-read\n**Answer:** —\n**Answered by:** —\n**Affects:** brief:1\n' >> "$T/bad.md"
out="$("$QL" --file "$T/bad.md" gate)"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q "MALFORMED: Q-50 — unknown Kind 'Code-read'" && ok "an unknown Kind value fails the gate" || fail "bad kind: exit $code: $out"

"$QL" --file "$Q" sort "$id" --options "A (recommended) | B" >/dev/null 2>&1; [ $? -eq 2 ] && ok "sort refuses a question that is no longer open" || fail "sort on assumed"
id3="$("$QL" --file "$Q" add --topic Opt --question "Which reminder?" --recommended "email (CF-1)" --affects brief:7)"
out="$("$QL" --file "$Q" list --unsorted)"; echo "$out" | grep -q "^$id3 " && ok "list --unsorted shows a question with no Group" || fail "unsorted: $out"
"$QL" --file "$Q" sort "$id3" --group user --options "email (recommended) — no new channel | SMS — needs a provider" >/dev/null \
  && grep -A12 "^### $id3" "$Q" | grep -q '^\*\*Options:\*\* email (recommended)' && ! "$QL" --file "$Q" list --unsorted | grep -q "^$id3 " \
  && ok "sort --options writes the Options line; the question is no longer unsorted" || fail "sort --options"

printf '\n### Q-60 open Broken heading\n**Question:** Broken?\n**Recommended:** r\n**Answer:** —\n**Answered by:** —\n**Affects:** brief:1\n' >> "$T/bad.md"
before="$(cat "$T/bad.md")"
"$QL" --file "$T/bad.md" answer Q-60 --answer x --by you >/dev/null 2>&1; c1=$?
"$QL" --file "$T/bad.md" ask-pm Q-60 >/dev/null 2>&1; c2=$?
[ $c1 -eq 2 ] && [ $c2 -eq 2 ] && [ "$before" = "$(cat "$T/bad.md")" ] && ok "answer and ask-pm refuse a malformed heading and change nothing" || fail "malformed answer: $c1 $c2"

exit $rc
