# Record as you go

Any session, skill or worker can add a record. A record keeps what would otherwise live only in a
chat: a decision and its reason, the proof that something works, a lesson. Later skills read them:
a catch-up, an audit of a report, a QA check, `reflect`.

The conversation itself is copied by a hook. Do not record what was said. Record what was decided,
proven or learned.

## When to record

| Something happened | Kind | Command |
|---|---|---|
| You chose between options in a way that changes what gets built, or the user decided something | `decision` | `record add decision --what "…" --why "…" [--options "A; B"] [--decided_by user\|agent] [--evidence PRF-3]` |
| You ran something that proves or disproves a claim: tests, a probe, a drive of the app, a number check | `evidence` | `record add evidence --claim "…" --result pass\|fail [--level L4\|L5] [--command "…"] [--path FILE --copy] [--refs "CF-2, B-4"] [--story S-1] [--ac AC-3]` |
| You established a code fact that others will rely on | `fact` | `record add fact --text "…" --cite file:line [--ref CF-4] [--level L2]` |
| A question for the user or the PM was raised, or answered | `question` | `record add question --ref Q-3 --status open\|answered\|my-call\|dropped --text "…" [--answer "…"]` |
| A signed-off artifact changed | `amendment` | `record add amendment --artifact spec.md --change "…" --why "…"` |
| Something went wrong or was corrected, and a rule or skill should change | `lesson` | `record add lesson --text "…" [--applies_to skill-or-file]` |
| Worth keeping, fits no other kind | `note` | `record add note --text "…"` |

`step`, `call` and `digest` are written by tools, not by hand. `record kinds` and
`record schema KIND` print every kind and its fields.

## Rules

- **Record right after it happens**, in the same turn. A record written at the end from memory is
  less exact.
- **One record per decision or proof.** Do not bundle five decisions into one note.
- **Evidence is what ran, not what you expect.** Record a failed run as `--result fail`. Never record
  a claim as evidence when nothing was run; that is a decision or a note.
- **Point, do not paste.** Give `--path` (with `--copy` when the file is temporary) or `--command`,
  not the whole output.
- **A correction is a new record** with `--replaces <id>`. Records are never edited.
- **No secrets.** The tool replaces secret values it can see with `[redacted]`, but do not rely on it:
  name where a secret lives, never its value.
- **The context is automatic, except the feature.** The tool adds the time, the session, the progress
  run, the repo (the main repo, also from a worktree), the worktree and the branch. It finds the
  feature only when the working folder is inside `docs/agora/<feature>/`. So in a feature flow, pass
  `--feature <name>` or export `EUREKA_FEATURE=<name>` once.
- **It never stops your work.** When the record folder is not set up, `record add` prints a warning
  and exits 0. In a session with the user, set it up before you go on: follow section 1 of the
  `record` skill, then run the `record add` again. A worker or headless run with no user goes on and
  reports the warning in its result. A usage mistake (unknown kind or field, a missing field) exits 2 with the reason: fix
  the call.

## Reading records

| Need | Command |
|---|---|
| Records of this feature | `record query --feature <name>` |
| Decisions of this progress run | `record query --run <id> --kind decision` |
| Evidence for one story | `record query --kind evidence --grep S-2` |
| Everything this session recorded | `record query --session <id>` |
| Where things go, and the keys a record made here would carry | `record where` |
| Past conversations about a topic | `record search "<words>"` |
