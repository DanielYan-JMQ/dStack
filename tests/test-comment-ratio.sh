#!/usr/bin/env bash
#
# Unit test: bin/comment-ratio — flags comment bloat against the code's own baseline (offline).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CR="$HERE/../bin/comment-ratio"
rc=0
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }
T="$(mktemp -d "${TMPDIR:-/tmp}/agora_cr.XXXXXX")"; trap 'rm -rf "$T"' EXIT
R="$T/repo"; mkdir -p "$R/app/Services"
git -C "$R" init -q; git -C "$R" config user.email t@t; git -C "$R" config user.name t
# a lightly commented existing file and a sibling: the baseline is ~5%
python3 - "$R" <<'PY'
import sys, os
r = sys.argv[1]
body = ["<?php", "// one short comment"] + ["$x%d = %d;" % (i, i) for i in range(40)]
open(os.path.join(r, "app/Services/Old.php"), "w").write("\n".join(body) + "\n")
open(os.path.join(r, "app/Services/Sibling.php"), "w").write("\n".join(body) + "\n")
PY
git -C "$R" add -A; git -C "$R" commit -qm base
MK="$T/marker.json"; "$HERE/../bin/plan-diff" --repo "$R" --mark > "$MK"

# a bloated NEW file (docblock essay + ALL-CAPS heading) and a lean edit to the old file
python3 - "$R" <<'PY'
import sys, os
r = sys.argv[1]
doc = ["/**", " * THE GUARD IS CHECKED BEFORE ANYTHING IS WRITTEN, IN THIS ORDER:"] + \
      [" * reasoning line %d about why this matters a great deal" % i for i in range(20)] + [" */"]
code = ["$y%d = %d;" % (i, i) for i in range(12)]
open(os.path.join(r, "app/Services/Bloated.php"), "w").write("\n".join(["<?php"] + doc + code) + "\n")
with open(os.path.join(r, "app/Services/Old.php"), "a") as fh:
    fh.write("\n".join("$z%d = %d;" % (i, i) for i in range(20)) + "\n")
PY

out="$("$CR" --repo "$R" --since "$MK")"; code=$?
[ $code -eq 0 ] && ok "exits 0 when flagged (a signal, not a gate)" || fail "exit $code"
echo "$out" | grep -q "comment-ratio: app/Services/Bloated.php — .*dir baseline" && ok "flags a bloated new file against its directory baseline" || fail "Bloated.php not flagged: $out"
echo "$out" | grep -q "Old.php" && fail "lean edit flagged: $out" || ok "does not flag a lean edit to an existing file"
echo "$out" | grep -q 'ALL-CAPS heading app/Services/Bloated.php' && ok "lists the ALL-CAPS docblock heading" || fail "no ALL-CAPS line: $out"
echo "$out" | tail -1 | grep -q "^comment-ratio: total added" && ok "ends with a summary line" || fail "no summary"
"$CR" --repo "$R" --since "$MK" --strict >/dev/null; [ $? -eq 1 ] && ok "--strict exits 1 when flagged" || fail "--strict should exit 1"

# PHP 8 attributes are code, CSS has no // comments
printf 'diff --git a/a.php b/a.php\nnew file mode 100644\n--- /dev/null\n+++ b/a.php\n+#[Attribute]\n+// c\n+$a = 1;\n' > "$T/d.diff"
"$CR" --repo "$R" --diff "$T/d.diff" --min-lines 1 | tail -1 | grep -q "total added code+comment 3, comment 1 " && ok "PHP #[attribute] counts as code" || fail "attribute miscounted"
"$CR" --repo "$R" >/dev/null 2>&1; [ $? -eq 2 ] && ok "no --since/--base/--diff is a usage error (2)" || fail "usage error expected"
exit $rc
