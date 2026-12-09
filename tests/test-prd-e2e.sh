#!/usr/bin/env bash
#
# End-to-end (offline, no models): drive the prd-implement step loop with the REAL tools over two
# throw-away git repos (backend + frontend). Only the implementer's edits are simulated. It proves
# the tools compose the way prd-implement/SKILL.md says they do:
#   prd-state next → clean-tree gate → feature branch (--no-track) → plan-diff marker → edits →
#   plan-diff --name-only (exactly the step's files) → commit → prd-state done → STORY READY →
#   prd-trace --check tests → contract-check → next = all done.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$HERE/../bin"
FX="$HERE/fixtures/prd/feature"
rc=0
T="$(mktemp -d "${TMPDIR:-/tmp}/agora_e2e.XXXXXX")"; trap 'rm -rf "$T"' EXIT
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

mkrepo() { git init -q -b main "$1"; printf 'base\n' > "$1/README.md"; git -C "$1" add README.md; git -C "$1" commit -qm base; }
mkrepo "$T/api"; mkrepo "$T/web"
F="$T/api/docs/agora/bulk-invite"; mkdir -p "$T/api/docs/agora"; cp -R "$FX" "$F"
printf 'docs/agora/\n' > "$T/api/.gitignore"; git -C "$T/api" add .gitignore; git -C "$T/api" commit -qm ignore
python3 - "$F/agora.json" "$T" <<'PY'
import json, sys
p, t = sys.argv[1], sys.argv[2]
d = json.load(open(p))
d["repos"] = [{"label": "backend", "path": t + "/api", "base_ref": "main"},
              {"label": "frontend", "path": t + "/web", "base_ref": "main"}]
d["stage"] = "implement"
json.dump(d, open(p, "w"), indent=2)
PY
repo_path() { [ "$1" = backend ] && echo "$T/api" || echo "$T/web"; }
BRANCH="feature/bulk-invite"

# files listed in a step's "Files to Create / Modify" table
step_files() { awk '/^#### Files to Create \/ Modify/{t=1;next} t&&/^#/{exit} t' "$F/outputs/plan/step-$1.md" \
               | grep -oE '^\| `[^`]+`' | sed 's/^| `//; s/`$//'; }
step_repo()  { grep -m1 '^\*\*Repo:\*\*' "$F/outputs/plan/step-$1.md" | sed 's/^\*\*Repo:\*\* *//'; }
step_msg()   { grep -m1 '^\*\*Commit message:\*\*' "$F/outputs/plan/step-$1.md" | sed 's/^\*\*Commit message:\*\* *//'; }

run_step() {   # run_step <n> — one prd-implement run, with the implementer simulated
  local n="$1" label repo files names msg sha
  label="$(step_repo "$n")"; repo="$(repo_path "$label")"
  [ -z "$(git -C "$repo" status --porcelain)" ] || { fail "ST-$n: tree not clean before the step"; return 1; }
  if [ "$(git -C "$repo" rev-parse --abbrev-ref HEAD)" != "$BRANCH" ]; then
    if git -C "$repo" show-ref --verify -q "refs/heads/$BRANCH"; then git -C "$repo" switch -q "$BRANCH"
    else git -C "$repo" switch -q -c "$BRANCH" --no-track main; fi
  fi
  "$BIN/prd-state" --feature-dir "$F" start "ST-$n" >/dev/null || { fail "ST-$n: start refused"; return 1; }
  mkdir -p "$F/history/implement/ST-$n"
  "$BIN/plan-diff" --repo "$repo" --mark > "$F/history/implement/ST-$n/marker_$label.json"
  files="$(step_files "$n")"
  for f in $files; do mkdir -p "$repo/$(dirname "$f")"; printf '// ST-%s\n' "$n" >> "$repo/$f"; done
  names="$("$BIN/plan-diff" --repo "$repo" --since "$F/history/implement/ST-$n/marker_$label.json" --name-only)"
  [ "$(echo "$names" | sort)" = "$(echo "$files" | sort)" ] || { fail "ST-$n: name-only ≠ the step's files: $names"; return 1; }
  msg="$(step_msg "$n")"
  git -C "$repo" add -A -- $names && git -C "$repo" commit -qm "$msg"
  sha="$(git -C "$repo" rev-parse --short HEAD)"
  "$BIN/prd-state" --feature-dir "$F" done "ST-$n" --commit "$label:$sha"
}

# --- the first run picks ST-1; a dirty tree must be caught before anything happens ---
n="$("$BIN/prd-state" --feature-dir "$F" next)"; [ "$n" = "ST-1" ] && ok "first run picks ST-1" || fail "first pick: $n"
printf 'scratch\n' > "$T/api/scratch.txt"
[ -n "$(git -C "$T/api" status --porcelain)" ] && ok "the clean-tree gate sees an unrelated untracked file" || fail "dirty tree not detected"
git -C "$T/api" stash -q -u

out="$(run_step 1)"; echo "$out" | grep -q 'ST-1 done' && ok "ST-1 committed and recorded" || fail "ST-1 run: $out"
[ "$(git -C "$T/api" rev-parse --abbrev-ref HEAD)" = "$BRANCH" ] && ok "backend is on $BRANCH" || fail "backend branch wrong"
git -C "$T/api" rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1 \
  && fail "the feature branch tracks something (must be --no-track)" || ok "the feature branch has no upstream (it will track its own remote on first push)"
[ "$(git -C "$T/api" log -1 --format=%s)" = "feat(invites): candidate invites table and model" ] && ok "commit message is the step's, with no trailer" || fail "commit msg: $(git -C "$T/api" log -1 --format=%B)"
git -C "$T/api" log -1 --format=%B | grep -qiE 'co-authored|claude|generated' && fail "AI attribution in the commit" || ok "no AI attribution in the commit"
[ "$(git -C "$T/api" show --name-only --format= HEAD | sort | tr '\n' ' ')" = "app/Models/CandidateInvite.php database/migrations/2026_09_23_000000_create_candidate_invites_table.php " ] \
  && ok "the commit contains exactly the step's files (the stashed scratch file stayed out)" || fail "commit files: $(git -C "$T/api" show --name-only --format= HEAD)"

# --- run the rest in the order prd-state chooses; watch the STORY READY lines ---
log=""
for i in $(seq 1 10); do
  n="$("$BIN/prd-state" --feature-dir "$F" next 2>/dev/null)" || break
  out="$(run_step "${n#ST-}")"
  log="$log
$n: $(echo "$out" | grep -oE 'STORY READY: S-[0-9]+' | tr '\n' ' ')"
done
echo "$log" | grep -q 'ST-4: .*STORY READY: S-1' && ok "S-1 becomes ready when ST-4 (its last step) lands" || fail "S-1 ready at the wrong step: $log"
echo "$log" | grep -q 'ST-5: .*STORY READY: S-2' && ok "S-2 becomes ready when ST-5 lands" || fail "S-2 ready at the wrong step"
echo "$log" | grep -qE 'ST-6: .*STORY READY: S-3|ST-7: .*STORY READY: S-3' && ok "S-3 becomes ready when its last step lands" || fail "S-3 not reported"
order="$(echo "$log" | grep -oE '^ST-[0-9]+' | tr '\n' ' ')"
[ "$order" = "ST-2 ST-3 ST-4 ST-5 ST-6 ST-7 " ] && ok "run order follows the DAG: $order" || fail "run order: $order"
"$BIN/prd-state" --feature-dir "$F" next >/dev/null 2>&1; [ $? -eq 5 ] && ok "after the last step, next exits 5 (→ stage verify)" || fail "not all done"
[ "$(git -C "$T/api" rev-list --count main..$BRANCH)" = "4" ] && [ "$(git -C "$T/web" rev-list --count main..$BRANCH)" = "3" ] \
  && ok "one commit per step: 4 on backend, 3 on frontend" || fail "commit counts wrong"

# --- AC ↔ tests, then the contract, as prd-verify phase 0 runs them ---
mkdir -p "$T/api/tests/Feature" "$T/web/src/__tests__"
printf '<?php // S-1.AC-2 S-1.AC-3 S-2.AC-1 S-2.AC-2 S-2.AC-3 S-3.AC-2\n' > "$T/api/tests/Feature/InvitesTest.php"
printf "it('S-1.AC-1', () => {}); it('S-3.AC-1', () => {});\n" > "$T/web/src/__tests__/Invites.test.tsx"
"$BIN/prd-trace" --feature-dir "$F" --check tests --repo backend="$T/api" --repo frontend="$T/web" >/dev/null \
  && ok "every story AC is named by a test in some repo" || fail "prd-trace --check tests failed"
cat > "$T/web/src/api/invites.ts" <<'EOF'
export const previewInvites = (jobId: number, f: File) => client.post(`/jobs/${jobId}/invites/preview`, form(f));
export const sendInvites = (jobId: number, rows: Row[]) => client.post(`/jobs/${jobId}/invites`, { rows });
export const getInvite = (token: string) => client.get(`/invites/${token}`);
EOF
cat > "$T/routes.json" <<'EOF'
[{"method":"POST","uri":"api/jobs/{job}/invites/preview","middleware":["api","auth:sanctum"]},
 {"method":"POST","uri":"api/jobs/{job}/invites","middleware":["api","auth:sanctum"]},
 {"method":"GET|HEAD","uri":"api/invites/{token}","middleware":["api"]}]
EOF
"$BIN/contract-check" --edd "$F/outputs/edd.md" --routes backend="$T/routes.json" --consumer frontend="$T/web" >/dev/null \
  && ok "the contract holds across both repos" || fail "contract-check failed"
st="$("$BIN/prd-state" --feature-dir "$F" status)"
echo "$st" | grep -qE 'ST-7 +frontend +done +ST-6 \(c-o\)' && ok "status shows the contract-only edge of ST-7" || fail "status row for ST-7: $(echo "$st" | grep ST-7)"

exit $rc
