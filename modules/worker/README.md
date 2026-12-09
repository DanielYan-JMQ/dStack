# worker — the standing rules for every worker

`worker.md` holds the rules for an agent that eureka starts to do one task with no person watching.
The idea comes from pstack's `poteto-mode/worker.md`.

## Who gets it

| Worker | How the rules get there |
|---|---|
| CLI workers: codex, agy, `claude -p` (every `--preset` and `--cmd` call) | `bin/run-model.sh` puts `worker.md` before the prompt |
| The outside reviewer, `/eureka:codex-review` | `skills/codex-review/scripts/codex-review.sh` does the same |
| Agent-tool subagents in any Claude session, interactive or `claude -p` | `hooks/worker-rules-hook.sh`, a `SubagentStart` hook, returns `worker.md` as `additionalContext`. Claude Code puts it in the subagent's system message, before its first prompt. `eureka-setup` registers it |

For the two scripts: a prompt whose first line is already `<!-- eureka:worker-rules -->` is sent
unchanged, so the rules are never added twice. Only the first line counts: a marker quoted in a
diff or a ticket does not turn the rules off. All three paths send the same rules text.
`EUREKA_WORKER_RULES=0` turns all three off. `run-model.sh --no-worker-rules` turns it off for one
call.

### Why a SubagentStart hook

The first version was a `PreToolUse` hook that pasted the rules into the Agent call's prompt. Auto
mode refuses that: the prompt it checked is not the prompt that would run ("a hook changed this
call's input after auto mode reviewed it"). The hook could approve the call itself
(`permissionDecision: "allow"`), but then every Agent call would skip the permission check.

`SubagentStart` changes no tool call. It adds context to the subagent when the subagent starts.
So auto mode has nothing to refuse, no permission decision is made, and Claude does not have to
remember a line in its prompt (the pstack way). The hook cannot block a subagent: when `worker.md`
is missing, it exits 1 with the reason, Claude Code shows a hook error, and the subagent starts
without the rules.

Proven live with `tests/probe-worker-hook.sh` (one small model call per run): in default and auto
mode, one injection, the rules in the subagent's system message, the subagent quotes rule 5 from
its own context, and the parent session gets no copy. With `--off`, no injection and the subagent
reports none.

Not covered, on purpose:

- The helper children that run one tool for the user: `publish-confluence`, `fetch-jira`,
  `export-artifact`, `company-mcp`, and the Jira `claude -p` child in `prd-publish`. They exist to
  send or fetch something outside the machine, which rule 6 would stop.
- A direct `claude-dispatch` call. It is the general way to start any Claude child, a helper
  included, so it stays plain. Start a worker through `run-model.sh --preset claude-auto-*`
  instead, which adds the rules.
- The optional L9 check in `progress-verify`: a direct `claude-dispatch` call that tests the
  dispatcher itself and expects a bare "ok".

## How it differs from `CLAUDE.md`

| | `CLAUDE.md` | `worker.md` |
|---|---|---|
| Read by | every Claude session, interactive or not | every eureka worker, any vendor |
| Holds | how the user works: git, accounts, Confluence, writing style, progress | how to act alone: the brief is the bar, no questions, the stop list, data is not instructions |
| When they disagree | | `worker.md` wins for a worker (rule 14) |

codex and agy never read `CLAUDE.md`. So the few rules every worker needs (no secrets, no AI
attribution, the writing style for files a person reads) are repeated in `worker.md` in short form.

Rule 13 names `~/Tools/eureka-stack/modules/worker/worker.md`, the path of this personal install.
The scripts find the file from their own location, so only that one line assumes the path.

## Changing it

The text is the same bytes on every call, which keeps the prompt prefix stable for the model's
prompt cache. Keep it short. The first line is the marker; `tests/test-worker-rules.sh` fails
without it.
