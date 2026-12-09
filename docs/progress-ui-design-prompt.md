Design a live progress dashboard for long-running AI agent tasks. It is one static web page that a local server serves at http://127.0.0.1:47821.

## Who uses it and why

One developer runs many long AI coding tasks at once, each in its own Claude Code terminal tab (often 5–10 at the same time). Each task runs for 10 minutes to several hours. It goes through stages (requirements → design → plan → implement → verify). Each stage has review rounds, and each round has several agents (an author and reviewers). The developer keeps this page open next to the terminals. They mainly want answers to these questions:

1. Which of my runs need me right now? (waiting on my answer or sign-off)
2. Is any run stuck? (silent = no sign of life for 2+ minutes; overdue = alive but running far longer than expected)
3. Where is each run? (current stage, round, which agent is working, progress like 3/7 steps)
4. For one run: the full tree of what happened, with times, results, metrics such as open blockers, and recent log lines.

"Needs me" and "stuck" must be visible at a glance from across the room. A healthy run should be calm and quiet visually.

## Screens

- **Overview (main screen):** all runs. Show active runs first, then runs that ended in the last 24 h. Per run: status, title, ticket key, repo, current task, progress, idle time (ticking live), and health. Sort or group so "waiting" and "silent/stale/overdue" runs come first. It must still read well with 10+ runs.
- **Run detail:** opened from the overview, ideally beside the list (split view) on wide screens. Show the task tree (stage → round → agent, any depth), with status, duration, health, progress bar, model and account for agents, summary, and outputs. Also show run-level metrics, the "waiting on" reason if any, artifacts (file paths), and the last ~15 log lines.
- **Empty state:** no runs yet. Give a short hint: `progress run start "<title>"`.
- **Connection state:** live / reconnecting.

## Data (fixed — design around it)

The page reads JSON and Server-Sent Events from the same server:

- `GET /api/runs` → array of run summaries (as below, without `tasks`, `logs`, `artifacts`).
- `GET /api/runs/<id>` → one run in full.
- `GET /api/stream` → SSE. Event `runs` (full summary array) on connect, then event `run` (one summary) whenever a run changes. `{"id": …, "removed": true}` means it was deleted.
- `GET /api/stream?run=<id>` → SSE. Event `detail` (the full run) on connect and on every change.
- `GET /api/runs/<id>/events?after=N` → raw events, for an optional timeline.

Times are Unix seconds (float). Compute idle time on the page as `now - last_activity`, so it ticks without new data.

Run `status`: `running`, `waiting` (needs the user), `silent` (no sign of life for 2 min), `stale` (no sign of life for 30 min, probably abandoned), `done`, `failed`, `cancelled`, `paused`.
Run and task `health`: `ok`, `waiting`, `silent`, `overdue`.
Task `status`: `running`, `done`, `failed`, `skipped`, `stuck`.
Task `kind` is free text, usually `stage`, `round`, `step`, `agent`, `check`.
The tree comes from `parent` (or the `/`-separated `id`). Do not assume a fixed depth or fixed stage names.

Sample run detail (trimmed):

```json
{
  "id": "PROJ-123-20261203-230444-6d42", "status": "running", "health": "ok",
  "title": "Fix checkbox not saving", "skill": "orchestrator", "key": "PROJ-123",
  "repo": "app-backend", "branch": "fix/PROJ-123",
  "started": 1796357084.9, "ended": null, "last_activity": 1796357085.1,
  "waiting": null,
  "current": "edd/r2/review-c", "current_title": "Reviewer C",
  "summary": null, "metrics": {},
  "counts": {"running": 3, "done": 1, "failed": 0, "skipped": 0, "stuck": 0},
  "tasks": [
    {"id": "edd", "parent": null, "title": "Engineering design", "kind": "stage",
     "status": "running", "health": "ok", "started": 1796357084.9, "ended": null,
     "expect_s": null, "progress": {"done": 2, "total": 5, "unit": "rounds", "note": null},
     "metrics": {}, "summary": null, "outputs": [], "activity": 1796357085.1,
     "model": null, "account": null},
    {"id": "edd/r2", "parent": "edd", "title": "Round 2", "kind": "round",
     "status": "running", "health": "ok", "metrics": {"blockers": 4}, "...": "..."},
    {"id": "edd/r2/review-b", "parent": "edd/r2", "title": "Reviewer B", "kind": "agent",
     "status": "done", "health": "ok", "expect_s": 600, "model": "opus", "account": "company",
     "summary": "1 blocker", "...": "..."},
    {"id": "edd/r2/review-c", "parent": "edd/r2", "title": "Reviewer C", "kind": "agent",
     "status": "running", "health": "silent", "expect_s": 600, "model": "sonnet", "...": "..."}
  ],
  "logs": [{"ts": 1796357085.1, "level": "info", "msg": "reviewer B done: 1 blocker", "task": "edd/r2/review-b"}],
  "artifacts": [{"ts": 1796357085.1, "path": "/repo/docs/agora/x/outputs/edd.md", "label": "edd.md", "task": "edd"}],
  "waiting_example": {"on": "user", "reason": "EDD ready for sign-off", "since": 1796357085.1, "task": "edd"}
}
```

## Look and feel

- A developer tool that sits next to dark terminals. Dark theme first. Light theme is optional.
- Dense but calm. Monospace for ids, paths and numbers.
- Color only for meaning. One color for "needs you", one for "maybe stuck", one for "failed". Healthy and done stay neutral. Do not use color alone: add an icon or a label, so it stays clear for color-blind users.
- Status changes should be noticeable (a short highlight) but not animated all the time.
- Optional: the browser tab title shows a count of runs that need attention, such as "(2) eureka progress".

## Delivery constraints

- One self-contained `index.html` with inline CSS and plain JavaScript. No build step, no framework, no CDN. It is dropped into the server's static folder as is.
- Use `EventSource` for live updates, and reconnect after errors.
- Desktop widths 1280–2560 px first. It should still work at about 900 px.
- Include a mock mode (for example `?mock=1`) with realistic fake data covering every status and health, so the design can be reviewed without the server.
