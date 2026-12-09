---
name: progress-verify
description: Use when the eureka live progress dashboard (modules/progress, http://127.0.0.1:47821) must be verified end to end — after changing its page, server, Docker image, the progress CLI, progress-hook.sh or claude-dispatch; after merging the progress branch or running eureka-setup; or when asked "is the progress dashboard working", "test the progress UI", "why does my run not show up". Invoked as /eureka:progress-verify [offline|live]. Not for other web apps (use browser-e2e-verify).
---

# progress-verify — end-to-end check of the live progress dashboard

## Overview

The dashboard has two halves that fail in different ways:

- **The product** (page, server, image, CLI). Scripts check it against fixed scenarios. It works
  in any checkout, a worktree included. This is **offline** mode.
- **The wiring on this Mac** (the installed hook, the real data folder, the running container).
  Only a real Claude session can show it. This is **live** mode. It needs the progress code
  merged into `~/Tools/eureka-stack` and `eureka-setup` run from there.

A fake hook payload (`echo '{…}' | progress hook`) proves only the hook's code. It never proves
the hook is installed and fires. Live mode exists for that reason.

Default: run **offline**. Run **live** too when the argument says `live`, or when the user asks
whether real runs show up.

## Rules

- Seeded scenarios go to a **temp** folder, never to `~/.claude/eureka-progress`.
- Never run `progress ui up` with a temp `EUREKA_PROGRESS_DIR` or another port. `compose.yaml`
  fixes the container name, so it **replaces the real dashboard**. Use `docker_check.sh` for the image.
- Any browser step you write yourself (live mode L5) uses `modules/progress/e2e/browser.py`
  (headless Chrome over a pipe). Do not use the Playwright MCP: it writes its files into the
  session's working folder. Offline mode needs no browser code of your own: step 3 drives it.
- **SKIP is never a pass.** A step that prints `SKIP:` (no Chrome, no Docker) goes in the report
  as SKIP, with the reason. The run as a whole is then "incomplete", not "passed".
- Each Bash call starts a fresh shell. Put a step's commands in one call, or use absolute paths.
  Do not rely on `export` from an earlier call.
- In live mode, touch only the run this skill starts, and end it.

## Offline mode (any checkout)

`R` is the root of the checkout under test: a worktree before the merge, `~/Tools/eureka-stack`
after it. Use absolute `$R/…` paths in every command (the commands do not depend on the current
folder). Use the session scratchpad for evidence.

First record what you test: `git -C $R rev-parse --short HEAD` and `git -C $R status --short`.
Uncommitted changes are tested too, so the report must say they were there.

A script step passes only when all three hold: exit code 0, at least one `ok:` line, and no
`FAIL:` or `SKIP:` line. Save each step's output to a log in the scratchpad and check all three.

| # | Command | Pass when |
|---|---|---|
| 1 | `bash $R/tests/test-progress.sh` | no `FAIL:` (CLI, state rules, hook code, dispatch) |
| 2 | `bash $R/tests/test-progress-server.sh` | no `FAIL:` (API, SSE, path safety) |
| 3 | `UI_SHOTS=<scratchpad>/progress-shots bash $R/tests/test-progress-ui.sh` | no `FAIL:`, and the 20 screenshots listed below exist |
| 4 | `bash $R/modules/progress/e2e/docker_check.sh` | no `FAIL:`. It uses its own image tag, container name (`eureka-progress-verify`), port and temp data. It never stops or replaces the real `eureka-progress` container |
| 5 | Open every screenshot from step 3 with Read | the visual checks below hold |
| 6 | `docker ps -a --format '{{.Names}} {{.Status}}'` and `git -C $R status --short` | `eureka-progress-verify` is gone; the real `eureka-progress` (if it ran before) still runs with the same uptime; `git status` is the same as before step 1. The `eureka-progress:verify` image may stay: that is expected |

Step 3 writes these screenshots: `01-overview`, `02-detail-waiting`, `03-acknowledged`,
`04-live-update`, `05-reconnecting`, `06-narrow-detail` (900 px), `07-mock`, and for each theme
(`civ`, `glass`, `light`) `theme-<name>` (1440 px, detail open) and `theme-<name>-narrow` (900 px),
numbered 08 to 13. Then the board layout for each theme: `board-<name>` (1920×1080, detail open)
and `board-<name>-portrait` (1080×1920, bottom sheet open), and `board-portrait-b`, numbered 14 to
20. A missing file means that part of the browser run did not happen: report step 3
as FAIL.

**Visual checks for step 5.** The scripts already check grouping, escaping, the header height
and the panel opacity. These need eyes:

- The wait reason, stage names and status words show in full. An ellipsis on a long title or
  branch name is fine.
- Nothing overlaps: no floating element covers a row, and no badge overlaps text. Rows that
  scroll under the fixed footer are normal.
- At 1440 px the header is one row, also in `05-reconnecting`. At 900 px it may wrap.
- In `06-narrow-detail` no list text shows through the detail panel.
- Fonts load: in the Civ theme, headings use the serif display font (Cinzel), not a fallback.
  The Glass themes use the system font on purpose.
- Themes: `theme-civ` shows labels in capitals; `theme-glass` is dark and `theme-light` is light,
  both in sentence case. Every theme shows the same runs and the same groups, and text stays
  readable on its background.
- Board: 4 columns (Needs you, Running, Stuck, Done). In landscape they sit side by side. In
  portrait, Needs you is a full-width band above the other 3, and the detail is a bottom sheet
  that hides no column header. In `board-portrait-b` the 4 columns sit in one row. Card text is
  not cut off in the middle of a word.
- Status colors match meaning: blue = needs you; amber = maybe stuck (SILENT, OVERDUE and STALE
  are all amber); red = failed. Each has an icon and a word too.
- In `03-acknowledged` the failed run has left FAILED. It shows under "ENDED · LAST 24 H" with
  the word "acknowledged", and the detail offers "Move back to failed". That is the intended result.

## Live mode (after merge and eureka-setup)

Run each step from `~/Tools/eureka-stack` in this Claude session.

| # | Do | Pass when |
|---|---|---|
| L1 | `~/Tools/eureka-stack/bin/eureka-setup status` | `progress-hook.sh` is linked, and registered on PostToolUse, UserPromptSubmit, Stop and Notification in both profiles |
| L2 | `curl -s http://127.0.0.1:47821/api/health`. If it fails: `progress ui up` | `{"ok": true, …}` |
| L3 | `progress run start "progress-verify live check" --skill progress-verify --tab verify`, then any two other tool calls (for example `progress status`) | it prints a run id |
| L4 | `grep '"heartbeat"' ~/.claude/eureka-progress/runs/<id>/events.jsonl`, and compare its `session` with `echo $CLAUDE_CODE_SESSION_ID` | a heartbeat exists with this session's id. **This step proves the installed hook fires.** You wrote no heartbeat yourself |
| L5 | `python3` with `browser.py`: open `http://127.0.0.1:47821/`, wait for `#list button[data-id="<id>"]`, take a screenshot | the run shows on the real dashboard |
| L6 | End your turn here. Tell the user that the next message continues the check | — |
| L7 | Next turn: look for a `wait` event (reason "turn ended…") followed by a `resume` in the run's `events.jsonl` | both exist. **This proves Stop and UserPromptSubmit fire** |
| L8 | `progress run end --summary "live check passed"` (or `--status failed`) | the run leaves `progress ls` |

L6–L7 cross a turn boundary on purpose: the Stop hook fires only when a turn ends. If the user
does not want to wait, skip them and report L7 as not run.

**Optional L9 (costs one small model call, ask first).** `EUREKA_TASK=verify/child claude-dispatch
--model claude-haiku-5-5 <<< "Reply with: ok"` → the run gets a `verify/child` task with
`account`, a start and an end, and heartbeats from the child's own session.

## Troubleshooting a run that does not show up

| Symptom | Check |
|---|---|
| `progress` not found | outside a Claude session with the plugin, call `~/Tools/eureka-stack/bin/progress` |
| No heartbeats | L1 failed: run `eureka-setup`. Or the session was started before setup: hooks load when a session starts |
| Run is in the files but not on the page | `curl …/api/runs`. Empty → the container mounts another folder: `progress ui down && progress ui up` |
| Page stuck on "Connecting…" | `progress ui logs`. Then `curl -N …/api/stream` must print `event: runs` |
| Child task never appears | the child was not started through `claude-dispatch`, or `EUREKA_TASK` was not set |

## Report

Start with the commit tested and whether uncommitted changes were present. Then one table: step,
result (pass / FAIL / SKIP / not run), evidence. Quote every `FAIL:` line. Give the screenshot
folder as a full path. List anything you saw in step 5 that the scripts did not catch. Say which
mode ran, and why live mode was skipped if it was. The overall result is "passed" only when every
step that ran passed and none was SKIP.
