# eureka live progress — protocol v1

Long eureka runs (orchestrator, prd-*, doc-compose, any skill) report what they are doing to
one folder. A local server reads the folder and shows every run live in a browser. Writers and
the UI share only this file format, so either side can change without the other.

## Files

```
~/.claude/eureka-progress/            # EUREKA_PROGRESS_DIR overrides it
  runs/<run-id>/events.jsonl          # append-only, the only source of truth for a run
  runs/<run-id>/blobs/<name>.txt      # long text that an event points to
  sessions/<claude-session-id>.json   # {"run": "<run-id>"}: which run a Claude tab owns
  sessions/<claude-session-id>.hb     # heartbeat throttle marker (hook only)
  sessions/<claude-session-id>.wait   # "this tab is waiting on the user" marker (hook only)
```

- One run = one long task. One Claude tab owns at most one run at a time. Many tabs = many runs.
- `run-id` matches `^[A-Za-z0-9][A-Za-z0-9._-]{0,120}$`, for example `PROJ-123-20261203-1412-a1b2`.
- Every writer appends whole lines with one `O_APPEND` write. A line is at most 3800 bytes, so
  the write is atomic and many writers need no lock. Longer strings go to `blobs/` (below).
- Readers must skip a line that does not parse, and must keep an unfinished last line
  (no `\n` yet) for the next read.

## Event line

```json
{"v":1,"ts":"2026-12-03T14:12:05.120Z","run":"PROJ-123-…","type":"task.start",
 "task":"edd/r2/review-c","by":"review-c","session":"…","pid":4812,
 "data":{"title":"Reviewer C","kind":"agent","expect_s":600}}
```

| Field | Required | Meaning |
|---|---|---|
| `v` | yes | Protocol version. Changes only on a breaking change |
| `ts` | yes | UTC, ISO 8601 with milliseconds and `Z` |
| `run` | yes | The run id (same as the folder name) |
| `type` | yes | One of the types below. Readers ignore types they do not know |
| `task` | no | Task id: a path such as `edd/r2/review-c` |
| `by` | no | Who wrote it (`$EUREKA_AGENT`), for display |
| `session` | no | The Claude session id of the writer (`$CLAUDE_CODE_SESSION_ID`) |
| `pid` | no | The writer's parent process id, for debugging |
| `data` | yes | Type-specific object. Readers ignore fields they do not know |

## Tasks

A task id is a path. Its parent is the path without the last part: `edd/r2/review-c` → `edd/r2`
→ `edd`. A task that appears in any event is created on first sight, with its parents. So
`task.start` is only needed to give a title, kind or expected duration.

`kind` is free text for the UI. The usual values: `stage`, `round`, `step`, `agent`, `check`.

## Types

| Type | `data` | Effect |
|---|---|---|
| `run.start` | `title, skill, key, cwd, repo, branch, tab` | Opens the run. `tab` is a short label for the terminal tab (`--tab` or `$EUREKA_TAB`) |
| `run.end` | `status` (`done` `failed` `cancelled` `paused`), `summary` | Closes the run |
| `task.start` | `title, kind, expect_s, model, account` | Task is `running` |
| `task.progress` | `done, total, unit, note` | Progress inside a task, such as 3/7 steps |
| `task.end` | `status` (`done` `failed` `skipped` `stuck`), `summary, outputs[]` | Task ends |
| `wait` | `on` (`user` `rate_limit` `lock` `ci`), `reason` | Run is waiting, not stuck |
| `resume` | — | The wait is over |
| `metric` | `name, value` | A number or short text, on the task if `task` is set, else on the run |
| `log` | `level` (`info` `warn` `error`), `msg` | One human line |
| `artifact` | `path, label` | A file the run produced |
| `heartbeat` | — | Liveness only. Does not count as progress |

### Long text

When a line would pass 3800 bytes, every string in `data` longer than 500 characters is written
to `blobs/<name>.txt`, cut to 300 characters in the line, and listed in `data.blobs`
(`{"summary": "blobs/…txt"}`). If the line is still too long, `data` becomes
`{"truncated": true, "blob": "blobs/…txt"}` with the whole data object in the blob.

## Which run an event belongs to

The `progress` CLI picks the run in this order:

1. `--run <id>`
2. `$EUREKA_RUN_ID`
3. the run bound to `$CLAUDE_CODE_SESSION_ID` in `sessions/`

`progress run start` binds the current Claude session, and `progress run end` unbinds it. So
every later call from the same tab, and from its in-process subagents (same session), finds the
run without passing anything. `claude-dispatch` exports `EUREKA_RUN_ID` to the `claude -p` child,
so the child's hooks and `progress` calls join the same run. With `EUREKA_TASK` set,
`claude-dispatch` also writes the child's `task.start` (with the account) and `task.end`.

## Hook

`hooks/progress-hook.sh` runs `progress hook` on these Claude Code events:

| Event | Writes |
|---|---|
| `PostToolUse` | `heartbeat` (tagged with `$EUREKA_TASK` if set), at most one per 15 s per session |
| `UserPromptSubmit`, `PostToolUse` after a wait | `resume` |
| `Stop`, `Notification` | `wait` on `user`: only in the tab that owns the run, never in a child |

It does nothing for a session with no run, and it always exits 0.

## Derived state (what the server shows)

Run `status`:

| Status | Rule |
|---|---|
| `done` `failed` `cancelled` `paused` | from `run.end` |
| `waiting` | an open `wait` |
| `stale` | no event and no heartbeat for 30 min (`EUREKA_PROGRESS_STALE_S`) |
| `silent` | no event and no heartbeat for 120 s (`EUREKA_PROGRESS_SILENT_S`) |
| `running` | otherwise |

Task `health`, for a running task only:

| Health | Rule |
|---|---|
| `waiting` | the run is waiting |
| `silent` | no event on the task or its children, no heartbeat for the task, and no heartbeat from the session that started it, for 120 s |
| `overdue` | alive, but running longer than 2 × `expect_s` |
| `ok` | otherwise |

The run's `health` is the worst health of its running tasks (silent > overdue > waiting > ok).

The run summary also has `stages`: the top-level tasks in start order, each with `id, title,
status, health, progress, started, ended`. Only stages that have started are listed. The
protocol does not know future stages.

## Server API

See the docstring of `server/server.py`. In short: `GET /api/runs`, `GET /api/runs/<id>`,
`GET /api/runs/<id>/events?after=N`, `GET /api/runs/<id>/blobs/<name>`, and SSE on
`GET /api/stream` (all runs) or `GET /api/stream?run=<id>` (one run in full).

## Compatibility rules

- New event types and new fields are allowed in v1. Readers ignore what they do not know.
- Removing or renaming a field, or changing its meaning, needs `v: 2`.
