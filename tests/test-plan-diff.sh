#!/usr/bin/env bash
#
# Unit test: bin/plan-diff — per-plan review diffs.
# The two behaviours that matter: a plan's diff must NOT include earlier plans' changes (the
# cumulative-diff false positive), and it MUST include files the implementer created but never
# `git add`ed (which a plain `git diff` cannot see at all).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PD="$HERE/../bin/plan-diff"
rc=0
T="$(mktemp -d "${TMPDIR:-/tmp}/agora_pd.XXXXXX")"; trap 'rm -rf "$T"' EXIT
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }

git -C "$T" init -q .
git -C "$T" config user.email a@b; git -C "$T" config user.name a
printf 'base\n' > "$T/a.txt"; git -C "$T" add a.txt; git -C "$T" commit -qm base

# --- plan 1 lands: one tracked edit + one new file ---
printf 'plan1\n' >> "$T/a.txt"; printf '<?php // plan1\n' > "$T/plan1.php"
"$PD" --repo "$T" --mark > "$T/m1.json" 2>/dev/null

python3 -c "import json;d=json.load(open('$T/m1.json'));assert d['sha'];assert 'plan1.php' in d['untracked']" 2>/dev/null \
  && ok "--mark records the worktree sha AND pre-existing untracked files" \
  || fail "--mark marker is missing sha or untracked list"

# --- plan 2 lands on top ---
printf 'plan2\n' >> "$T/a.txt"; printf '<?php // plan2\n' > "$T/plan2.php"

out="$("$PD" --repo "$T" --since "$T/m1.json" --label backend)"
echo "$out" | grep -q '^+plan2'      && ok "per-plan diff includes this plan's tracked change" || fail "missing plan 2's tracked change"
echo "$out" | grep -q '^+plan1'      && fail "per-plan diff leaked plan 1's tracked change"     || ok "per-plan diff excludes the earlier plan's tracked change"
echo "$out" | grep -q 'plan2\.php'   && ok "per-plan diff includes the NEW untracked file"      || fail "untracked new file missing — it would go unreviewed"
echo "$out" | grep -q 'plan1\.php'   && fail "per-plan diff leaked the earlier plan's new file" || ok "per-plan diff excludes the earlier plan's new file"
echo "$out" | grep -q 'this plan.s changes only' && ok "output states the diff basis" || fail "diff basis not labelled"
echo "$out" | grep -q 'Repo: backend' && ok "output carries the repo label" || fail "repo label missing"

# --- cumulative mode still shows everything (verify uses it) ---
cum="$("$PD" --repo "$T" --base HEAD)"
echo "$cum" | grep -q '^+plan1' && echo "$cum" | grep -q '^+plan2' \
  && ok "--base gives the cumulative diff" || fail "--base should show all plans"
echo "$cum" | grep -q 'cumulative' && ok "cumulative basis is labelled" || fail "cumulative basis not labelled"

# --- gitignored files must never reach a reviewer ---
printf 'secret.txt\n' > "$T/.gitignore"; printf 'SHHH\n' > "$T/secret.txt"
"$PD" --repo "$T" --since "$T/m1.json" | grep -q 'SHHH' \
  && fail "gitignored file leaked into the review diff" || ok "gitignored files are excluded"

# --- a bare sha still works (no untracked history available) ---
sha="$(python3 -c "import json;print(json.load(open('$T/m1.json'))['sha'])")"
"$PD" --repo "$T" --since "$sha" >/dev/null 2>&1 \
  && ok "--since accepts a bare sha" || fail "--since should accept a bare sha"

# --- clean tree marks against HEAD rather than failing ---
T2="$(mktemp -d "${TMPDIR:-/tmp}/agora_pd2.XXXXXX")"; trap 'rm -rf "$T" "$T2"' EXIT
git -C "$T2" init -q .; git -C "$T2" config user.email a@b; git -C "$T2" config user.name a
printf 'x\n' > "$T2/f"; git -C "$T2" add f; git -C "$T2" commit -qm x
"$PD" --repo "$T2" --mark 2>/dev/null | python3 -c "import json,sys;assert json.load(sys.stdin)['sha']" 2>/dev/null \
  && ok "--mark on a clean tree falls back to HEAD" || fail "--mark failed on a clean tree"
"$PD" --repo "$T2" --base HEAD | grep -q 'No changes' \
  && ok "no changes reported plainly" || fail "empty diff not reported"

# --- errors ---
"$PD" --repo "$T" >/dev/null 2>&1; [ $? -eq 2 ] && ok "missing --since/--base exits 2" || fail "should exit 2"
"$PD" --repo "$T/nope" --base HEAD >/dev/null 2>&1; [ $? -eq 2 ] && ok "non-repo exits 2" || fail "non-repo should exit 2"
printf 'not json' > "$T/bad.json"
"$PD" --repo "$T" --since "$T/bad.json" >/dev/null 2>&1; [ $? -eq 2 ] && ok "bad marker file exits 2" || fail "bad marker should exit 2"


# A repo with no commits: `git rev-parse HEAD` prints the literal "HEAD", which was being recorded as
# a marker and then silently diffed against nothing — an incomplete review diff that looks fine.
T4="$(mktemp -d "${TMPDIR:-/tmp}/agora_pd4.XXXXXX")"; trap 'rm -rf "$T" "$T2" "$T4"' EXIT
git -C "$T4" init -q .; git -C "$T4" config user.email a@b; git -C "$T4" config user.name a
printf 'x\n' > "$T4/f"; git -C "$T4" add f
"$PD" --repo "$T4" --mark > "$T4/m.json" 2>/dev/null
python3 -c "import json,sys;s=json.load(open('$T4/m.json'))['sha'];sys.exit(0 if s and s!='HEAD' and len(s)==40 else 1)" \
  && ok "empty repo yields a real marker object, not the string HEAD" \
  || fail "empty-repo marker is not a usable object id"
"$PD" --repo "$T4" --since "$T4/m.json" 2>/dev/null | grep -q 'f' \
  && ok "empty-repo marker produces a usable diff" || fail "empty-repo marker produced nothing"

# An unresolvable ref must fail, not render as "no changes".
"$PD" --repo "$T4" --base deadbeef99 >/dev/null 2>&1
[ $? -eq 2 ] && ok "unresolvable ref exits 2 instead of emitting an empty diff" \
             || fail "bad ref should exit 2"

# --name-only: the file list the prd step commit uses. It must list exactly this step's changes —
# tracked edits and NEW untracked files — and never an untracked file that predates the marker
# (committing that would sweep someone else's work into the step commit).
T5="$(mktemp -d "${TMPDIR:-/tmp}/agora_pd5.XXXXXX")"; trap 'rm -rf "$T" "$T2" "$T4" "$T5"' EXIT
git -C "$T5" init -q .; git -C "$T5" config user.email a@b; git -C "$T5" config user.name a
printf 'base\n' > "$T5/a.txt"; printf 'keep\n' > "$T5/b.txt"; git -C "$T5" add a.txt b.txt; git -C "$T5" commit -qm base
printf 'mine\n' > "$T5/preexisting.txt"          # untracked BEFORE the step starts
"$PD" --repo "$T5" --mark > "$T5/m.json" 2>/dev/null
printf 'step\n' >> "$T5/a.txt"; mkdir -p "$T5/src"; printf 'new\n' > "$T5/src/new.php"
names="$("$PD" --repo "$T5" --since "$T5/m.json" --name-only)"
echo "$names" | grep -qx 'a.txt'        && ok "--name-only lists the tracked edit"          || fail "--name-only missed a.txt: $names"
echo "$names" | grep -qx 'src/new.php'  && ok "--name-only lists the new untracked file"    || fail "--name-only missed src/new.php"
echo "$names" | grep -q 'preexisting'   && fail "--name-only swept in a pre-existing untracked file" || ok "--name-only excludes untracked files that predate the marker"
echo "$names" | grep -q 'b.txt'         && fail "--name-only listed an unchanged file" || ok "--name-only excludes unchanged files"
echo "$names" | grep -q '```'           && fail "--name-only output is not a plain list" || ok "--name-only prints a plain list"

exit $rc
