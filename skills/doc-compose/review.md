# doc-compose reviews — `pair`, `loop:N` and review only

Read this file only when the brief's `review` is `pair` or `loop:N`, or its `step` is `"review"`.
`orchestrator.md` in this folder holds everything else: the brief, the folder, §6 record and §7 result.
Paths that start with `modules/` or `skills/` are relative to the eureka-stack root. Quote every path.

## 5. Review: run `review-round`

`self` and `none`: skip this step (`doc-write` already ran the self-check for `self`; `none` skips it).

The reviews are the review module's: `skills/review-round/SKILL.md` (one round) and, for `loop:N`,
`modules/review/loop-rules.md` (the loop). Read both and follow them in place.

**Stage dir.** Each run that reviews gets a new one: `"<doc_dir>/_reviews/<YYYYMMDD-HHMMSS>"`, with
rounds from 1. So an old round never answers for a new one. The reviews stay with the doc;
`meta.json` `reviews` points at them (`orchestrator.md` §6).

**Source copies, once, before round 1.** Reviewers read redacted copies only, and only from
`"<workdir>/review"`, which is `ctx_dir`. Put nothing else there. First make each source a file in
`"<workdir>/review-src"`, named `S<n>-<kind>.<ext>` so the reviewer can match it to the doc's keys:
- a chat source: `doc-store chat turns --transcript "<t>" --role all --since "<since>" --until "<until>" --max-chars 4000 --redact > "<workdir>/review-src/S<n>-chat.json"`;
- a source with a `copy`: copy that file;
- another `jira`, `url` or `text` source: `"<workdir>/tmp-S<n>.md"` holds what `doc-write` fetched.
  When it is missing, make it (`fetch-jira <KEY>`; `export-artifact <link>`; `gh pr view`; fetch a
  public page; the pasted text);
- another `file` source: copy the file.

Pass these files as `context` in round 1; `review-round` redacts each into `ctx_dir`. Later rounds
pass no `context`: `ctx_dir` already holds the redacted copies, and the prompt lists what is there. A code source is a repo
(`repos`: `label=path`), read in place. Reviewers never get a raw transcript, the brief or an
unredacted source.

**Inputs for every round:** `target` `doc:<doc_file>`, `lens` `standard` (or `focus:<focus>` when
the brief has a `focus`, with the standard still passed), `reviewers` from the brief, `stage_dir`,
`standard` = `modules/document/standards/<type>/standard.md` and
`modules/document/standards/writing-rules.md`, `purpose` (who reads it and what for; for a guide:
"<user>, a non-native English speaker, uses it to understand the topic and explain it to the reader the request names"),
`languages`, `decisions`, `ctx_dir`, and `already_checked`: for a doc reviewed in an earlier run,
the `DISPUTED` lines of every `changes.md` in the stage dir that `meta.json` `reviews` names last;
else none.

`pair`: one `review-round`, `round` 1. Change nothing; report its findings.

`loop:N`: the loop of `loop-rules.md` with `max_rounds` = N:
1. `review-round` for round n.
2. `GATE: pass` → stop.
3. Stop rules (`max_rounds`, an `escalate` id, `STAGNATION: yes`) → stop; this is a stop that is not
   a pass (step 6 below).
4. Otherwise run `doc-write` with `mode` = `revise`, `findings` = the output of
   `ledger --stage-dir "<stage_dir>" packet --for author`, `round` n, `stage_dir`, `action` =
   `update`. It edits `"<workdir>/draft.md"`, writes the doc again (the old text goes to
   `_versions/`) and writes `round-(n+1)/changes.md`. Then round n+1.
5. A `NEEDS-USER` line in `changes.md` → stop the loop before the next round: write all state to
   disk and return `RESULT: needs input (questions)` with each question and its finding id (`orchestrator.md` §7).
   When the caller sends the answers, run `doc-write mode: revise` once more with `answers` = the
   caller's answers, the same `round` and `stage_dir` (it replaces only the `NEEDS-USER` lines of
   that `changes.md`), then continue at the next round.
6. **A stop that is not a pass:** return `RESULT: needs input (stop)` with the open gating findings
   (`orchestrator.md` §7). The caller asks the user the stop question of `loop-rules.md` step 9 and sends the answer:
   "another round" → continue at the next round with `max_rounds` one higher; "accept as follow-ups"
   → write the open findings to `"<stage_dir>/follow_ups.md"` and return `done`; "stop" → return
   `done` with every open finding in `Top findings`, marked `open`. Never report a loop that stopped
   with open findings as clean.

`late-minor` findings in a receipt go to `"<stage_dir>/follow_ups.md"` and the report, never to the
author. A `question` finding does not gate, so a loop can pass with one open: a stand-alone doc has no
question ledger, so put every open `question` finding (from the author packet) into `Questions for
you`, with its id. `pair` does the same.

## 8. Review only (an existing doc, after its first run)

**In the same run as the first write** (the caller sent "review only" or a follow-up change to this
subagent): `orchestrator.md` §7 deleted every `copy` and `tmp-S<n>.md`. Before `review-round` or `doc-write` reads a
source, make each `copy` again at the same path, the way `orchestrator.md` §3 made it (fetch the page; `gzip -dc` the
archived digest). Keep the sources list as it is: add no source and change no key. A follow-up change then runs `doc-write` with `changes`
and `action` = `update`, and `orchestrator.md` §6 and `orchestrator.md` §7 as usual.

Used when the brief's `step` is `"review"`, or when the caller asks this same run to "review only".
Write nothing new first.
1. If this is a new run: read the brief, and give each source its key: the keys in the doc's
   `meta.json` `sources` when it has them (the doc cites those), else `S1` … in the brief's order.
   Check that every source can be read, and fetch each `jira` and `url` source into
   `"<workdir>/tmp-S<n>.md"` (`orchestrator.md` §3 for a page that needs a sign-in) **before** `prepare`; a source that
   cannot be read → return `needs input` and write nothing. Also keep each `meta.json` source that
   the brief lacks (a digest the first run added), under its key. Run `orchestrator.md` §3 too: a page or digest that
   is already a source (same `ref`) gets its `copy` made again under its own key; a digest is added
   only when `meta.json` holds none for that session. Then `doc-store prepare --existing "<existing>"`
   gives `doc_dir` and `doc_file`. Copy the doc to `"<workdir>/draft.md"`, so loop fixes have a draft
   to edit.
2. Run §5 with the requested `review` (`pair` or `loop:N`) and `reviewers`, in a new stage dir with
   rounds from 1 (§5 "Stage dir"). A loop's revise passes run `doc-write` with `action` = `update`.
   **Resume:** when `changes` holds a stopped loop's answers with its stage dir (the caller's
   fallback after `needs input`), continue that stage dir instead, from its newest round
   (`loop-rules.md` resume rule): apply the answers as §5 step 5 or 6 says.
3. Run `orchestrator.md` §6 step 1 for the new review rounds only (`--add reviews=…`), then `orchestrator.md` §7. In the result block,
   `Doc:` says `reviewed` (pair) or `updated, old text in _versions/<file>` (loop with fixes), and
   `Check:` holds only the review part.

