#!/usr/bin/env bash
# Link check for the doc module: every file path, writing-rule id and map entry must point at
# something that exists, and every doc module file must be on the map.
set -u
HERE="$(cd -- "$(dirname -- "$0")" && pwd)"
ROOT="$(cd -- "$HERE/.." && pwd)"
fail=0
ok()  { echo "  ok: $*"; }
bad() { echo "  FAIL: $*"; fail=1; }
echo "test-doc-links"

python3 - "$ROOT" <<'EOF' || fail=1
import os, re, sys
root = sys.argv[1]
skill = os.path.join(root, "skills", "doc-compose")
skill_dirs = [os.path.join(root, "skills", s) for s in ("doc-compose", "doc-write", "review-round")]
rules_file = os.path.join(root, "modules", "document", "standards", "writing-rules.md")
map_file = os.path.join(root, "docs", "doc-module-map.md")
problems = []

docs = []
for base in skill_dirs + [os.path.join(root, "modules", "document")]:
    for d, _, fs in os.walk(base):
        docs += [os.path.join(d, f) for f in fs if f.endswith(".md")]
docs.append(map_file)

# 1. Writing-rule ids: defined once each, and every cited id exists.
defined = re.findall(r"^- \*\*(W\d+)\.", open(rules_file, encoding="utf-8").read(), re.M)
dupes = {i for i in defined if defined.count(i) > 1}
if dupes:
    problems.append(f"writing-rules.md defines these ids twice: {sorted(dupes)}")
for p in docs:
    text = open(p, encoding="utf-8").read()
    for rid in set(re.findall(r"\bW\d+\b", text)):
        if rid not in defined and not re.search(rf"{rid}[–-]W\d+", text) and not re.search(rf"W\d+[–-]{rid}\b", text):
            problems.append(f"{os.path.relpath(p, root)} cites {rid}, which writing-rules.md does not define")

# 2. File paths in code format: modules/…, skills/…, docs/…, bin/…, tests/…, workflows/…, prompts/….
pat = re.compile(r"`((?:modules|skills|docs|bin|tests|workflows|prompts)/[^`\s]+?\.(?:md|json|py|sh)|bin/[\w-]+|orchestrator\.md)`")
for p in docs:
    for ref in set(pat.findall(open(p, encoding="utf-8").read())):
        if "<" in ref or "*" in ref or "superpowers" in ref:
            continue
        cands = [os.path.join(root, ref), os.path.join(os.path.dirname(p), ref)] + [os.path.join(s, ref) for s in skill_dirs]
        if not any(os.path.exists(c) for c in cands):
            problems.append(f"{os.path.relpath(p, root)} names `{ref}`, which does not exist")

# 3. The map lists every doc module file, and every file it lists exists.
listed = set(re.findall(r"^\| `([^`]+)` \|", open(map_file, encoding="utf-8").read(), re.M))
for f in listed:
    if not os.path.exists(os.path.join(root, f)):
        problems.append(f"the map lists `{f}`, which does not exist")
need = {"bin/doc-store", "tests/test-doc-store.sh", "tests/test-doc-links.sh", "docs/doc-module-decisions.md"}
for base in skill_dirs + [os.path.join(root, "modules", "document")]:
    for d, _, fs in os.walk(base):
        need |= {os.path.relpath(os.path.join(d, f), root) for f in fs if not f.startswith(".") and "__pycache__" not in d}
for f in sorted(need - listed):
    problems.append(f"`{f}` is not on the map (docs/doc-module-map.md)")

for line in problems:
    print("  FAIL: " + line)
print(f"  {'ok' if not problems else 'FAIL'}: {len(defined)} rule ids, {len(docs)} files, {len(listed)} map entries checked")
sys.exit(1 if problems else 0)
EOF

exit $fail
