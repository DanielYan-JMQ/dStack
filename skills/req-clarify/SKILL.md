---
name: req-clarify
description: Turns a ticket, PRD, or prose request into a grounded brief, user decisions, and route. Use before design or fix. Do not use for read-only code questions or writing specs.
disable-model-invocation: true
---

# req-clarify

**Level:** bigger skill of the requirement module. It calls only scripts and its own worker. The
orchestrator calls it once per feature; a person can also run it by hand.

**Profile:** Balanced by default (`--profile fast|balanced|strict`, see `modules/profiles.md`). Runs
as a thin session with one long-lasting worker (`docs/session-worker-pattern.md`). The worker reads
the sources and code, writes every file, and decides what to ask. A second reading on another model
runs as a CLI child process per profile (`fast`: off; `balanced`: Standard/Large; `strict`: always).
This session only passes questions to the user, relays answers back, and shows the final report.

**Non-negotiable**
1. Do not read the sources or the code here. The worker does.
2. Put every question the worker returns to the user. Never answer one yourself.
3. Send each answer to the **same** worker (SendMessage), so it keeps what it has read.
4. Show the user only the questions and the final report.

Inputs: a Jira key or URL, an Azure DevOps URL, a file, or prose; `--profile fast|balanced|strict`;
`--staged <dir>`; `--feature-dir <folder>` (resume); `--reroute <folder> --reason "<fact>"`;
`--tier <size>` when the user already chose the size.

## Steps

1. **Start the worker.** Agent tool, `general-purpose`, prompt:
   `Read <this skill's folder>/worker.md and follow it. Input: <the input, word for word>. Options:
   <the options given, or none>.` Prose input goes in the prompt as given; the worker stages it.
2. **Wait** for its return. It ends with:
   ```
   STATUS: need-size | need-decisions | done | stopped
   FOLDER: <F, or none yet>
   ROUND: <path of a round file, one per line, or none>
   ```
3. **need-size / need-decisions.** Read each round file (a few short questions or an assumptions-first
   batch table). Ask them in the question dialog, one call per file, recommended option first. If the
   user picks Other or writes freeform text, drop pickers and ask one plain-text follow-up. SendMessage
   to the worker: `Answers, round <n>:` with `Q-N: <answer>` (`S-1:` for size). Go back to step 2.
4. **done / stopped.** Show the user the report above the block, as it is. Stop.

**If the worker is lost** (the session restarted), start a new one with `--feature-dir <F>`. The
ledger keeps every answer, so nothing is asked twice; the new worker reads the code again.

**If the worker fails** (no return block), show its last lines and the folder, and stop.
