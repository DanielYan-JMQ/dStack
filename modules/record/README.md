# record — one folder that holds all the data

`record` keeps every kind of eureka data in one local folder that you own: the conversation of every
Claude session, and typed records that skills and sessions add (decisions, evidence, facts,
findings, questions, amendments, lessons, notes). Some records also have copies in other places,
such as a feature folder, but the record folder is complete on its own. Nothing in eureka deletes or
compresses data in it on its own.

- What to record and when: [`record-as-you-go.md`](record-as-you-go.md). Skills point here.
- The kinds and their fields: [`kinds.json`](kinds.json), or `record kinds` / `record schema KIND`.
- The CLI: `record --help` (on `PATH` from the plugin's `bin/`; outside Claude Code,
  `~/Tools/eureka-stack/bin/record`).
- Design background: `docs/modules-design.md` §5.14.

## Setup

The skills `/eureka:record`, `/eureka:session-digest` and `/eureka:record-archive` do these steps
themselves when a part is missing, before the work you asked for. By hand:

1. The default folder is `~/EurekaLib`. `eureka-setup` creates it, and so does a plain `record init`.
   To use another folder, run `record init --root <folder>`. It creates the layout and writes
   `EUREKA_RECORD_ROOT=<folder>` into the eureka `.env`. The skill `/eureka:record` asks for the
   folder and runs it for you.
2. Run `eureka-setup`. It links `hooks/record-session-hook.sh` and registers it on `Stop`,
   `SessionEnd` and `SessionStart` in every Claude profile. `eureka-setup status` shows whether the
   folder and the hooks are in place.
3. Run `record session-sync --all` once. It copies the transcripts still on disk. Claude Code deletes
   transcripts after `cleanupPeriodDays` (30 by default), so older sessions are gone.

## The folder

```
<EUREKA_RECORD_ROOT>/
  README.md                                    what this folder is
  sessions/index.jsonl                         one line per session: id, title, profile, cwd, branch, times, file
  sessions/<yyyy>/<mm>/<date>_<session8>_<title>.md     the conversation of one session
  sessions/<yyyy>/<mm>/<date>_<session8>_<title>.digest.md   its digest (a later one: .digest-2.md, …)
  events/<yyyy>/<mm>.jsonl                     typed records, one JSON line each
  evidence/<yyyy>/<mm>/<PRF-N>_<file>          copies of evidence files (record add evidence --copy)
  archive/…                                    what /eureka:record-archive compressed (.gz); still read
  .state/                                      sync offsets, id counters, locks, sync.log
```

## Sessions

Every Claude session is copied, also sessions that use no eureka skill. Only the conversation is
kept.

| Kept | Dropped |
|---|---|
| your messages (`type: user`, `origin.kind: "human"`; older transcripts without `origin` use the `isMeta` flag and the wrapper tags) | thinking blocks |
| prompts you typed while the AI was working (`queued_command` attachments) | tool calls and tool output |
| slash commands you ran, as one line: `/eureka:fix PROJ-123` | subagent work (separate transcript files) |
| every `text` block of the AI's replies, also the text between tool calls | task notifications, messages from other sessions, system reminders, compaction summaries |
| images, as `[image]` | `[Image: …]` notes (`isMeta`) that come with a pasted image or a screenshot a tool read |
| | headless sessions (latest `entrypoint` `sdk-*`: `claude -p`, `claude-dispatch`), unless `--include-headless`. A headless session resumed interactively is copied from its start |

- **When it runs.** The hook runs `record hook`, which starts the copy in the background and exits at
  once. `Stop` copies the new part of the session after each turn. `SessionEnd` copies the last turn.
  `SessionStart` sweeps every transcript, for sessions where a hook did not run (another machine
  profile, a crash). A sweep with nothing new takes about 0.07 s.
- **Incremental.** `.state/sync.json` keeps a byte offset per transcript, with the file's inode and
  a hash of the whole part already read. A line still being written waits for the next run. A transcript
  that shrank, was replaced, or changed in the part already read is read again from the start.
  `--force` reads every transcript again from the start.
- **Idempotent and crash-safe.** Each message carries its transcript `uuid` in a comment
  (`<!-- id:… -->`), and every run skips the ids already in the session file. The new messages are
  written and fsynced before the offset is saved. So a crash at any point neither loses a message
  nor writes it twice. One transcript that fails (for example a read-only disk) is logged and
  skipped; its messages are copied on the next run.
- **Rewinds.** When you edit an earlier message and send it again, the transcript keeps both
  versions, and so does the copy. Both were typed by you.
- **Secrets and privacy.** Every message, title and file name goes through the same redaction as
  `doc-store write`. A secret value becomes `[redacted: <what>]`. The folder and its sub-folders are
  mode 700 and every file mode 600. Keep the folder out of iCloud, Dropbox and synced vaults: the
  records are private, and a sync conflict can break `.state/`.
- **A missing folder** (an external disk that is not mounted) is never created by the tools. They
  warn and record nothing until `record init` runs. Only `record init` and `eureka-setup` create a
  folder, the default `~/EurekaLib` included.
- **Names.** `EUREKA_RECORD_USER_LABEL` (default `User`) and `EUREKA_RECORD_AI_LABEL` (default
  `Claude`) set the speaker names. The files are for you only.
- **Errors.** The background copy writes errors to `.state/sync.log`. `record status` shows the last
  five.

## Archive

`/eureka:record-archive` is the only way to compress records, and only the user starts it (the skill
has `disable-model-invocation: true`). `record archive --older-than DAYS` lists the files and prints
a token; `--apply --token T` compresses them. The token comes only from a listing of the last hour
for the same number of days and the same list of files: when the list changed, it is refused and
the user sees the new list. So an agent cannot compress in one step by mistake. It is a guard
against accidents, not a lock: an agent that runs both steps itself still could, and the rules
forbid it.

For each file: write the `.gz`, fsync it, read it back, then (for a session) save the index with the
new path, and only then remove the live file. An existing `.gz` with other content is never
overwritten. An archive that stops at any point leaves every record readable, and the session tools
repair the index on the next read. A session that gets new messages is brought back to `sessions/`
with its digest. A message whose label is neither current label (the labels changed) stays in both `--role` views, and the view note names that label. A digest record with no `upto` (an older one) makes `--since last-digest` show the whole session. `session show --since last-digest` cuts right after the message id that the newest digest record keeps in `upto`, so nothing between two digests is lost. `--since <time>` compares the minute in each message head, which is local time with no zone: after a move to another zone, cut by digest instead. Every reader (`query`, `search`, `session show`) reads archived files. A `digest`
record keeps the path the digest had when it was written; after an archive, the file is the same
path under `archive/` with `.gz` added.

## Typed records

Every line in `events/` is one JSON object:

```json
{"id": "PRF-7", "kind": "evidence", "ts": "2026-12-05T14:02:11-05:00",
 "session_id": "18e6ba8a-…", "run_id": "20261205-…", "repo": "/Users/…/eureka-stack",
 "worktree": "/Users/…/eureka-stack-record", "branch": "feature/record", "feature": null, "agent": null,
 "claim": "SubagentStart injects the rules once", "result": "pass", "level": "L4",
 "command": "tests/probe-worker-hook.sh --mode auto", "path": "/tmp/probe.log",
 "sha256": "…", "bytes": 1832, "copy_path": "evidence/2026/12/PRF-7_probe.log"}
```

- **Ids** are a prefix per kind and one counter per prefix for the whole folder: `DEC-12`, `PRF-7`,
  `FCT-3`. Evidence uses `PRF` (proof) because `EV-N` already names cross-repo events in an EDD.
- **Context keys** come from the environment: `session_id` from `$CLAUDE_CODE_SESSION_ID`, `run_id`
  from `$EUREKA_RUN_ID` or the progress run bound to the session, `repo` (the main repo, so records
  from two worktrees of one repo join), `worktree` and `branch` from git, `feature` from
  `$EUREKA_FEATURE` or a `docs/agora/<feature>/` working folder, `agent` from `$EUREKA_AGENT`.
  `--feature`, `--run` and `--session` override them. In a feature flow, pass `--feature` or export
  `EUREKA_FEATURE`: skills usually run from the repo root.
- **Add-only.** A record is never edited. A correction is a new record with `--replaces <id>`. The
  id must exist, be of the same kind, and not be replaced already. `record query` then hides the
  old one; `--all` and `--id` show it, with "replaced by".
- **Values** are text, numbers or true/false. An object or a list is refused, so every text value
  goes through the redaction.
- **Validation.** An unknown kind or field, a missing required field, or a value outside a kind's
  list exits 2 with the reason. A missing record folder prints a warning and exits 0, so a skill
  never stops because the folder is not set up.

## Module contract

| Field | Value |
|---|---|
| **Abilities** | store (`record add`), query (`record query`), describe (`record where`, `kinds`, `schema`, `status`), session capture (`record session-sync`, the hook), session read (`record sessions`, `session show` with `--role` and `--since`, `session outline`, `session path`, `search`), session digest (skill `/eureka:session-digest`), archive (skill `/eureka:record-archive`, user only), setup (`record init`, `eureka-setup`, skill `/eureka:record`) |
| **Inputs** | Claude Code transcripts under `<config dir>/projects/*/<uuid>.jsonl`; `record add` calls |
| **Outputs** | files under `EUREKA_RECORD_ROOT` only; the id of each new record on stdout. `record init --root` also writes one line in the eureka `.env` |
| **Records** | writes every kind; reads every kind |
| **Settings** | `EUREKA_RECORD_ROOT` (required for any write), `EUREKA_RECORD=0` (turns the hook off), `EUREKA_RECORD_INCLUDE_HEADLESS=1`, `EUREKA_RECORD_USER_LABEL`, `EUREKA_RECORD_AI_LABEL`, `EUREKA_RECORD_CLAUDE_DIRS` |
| **Mechanical checks** | `kinds.json` validation on every `record add`; redaction on every write |
| **Stops** | none. Usage mistakes exit 2; a missing folder exits 0 with a warning; the hook always exits 0 |
| **Tests** | `tests/test-record.sh` (offline, in `tests/run.sh`) |

## Not built yet

These belong to later phases of `docs/modules-design.md`:

- `progress` writing `step` records, and `run-model.sh` writing `call` records.
- `ledger`, `qledger` and `amend` writing `finding`, `question` and `amendment` records.
- The `prove` module writing `evidence`, and a catch-up skill reading the records (idea 10).
- Copies of a feature's records into its feature folder when the flow ends.
