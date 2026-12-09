#!/usr/bin/env bash
#
# Structural test for the prd-* suite (offline). The suite's value is the file bus between the
# orchestrator and its workers, so this checks that the pieces that make it up are consistent:
#   * every prd skill that dispatches workers ships the SAME briefs/dispatch.md;
#   * every brief template renders with `brief` when all its slots are filled (no stray syntax),
#     and the SKILL names the slots it will fill — a slot the SKILL never mentions is a slot the
#     orchestrator will forget;
#   * no `<<SHARED:…>>` placeholder was left unexpanded;
#   * every bin tool a SKILL tells the orchestrator to run exists;
#   * every reviewer prompt carries the ledger grammar (finding ids, Prior findings, one defect
#     per finding) and every author/implementer prompt the answer grammar.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
BR="$ROOT/bin/brief"
rc=0
T="$(mktemp -d "${TMPDIR:-/tmp}/agora_prdsuite.XXXXXX")"; trap 'rm -rf "$T"' EXIT
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }

DISPATCHERS="prd-refine prd-stories prd-edd prd-plan prd-implement prd-verify"

# 1. identical dispatch briefs
ref="$ROOT/skills/prd-refine/briefs/dispatch.md"
for s in $DISPATCHERS; do
  f="$ROOT/skills/$s/briefs/dispatch.md"
  if [ ! -s "$f" ]; then fail "$s: missing briefs/dispatch.md"; continue; fi
  cmp -s "$ref" "$f" && ok "$s: briefs/dispatch.md identical to the shared copy" || fail "$s: briefs/dispatch.md DIVERGED from prd-refine's"
done
grep -q 'RECEIPT {ROLE} round {ROUND}' "$ref" && ok "dispatch brief ends in the receipt format" || fail "dispatch brief lost the receipt"
grep -q '<<<FILE' "$ref" && ok "dispatch brief carries the refused-write fallback" || fail "dispatch brief lost the refused-write fallback"

# 2. every brief template renders when all slots are filled; slots are named in the SKILL
for f in "$ROOT"/skills/prd-*/briefs/*.md; do
  s="$(basename "$(dirname "$(dirname "$f")")")"
  args=()
  for slot in $(grep -oE '\{[A-Z][A-Z0-9_]*\}' "$f" | sort -u | tr -d '{}'); do args+=(--set "$slot=x"); done
  "$BR" --template "$f" "${args[@]}" > /dev/null 2>"$T/err" \
    && ok "$s/briefs/$(basename "$f"): renders with every slot filled (${#args[@]} slots)" \
    || fail "$s/briefs/$(basename "$f"): does not render: $(cat "$T/err")"
done
for s in $DISPATCHERS; do
  for b in "$ROOT/skills/$s"/briefs/*.md; do
    name="briefs/$(basename "$b")"
    grep -qF "$name" "$ROOT/skills/$s/SKILL.md" && ok "$s: SKILL references $name" || fail "$s: SKILL never references $name (the template would be dead)"
  done
done

# 2b. every slot of every template is named in its SKILL (skills review I1: a slot the SKILL never
#     explains is filled differently by every orchestrator — the freehand drift D16 exists to stop)
for s in $DISPATCHERS; do
  missing=""
  for b in "$ROOT/skills/$s"/briefs/*.md; do
    for slot in $(grep -oE '\{[A-Z][A-Z0-9_]*\}' "$b" | sort -u | tr -d '{}'); do
      if [ "$(basename "$b")" = dispatch.md ]; then
        grep -qE "\b$slot\b" "$ROOT/skills/$s/SKILL.md" || missing="$missing dispatch:$slot"
      else
        grep -qF "{$slot}" "$ROOT/skills/$s/SKILL.md" || missing="$missing $(basename "$b" .md):$slot"
      fi
    done
  done
  [ -z "$missing" ] && ok "$s: every brief slot is explained in the SKILL" || fail "$s: slots the SKILL never explains:$missing"
done

# 3. no unexpanded shared placeholders
if grep -l '<<SHARED:' "$ROOT"/skills/prd-*/SKILL.md >/dev/null 2>&1; then
  fail "unexpanded <<SHARED:…>> placeholder in: $(grep -l '<<SHARED:' "$ROOT"/skills/prd-*/SKILL.md | xargs -n1 dirname | xargs -n1 basename | tr '\n' ' ')"
else ok "no unexpanded <<SHARED:…>> placeholder"; fi

# 4. every tool named in a prd SKILL exists in bin/
for tool in brief ledger qledger prd-trace prd-state publish-sync contract-check plan-graph plan-diff resolve-config build-context amend reviewer-stats context-audit run-model.sh; do
  users="$(grep -l -- "$tool" "$ROOT"/skills/prd-*/SKILL.md 2>/dev/null | wc -l | tr -d ' ')"
  [ "$users" -eq 0 ] && continue
  [ -x "$ROOT/bin/$tool" ] && ok "tool '$tool' (used by $users prd skills) exists" || fail "tool '$tool' is named by $users prd skills but bin/$tool does not exist"
done

# 5. grammar anchors in the prompts
for f in "$ROOT"/skills/prd-refine/prompts/review_*.md "$ROOT"/skills/prd-stories/prompts/review.md \
         "$ROOT"/skills/prd-edd/prompts/review_*.md "$ROOT"/skills/prd-plan/prompts/review.md \
         "$ROOT"/skills/prd-implement/prompts/review_*.md; do
  rel="${f#$ROOT/skills/}"; n=0
  grep -qE '\[[BC]-[0-9]+\] \[(blocker|P[012])\]' "$f" || { fail "$rel: no finding-grammar example ([B-1] [blocker])"; n=1; }
  grep -q '### Prior findings' "$f"                   || { fail "$rel: no '### Prior findings' section"; n=1; }
  grep -q 'UNRESOLVED-EVIDENCE' "$f"                  || { fail "$rel: no evidence-typed verdicts"; n=1; }
  grep -qi 'one defect per finding' "$f"              || { fail "$rel: no one-defect-per-finding rule"; n=1; }
  grep -q 'Next new id' "$f"                          || { fail "$rel: does not continue ids from the packet"; n=1; }
  [ $n -eq 0 ] && ok "$rel: ledger grammar anchors present"
done
for f in "$ROOT"/skills/prd-refine/prompts/author.md "$ROOT"/skills/prd-stories/prompts/author.md \
         "$ROOT"/skills/prd-edd/prompts/author.md "$ROOT"/skills/prd-plan/prompts/author.md \
         "$ROOT"/skills/prd-implement/prompts/implementer.md; do
  rel="${f#$ROOT/skills/}"
  grep -q 'FIXED' "$f" && grep -q 'DISPUTED' "$f" && grep -q 'NEEDS-USER' "$f" && grep -q 'changes.md' "$f" \
    && ok "$rel: answer grammar (FIXED / DISPUTED / NEEDS-USER in changes.md)" || fail "$rel: missing the answer grammar"
done
grep -qiE 'never delete, skip, or weaken an existing test' "$ROOT/skills/prd-implement/prompts/implementer.md" \
  && ok "implementer may not weaken tests" || fail "implementer lost the never-weaken-tests rule"
grep -qiE 'deleted, skipped or weakened existing test' "$ROOT/skills/prd-implement/prompts/review_b.md" \
  && ok "reviewer B checks for weakened tests" || fail "reviewer B lost the weakened-test check"

# 6. the git rules of prd-implement: no-track branch, never push, commit only the step's files
I="$ROOT/skills/prd-implement/SKILL.md"; n=0
grep -q -- '--no-track' "$I"            || { fail "prd-implement: new branch must be created --no-track"; n=1; }
grep -qi 'never push' "$I"               || { fail "prd-implement: must state 'never push'"; n=1; }
grep -q -- '--name-only' "$I"           || { fail "prd-implement: commit must use plan-diff --name-only"; n=1; }
grep -qi 'no AI attribution' "$I"        || { fail "prd-implement: commit rule must forbid AI attribution"; n=1; }
grep -q 'status --porcelain' "$I"       || { fail "prd-implement: no clean-tree gate"; n=1; }
[ $n -eq 0 ] && ok "prd-implement: git rules stated (clean tree, --no-track, name-only commit, no attribution, never push)"

# 7. publishing asks first
P="$ROOT/skills/prd-publish/SKILL.md"
grep -q 'AskUserQuestion' "$P" && grep -qi 'No yes → nothing is written' "$P" \
  && ok "prd-publish: confirms before any write" || fail "prd-publish: no explicit confirmation gate"

exit $rc
