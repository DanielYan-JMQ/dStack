---
name: progress-integrate
description: Use when a skill, script or agent workflow (in eureka or outside it) should report live progress to the eureka progress dashboard (http://127.0.0.1:47821, the `progress` CLI) — "add progress reporting to this skill", "make my skill show on the dashboard", "instrument the orchestrator", "why does my run stay running / show the bare id / never end". Also use when reviewing a skill that already calls `progress`. Invoked as /eureka:progress-integrate <path to SKILL.md>.
---

# progress-integrate — add live progress to a skill, and prove it is right

## Overview

The protocol reference is `$E/modules/progress/README.md`. Read it once. This skill is the procedure: map the skill, insert the calls, then **verify every
exit path in a sandbox** with `dryrun.sh` and `progress check`. A skill that only reports on
its success path leaves runs "running" forever on the dashboard, which is the mistake this
procedure exists to prevent.

`E` below means the eureka checkout that holds the progress code (`~/Tools/eureka-stack`, or a
worktree before the merge).

## Step 1 — Map the skill

Read the target `SKILL.md`. Write down:

1. **Stages:** the big phases a user would name (3 to 7). Each becomes a top-level task with
   `--kind stage`. Ids are short slugs: `range`, `notes`, `draft`.
2. **Repeats inside a stage:** review rounds → `<stage>/r<N>` (`--kind round`); plan steps →
   `<stage>/<step-id>` (`--kind step`); checks → `<stage>/<check>` (`--kind check`).
3. **Children:** every `claude-dispatch`, codex or script call that runs over a minute →
   `<stage>/<role>` (`--kind agent`), with an expected time in seconds.
4. **Questions to the user:** every place the skill asks and waits.
5. **Exit paths:** success, and every early stop: a child fails, the user rejects, nothing to do,
   a limit of rounds is hit, an error.
6. **Nested?** Can another skill call this one inside its own run (the orchestrator calls prd-*)?

Put the result in the target skill as a short **task table** (id, kind, what it covers). It is
the contract the calls must follow.

## Step 2 — Insert the calls

Add a short "Progress reporting" section at the top of the target skill, then put each call at
its exact step. The recipe:

| Where | Call |
|---|---|
| Section top | the command. Write this line into the target skill, and start each Bash call that reports with it (each Bash call is a fresh shell): `P="$(command -v progress \|\| echo ~/Tools/eureka-stack/bin/progress)"; [ -x "$P" ] \|\| P=true`. Then every call is `"$P" …`. When the tool is missing, `true` swallows the calls, so the skill still runs |
| First step | `progress current`. Empty → `progress run start "<title>" --skill <name> [--key <ticket>]` and this skill **owns** the run. An id → nested: `progress start <name> "<Title>" --kind stage`, and every task id below gets the prefix `<name>/` |
| Each stage | `progress start <stage> "<Title>" --kind stage` before it; `progress end <stage> --summary "<result in a few words>"` after it |
| Each round, step or check | `progress start <id> "<Title>" --kind round\|step\|check [--expect S]`, then `progress end <id> --summary …` |
| Counted work | `progress update <stage> --done N --total M --unit <word>`. The unit is free text: rounds, steps, agents, files |
| Each child via claude-dispatch | `EUREKA_TASK=<id> EUREKA_TASK_TITLE="<Title>" EUREKA_TASK_EXPECT=<seconds> claude-dispatch …`. claude-dispatch writes the start (account, model) and the end (done/failed). **No own start or end for that id** |
| Other child process | `progress start <id> "<Title>" --kind agent --expect S` before, `progress end <id> [--status failed --summary …]` after, and pass `EUREKA_RUN_ID="$(progress current)" EUREKA_TASK=<id>` to it |
| Before each question | `progress wait --reason "<what the user must answer>"`; after the answer: `progress resume` |
| A review round the user or a reviewer rejects | end the round `done --summary "Rejected: <reason in a few words>"`. The round did its work. `failed` is for work that broke |
| Success end | owner: `progress run end --summary "<result>"`. Nested: `progress end <name> --summary …` |
| **Every early stop** | end every open task (`--status failed\|skipped --summary "<why>"`), then owner: `progress run end --status failed\|cancelled --summary "<why>"`; nested: `progress end <name> --status failed\|skipped` |

Status words differ. A run ends `done | failed | cancelled | paused`. A task ends
`done | failed | skipped | stuck`. A wrong word is ignored with a warning, so the row keeps the
old state.

A parent that ends `done` while a child failed hides the failure. End the parent `failed`, or
retry the child until it ends `done`.

## Step 3 — Verify in a sandbox (required)

Write one small script per **distinct ending**: each early stop from Step 1, the success path,
a success after one rejected round (if the skill has rounds), and each nested variant. Paths that
end the same way and differ only in a count can share one script. The script per exit path: the same `progress` and `claude-dispatch`
lines the skill now has, in the same order, with the real work left out. Use plain `progress`
and `claude-dispatch` (the sandbox puts them on PATH). For a nested path, the script first runs
`progress run start "Parent" --skill parent`, then the skill's lines **as they run when nested**
(the wrapper task and the `<name>/` prefix on every id), then `progress run end`.

Run each one:

```bash
bash $E/modules/progress/e2e/dryrun.sh <path-script.sh> --strict
STUB_FAIL='^notes/infra$' bash $E/modules/progress/e2e/dryrun.sh <child-fails.sh> --strict   # that child exits 3
```

`STUB_FAIL` is a regex on the child's `EUREKA_TASK`. Anchor it (`^…$`) and use the full id, with
the `<name>/` prefix in a nested script.

| Pass when | Meaning |
|---|---|
| the last line is `DRYRUN: PASS` | `progress check` found no error and no warning on any run |
| the printed tree shows each stage once, with real titles | the task table and the calls agree |
| the failure paths end `failed` / `cancelled` / `skipped`, never `running` | every exit path closes what it opened |

Fix the skill, update the script to match, and run again until every path passes. To look at
a path on the dashboard, add `--ui`: it prints a URL and the command to stop that server.

## Step 4 — One real run (when the skill is cheap to run)

Run the skill once for real in a Claude session. Then run `progress check <run-id>`: it must
print `0 errors`. With the hook installed (after `eureka-setup`), `progress status` also shows the
run's heartbeats. Skip this step when the skill is expensive, and say so in the report.

## Report

List: the task table, the exit paths with the result of each dry run (`PASS` or the `ERROR` and
`WARN` lines), whether Step 4 ran and its `progress check` line, and any behaviour of the target
skill you changed while adding the calls (for example, an early stop that was in the wrong step).
Ask the user before you keep such a change. A subagent that cannot ask lists each change as a
proposal in its report.

## Common mistakes

| Mistake | What `progress check` says |
|---|---|
| Only the success path ends the run | `no run.end` / `task … never ended` |
| A nested skill never ends its wrapper task | `task '<name>' … never ended` |
| No `--reason` on a wait, or no `resume` after the answer | `wait without --reason` / `… while still waiting` |
| An agent or check with no expected time | `has no --expect, so it can never show as overdue` |
| A title left out | `has no title, so the dashboard shows the bare id` |
| A stage ends done over a failed child | `ended done, but … failed` |
