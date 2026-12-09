# Thin session, long-lasting worker

A pattern for any skill that reads a lot and also needs answers from the user. First used by
`req-clarify` (the requirement module design, section 4).

## The rule

The user's session keeps only **the procedure and the results**: which step the work is at, the
questions the user must answer, and the final report. All reading, writing and back-and-forth with
tools happen in **one worker subagent** that lives for the whole task. The session never holds code,
drafts or tool output.

| Who | Does | Keeps in its context |
|---|---|---|
| Session | starts the worker, asks the user each round, passes the answers back, shows the result | the return blocks, the user's answers, the report |
| Worker (Agent tool subagent) | reads sources and code, runs the scripts, writes every file, decides what to ask | everything it read, for the whole task |
| CLI child process (`run-model.sh`) | an independent second opinion on another model, when the skill wants one | its own run only |

## Why

The goal is a small main session, not a cheaper or better run. The session controls the flow and
sees only major results: the questions the user must answer and the final report. It does not see
each round's details or what one review said. The bar for a skill that uses the pattern: it beats a
plain prompt on quality, and it may be somewhat slower.

- **The session stays small.** A worker may read thousands of lines and make dozens of tool calls.
  None of that enters the session, so the session stays fast and cheap across many tasks (for
  example, the orchestrator running several features).
- **Nothing is read twice.** A subagent can be continued with SendMessage: it resumes from its saved
  transcript with its context intact, and the kept context comes from the prompt cache. Measured on
  2026-12-07: a subagent read a 184-line file, stopped, and later answered a detail of it from memory
  with no new tool call (context 42.4k → 42.6k tokens).
- **Only the session can ask the user.** A subagent cannot open the question dialog. So the worker
  writes its questions to a file and returns; asking in rounds fits that well.

## The contract

1. The worker ends every return with a fixed block, for example:
   ```
   STATUS: need-decisions | done | stopped
   FOLDER: <work folder>
   ROUND: <file with the questions, or none>
   ```
2. A round file holds at most 4 questions (one question-dialog call), each with a one-line reason and
   2–4 options, the recommended one first.
3. The session asks, then sends one message to the **same** worker: `Q-N: <answer>` per line.
4. State that must survive (answers, step markers) goes into files through scripts (for example
   `qledger`, `intake-state`), never only into the worker's memory.

## Limits

- A continued worker exists only inside the same Claude session. After a restart, a new worker starts
  from the files (for `req-clarify`: `--feature-dir`), and reads the code again.
- An Agent-tool subagent uses the session's account. Use a `run-model.sh` child process when the
  account or the model must differ; a child process cannot be continued between rounds.
- One worker per task. Two workers on one folder would race on its files.
