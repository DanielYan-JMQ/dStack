#!/usr/bin/env bash
#
# Guard: no SKILL.md or template may restate a default VALUE in prose.
#
# bin/resolve-config is the single source of truth for defaults. Prose like "reviewer B, default
# `codex`" silently goes stale the moment SKILL_DEFAULTS changes, and it also misleads: with the
# task > project > default cascade, the effective value may come from any of three levels, so
# naming one here is wrong even when it happens to match.
#
# The forbidden values are read FROM the resolver, so this test tracks it automatically.
# Say "resolved via the config cascade" / "see `resolve-config --defaults`" instead.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/.."
rc=0

# Non-empty default values, from the resolver itself.
VALUES="$("$ROOT/bin/resolve-config" --defaults | python3 -c "
import json, sys
for k, v in json.load(sys.stdin).items():
    if isinstance(v, bool) or v is None:      continue
    if isinstance(v, (list, dict)) or v == '': continue
    print(v)
")"

if [ -z "$VALUES" ]; then
  echo "  FAIL: could not read defaults from bin/resolve-config"; exit 1
fi

found=0
while IFS= read -r value; do
  [ -n "$value" ] || continue
  # "default <value>", "defaults to <value>", "default = <value>", with optional backticks.
  pattern="[Dd]efaults?( to| =|:)?[[:space:]]*\`?${value}\`?"
  while IFS= read -r hit; do
    [ -n "$hit" ] || continue
    echo "  FAIL: restates the default value '$value' in prose — ${hit}"
    found=1; rc=1
  done <<EOF
$(grep -rnE "$pattern" "$ROOT/skills" --include='*.md' 2>/dev/null | sed "s#$ROOT/##")
EOF
done <<EOF
$VALUES
EOF

if [ "$found" -eq 0 ]; then
  echo "  ok: no SKILL/template restates a default value (checked: $(echo "$VALUES" | tr '\n' ' '))"
  echo "  ok: defaults live only in bin/resolve-config"
fi

exit $rc
