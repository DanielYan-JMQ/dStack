#!/usr/bin/env bash
# Offline tests for bin/eureka-deps. A local git repo stands in for the upstream package.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEPS="$HERE/../bin/eureka-deps"
fail=0
ok()  { echo "  ok: $1"; }
bad() { echo "  FAIL: $1"; fail=1; }

T="$(mktemp -d "${TMPDIR:-/tmp}/eureka-deps-test.XXXXXX")"
trap 'rm -rf "$T"' EXIT
export EUREKA_HOME="$T/home" EUREKA_DEPS_FILE="$T/deps.json"
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

# Fake upstream: the package lives in pkg/, next to a file that must not be installed.
UP="$T/upstream"
mkdir -p "$UP/pkg" && cd "$UP" && git init -q -b main
echo "v1" > pkg/SKILL.md; echo "not part of the package" > README.md
git add . && git commit -q -m one && git tag -a v1.0.0 -m v1.0.0
C1="$(git rev-parse HEAD)"
echo "v1.1" > pkg/SKILL.md && git commit -q -am two && git tag -a v1.1.0 -m v1.1.0
C2="$(git rev-parse HEAD)"
cd "$HERE"

write_deps() { # <ref> <commit> <interval>
  cat > "$EUREKA_DEPS_FILE" <<EOF
{"packages": {"demo": {"source": "file://$UP", "ref": "$1", "commit": "$2", "subdir": "pkg", "check_updates_every": "$3"}},
 "tools": {"git": {"hint": "install git"}}}
EOF
}

echo "== eureka-deps =="

write_deps v1.0.0 "$C1" 7d
"$DEPS" path demo >/dev/null 2>&1; [ $? -eq 3 ] && ok "path exits 3 before install" || bad "path should exit 3 before install"

out="$("$DEPS" ensure demo 2>"$T/err")"; rc=$?
dir="$EUREKA_HOME/vendor/demo@v1.0.0"
[ $rc -eq 0 ] && [ "$out" = "$dir" ] && ok "ensure installs and prints the package dir" || bad "ensure: rc=$rc out=$out"
[ "$(cat "$dir/SKILL.md" 2>/dev/null)" = "v1" ] && ok "installed the pinned tag's content" || bad "wrong content installed"
[ ! -e "$dir/README.md" ] && [ ! -e "$dir/.git" ] && ok "only the subdir is installed, without .git" || bad "extra files installed"
grep -q "$C1" "$dir/.eureka-installed" && ok "marker records the verified commit" || bad "marker missing commit"
grep -q "v1.1.0 is available" "$T/err" && ok "first ensure reports the newer tag" || bad "no update notice: $(cat "$T/err")"

"$DEPS" ensure demo 2>"$T/err2" >/dev/null
grep -q "installing" "$T/err2" && bad "second ensure reinstalled" || ok "second ensure reuses the cache"

# Inside the interval the remote is not asked again: a new tag stays unseen without --force.
cd "$UP" && echo "v1.2" > pkg/SKILL.md && git commit -q -am three && git tag -a v1.2.0 -m v1.2.0 && cd "$HERE"
"$DEPS" check demo 2>"$T/err3"
grep -q "v1.2.0" "$T/err3" && bad "check contacted the remote inside the interval" || ok "check honours check_updates_every"
"$DEPS" check demo --force 2>"$T/err4"
grep -q "v1.2.0 is available" "$T/err4" && ok "check --force finds the newest tag" || bad "check --force: $(cat "$T/err4")"

# A tag that does not point at the pinned commit must fail and install nothing.
write_deps v1.1.0 "$C1" 7d
"$DEPS" ensure demo >/dev/null 2>"$T/err5"; rc=$?
[ $rc -eq 4 ] && grep -q "pins" "$T/err5" && ok "commit mismatch exits 4" || bad "commit mismatch: rc=$rc $(cat "$T/err5")"
[ ! -e "$EUREKA_HOME/vendor/demo@v1.1.0" ] && ok "nothing installed on a mismatch" || bad "installed despite mismatch"
ls "$EUREKA_HOME/vendor" | grep -q '^\.tmp-' && bad "temp dir left behind" || ok "no temp dir left behind"

# update rewrites the pin with the peeled commit of an annotated tag, and installs it.
write_deps v1.0.0 "$C1" 7d
"$DEPS" update demo v1.1.0 2>"$T/err6"; rc=$?
ref="$(python3 -c "import json;d=json.load(open('$EUREKA_DEPS_FILE'))['packages']['demo'];print(d['ref'],d['commit'])")"
[ $rc -eq 0 ] && [ "$ref" = "v1.1.0 $C2" ] && ok "update pins tag and commit in deps.json" || bad "update: rc=$rc pin=$ref $(cat "$T/err6")"
[ "$(cat "$EUREKA_HOME/vendor/demo@v1.1.0/SKILL.md" 2>/dev/null)" = "v1.1" ] && ok "update installs the new tag" || bad "update did not install"
"$DEPS" update demo v9.9.9 >/dev/null 2>&1; [ $? -eq 4 ] && ok "update to an unknown tag exits 4" || bad "unknown tag should exit 4"

"$DEPS" ensure nope >/dev/null 2>&1; [ $? -eq 2 ] && ok "unknown package exits 2" || bad "unknown package should exit 2"
"$DEPS" doctor >"$T/doc" 2>&1
grep -q "demo" "$T/doc" && grep -q "git" "$T/doc" && ok "doctor lists packages and tools" || bad "doctor output: $(cat "$T/doc")"

exit $fail
