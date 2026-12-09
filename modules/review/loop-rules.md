# The review loop

The procedure a bigger skill follows to review a target until it passes. Its small skills are
`review-round` (one round of outside review) and `doc-write mode: revise` (the author answers). The
`ledger` script keeps the findings from round to round. Used by `doc-compose` (`loop:N`), and by the
flow stages as they move to the review module (`docs/review-module-design.md` §15).

## Steps

1. **Round numbers.** Round N is the Nth time the target goes to review. Everything between two
   reviews (the author's fix, a question pass, a mechanical bounce) belongs to the next round's
   folder: the answers to round 1 are in `round-02/changes.md`.
2. **Mechanical checks first.** Run the target's scripts (`doc-store check`, `doc-check`,
   `prd-trace`, `plan-graph`) before any model. A failure goes back to the author without a review.
   It counts toward `max_rounds`, so the loop cannot run forever.
3. **Review:** `review-round` with the step's lens and reviewers, `round` N.
4. `GATE: pass` → stop and go to the sign-off.
5. **Questions.** `question` findings go to the question ledger (`qledger add --origin <finding
   id>`). The bigger skill asks them in rounds of at most 4 in the question dialog, its
   recommendation first, and records each answer with `qledger answer`; the answers go to the author.
6. **The author answers** the open findings and writes `<stage_dir>/round-(N+1)/changes.md`:
   - a document of a type `doc-write` knows (brief, spec, prd, edd, guide, system, digest):
     `doc-write mode: revise`;
   - stories, a design, a plan: the stage's own author, until the type is in the document module;
   - code: the stage's builder.
7. **Next round:** `review-round` with `round` N+1. Only round 1 is a full review. Round N+1 checks
   the open findings and the delta, and only reviewers with an open P0, P1 or question run again
   (`review-prep` skips the others). There is no fixed round count: the loop ends on the stop rules.
8. **Stop rules,** checked after each round:
   - the gate passes;
   - `max_rounds` is reached (the setting; default 5; `doc-compose loop:N` sets it to N);
   - the receipt names an `escalate` id;
   - `STAGNATION: yes`: the gating count did not go down over the last 2 review rounds. With a cap of
     5 it can fire from round 3; with a cap of 3 or less it never fires before the cap.
9. **A stop that is not a pass.** The bigger skill shows the open findings and asks one question
   with three answers:

   > The review stopped at round <n> with <k> open findings (<ids>). How do you want to go on?
   > - **Another round**: the author fixes them and the reviewers check again.
   > - **Accept as follow-ups**: sign off now; the findings go to the follow-ups.
   > - **Stop**: leave the target as it is, not signed off.

   Escalated disputes are asked one by one. The answer goes into
   `<stage_dir>/round-NN/decisions.md` as `- [<id>] USER-WITHDRAWN — <note>` or
   `- [<id>] USER-KEEP — <note>`.
10. **Late findings.** A new non-gating finding after a reviewer's first review (`late-minor` in the
    receipt) goes to `outputs/follow_ups.md`, or for a stand-alone doc to
    `<stage_dir>/follow_ups.md` and the report. It never goes to the author.

## A loop that runs in a subagent

A bigger skill started from the main chat runs its loop in one subagent, so the long reviews stay out
of the chat. Everything that needs the user goes back to the main chat: `question` findings and
`NEEDS-USER` lines (step 5), a re-scout (a finding proves a scout fact wrong; only the main chat can
start scouts), and a stop that is not a pass (step 9).

The subagent writes all state to disk first, then returns `RESULT: needs input (questions | re-scout
| stop)` with the ids. The main chat asks, records the answers (`qledger`, `decisions.md`), starts any
scout, and then continues the loop: the same subagent through `SendMessage`, or, when that fails, a
new loop subagent.

**Resume rule.** A loop always continues from the newest round folder in the stage dir and the
ledger, never from memory. So a new subagent picks up where the old one stopped: the next round is
one more than the newest `round-NN` that has a `status.json`.

## Other uses

- **Builder check** (a brief, a Small spec, a Quick task): one `review-round lens: builder`. Its
  questions go to the question ledger (`qledger add`), and the bigger skill asks them. No loop.
- **A pair review** (`doc-compose pair`): one `review-round`, no fix.
- **`already_checked`** is only for a new run on a target reviewed in an earlier run: the `DISPUTED`
  lines of every `changes.md` of that run. Inside a run, a rejected finding is a `DISPUTED` line that
  the reviewer's packet already carries.
