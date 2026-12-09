# eureka live progress — integration guide

Any long task can show its progress live on the local dashboard (http://127.0.0.1:47821). This
guide is for authors of skills, scripts and tools, inside eureka or outside it. It says which
calls to make, where, and how to name things.

- The file format and the exact rules: [`PROTOCOL.md`](PROTOCOL.md).
- Step by step, with checks: the skill `/eureka:progress-integrate` adds reporting to a skill and
  verifies it. It follows this guide.
- Start the dashboard: `progress ui up`. Stop it: `progress ui down`.

## When to report progress

Report when a task can run for more than about 2 minutes, or when it starts agents, review rounds
or steps. Do not report for a quick answer or a single edit. The page then fills with noise.

## Getting the command

| Where your code runs | How to call it |
|---|---|
| A Claude Code session with the eureka plugin enabled (any skill, inside or outside eureka) | `progress …`: the plugin's `bin/` is on `PATH` |
| A shell or script outside Claude Code | `~/Tools/eureka-stack/bin/progress …` |
| A skill that must work with or without eureka | `P="$(command -v progress \|\| echo ~/Tools/eureka-stack/bin/progress)"; [ -x "$P" ] \|\| P=true`, then `"$P" …`. With no tool, `true` swallows the calls |
| Another language, no shell | Append JSON lines to the run's `events.jsonl` yourself, as `PROTOCOL.md` describes |

Every write command exits 0, even on error. It prints a warning to stderr instead. So a progress
call can never break your task, and you need no error handling around it.

## The calls a skill needs

Five calls cover almost every skill:

```bash
progress run start "Fix checkbox not saving" --skill orchestrator --key PROJ-123   # once, at the start
progress start edd "Engineering design" --kind stage                              # a unit begins
progress update edd --done 2 --total 4 --unit rounds                              # optional: progress
progress wait --reason "EDD ready for sign-off"                                   # before you ask the user
progress end edd --summary "Approved after 2 rounds"                              # the unit ends
progress run end --summary "PR #482 opened"                                       # once, at the end
```

### 1. Start the run, once

```bash
progress run start "<title the user will recognise>" --skill <skill-name> [--key <ticket>] [--tab <label>]
```

- It prints the run id, and it binds the run to this Claude session (tab). Later calls from the
  same session, and from its in-process subagents, find the run on their own. You do not need to
  pass the id around.
- **One active run per tab.** If this session already has an open run, `run start` first ends it
  `done` with the summary "Superseded by a new task: <new title>". So a forgotten `run end` never
  leaves a row running. `--no-bind` starts a side run and leaves the tab's run open. This is why a
  nested skill must not call `run start`: it would end its parent's run.
- `--key` is the ticket key, if there is one (`PROJ-123`). The page uses it to name the run.
- `--tab` is a short label the user sees in the terminal tab. Leave it out, and `$EUREKA_TAB` is used.
- **Nested skills.** If a run is already active (`progress current` prints an id), do not start a
  second one. Report your work as tasks under a prefix instead. Example: the orchestrator starts
  the run, and `prd-edd` reports `edd/…` tasks into it.

```bash
if [ -z "$(progress current)" ]; then progress run start "…" --skill prd-edd --key PROJ-123; OWN_RUN=1; fi
```

- A nested skill starts **and ends** one wrapper task for itself (`progress start edd "Engineering
  design" --kind stage`, later `progress end edd`). A parent task that exists only through its
  children never ends, so the row stays "running" forever.
- Run and task status words differ. `run end` takes `done|failed|cancelled|paused`. A task's `end`
  takes `done|failed|skipped|stuck`. Where an owning skill would cancel the run, a nested skill
  ends its wrapper task `skipped`.

### 2. Report units of work as tasks

```bash
progress start <task-id> "<title>" --kind stage|round|step|agent|check [--expect <seconds>] [--model M]
progress end   <task-id> [--status done|failed|skipped|stuck] [--summary "<one line>"] [--output <path>]
```

Task ids are paths. The page draws them as a tree.

| Level | Convention | Example |
|---|---|---|
| Stage | the stage's short name | `requirements`, `edd`, `plan`, `impl`, `verify` |
| Round | `<stage>/r<N>` | `edd/r2` |
| Agent in a round | `<stage>/r<N>/<role>` | `edd/r2/author`, `edd/r2/review-b` |
| Step | `<stage>/<step-id>` | `impl/st-3` |
| Check | `<stage>/<check>` | `verify/unit`, `verify/e2e` |

Rules:

- Use lowercase letters, digits, `.`, `_`, `-` and `/`. Keep ids stable across re-runs, so a
  resumed task updates the same row.
- The top level is the **stage list** the page shows as a timeline. Keep it short: 3–8 stages.
- `--expect` is the normal duration in seconds. Give it for agents and checks. The page marks a
  task **overdue** when it runs longer than 2 × this value. Leave it out when you have no idea.
- `--summary` is one line the user reads in the tree: "3 blockers", "Approved after 2 rounds",
  "412 passed". Not a paragraph. Long text goes to a file, passed with `--output`.
- Always end what you start. A task left open looks like it is still running, and later it shows
  as **silent**. On an error path, end it with `--status failed`.

### 3. Optional detail

```bash
progress update <task-id> --done 3 --total 7 --unit steps [--note "<short text>"]
progress metric blockers 4 --task edd/r2          # a number the page shows as a chip
progress log "reviewer C started" --task edd/r2/review-c [--level warn]
progress artifact docs/agora/x/outputs/edd.md --task edd --label edd.md
```

### 4. Say when you wait for the user

Call `progress wait` right **before** you ask the user a question or ask for a sign-off. The
page then shows the run under **Needs you**, not as stuck.

```bash
progress wait --reason "EDD ready for sign-off"
```

After the eureka hook is installed (`eureka-setup`), this is also automatic. When the tab that
owns the run ends its turn or shows a permission prompt, the hook writes the wait. The user's
next prompt writes `resume`. An explicit `progress wait` still helps, because it gives the reason.

Other waits: `progress wait --on rate_limit|lock|ci --reason "…"`, then `progress resume`.

### 5. End the run, once

```bash
progress run end [--status done|failed|cancelled|paused] --summary "<one line result>"
```

This unbinds the session. Only the skill that started the run ends it (see `OWN_RUN` above).

## Child agents

- **`claude -p` children through `claude-dispatch`.** These join the run on their own:
  `claude-dispatch` exports `EUREKA_RUN_ID`. Set `EUREKA_TASK` to give the child its own row:

  ```bash
  EUREKA_TASK=edd/r2/review-b claude-dispatch --model … < prompt.txt
  ```

  `claude-dispatch` then writes the task's start (with the account and model) and end: `done` on
  exit 0, else `failed`. Set `EUREKA_TASK_TITLE` and `EUREKA_TASK_EXPECT` (seconds) to fill the
  row's title and expected time. Do not call `progress start/end` for that task yourself. The
  child's tool calls send heartbeats for that task, so the page can tell a working child from a
  hung one.

- **Other child processes** (codex, a script). Pass `EUREKA_RUN_ID="$(progress current)"` and
  `EUREKA_TASK=<task-id>` in their environment, and call `progress start/end` around them yourself.

- **In-process subagents (the Agent tool).** They share the parent's session, so plain `progress`
  calls in their Bash commands already find the run. Name their task id in the brief, so they
  report to the right row.

## Liveness and "stuck"

You do not send heartbeats yourself. The eureka hook sends one on tool use, at most every 15 s per
session. The page derives these states (full rules in `PROTOCOL.md`):

| Shown as | Meaning |
|---|---|
| Needs you | an open `wait` |
| Silent | no event and no heartbeat for 2 min |
| Overdue | alive, but running over 2 × `--expect` |
| Stale | no sign of life for 30 min (probably abandoned) |
| Failed / Done | from `run end` |

## A block to paste into a SKILL.md

```markdown
## Progress reporting
This skill reports live progress (eureka `modules/progress/README.md`). It makes these calls:
- At the start: `progress run start "<feature title>" --skill <name> --key <ticket>`, unless
  `progress current` already prints a run id. Then report into that run under one wrapper task
  `progress start <name> "<Title>" --kind stage`, end that task at the end, and do not end the run.
- Each stage: `progress start <stage> "<Title>" --kind stage` … `progress end <stage> --summary "…"`.
- Each review round: `<stage>/r<N>`, and each agent in it `<stage>/r<N>/<role>` with `--expect`.
  Dispatch children with `EUREKA_TASK=<stage>/r<N>/<role> EUREKA_TASK_TITLE="<Title>"
  EUREKA_TASK_EXPECT=<seconds> claude-dispatch …` (no own start or end for that task).
- Before any question or sign-off: `progress wait --reason "<what the user must decide>"`, and
  `progress resume` after the answer.
- On every early stop (error, rejection limit, nothing to do): end each open task
  (`--status failed|skipped`), and the run (if this skill started it) with
  `progress run end --status failed|cancelled --summary "…"`.
- At the end (only if this skill started the run): `progress run end --summary "<result>"`.
```

## Checking your integration

- `progress check [RUN]` lints a run's event log: tasks never ended, no run end, a wait without a
  reason or without a resume, an agent with no `--expect`, a parent ended done over a failed
  child, and more. It exits 1 on errors. `--open` accepts a run that is still going.
- `bash modules/progress/e2e/dryrun.sh <script.sh> --strict [--ui]` runs a script of your
  skill's progress calls in a sandbox (temp data, a stub `claude`), then runs `progress check` on
  each run. `--ui` opens a dashboard on the sandbox data, so you can look at the result.
- `progress status` prints the current run's tree in the terminal.
- `progress ls` lists the active runs from all tabs.
- `/eureka:progress-verify` runs the end-to-end check of the dashboard itself.
- `tests/test-progress-ui.sh` checks the page against fixed scenarios, without a model.
