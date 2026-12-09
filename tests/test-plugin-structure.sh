#!/usr/bin/env bash
#
# Structural integrity of the plugin (offline): manifest + presets valid, runner executable,
# every skill's frontmatter `name` equals its directory, and all expected skills are present.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
rc=0
ok(){ echo "  ok: $1"; }
bad(){ echo "  FAIL: $1"; rc=1; }

python3 -c "import json;d=json.load(open('$ROOT/.claude-plugin/plugin.json'));assert d.get('name')=='eureka'" 2>/dev/null \
  && ok "plugin.json valid (name=eureka)" || bad "plugin.json invalid or name != eureka"

python3 -c "import json;json.load(open('$ROOT/presets.json'))" 2>/dev/null \
  && ok "presets.json valid JSON" || bad "presets.json invalid JSON"

python3 -c "import json;d=json.load(open('$ROOT/deps.json'));assert all(k in p for p in d['packages'].values() for k in ('source','ref','commit'))" 2>/dev/null \
  && ok "deps.json valid (every package pins source, ref, commit)" || bad "deps.json invalid or a package lacks source/ref/commit"
[ -x "$ROOT/bin/run-model.sh" ] && ok "bin/run-model.sh executable" || bad "bin/run-model.sh not executable"
[ -x "$ROOT/bin/resolve-config" ] && ok "bin/resolve-config executable" || bad "bin/resolve-config not executable"
[ -x "$ROOT/bin/build-context" ] && ok "bin/build-context executable" || bad "bin/build-context not executable"
[ -x "$ROOT/bin/amend" ] && ok "bin/amend executable" || bad "bin/amend not executable"
[ -x "$ROOT/bin/reviewer-stats" ] && ok "bin/reviewer-stats executable" || bad "bin/reviewer-stats not executable"
[ -x "$ROOT/bin/plan-diff" ] && ok "bin/plan-diff executable" || bad "bin/plan-diff not executable"
[ -x "$ROOT/bin/plan-graph" ] && ok "bin/plan-graph executable" || bad "bin/plan-graph not executable"
for t in brief ledger qledger prd-trace prd-state publish-sync contract-check eureka-deps eureka-setup progress skill-lint eval-tool design-tool; do
  [ -x "$ROOT/bin/$t" ] && ok "bin/$t executable" || bad "bin/$t not executable"
done

# The config cascade only works if the scaffolded feature config ships its inheritable keys EMPTY.
# A concrete value there shadows docs/agora/agora.project.json and silently kills the project level.
python3 - "$ROOT/skills/init/templates/agora.json" <<'PY' 2>/dev/null && ok "init template ships inheritable keys empty (= inherit)" || bad "init template hardcodes a value that would shadow the project config"
import json, sys
d = json.load(open(sys.argv[1]))
for k in ("agent_a_cmd","agent_b_cmd","agent_c_cmd","project_dir","project_rules_dir","git_base_ref"):
    assert d.get(k, "") == "", "%s must be \"\" in the init template, got %r" % (k, d.get(k))
assert d.get("repos") == [], "repos must be [] in the init template"
assert d.get("max_rounds") is None, "max_rounds must be null in the init template"
assert d.get("stage") == "requirements", "stage must start at requirements"
PY

# The sdd-init template must also ship its inheritable keys empty AND mark itself as the sdd suite.
python3 - "$ROOT/skills/sdd-init/templates/agora.json" <<'PY' 2>/dev/null && ok "sdd-init template ships inheritable keys empty (= inherit) and suite=sdd" || bad "sdd-init template hardcodes a value that would shadow the project config, or is missing suite=sdd"
import json, sys
d = json.load(open(sys.argv[1]))
for k in ("agent_a_cmd","agent_b_cmd","agent_c_cmd","project_dir","project_rules_dir","git_base_ref"):
    assert d.get(k, "") == "", "%s must be \"\" in the sdd-init template, got %r" % (k, d.get(k))
assert d.get("repos") == [], "repos must be [] in the sdd-init template"
assert d.get("max_rounds") is None, "max_rounds must be null in the sdd-init template"
assert d.get("stage") == "requirements", "stage must start at requirements"
assert d.get("suite") == "sdd", "suite must be \"sdd\" in the sdd-init template"
PY

# The prd-init template: inheritable keys empty (incl. the prd-only ones), suite=prd, stage=refine.
python3 - "$ROOT/skills/prd-init/templates/agora.json" <<'PY' 2>/dev/null && ok "prd-init template ships inheritable keys empty (= inherit), suite=prd, stage=refine" || bad "prd-init template hardcodes a value that would shadow the project config, or has the wrong suite/stage"
import json, sys
d = json.load(open(sys.argv[1]))
for k in ("agent_a_cmd","agent_b_cmd","agent_c_cmd","project_dir","project_rules_dir","git_base_ref","commit_mode","feature_branch"):
    assert d.get(k, "") == "", "%s must be empty in the prd-init template, got %r" % (k, d.get(k))
assert d.get("repos") == [], "repos must be []"
for k in ("jira", "confluence", "stages"):
    assert d.get(k) == {}, "%s must be {} in the prd-init template" % k
assert d.get("max_rounds") is None
assert d.get("stage") == "refine", "stage must start at refine"
assert d.get("suite") == "prd", "suite must be prd"
PY

# The project-level config template must exist and must NOT carry task-only keys.
python3 - "$ROOT/skills/setup/templates/agora.project.json" <<'PY' 2>/dev/null && ok "setup ships a valid agora.project.json template" || bad "setup/templates/agora.project.json missing, invalid, or carries task-only keys"
import json, sys
d = json.load(open(sys.argv[1]))
for k in ("feature", "stage"):
    assert k not in d, "%s is task-only and must not appear in the project template" % k
PY

# every skill: frontmatter `name` must equal its directory name (required for the loader)
for d in "$ROOT"/skills/*/; do
  name="$(basename "$d")"
  f="${d}SKILL.md"
  [ -f "$f" ] || { bad "skills/$name missing SKILL.md"; continue; }
  fm="$(python3 - "$f" <<'PY'
import sys, re
t = open(sys.argv[1]).read()
m = re.match(r'^---\n(.*?)\n---', t, re.S)
name = re.search(r'^name:\s*(\S+)', m.group(1), re.M) if m else None
print(name.group(1) if name else "")
PY
)"
  [ "$fm" = "$name" ] && ok "skill '$name': frontmatter name matches dir" \
    || bad "skill '$name': frontmatter name='$fm' != dir '$name'"
done

# the SDLC suite must be complete
for s in init setup requirements tech-design implement verify verify-fix \
         sdd-init sdd-requirements sdd-design sdd-tasks sdd-implement sdd-verify sdd-verify-fix \
         prd-init prd-refine prd-stories prd-edd prd-plan prd-implement prd-verify prd-verify-fix prd-publish \
         reflect correct drive-setup drive-maintain drive-run record session-digest record-archive doc-write review-round discipline-guide discipline-review discipline-eval design-run; do
  [ -f "$ROOT/skills/$s/SKILL.md" ] && ok "skill '$s' present" || bad "expected skill '$s' missing"
done

# Two levels of skills: bigger skills call small skills; small skills call only scripts; a bigger
# skill never calls another bigger skill. A skill states its level in a "**Level:**" line. A call is
# a path to another skill's SKILL.md ("read skills/x/SKILL.md and follow it"), or, in a skill with a
# level, a line that runs, invokes or calls /eureka:x. Every skill that calls by path, or is called,
# needs a level. The runner (orchestrator, "**Level:** runner") calls only bigger skills. Exceptions,
# listed by name below: the flow skills
# that are rebuilt from small skills later (docs: modules-design.md section 4.0 and section 11). A
# new skill is not on that list, so it needs a level as soon as it calls or is called.
python3 - "$ROOT" <<'EOF' && ok "skill levels: small skills call no skill, bigger skills call only small ones" || bad "skill levels broken (see above)"
import os, re, sys
root = sys.argv[1]
level, calls, invokes = {}, {}, {}
for name in sorted(os.listdir(os.path.join(root, "skills"))):
    f = os.path.join(root, "skills", name, "SKILL.md")
    if not os.path.isfile(f):
        continue
    text = open(f, encoding="utf-8").read()
    m = re.search(r"^\*\*Level:\*\* (?:(small|bigger) skill|(runner))", text, re.M)
    if m:
        level[name] = m.group(1) or m.group(2)
    allmd = ""            # every file of the skill: an orchestrator.md calls skills too
    for d, _, fs in os.walk(os.path.join(root, "skills", name)):
        allmd += "".join(open(os.path.join(d, x), encoding="utf-8").read() for x in fs if x.endswith(".md"))
    calls[name] = {c for c in re.findall(r"skills/([a-z0-9-]+)/SKILL\.md", allmd) if c != name}
    invokes[name] = {c for line in allmd.splitlines()
                     if re.search(r"\b(invoke|invokes|run|runs|call|calls|follow|dispatch|dispatches)\b", line, re.I)
                     for c in re.findall(r"`/?eureka:([a-z0-9-]+)", line) if c != name}
NOT_YET = {"fix", "implement", "init", "jira-to-agora", "requirements", "setup", "tech-design", "verify",
           "verify-fix", "prd-edd", "prd-implement", "prd-init", "prd-plan", "prd-publish", "prd-refine",
           "prd-stories", "prd-verify", "prd-verify-fix", "sdd-design", "sdd-implement", "sdd-init",
           "sdd-requirements", "sdd-tasks", "sdd-verify", "sdd-verify-fix"}
EXEMPT = NOT_YET
bad = []
skills = set(calls)
edges = {(n, c) for n in skills for c in calls[n] | (invokes[n] & skills)}
for a, b in sorted(edges):
    for who in (a, b):
        if who not in level and who not in EXEMPT:
            bad.append(f"{who} has no **Level:** line, but it takes part in the call {a} -> {b}")
for name in sorted(EXEMPT):
    if name not in skills:
        bad.append(f"the exempt list names {name}, which is not a skill")
    elif name in level:
        bad.append(f"{name} has a level now: take it off the exempt list")
def allowed(lv, callee):
    if lv == "small":             # a small skill calls only scripts
        return False
    if lv == "runner":            # the runner calls bigger skills, and stage skills not levelled yet
        return level.get(callee) == "bigger" or callee in NOT_YET
    return level.get(callee) == "small"
for name, lv in level.items():   # "run `/eureka:x`" in a marked skill is a call by name
    for c in sorted(invokes[name] & skills):
        if not allowed(lv, c):
            bad.append(f"{lv} {name} invokes /eureka:{c}, which is {level.get(c, 'not levelled')}")
for name, lv in level.items():
    for c in sorted(calls[name]):
        if lv == "small":
            bad.append(f"small skill {name} calls the skill {c}")
        elif not allowed(lv, c):
            bad.append(f"{lv} skill {name} calls {c}, which is {level.get(c, 'not levelled')}")
for line in bad:
    print("      " + line)
sys.exit(1 if bad else 0)
EOF

# Removed skills: no live file may still name them (docs/ keeps old names in review logs on purpose).
removed="doc-review review-gaps"
for r in $removed; do
  [ ! -e "$ROOT/skills/$r" ] || bad "removed skill '$r' still has a folder"
  hits="$(grep -rlE "(^|[^a-z-])$r([^a-z-]|$)" "$ROOT/skills" "$ROOT/modules" "$ROOT/bin" "$ROOT/tests" "$ROOT/README.md" 2>/dev/null \
          | grep -v "/tests/test-plugin-structure.sh$")"
  [ -z "$hits" ] && ok "no file names the removed skill '$r'" || bad "files still name removed skill '$r': $hits"
done

# docs/agora/ is git-ignored, so .gitkeep files would be ignored too and preserve nothing.
# Forbid affirmative instructions to create them (negative mentions like "no `.gitkeep`" are fine).
if grep -rnE '(Drop|Create|Add|drop|create|add) +(a +)?`?\.gitkeep' "$ROOT/skills" >/dev/null 2>&1; then
  bad ".gitkeep scaffolding is back — the workspace is git-ignored, so .gitkeep preserves nothing"
  grep -rnE '(Drop|Create|Add|drop|create|add) +(a +)?`?\.gitkeep' "$ROOT/skills" | sed 's/^/      /'
else
  ok "no .gitkeep scaffolding (workspace is git-ignored)"
fi

# Both scaffolding skills must document the git policy, including the untrack caveat.
for s in init setup; do
  f="$ROOT/skills/$s/SKILL.md"; n=0
  grep -q 'Git policy' "$f"                    || { bad "$s: no 'Git policy' section";                     n=1; }
  grep -q 'git check-ignore' "$f"              || { bad "$s: does not check whether docs/agora is ignored"; n=1; }
  grep -q 'git rm -r --cached' "$f"            || { bad "$s: missing the already-tracked untrack caveat";   n=1; }
  grep -qE 'ask before editing' "$f"           || { bad "$s: must ask before editing the user's .gitignore"; n=1; }
  [ "$n" -eq 0 ] && ok "$s: git policy documented (check, ask, untrack caveat)"
done

# The sdd-init / prd-init scaffolding skills must also document the git policy, including the untrack caveat.
for s in sdd-init prd-init; do
  f="$ROOT/skills/$s/SKILL.md"; n=0
  grep -q 'Git policy' "$f"                    || { bad "$s: no 'Git policy' section";                     n=1; }
  grep -q 'git check-ignore' "$f"              || { bad "$s: does not check whether docs/agora is ignored"; n=1; }
  grep -q 'git rm -r --cached' "$f"            || { bad "$s: missing the already-tracked untrack caveat";   n=1; }
  grep -qE 'ask before editing' "$f"           || { bad "$s: must ask before editing the user's .gitignore"; n=1; }
  [ "$n" -eq 0 ] && ok "$s: git policy documented (check, ask, untrack caveat)"
done

exit $rc
