"""
scenarios — fixed progress runs for the dashboard tests, written as raw protocol lines with
times relative to now. Used by tests/test-progress-ui.sh and /eureka:progress-verify.

    python3 scenarios.py <data-dir>            # write all scenarios
    python3 scenarios.py <data-dir> --late     # add the "ui-late" run (for the live check)

Each run id says what it covers:
  ui-waiting   needs you: a wait with a reason, two stages, stage progress, tab label, full meta
  ui-silent    maybe stuck: no event or heartbeat for 7 min, and no key, repo, branch, skill or tab
  ui-overdue   maybe stuck: alive (heartbeat now), but a check expected 120 s has run 25 min
  ui-failed    failed: ended with status failed and a summary
  ui-running   healthy: recent activity, an agent with model and account
  ui-xss       escaping: HTML in the run title and in a task title
"""
import json
import os
import sys
import time


def _iso(t):
    return time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime(t)) + ".000Z"


def write_run(root, rid, events, now=None, mode="w"):
    now = now or time.time()
    d = os.path.join(root, "runs", rid)
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, "events.jsonl"), mode) as fh:
        for ago, etype, task, data in events:
            ev = {"v": 1, "ts": _iso(now - ago), "run": rid, "type": etype,
                  "session": "s-" + rid, "data": data}
            if task:
                ev["task"] = task
            fh.write(json.dumps(ev) + "\n")


SCENARIOS = {
    "ui-waiting": [
        (900, "run.start", None, {"title": "Waiting run", "skill": "orchestrator", "key": "UI-1",
                                  "repo": "repo-a", "branch": "fix/ui-1", "tab": "tab 7"}),
        (890, "task.start", "req", {"title": "Requirements", "kind": "stage"}),
        (600, "task.end", "req", {"status": "done", "summary": "Approved after 1 round"}),
        (590, "task.start", "edd", {"title": "Engineering design", "kind": "stage"}),
        (580, "task.start", "edd/r1", {"title": "Round 1", "kind": "round"}),
        (570, "task.start", "edd/r1/review-b", {"title": "Reviewer B", "kind": "agent",
                                               "expect_s": 600, "model": "opus", "account": "company"}),
        (300, "task.end", "edd/r1/review-b", {"status": "done", "summary": "2 blockers"}),
        (290, "metric", "edd/r1", {"name": "blockers", "value": 2}),
        (100, "task.progress", "edd", {"done": 2, "total": 4, "unit": "rounds"}),
        (60, "wait", None, {"on": "user", "reason": "Sign off the design"}),
    ],
    "ui-silent": [
        (900, "run.start", None, {"title": "Silent run"}),
        (890, "task.start", "impl", {"title": "Implement", "kind": "stage"}),
        (420, "task.start", "impl/st-4", {"title": "Step four", "kind": "step"}),
    ],
    "ui-overdue": [
        (2000, "run.start", None, {"title": "Overdue run", "key": "UI-3"}),
        (1500, "task.start", "verify", {"title": "Verify", "kind": "stage"}),
        (1500, "task.start", "verify/e2e", {"title": "E2E smoke", "kind": "check", "expect_s": 120}),
        (1, "heartbeat", None, {}),
    ],
    "ui-failed": [
        (3000, "run.start", None, {"title": "Failed run", "key": "UI-4"}),
        (2900, "task.start", "verify", {"title": "Verify", "kind": "stage"}),
        (2800, "task.end", "verify", {"status": "failed", "summary": "3 tests failing"}),
        (2790, "run.end", None, {"status": "failed", "summary": "Verify failed"}),
    ],
    "ui-running": [
        (300, "run.start", None, {"title": "Running run", "key": "UI-6", "repo": "repo-b"}),
        (290, "task.start", "design", {"title": "Design", "kind": "stage"}),
        (280, "task.start", "design/r1/author", {"title": "Author", "kind": "agent",
                                                 "expect_s": 900, "model": "sonnet", "account": "personal"}),
        (5, "task.progress", "design", {"done": 1, "total": 3, "unit": "rounds"}),
        (1, "heartbeat", None, {}),
    ],
    "ui-xss": [
        (30, "run.start", None, {"title": "<img src=x onerror=alert(1)> evil", "key": "UI-5"}),
        (20, "task.start", "a", {"title": "<b>bold</b>", "kind": "stage"}),
        (1, "heartbeat", None, {}),
    ],
}

LATE = ("ui-late", [(0, "run.start", None, {"title": "Late run"})])


def seed(root):
    now = time.time()
    for rid, events in SCENARIOS.items():
        write_run(root, rid, events, now)


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print(__doc__.strip())
        sys.exit(2)
    if "--late" in sys.argv:
        write_run(sys.argv[1], LATE[0], LATE[1])
    else:
        seed(sys.argv[1])
