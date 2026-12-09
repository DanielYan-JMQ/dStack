#!/usr/bin/env bash
#
# Guard: prose blocks marked `<!-- shared:NAME -->` must be IDENTICAL in every SKILL.md that has them.
#
# Skills load one file at a time, so cross-cutting rules (the dispatch fallback, the amendment path,
# the reviewer-stats check, the backgrounding rule) must be repeated per stage. That is the same
# duplication that let "default codex" and the inline-author text drift until each caused a wrong
# decision at runtime. Copies are fine; copies that diverge are not.
#
# The marker lives at the block, not in a list here: a hardcoded list was already incomplete once,
# and auto-discovering every shared heading is wrong the other way (## Preconditions and ## Outputs
# are *supposed* to differ per stage). Marking states intent where the block is written.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/.."
rc=0
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }

# extract <file> <marker-name> — the marked heading plus its body, to the next heading of the same
# or higher level. Prints nothing and fails if the marker is absent.
extract() {
  python3 - "$1" "$2" <<'PY'
import re, sys
path, name = sys.argv[1], sys.argv[2]
text = open(path, errors="replace").read()
marker = "<!-- shared:%s -->" % name
i = text.find(marker)
if i == -1:
    sys.exit(1)
rest = text[i + len(marker):].lstrip("\n")
m0 = re.match(r"(#{1,6}) .*", rest)
if not m0:
    sys.exit(1)
level = len(m0.group(1))
body = rest[m0.end():]
m = re.search(r"^#{1,%d} " % level, body, re.M)
body = body[:m.start()] if m else body
# a block also ends where the NEXT block's marker line starts (two shared blocks back to back)
mk = re.search(r"^<!-- shared:[a-z-]+ -->$", body, re.M)
body = body[:mk.start()] if mk else body
print(m0.group(0).strip())
print("\n".join(l.rstrip() for l in body.strip().splitlines()))
PY
}

# Reviewer prompts carry shared blocks too (the proof-level table), so they are checked the same way.
FILES="$(ls "$ROOT"/skills/*/SKILL.md "$ROOT"/skills/*/prompts/*.md 2>/dev/null)"
label() { local r="${1#$ROOT/skills/}"; echo "${r%/SKILL.md}"; }
NAMES="$(grep -ho '<!-- shared:[a-z-]* -->' $FILES \
         | sed 's/<!-- shared:\(.*\) -->/\1/' | sort -u)"
[ -n "$NAMES" ] || { fail "no <!-- shared:NAME --> markers found — the guard is inert"; exit 1; }

for name in $NAMES; do
  files=""; hashes=""; count=0
  for f in $FILES; do
    grep -q "<!-- shared:$name -->" "$f" || continue
    body="$(extract "$f" "$name")" || { fail "$name: marker in $(label "$f") is not followed by a heading"; continue; }
    [ -n "$body" ] || { fail "$name: empty block in $(label "$f")"; continue; }
    files="$files $(label "$f")"
    hashes="$hashes $(printf '%s' "$body" | shasum | cut -d' ' -f1)"
    count=$((count + 1))
  done
  if [ "$count" -lt 2 ]; then
    ok "$name: only in$files (nothing to keep in sync)"
    continue
  fi
  uniq_n=$(echo $hashes | tr ' ' '\n' | grep -v '^$' | sort -u | wc -l | tr -d ' ')
  if [ "$uniq_n" -eq 1 ]; then
    ok "$name: identical across$files"
  else
    fail "$name: DIVERGED across$files"
    for f in $FILES; do
      grep -q "<!-- shared:$name -->" "$f" || continue
      echo "      $(label "$f"): $(extract "$f" "$name" | shasum | cut -c1-12)"
    done
  fi
done

exit $rc
