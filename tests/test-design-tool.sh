#!/usr/bin/env bash
#
# Offline unit tests for bin/design-tool (prep, check, --write-waves, approve,
# canonical path/symlink overlap, ancestor-created Modify, extensionless/line-bound
# citations, malformed unit filenames, inputs/requirements coverage, context-audit --strict).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
TOOL="$ROOT/bin/design-tool"
rc=0
ok()  { echo "  ok: $1"; }
bad() { echo "  FAIL: $1"; rc=1; }

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT

mkdir -p "$T/repo/src" "$T/repo/bin" "$T/repo/tests" "$T/repo/docs/agora/feat-1/outputs/units" "$T/repo/docs/agora/context"
(cd "$T/repo" && git init -q)
printf 'export function a() {}\n' > "$T/repo/src/a.ts"
printf 'export function b() {}\n' > "$T/repo/src/b.ts"
printf '#!/usr/bin/env bash\necho ok\n' > "$T/repo/bin/helper"
ln -s src "$T/repo/src_link"
printf 'See `src/does-not-exist.ts`.\n' > "$T/repo/docs/agora/context/broken.md"

F="$T/repo/docs/agora/feat-1"
cat > "$F/agora.json" <<'JSON'
{
  "feature": "feat-1",
  "suite": "sdd",
  "stage": "design",
  "agent_a_cmd": "claude",
  "agent_b_cmd": "codex",
  "agent_c_cmd": "claude-sonnet"
}
JSON

cat > "$F/outputs/spec.md" <<'MD'
# Spec
- FR-1: Export CSV with filter
- FR-2: Persist export audit log
MD

# 1. prep discovers upstream files, FR IDs, AND surfaces context-audit --strict findings (A-11).
out="$("$TOOL" prep --feature-dir "$F" --repo "$T/repo" --json)"
[ $? -eq 0 ] && echo "$out" | grep -q '"FR-1"' && echo "$out" | grep -q '"clean": false' \
  && ok "prep extracts FR-1/FR-2 and reports context-audit --strict findings" \
  || bad "prep failed: $out"

cat > "$F/outputs/design.md" <<'MD'
# Design
## Goal
Deliver FR-1 and FR-2.
## Current state
Existing helpers live in `src/a.ts:1`, `src/b.ts:1`, and `bin/helper:1`.
## Approach
Add shared filter type first, then split pure CSV formatting from DB audit logging.
## Interfaces
`ExportFilter` -> `formatCsv()` and `recordAudit()`.
## Review focus
Empty rows, invalid UTF-8, DB write failure.
## Execution waves
- Pending.
MD

cat > "$F/outputs/units/unit-01.md" <<'MD'
# Unit 01 — Shared ExportFilter type
- **Depends on:** none
- **Files:**
  - Create: `src/types.ts`
  - Test: `tests/types.test.ts`
- **Shared state:** none (pure types)
- **Interfaces:**
  - Consumes: none
  - Produces: `ExportFilter` in `src/types.ts`
- **Behavior and edge cases:**
  - Defines immutable `ExportFilter` fields with strict validation.
- **Tests:**
  - Validates default and invalid filter inputs.
- **Verify:** `npm test -- tests/types.test.ts`
MD

cat > "$F/outputs/units/unit-02.md" <<'MD'
# Unit 02 — Pure CSV formatter (FR-1)
- **Depends on:** unit-01
- **Files:**
  - Modify: `src/a.ts`
  - Modify: `src/types.ts`
  - Test: `tests/a.test.ts`
- **Shared state:** none
- **Interfaces:**
  - Consumes: `ExportFilter` from unit-01
  - Produces: `formatCsv(rows, filter): string`
- **Behavior and edge cases:**
  - Escapes commas, quotes, and leading formula chars.
- **Tests:**
  - Empty rows return header only; special chars are escaped.
- **Verify:** `npm test -- tests/a.test.ts`
MD

cat > "$F/outputs/units/unit-03.md" <<'MD'
# Unit 03 — Pure filter validator (FR-1)
- **Depends on:** unit-01
- **Files:**
  - Modify: `src/b.ts`
  - Test: `tests/b.test.ts`
- **Shared state:** none
- **Interfaces:**
  - Consumes: `ExportFilter` from unit-01
  - Produces: `validateFilter(raw): ExportFilter`
- **Behavior and edge cases:**
  - Rejects empty or malformed filter fields with `ValueError`.
- **Tests:**
  - Valid filter passes; malformed fields raise `ValueError`.
- **Verify:** `npm test -- tests/b.test.ts`
MD

cat > "$F/outputs/units/unit-04.md" <<'MD'
# Unit 04 — Audit log writer (FR-2)
- **Depends on:** unit-01
- **Files:**
  - Create: `src/audit.ts`
  - Test: `tests/audit.test.ts`
- **Shared state:** db
- **Interfaces:**
  - Consumes: `ExportFilter` from unit-01
  - Produces: `recordAudit(entry): Promise<void>`
- **Behavior and edge cases:**
  - Writes audit record atomically and propagates DB write errors.
- **Tests:**
  - Persists audit row; DB failure raises error without partial write.
- **Verify:** `npm test -- tests/audit.test.ts`
MD

# 2. Placeholder Execution waves fails without --write-waves, then passes and populates with --write-waves (T-2, A-7, T-3).
out="$("$TOOL" check --feature-dir "$F" --repo "$T/repo" 2>&1)"
[ $? -eq 1 ] && echo "$out" | grep -q 'placeholder' \
  && ok "rejects placeholder Execution waves without --write-waves" \
  || bad "placeholder waves not rejected: $out"

out="$("$TOOL" check --feature-dir "$F" --repo "$T/repo" --write-waves)"
[ $? -eq 0 ] && echo "$out" | grep -q '\[P\] `unit-02`, `unit-03`' && echo "$out" | grep -q '`unit-04` (sequential: shared_state=db)' \
  && grep -q '\[P\] `unit-02`, `unit-03`' "$F/outputs/design.md" \
  && ok "--write-waves passes (incl. ancestor-created Modify + parenthetical Shared state) and writes waves into design.md" \
  || bad "clean --write-waves failed: $out"

# 3. Canonical path & symlink alias overlap between independent units fails (A-3).
cp "$F/outputs/units/unit-03.md" "$T/u3.bak"
sed -i.bak 's|src/b.ts|./src_link/a.ts|' "$F/outputs/units/unit-03.md"
out="$("$TOOL" check --feature-dir "$F" --repo "$T/repo" 2>&1)"
[ $? -eq 1 ] && echo "$out" | grep -q 'file overlap between independent units unit-02 and unit-03' \
  && ok "rejects canonical/symlink path alias overlap between independent units" \
  || bad "alias overlap not caught: $out"
mv "$T/u3.bak" "$F/outputs/units/unit-03.md"

# 4. Dead Modify path (including docs/agora/ghost.md), extensionless dead cite, and out-of-bounds line fail (A-8).
cp "$F/outputs/units/unit-02.md" "$T/u2.bak"
sed -i.bak 's|src/a.ts|docs/agora/ghost.md|' "$F/outputs/units/unit-02.md"
out="$("$TOOL" check --feature-dir "$F" --repo "$T/repo" 2>&1)"
[ $? -eq 1 ] && echo "$out" | grep -q 'docs/agora/ghost.md' \
  && ok "rejects nonexistent Modify: docs/agora/ghost.md" \
  || bad "dead docs/agora path not caught: $out"
mv "$T/u2.bak" "$F/outputs/units/unit-02.md"

cp "$F/outputs/design.md" "$T/d.bak"
printf '\nSee `bin/missing-tool:12` and `src/a.ts:99`.\n' >> "$F/outputs/design.md"
out="$("$TOOL" check --feature-dir "$F" --repo "$T/repo" 2>&1)"
[ $? -eq 1 ] && echo "$out" | grep -q 'bin/missing-tool' && echo "$out" | grep -q 'out of bounds' \
  && ok "rejects dead extensionless citation and out-of-bounds line number" \
  || bad "extensionless/bounds check missed: $out"
mv "$T/d.bak" "$F/outputs/design.md"

# 5. Malformed unit filename is rejected instead of silently ignored (A-9).
printf '# bad\n' > "$F/outputs/units/unit-2.md"
out="$("$TOOL" check --feature-dir "$F" --repo "$T/repo" 2>&1)"
[ $? -eq 1 ] && echo "$out" | grep -q 'invalid unit filename' \
  && ok "rejects malformed unit filename unit-2.md" \
  || bad "malformed unit filename not caught: $out"
rm -f "$F/outputs/units/unit-2.md"

# 6. Dependency cycle fails.
cp "$F/outputs/units/unit-01.md" "$T/u1.bak"
sed -i.bak 's|Depends on:\*\* none|Depends on:** unit-02|' "$F/outputs/units/unit-01.md"
out="$("$TOOL" check --feature-dir "$F" --repo "$T/repo" 2>&1)"
[ $? -eq 1 ] && echo "$out" | grep -q 'dependency cycle' \
  && ok "rejects dependency cycle" \
  || bad "cycle not caught: $out"
mv "$T/u1.bak" "$F/outputs/units/unit-01.md"

# 7. inputs/requirements.md FR coverage is checked when outputs/spec.md is absent (A-10).
mv "$F/outputs/spec.md" "$T/spec.bak"
mkdir -p "$F/inputs"
printf '# Req\n- FR-99: Must check input requirements\n' > "$F/inputs/requirements.md"
out="$("$TOOL" check --feature-dir "$F" --repo "$T/repo" 2>&1)"
[ $? -eq 1 ] && echo "$out" | grep -q 'FR-99' \
  && ok "checks FR coverage from inputs/requirements.md when outputs/spec.md is absent" \
  || bad "inputs/requirements.md FR not checked: $out"
rm -f "$F/inputs/requirements.md"
mv "$T/spec.bak" "$F/outputs/spec.md"

# 8. Vague Verify: TBD fails.
cp "$F/outputs/units/unit-04.md" "$T/u4.bak"
sed -i.bak 's|npm test -- tests/audit.test.ts|TBD|' "$F/outputs/units/unit-04.md"
out="$("$TOOL" check --feature-dir "$F" --repo "$T/repo" 2>&1)"
[ $? -eq 1 ] && echo "$out" | grep -q 'concrete test command' \
  && ok "rejects vague Verify: TBD" \
  || bad "vague verify not caught: $out"
mv "$T/u4.bak" "$F/outputs/units/unit-04.md"

# 9. approve exports SDD tasks (incl. task-0.md from unit-00.md) honoring deps in plan-graph --strict,
#    advances stage=implement, and reconciles stale tasks on re-approval (A-4, A-13, A-14).
cat > "$F/outputs/units/unit-00.md" <<'MD'
# Unit 00 — Prerequisites
- [ ] Confirm `src/a.ts:1` is deployed on staging.
MD
out="$("$TOOL" approve --feature-dir "$F" --repo "$T/repo")"
[ $? -eq 0 ] && echo "$out" | grep -q 'plan_graph_strict: pass' && echo "$out" | grep -q 'stage = implement' \
  && [ -f "$F/outputs/design-approved.json" ] && [ -f "$F/outputs/tasks/task-0.md" ] && [ -f "$F/outputs/tasks/task-1.md" ] \
  && grep -q '"stage": "implement"' "$F/agora.json" \
  && ok "approve exports task-0..4, passes plan-graph --strict, advances stage" \
  || bad "approve failed: $out"

# Verify plan-graph honors exported Depends on (task 2 and 3 depend on task 1 -> cannot be in group 1 with task 1)
pg_json="$("$HERE/../bin/plan-graph" --plans-dir "$F/outputs/tasks" --json --strict)"
python3 -c '
import json, sys
d = json.loads(sys.argv[1])
groups = d["concurrency_groups"]
pos = {p: i for i, g in enumerate(groups) for p in g}
assert pos["2"] > pos["1"], f"task 2 must run after task 1: {groups}"
assert pos["3"] > pos["1"], f"task 3 must run after task 1: {groups}"
assert pos["4"] > pos["2"] and pos["4"] > pos["3"], f"task 4 must run after 2 and 3: {groups}"
' "$pg_json" && ok "plan-graph honors exported Depends on ordering in concurrency_groups" \
  || bad "plan-graph ignored exported Depends on: $pg_json"

# Re-approval after removing unit-04 and unit-00 removes stale task-4.md and task-0.md, preserving hand-authored notes.
printf '# Hand-authored note\n' > "$F/outputs/tasks/notes.md"
cp "$F/outputs/units/unit-04.md" "$T/u4.bak"
rm -f "$F/outputs/units/unit-04.md" "$F/outputs/units/unit-00.md"
out="$("$TOOL" approve --feature-dir "$F" --repo "$T/repo")"
[ $? -eq 0 ] && [ ! -f "$F/outputs/tasks/task-4.md" ] && [ ! -f "$F/outputs/tasks/task-0.md" ] \
  && [ -f "$F/outputs/tasks/notes.md" ] \
  && ok "re-approval removes stale generated tasks while preserving unrelated files" \
  || bad "re-approval reconciliation failed: $out"
mv "$T/u4.bak" "$F/outputs/units/unit-04.md"
rm -f "$F/outputs/tasks/notes.md"

# 10. Symlink + `..` alias is canonicalized before overlap check (A-3).
mkdir -p "$T/repo/dir/sub"
ln -s "$T/repo/dir/sub" "$T/repo/link"
cp "$F/outputs/units/unit-02.md" "$T/u2.bak"
cp "$F/outputs/units/unit-03.md" "$T/u3.bak"
sed -i.bak 's|Modify: `src/a.ts`|Create: `link/../x.ts`|' "$F/outputs/units/unit-02.md"
sed -i.bak 's|Modify: `src/b.ts`|Create: `dir/x.ts`|' "$F/outputs/units/unit-03.md"
out="$("$TOOL" check --feature-dir "$F" --repo "$T/repo" 2>&1)"
[ $? -eq 1 ] && echo "$out" | grep -q 'file overlap between independent units' \
  && ok "catches symlink + .. overlap (link/../x.ts vs dir/x.ts)" \
  || bad "symlink + .. overlap bypassed: $out"
mv "$T/u2.bak" "$F/outputs/units/unit-02.md"
mv "$T/u3.bak" "$F/outputs/units/unit-03.md"

# 11. Root-level dead citation and reversed line range both fail (A-8).
cp "$F/outputs/design.md" "$T/d.bak"
printf '\nSee `missing.md:99` and `src/a.ts:99-1`.\n' >> "$F/outputs/design.md"
out="$("$TOOL" check --feature-dir "$F" --repo "$T/repo" 2>&1)"
[ $? -eq 1 ] && echo "$out" | grep -q 'missing.md' && echo "$out" | grep -q 'reversed line range' \
  && ok "rejects root-level missing.md:99 and reversed range src/a.ts:99-1" \
  || bad "root/reversed citation missed: $out"
mv "$T/d.bak" "$F/outputs/design.md"

# 12. `### Execution waves` heading is rewritten in place without duplication (A-15).
cp "$F/outputs/design.md" "$T/d.bak"
sed -i.bak 's|^## Execution waves|### Execution waves|' "$F/outputs/design.md"
"$TOOL" check --feature-dir "$F" --repo "$T/repo" --write-waves >/dev/null \
  && "$TOOL" check --feature-dir "$F" --repo "$T/repo" >/dev/null \
  && [ "$(grep -c -E '^#{2,3} Execution waves' "$F/outputs/design.md")" -eq 1 ] \
  && ok "rewrites ### Execution waves in place without duplicating heading" \
  || bad "### Execution waves rewrite failed"
mv "$T/d.bak" "$F/outputs/design.md"

# 13. Duplicate numeric unit IDs (unit-01.md + unit-001.md) are rejected (A-16).
cp "$F/outputs/units/unit-01.md" "$F/outputs/units/unit-001.md"
out="$("$TOOL" check --feature-dir "$F" --repo "$T/repo" 2>&1)"
[ $? -eq 1 ] && echo "$out" | grep -q 'duplicate numeric unit ID' \
  && ok "rejects duplicate numeric unit IDs (unit-01.md + unit-001.md)" \
  || bad "duplicate numeric unit ID not caught: $out"
rm -f "$F/outputs/units/unit-001.md"

# 14. Repo-escaping path (../outside.ts) is rejected (C-5).
printf 'outside\n' > "$T/outside.ts"
cp "$F/outputs/units/unit-02.md" "$T/u2.bak"
sed -i.bak 's|Modify: `src/a.ts`|Modify: `../outside.ts`|' "$F/outputs/units/unit-02.md"
out="$("$TOOL" check --feature-dir "$F" --repo "$T/repo" 2>&1)"
[ $? -eq 1 ] && echo "$out" | grep -q 'escapes repo root' \
  && ok "rejects repo-escaping path ../outside.ts" \
  || bad "repo-escaping path not caught: $out"
mv "$T/u2.bak" "$F/outputs/units/unit-02.md"

# 15. Delimited Not-in-this-task check handles substring collision (old/src/types.ts vs src/types.ts) on approve (C-3).
cp "$F/outputs/units/unit-01.md" "$T/u1.bak"
printf '\n- **Not in this unit:** legacy `old/src/types.ts` cleanup\n' >> "$F/outputs/units/unit-01.md"
out="$("$TOOL" approve --feature-dir "$F" --repo "$T/repo" 2>&1)"
[ $? -eq 0 ] && echo "$out" | grep -q 'plan_graph_strict: pass' \
  && ok "delimited Not-in-this-task check handles old/src/types.ts vs src/types.ts cleanly" \
  || bad "delimited Not-in-this-task check failed: $out"
mv "$T/u1.bak" "$F/outputs/units/unit-01.md"

# 16. Execution waves at EOF without trailing newline is rewritten without duplicating heading (C-7).
cp "$F/outputs/design.md" "$T/d.bak"
python3 -c '
p = "'"$F/outputs/design.md"'"
txt = open(p).read().split("## Execution waves")[0] + "## Execution waves"
open(p, "w").write(txt)
'
"$TOOL" check --feature-dir "$F" --repo "$T/repo" --write-waves >/dev/null \
  && [ "$(grep -c -E '^#{2,3} Execution waves' "$F/outputs/design.md")" -eq 1 ] \
  && ok "rewrites EOF Execution waves heading without trailing newline cleanly" \
  || bad "EOF Execution waves rewrite duplicated heading"
mv "$T/d.bak" "$F/outputs/design.md"

# 17. Rejects multi-line/quoted/bold/header ellipsis placeholders while allowing Python stubs incl. wrapped `) -> Body: ...` (G-1, G-13).
cp "$F/outputs/design.md" "$T/d.bak"
printf '\n- **Produces:** ...\n- Next: ok\n- Headers:\n  X-RateLimit-Limit: ...\n  "X-RateLimit-Remaining": "..."\n' >> "$F/outputs/design.md"
out="$("$TOOL" check --feature-dir "$F" --repo "$T/repo" 2>&1)"
[ $? -eq 1 ] && echo "$out" | grep -q 'Produces' && echo "$out" | grep -q 'X-RateLimit-Limit' && echo "$out" | grep -q 'X-RateLimit-Remaining' \
  && ok "rejects bold, multi-line, header, and quoted ellipsis placeholders" \
  || bad "bold/multi-line/quoted ellipsis not caught: $out"
mv "$T/d.bak" "$F/outputs/design.md"

cp "$F/outputs/design.md" "$T/d.bak"
printf '\n```python\nclass Payload: ...\ndef build(\n    fn: Callable[..., int]\n) -> Body: ...\n```\n' >> "$F/outputs/design.md"
"$TOOL" check --feature-dir "$F" --repo "$T/repo" >/dev/null 2>&1 \
  && ok "allows Python class/def/wrapped stubs and Callable[..., int] without false positive" \
  || bad "false positive on Python class/def/wrapped stub ellipsis"
mv "$T/d.bak" "$F/outputs/design.md"

# 18. Warns independently when Behavior is empty even when immediately followed by - **Tests:** (G-6, G-13).
cp "$F/outputs/units/unit-04.md" "$T/u4.bak"
sed -i.bak '/^- \*\*Tests:\*\*/,+1d' "$F/outputs/units/unit-04.md"
out="$("$TOOL" check --feature-dir "$F" --repo "$T/repo" 2>&1)"
[ $? -eq 0 ] && echo "$out" | grep -q 'missing or empty `Tests:`' \
  && ok "warns independently when Tests section is missing" \
  || bad "missing Tests warning not emitted: $out"
mv "$T/u4.bak" "$F/outputs/units/unit-04.md"

cp "$F/outputs/units/unit-04.md" "$T/u4.bak"
sed -i.bak '/Writes audit record atomically/d' "$F/outputs/units/unit-04.md"
out="$("$TOOL" check --feature-dir "$F" --repo "$T/repo" 2>&1)"
[ $? -eq 0 ] && echo "$out" | grep -q 'missing or empty `Behavior and edge cases:`' \
  && ok "warns when Behavior is empty right before - **Tests:**" \
  || bad "empty Behavior before Tests warning not emitted: $out"
mv "$T/u4.bak" "$F/outputs/units/unit-04.md"

# 19. Accepts bold **Create:**, column-0 sub-bullets, Depends on: unit-00, and rejects nonexistent unit-09 ref in design.md (G-8).
cp "$F/outputs/units/unit-01.md" "$T/u1.bak"
cat > "$F/outputs/units/unit-00.md" <<'MD'
# Unit 00 — Prereqs
- [ ] Verify env key.
MD
cat > "$F/outputs/units/unit-01.md" <<'MD'
# Unit 01 — Shared ExportFilter type
- **Depends on:** unit-00
- **Files:**
- **Create:** `src/types.ts`
- **Test:** `tests/types.test.ts`
- **Shared state:** none (pure types)
- **Interfaces:**
  - Consumes: none
  - Produces: `ExportFilter` in `src/types.ts`
- **Behavior and edge cases:**
  - Immutable filter fields.
- **Tests:**
  - Validates filter inputs.
- **Verify:** `npm test -- tests/types.test.ts`
MD
"$TOOL" check --feature-dir "$F" --repo "$T/repo" >/dev/null 2>&1 \
  && ok "accepts bold **Create:**, column-0 sub-bullets, and Depends on: unit-00" \
  || bad "bold Create / col-0 bullets / unit-00 dep failed"
mv "$T/u1.bak" "$F/outputs/units/unit-01.md"
rm -f "$F/outputs/units/unit-00.md"

cp "$F/outputs/design.md" "$T/d.bak"
printf '\nSee `unit-09` for details.\n' >> "$F/outputs/design.md"
out="$("$TOOL" check --feature-dir "$F" --repo "$T/repo" 2>&1)"
[ $? -eq 1 ] && echo "$out" | grep -q 'references missing unit `unit-09`' \
  && ok "rejects nonexistent unit-09 reference in design.md" \
  || bad "missing unit ref in design.md not caught: $out"
mv "$T/d.bak" "$F/outputs/design.md"

exit "$rc"
