#!/usr/bin/env bash
#
# Unit + repo ratchet tests for bin/skill-lint.
# Proves the linter catches each violation class on synthetic skills and passes on the real repo.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
LINT="$ROOT/bin/skill-lint"
BASELINE="$HERE/skill-lint-baseline.json"
rc=0
ok()  { echo "  ok: $1"; }
bad() { echo "  FAIL: $1"; rc=1; }

# 1. Real repo: discipline skills must pass with zero baseline exemptions.
for s in discipline-guide discipline-review discipline-eval design-run; do
  "$LINT" "$s" --root "$ROOT" >/dev/null 2>&1 \
    && ok "$s passes skill-lint cleanly" \
    || bad "$s failed skill-lint"
done

# 2. Real repo: all skills must pass against the baseline ratchet.
"$LINT" --all --root "$ROOT" --baseline "$BASELINE" >/dev/null 2>&1 \
  && ok "all repo skills pass skill-lint against baseline ratchet" \
  || bad "repo skills regressed above skill-lint-baseline.json"

# 3. Synthetic fixture tests in a temp repo.
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/docs" "$TMP/skills"

make_skill() {
  local name="$1"
  shift
  mkdir -p "$TMP/skills/$name"
  cat > "$TMP/skills/$name/SKILL.md"
}

# Clean skill passes.
make_skill good-skill <<'MD'
---
name: good-skill
description: Runs a focused check on one target file. Use when testing good-skill. Do not use for other tasks.
disable-model-invocation: true
---

# good-skill

Read `docs/leaf.md` and report findings.
MD
printf '# leaf\n\nPlain leaf reference.\n' > "$TMP/docs/leaf.md"

"$LINT" good-skill --root "$TMP" >/dev/null 2>&1 \
  && ok "clean synthetic skill passes" \
  || bad "clean synthetic skill unexpectedly failed"

# Over-length (> 150 lines) fails.
{
  printf -- '---\nname: too-long\ndescription: Short valid description.\n---\n\n# too-long\n'
  for _ in $(seq 1 160); do echo "line"; done
} | make_skill too-long
! "$LINT" too-long --root "$TMP" >/dev/null 2>&1 \
  && ok "rejects skill over 150 lines" \
  || bad "failed to reject skill over 150 lines"

# Long description (> 300 chars) fails.
long_desc="$(python3 -c 'print("x" * 310)')"
printf -- '---\nname: long-desc\ndescription: %s\n---\n\n# long-desc\n' "$long_desc" | make_skill long-desc
! "$LINT" long-desc --root "$TMP" >/dev/null 2>&1 \
  && ok "rejects description over 300 chars" \
  || bad "failed to reject description over 300 chars"

# Hop depth > 1 fails.
printf '# hop1\n\nRead `docs/hop2.md` next.\n' > "$TMP/docs/hop1.md"
printf '# hop2\n\nSecond hop.\n' > "$TMP/docs/hop2.md"
make_skill deep-hops <<'MD'
---
name: deep-hops
description: Short valid description.
---

# deep-hops

Read `docs/hop1.md`.
MD
! "$LINT" deep-hops --root "$TMP" >/dev/null 2>&1 \
  && ok "rejects reference hop depth > 1" \
  || bad "failed to reject reference hop depth > 1"

# Broken local ref fails.
make_skill broken-ref <<'MD'
---
name: broken-ref
description: Short valid description.
---

# broken-ref

Read `docs/does-not-exist.md`.
MD
! "$LINT" broken-ref --root "$TMP" >/dev/null 2>&1 \
  && ok "rejects broken local .md reference" \
  || bad "failed to reject broken local .md reference"

# Copy-pasted shared block fails.
make_skill has-shared <<'MD'
---
name: has-shared
description: Short valid description.
---

# has-shared

<!-- shared:receiving-review -->
Copied text.
MD
! "$LINT" has-shared --root "$TMP" >/dev/null 2>&1 \
  && ok "rejects copy-pasted <!-- shared:* --> block" \
  || bad "failed to reject copy-pasted <!-- shared:* --> block"

# Ratchet catches growth on a grandfathered skill.
"$LINT" --write-baseline "$TMP/base.json" --root "$TMP" >/dev/null 2>&1
"$LINT" --all --root "$TMP" --baseline "$TMP/base.json" >/dev/null 2>&1 \
  && ok "baseline ratchet passes before growth" \
  || bad "baseline ratchet failed before growth"

echo "one extra line" >> "$TMP/skills/too-long/SKILL.md"
! "$LINT" --all --root "$TMP" --baseline "$TMP/base.json" >/dev/null 2>&1 \
  && ok "baseline ratchet fails when grandfathered skill grows" \
  || bad "baseline ratchet missed growth on grandfathered skill"

exit "$rc"
