#!/usr/bin/env bash
#
# Unit test: bin/plan-graph on prd-* step files (step-N.md) — the cross-repo DAG.
# A step touches exactly one repo and declares its dependencies, so plan-graph must: key files by
# repo (the same path in two repos is NOT an overlap), compute waves from HARD dependencies only
# (a `contract-only` edge does not order steps), and fail --strict on a missing Repo, an unknown
# dependency, or a cycle.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PG="$HERE/../bin/plan-graph"
rc=0
T="$(mktemp -d "${TMPDIR:-/tmp}/agora_pgs.XXXXXX")"; trap 'rm -rf "$T"' EXIT
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }

# step <dir> <id> <repo|-> <depends> <notin> <file...>
step() {
  local dir="$1" id="$2" repo="$3" deps="$4" notin="$5"; shift 5
  mkdir -p "$dir"
  { echo "### Step $id: test step $id"; echo
    [ "$repo" != "-" ] && echo "**Repo:** $repo"
    echo "**Depends on:** $deps"
    echo "**Delivers:** S-1.AC-$id"
    echo "**Implements:** none"
    echo "**Consumes:** none"
    echo "**Not in this step:** $notin"; echo
    echo "#### Files to Create / Modify"
    echo "| File | Action | Key details |"; echo "|------|--------|-------------|"
    for f in "$@"; do echo "| \`$f\` | modify | x |"; done
    echo; echo "#### Hand-off"; echo "None."
  } > "$dir/step-$id.md"
}

D="$T/good"; mkdir -p "$D"
{ echo "### Step 0: pre-check"; echo; echo "- [ ] branch exists"; } > "$D/step-0.md"
step "$D" 1 backend  "None"                     "none" app/Models/Invite.php database/migrations/x.php
step "$D" 2 backend  "ST-1"                     "none" app/Http/Controllers/InviteController.php routes/api.php
step "$D" 3 frontend "ST-2"                     "none" src/pages/Invite.tsx src/api/invites.ts
step "$D" 4 frontend "ST-2 (contract-only)"     "none" src/components/InviteList.tsx
step "$D" 5 backend  "ST-2"                     "none" routes/web.php
# same relative path in two repos must NOT count as a shared file:
step "$D" 6 frontend "None"                     "none" routes/api.php

out="$("$PG" --plans-dir "$D" --strict)"; code=$?
[ $code -eq 0 ] && ok "a valid step DAG passes --strict (exit 0)" || { fail "valid DAG exit $code"; echo "$out" | sed 's/^/      /'; }
echo "$out" | grep -q 'ST-0' && fail "step 0 (pre-check) leaked into the graph" || ok "step 0 is excluded"
echo "$out" | grep -qE 'ST-2 <-> ST-6|ST-6 <-> ST-2' && fail "same path in two repos was treated as one file" || ok "same path in two repos is not an overlap"

j="$("$PG" --plans-dir "$D" --json)"
echo "$j" | python3 -c '
import json,sys
d=json.load(sys.stdin)
s=d["steps"]
assert s["3"]["repo"]=="frontend", s["3"]
assert s["4"]["deps"]==[{"id":"2","kind":"contract-only"}], s["4"]["deps"]
assert s["2"]["deps"]==[{"id":"1","kind":"hard"}], s["2"]["deps"]
assert s["1"]["delivers"]==["S-1.AC-1"], s["1"]
assert "backend:routes/api.php" in s["2"]["files"], s["2"]["files"]
w=d["waves"]
# hard deps only: wave1 = 1,4,6 (4 is contract-only on 2); wave2 = 2; wave3 = 3,5
assert w==[["1","4","6"],["2"],["3","5"]], w
' 2>/dev/null && ok "--json carries repo/deps/delivers/files and hard-dep waves" || { fail "--json steps/waves wrong"; echo "$j" | python3 -c 'import json,sys;d=json.load(sys.stdin);print(d.get("waves"), d.get("steps",{}).get("4"))' | sed 's/^/      /'; }
echo "$out" | grep -q 'wave 1: ST-1, ST-4, ST-6' && ok "text report prints the waves" || fail "waves not printed: $(echo "$out" | grep -i wave)"

# --repos validates the Repo labels
"$PG" --plans-dir "$D" --strict --repos backend,frontend >/dev/null 2>&1; code=$?
[ $code -eq 0 ] && ok "--repos accepts known labels" || fail "--repos rejected known labels (exit $code)"
out="$("$PG" --plans-dir "$D" --strict --repos backend 2>&1)"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'UNKNOWN REPO' && ok "--repos flags a step in an unknown repo (exit 3)" || fail "unknown repo not flagged (exit $code)"

# unknown dependency
U="$T/unknown"
step "$U" 1 backend "None" "none" a.php
step "$U" 2 backend "ST-9" "none" b.php
out="$("$PG" --plans-dir "$U" --strict 2>&1)"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'UNKNOWN DEPENDENCY.*ST-9' && ok "unknown dependency fails --strict and is named" || fail "unknown dep not caught (exit $code)"

# cycle
C="$T/cycle"
step "$C" 1 backend "ST-3" "none" a.php
step "$C" 2 backend "ST-1" "none" b.php
step "$C" 3 backend "ST-2" "none" c.php
out="$("$PG" --plans-dir "$C" --strict 2>&1)"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'CYCLE' && ok "a dependency cycle fails --strict" || fail "cycle not caught (exit $code)"
echo "$out" | grep -qE 'CYCLE: ST-1 -> ST-3 -> ST-2 -> ST-1|CYCLE: ST-.* -> ST-.* -> ST-.* -> ST-' && ok "the cycle path is printed" || fail "cycle path missing: $(echo "$out" | grep CYCLE)"

# missing Repo
M="$T/norepo"
step "$M" 1 - "None" "none" a.php
out="$("$PG" --plans-dir "$M" --strict 2>&1)"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'NO REPO' && ok "a step without **Repo:** fails --strict" || fail "missing Repo not caught (exit $code)"

# a shared file inside ONE repo still needs the Not-in declaration (existing rule, per repo)
O="$T/overlap"
step "$O" 1 backend "None" "none" routes/api.php
step "$O" 2 backend "ST-1" "none" routes/api.php
out="$("$PG" --plans-dir "$O" --strict 2>&1)"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'UNDECLARED' && ok "an undeclared same-repo overlap fails --strict" || fail "same-repo overlap not flagged (exit $code)"
O2="$T/overlap2"
step "$O2" 1 backend "None" "\`routes/api.php\` is also edited by ST-2" routes/api.php
step "$O2" 2 backend "ST-1" "\`routes/api.php\` is also edited by ST-1" routes/api.php
"$PG" --plans-dir "$O2" --strict >/dev/null 2>&1; code=$?
[ $code -eq 0 ] && ok "a declared same-repo overlap (path without repo prefix) passes" || fail "declared overlap rejected (exit $code)"

exit $rc
