#!/usr/bin/env bash
#
# Offline test for bin/context-audit: the project context library is injected into every
# stage prompt as binding truth, and in PROJ-57 it was wrong three times (dead file cite,
# stale line count, a mandated file that was git-ignored). This checks the tool catches
# each class, stamps, and reports staleness.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/.."
BIN="$ROOT/bin/context-audit"
rc=0
fail() { echo "  FAIL: $*"; rc=1; }
ok()   { echo "  ok: $*"; }

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

# Fixture repo: a real 50-line file, and an ignored file.
REPO="$T/repo"
mkdir -p "$REPO/src" "$REPO/docs/context"
git -C "$REPO" init -q
for i in $(seq 1 50); do echo "line $i"; done > "$REPO/src/real.php"
echo "docs/ignored.md" > "$REPO/.gitignore"
echo "x" > "$REPO/docs/ignored.md"
git -C "$REPO" add -A && git -C "$REPO" -c user.email=t@t -c user.name=t commit -qm init

RULES="$REPO/docs/context"

# 1. Clean doc -> exit 0, no findings.
cat > "$RULES/clean.md" <<'EOF'
# Standards
See `src/real.php` for the pattern (~50 lines). Also `src/real.php:10-20`.
EOF
out=$("$BIN" --rules-dir "$RULES" --repo "$REPO" 2>&1); code=$?
[ $code -eq 0 ] || fail "clean doc: expected exit 0, got $code ($out)"
echo "$out" | grep -qi 'finding' && fail "clean doc: unexpected findings: $out"
ok "clean doc passes"

# 2. Each failure class is caught.
cat > "$RULES/bad.md" <<'EOF'
# Standards
The controller lives in `src/missing.php` (~1450 lines).
`src/real.php` is huge (~500 lines).
Deep dive: `src/real.php:120-140`.
Always update `docs/ignored.md` in the same change.
EOF
out=$("$BIN" --rules-dir "$RULES" --repo "$REPO" 2>&1); code=$?
[ $code -eq 0 ] || fail "non-strict: findings must still exit 0, got $code"
echo "$out" | grep -q 'src/missing.php' || fail "missing path not reported"
echo "$out" | grep -qE 'real\.php.*(claims|~)500' || fail "line-count mismatch not reported"
echo "$out" | grep -qE 'real\.php:120' || fail "beyond-EOF cite not reported"
echo "$out" | grep -qE 'ignored\.md.*git-ignored|git-ignored.*ignored\.md' || fail "git-ignored mandate not reported"
"$BIN" --rules-dir "$RULES" --repo "$REPO" --strict >/dev/null 2>&1
[ $? -eq 4 ] || fail "--strict with findings must exit 4"
ok "all four failure classes caught; strict exits 4"

# 3. Stamp + staleness.
rm "$RULES/bad.md"
"$BIN" --rules-dir "$RULES" --repo "$REPO" --stamp >/dev/null 2>&1
[ -f "$RULES/.context-verified" ] || fail "--stamp did not write .context-verified"
grep -q '"clean": true' "$RULES/.context-verified" || fail "stamp should record clean: true"
echo "drift" >> "$REPO/src/real.php"
git -C "$REPO" -c user.email=t@t -c user.name=t commit -qam drift
out=$("$BIN" --rules-dir "$RULES" --repo "$REPO" 2>&1)
echo "$out" | grep -qE 'HEAD has moved|commits? since' || fail "staleness after HEAD moved not reported: $out"
ok "stamp round-trip + staleness note"

# 4. Usage errors.
"$BIN" --rules-dir "$T/nope" --repo "$REPO" >/dev/null 2>&1
[ $? -eq 2 ] || fail "missing rules dir must exit 2"
ok "usage error exits 2"

# 5. file:line:col cites (eslint/flake8/phpstan style) must resolve the path correctly, not
#    fall through to treating the whole "path:line:col" string as a missing path.
cat > "$RULES/colcite.md" <<'EOF'
# Standards
In range: `src/real.php:10:5`.
Out of range: `src/real.php:9999:1`.
EOF
out=$("$BIN" --rules-dir "$RULES" --repo "$REPO" 2>&1)
echo "$out" | grep -q 'missing-path' && fail "file:line:col cite wrongly reported as missing-path: $out"
echo "$out" | grep -q 'cite-beyond-eof' || fail "out-of-range file:line:col cite not reported as cite-beyond-eof: $out"
echo "$out" | grep -q '9999' || fail "out-of-range file:line:col cite detail missing the line number: $out"
rm "$RULES/colcite.md"
ok "file:line:col cites resolve the path (in-range passes, out-of-range flagged)"

# 6. A corrupt-but-syntactically-valid .context-verified (e.g. a JSON array, or a
#    partially-written file) must not crash the tool — it's "no stamp" plus a NOTE.
echo '["not","a","dict"]' > "$RULES/.context-verified"
out=$("$BIN" --rules-dir "$RULES" --repo "$REPO" 2>&1); code=$?
[ $code -eq 0 ] || fail "corrupt stamp: expected exit 0, got $code ($out)"
echo "$out" | grep -qi 'traceback' && fail "corrupt stamp crashed the tool: $out"
echo "$out" | grep -qi 'corrupt' || fail "corrupt stamp: expected a NOTE flagging the corrupt stamp: $out"
ok "corrupt stamp handled gracefully (no crash, reported)"

# 7. A fully clean run (no findings, no staleness) must still emit an explicit
#    clean-confirmation signal — distinct from and never containing the word "finding" —
#    so a caller can tell "ran and found nothing" apart from "produced no output".
rm -f "$RULES/.context-verified"
out=$("$BIN" --rules-dir "$RULES" --repo "$REPO" 2>&1); code=$?
[ $code -eq 0 ] || fail "clean run: expected exit 0, got $code"
echo "$out" | grep -qi 'finding' && fail "clean run: unexpected mention of 'finding': $out"
echo "$out" | grep -qi 'clean' || fail "clean run: expected an explicit clean-confirmation line: $out"
ok "clean run emits an explicit clean signal without mentioning 'finding'"

# 8. Slash-command mentions (`/agora`, `/eureka:tech-design`) are prose about a command,
#    not a path — the plugin's own setup templates cite these and must not false-positive.
cat > "$RULES/slashcmd.md" <<'EOF'
# Slash commands
Run `/agora` to see available stages. Then run `/eureka:tech-design` for design.
EOF
out=$("$BIN" --rules-dir "$RULES" --repo "$REPO" 2>&1); code=$?
[ $code -eq 0 ] || fail "slash-command doc: expected exit 0, got $code"
echo "$out" | grep -qi 'finding' && fail "slash-command mentions wrongly reported as findings: $out"
rm "$RULES/slashcmd.md"
ok "slash-command tokens (/agora, /eureka:tech-design) produce no finding"

# 9. A doc citing a sibling file relative to the rules dir (not --repo) must not be
#    reported as missing — e.g. a rules-dir README pointing at `sub/sibling.md`, which
#    only resolves under the rules dir, not under --repo.
mkdir -p "$RULES/sub"
echo "x" > "$RULES/sub/sibling.md"
cat > "$RULES/relcite.md" <<'EOF'
# Relative cite
See `sub/sibling.md` for details.
EOF
out=$("$BIN" --rules-dir "$RULES" --repo "$REPO" 2>&1); code=$?
[ $code -eq 0 ] || fail "doc-relative cite: expected exit 0, got $code"
echo "$out" | grep -q 'missing-path' && fail "doc-relative sibling cite wrongly reported as missing-path: $out"
rm -rf "$RULES/relcite.md" "$RULES/sub"
ok "doc citing a sibling file relative to the rules dir produces no missing-path finding"

# 10. The rules dir itself is git-ignored BY DESIGN (setup's own Git-policy section mandates
#     ignoring docs/agora/ before scaffolding) — a doc citing a sibling INSIDE the rules dir via
#     the doc-relative fallback (e.g. a scaffold README pointing at `discovery/` or
#     `tech-design/codebase_scan.md`) must not be flagged git-ignored: that ignore status is
#     intentional, not a defect in the cited path. This fixture (unlike REPO above, whose rules
#     dir is tracked) git-ignores docs/agora/, matching a real untouched `/eureka:setup` scaffold.
REPO2="$T/repo2"
mkdir -p "$REPO2/docs/agora/context/discovery" "$REPO2/docs/agora/context/tech-design"
git -C "$REPO2" init -q
printf 'docs/agora/\n' > "$REPO2/.gitignore"
echo "x" > "$REPO2/docs/agora/context/discovery/README.md"
echo "x" > "$REPO2/docs/agora/context/tech-design/codebase_scan.md"
cat > "$REPO2/docs/agora/context/README.md" <<'EOF'
# Agora project context
See `tech-design/codebase_scan.md` for the design-stage guide.
Put heavy orientation docs in `discovery/`.
EOF
git -C "$REPO2" add -A && git -C "$REPO2" -c user.email=t@t -c user.name=t commit -qm init
out=$("$BIN" --rules-dir "$REPO2/docs/agora/context" --repo "$REPO2" --stamp 2>&1); code=$?
[ $code -eq 0 ] || fail "untouched scaffold w/ git-ignored rules dir: expected exit 0, got $code ($out)"
echo "$out" | grep -qi 'finding' && fail "untouched scaffold w/ git-ignored rules dir: false-positive findings: $out"
echo "$out" | grep -qi 'clean' || fail "untouched scaffold w/ git-ignored rules dir: expected explicit clean signal: $out"
ok "rules dir git-ignored by design: doc-relative self-cites are not false-flagged as git-ignored"

# 11. --stamp must never write a fake sha. `_git` discarded rev-parse's exit code, so in a
#     commit-less repo (`git rev-parse HEAD` exits non-zero but echoes the literal string "HEAD"
#     to stdout as part of its own usage message) the stamp recorded {"sha": "HEAD"} as if it
#     were real — and in a directory that is not a git repo at all (empty stdout), --stamp wrote
#     nothing and said nothing. Both must now be a reported skip, never a silent write/no-write.
NOCOMMIT="$T/nocommit"
mkdir -p "$NOCOMMIT/docs/context"
git -C "$NOCOMMIT" init -q
cat > "$NOCOMMIT/docs/context/clean.md" <<'EOF'
# Standards
Nothing to see here.
EOF
out=$("$BIN" --rules-dir "$NOCOMMIT/docs/context" --repo "$NOCOMMIT" --stamp 2>&1); code=$?
[ $code -eq 0 ] || fail "commit-less repo: expected exit 0, got $code ($out)"
[ -f "$NOCOMMIT/docs/context/.context-verified" ] && fail "commit-less repo: --stamp must not write a fake sha: $(cat "$NOCOMMIT/docs/context/.context-verified")"
echo "$out" | grep -qi 'skip' || fail "commit-less repo: --stamp must report the skip, not go silent: $out"
ok "commit-less repo: --stamp skips (no fake sha) and says so"

NOTAREPO="$T/notarepo"
mkdir -p "$NOTAREPO/docs/context"
cat > "$NOTAREPO/docs/context/clean.md" <<'EOF'
# Standards
Nothing to see here.
EOF
out=$("$BIN" --rules-dir "$NOTAREPO/docs/context" --repo "$NOTAREPO" --stamp 2>&1); code=$?
[ $code -eq 0 ] || fail "non-git repo: expected exit 0, got $code ($out)"
[ -f "$NOTAREPO/docs/context/.context-verified" ] && fail "non-git repo: --stamp must not write anything"
echo "$out" | grep -qi 'skip' || fail "non-git repo: --stamp must report the skip, not go silent: $out"
ok "non-git repo: --stamp skips and says so (not a silent no-op)"

# 12. `--json --stamp` combined on a commit-less (or non-git) repo must still emit exactly ONE
#     JSON object on stdout. The stamp decision happens after the main JSON is printed, so the
#     skip note was being printed as a second bare `{"stamp_skipped": ...}` object — breaking
#     `json.loads()` on the full stdout with "Extra data". The skip must be folded into the
#     single main JSON object instead.
out=$("$BIN" --rules-dir "$NOCOMMIT/docs/context" --repo "$NOCOMMIT" --json --stamp 2>&1); code=$?
[ $code -eq 0 ] || fail "json+stamp commit-less repo: expected exit 0, got $code ($out)"
echo "$out" | python3 -c 'import json,sys; json.load(sys.stdin)' \
    || fail "json+stamp commit-less repo: stdout is not a single JSON object: $out"
echo "$out" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d.get("stamp_skipped"), "not recorded"' \
    || fail "json+stamp commit-less repo: stamp_skipped not recorded in the JSON object: $out"
ok "--json --stamp on commit-less repo emits a single JSON object with stamp_skipped recorded"

exit $rc
