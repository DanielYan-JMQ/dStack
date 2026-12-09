#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

python3 - "$ROOT" <<'PY'
import json
from pathlib import Path
import subprocess
import sys
import tempfile

root = Path(sys.argv[1])
exe = root / "bin" / "qa-report"
assert (root / "skills" / "qa-check" / "SKILL.md").is_file()
assert (root / "skills" / "qa-room" / "SKILL.md").is_file()

with tempfile.TemporaryDirectory() as scratch:
    folder = Path(scratch) / "assignment"
    folder.mkdir()
    report_path = folder / "report.json"
    artifact = folder / "run.log"
    artifact.write_text("The saved setting reverted after reload.\n")
    check = {
        "id": "AC-1", "status": "fail", "expected": "Setting survives reload",
        "action": "Save Weekly and reload", "observed": "Daily", "evidence": ["run.log"],
    }
    pending = {"id": "AC-2", "status": "blocked", "observed": "No fixture"}
    report = {"target": "local build", "charter": "Preferences", "checks": [check, pending]}

    def run(*args):
        report_path.write_text(json.dumps(report))
        return subprocess.run([exe, "check", report_path, *args], text=True, capture_output=True)

    def rejected(reason, *args):
        result = run(*args)
        assert result.returncode == 1 and reason in result.stderr, result

    valid = run("--require", "AC-1", "--require", "AC-2")
    assert valid.returncode == 0 and "fail 1, blocked 1" in valid.stdout, valid
    rejected("missing required checks: AC-3", "--require", "AC-3")
    report["checks"].append(dict(check))
    rejected("duplicate check ID")
    report["checks"].pop()
    check["status"] = "pass"
    check["evidence"] = []
    rejected("pass needs an evidence list")
    check["evidence"] = ["unwritten.log"]
    rejected("evidence is missing or empty")
    external = Path(scratch) / "foreign.log"
    external.write_text("A different assignment's evidence\n")
    (folder / "linked.log").symlink_to(external)
    check["evidence"] = ["linked.log"]
    rejected("evidence path escapes the assignment")
    check["evidence"] = ["../foreign.log"]
    rejected("evidence path must stay inside the assignment")
    check["evidence"] = ["run.log"]
    assert run().returncode == 0
    artifact.write_text("")
    rejected("evidence is missing or empty")

print("QA report checks passed")
PY
