---
name: sdd-verify
description: Use to run the SDD verification stage for a feature after implementation — a 2-agent deliberation (Claude + one configurable reviewer) that independently reviews the code, cross-reads, merges, and converges on a consolidated code_review_final.md. Invoked as /eureka:sdd-verify. Triggers on "sdd verify", "final sdd code review", "run the sdd verify stage for <feature>".
---

# sdd-verify — the verification loop (A + B deliberate)

The verification stage of the spec-driven (SDD v2) suite. A **2-agent deliberation**:
**Claude (agent A)** and one configurable reviewer (**agent B**, resolved via the config cascade, via
`run-model.sh`, read-only) each review the implementation independently, then cross-read, then Claude merges
into `code_review_final.md`, then both approve. Produces the consolidated final review.

## Preconditions

- Run inside a feature after `/eureka:sdd-implement`. **Resolve the config with `resolve-config`** (on
  PATH from the plugin's `bin/`) — never read `agora.json` directly. Values cascade
  **task → project → skill default**; an empty key inherits:

  ```
  resolve-config --feature-dir docs/agora/<feature> --validate --explain
  ```

  - **`agent_a_cmd`** — MUST resolve to a Claude variant; `--validate` enforces it (exit 4), else
    STOP with an error. Agent A: independent reviewer + merger (see Roles).
  - **`agent_b_cmd`** (reviewer B, read-only).
  - **`project_dir`** + **`git_base_ref`** — the diff under review; `spec.md` / `design.md` /
    `outputs/tasks/` as the spec; `inputs/verify.md` for the
    verification focus + intentional-deviations + out-of-scope lists (do NOT re-flag those);
    `outputs/implementation_notes_final.md` + `outputs/follow_ups.md` (if present) as known state —
    inject both into each phase-1 reviewer prompt so recorded open P2s, pulled-forward deviations,
    and already-dispositioned deferrals are not re-discovered as fresh findings.
- **Suite check:** the resolved config must show `"suite": "sdd"`. If it does not, STOP: this feature
  belongs to the v1 story-based suite — use `/eureka:verify` instead.
- **Stage check:** the resolved `"stage"` must be `"verify"` (set by `/eureka:sdd-implement` when its
  selected tasks converge). If it is still `"implement"`, the implementation stage has not finished —
  finish or explicitly stop it first rather than verifying a half-implemented tree.

## Project context (injected)

Build the context slice with `build-context --rules-dir <project_rules_dir> --standards` (default
`docs/agora/context`; on PATH) — concise standards inlined; `discovery/` is NOT injected here (kept lean).
Pass it into agent A's and reviewer B's prompts. If the dir is absent, `build-context` prints nothing.

## Multi-repo working set

Same resolution as sdd-implement: `agora.json.repos` (each `{label, path, base_ref}`, `repos[0]` primary) if
non-empty, else the single `{project_dir, git_base_ref}`. Read it from `resolve-config`'s output — repo
entries with an empty `base_ref` are already filled from the resolved `git_base_ref`. The verify diff is computed **per repo**,
labeled, and inlined into A's and B's review prompts (so read-only reviewers need no cross-repo access).
`code_review_final.md` covers all repos.

## Roles — lean orchestrator + dispatched Claude subagents

- **Orchestrator = the in-session Claude** running this skill, kept **lean**. It builds the per-repo diff +
  context slice, **dispatches Claude subagents** for **agent A** and **reviewer B** through the deliberation
  (phases 1–4), collects their verdicts, enforces early-exit / the approval-round cap, and advances
  `agora.json.stage`. It holds **paths + summaries**.
- **Each worker is a native Claude subagent** in isolated context. Given its role model `agent_X_cmd`:
  - **a Claude on the session account** → reviews / merges **directly**;
  - **codex / antigravity / a different Claude account** → runs `run-model.sh --preset <agent_X_cmd>
    --prompt-file <assembled>` (read-only), then **cleans + verifies** (strip preamble; check every cited
    `file:line` against the real repo; honor `inputs/verify.md` deviations/OOS — never re-flag ratified items).
  - **writes its own artifact**: the per-reviewer drafts (`review_a_draft.md`, `review_b_draft.md`); **agent
    A** also writes the merged `outputs/code_review_final.md` (phase 3). Each snapshots to `history/`.
- Worker subagents are non-interactive; the orchestrator drives the loop + stage but persists nothing else.
- **Model per role**: a CLI-wrapping reviewer can run on a cheap Claude tier.

<!-- shared:dispatch-fallback -->
### If subagent dispatch is unavailable (fallback — NOT an equivalent)

If the Agent tool is unavailable, or the user has a standing rule against subagents, the orchestrator MAY
call `run-model.sh` directly. This is a **degraded fallback**, and taking it means the orchestrator must
also take on everything the worker subagent would have done:

- **clean + verify the raw output itself** — strip CLI preamble, and check every cited `file:line` against
  the real repo. This is the step that catches hallucinated locations; skipping it is how invented findings
  reach the artifact.
- **write the artifact** (`outputs/artifacts/<stage>/...`) and the round's `history/` snapshot.
- accept that **full drafts and reviews now occupy orchestrator context** — precisely what the worker split
  exists to prevent. Expect degradation over a long loop.

**Say so explicitly when you take this path, and do not call it equivalent to dispatching — it is not.**
**Do not ask the user to re-authorise dispatch.** Invoking this skill *is* the request for the
architecture it documents, so a standing "no subagents unless asked" preference is already satisfied —
dispatch, and simply note that you are doing so. Take this fallback only when the Agent tool is genuinely
**unavailable** (a missing capability), never as a way to honour a general preference.

## Scoped re-verify — remediation cycles (`verify_cycles` ≥ 1)

The full blind deliberation below is for **cycle 0 only**. When the resolved `verify_cycles` is
≥ 1, the tree has already been through it once and the change under test is a small remediation —
re-running two blind reviews over the whole cumulative diff mostly re-finds what was already
adjudicated. Instead, phase 1 swaps `prompts/independent.md` for **`prompts/reverify.md`** (both
reviewers), whose inputs are: the previous cycle's `code_review_final.md`, the remediation
`task-fix-NN.md` file(s), and the **fix-scoped diff** (`plan-diff --repo <path> --since
history/implement/task-fix-NN/marker.json`, per repo — if a marker is missing, say so and fall
back to the cumulative diff). For a **micro-only cycle** (verify-fix applied FIX-MICRO fixes and
composed no `task-fix-NN.md`), the closure anchors are instead the accepted micro findings recorded
in `inputs/verify.md`'s decision log, and the scoped diff comes from
`plan-diff --since history/verify-fix/micro-marker.json`. Each reviewer verdicts every named finding CLOSED/NOT CLOSED with
evidence and reviews only the fix diff for new breakage. Phases 2–4 (cross-read, merge, approval)
run unchanged over these smaller drafts. Prior-cycle findings the remediation did not name carry
into the merged doc at their recorded state — they were dispositioned in verify-fix, not re-argued
here.

## The deliberation

```
   PHASE 1 — INDEPENDENT   both review the diff BLIND (each unaware of the other):
     (cycle 0 only — verify_cycles ≥ 1 uses the scoped re-verify above)
     • A: Claude reviews  → outputs/artifacts/verify/review_a_draft.md
     • B: run-model.sh --preset <agent_b_cmd> ← prompts/independent.md → outputs/artifacts/verify/review_b_draft.md
     └─ EARLY EXIT: if BOTH approve with zero blockers → write a clean code_review_final.md, done.
        Copy every `Proof: L1`/`L2` P1 lead from either draft under its `## Needs proof` first.
        │
        ▼
   PHASE 2 — CROSS-READ     each re-reviews after reading the other's draft ← prompts/cross_read.md
                            (accept / reject / dispute theirs; keep / downgrade / WITHDRAW their own)
                            → overwrites review_a_draft.md / review_b_draft.md
        │
        ▼
   PHASE 3 — MERGE          Claude consolidates both into outputs/code_review_final.md
                            ← prompts/merge.md (dedupe; reconcile severities; note disputes; keep P0/P1/P2)
        │
        ▼
   PHASE 4 — APPROVAL LOOP  both vote on the MERGED DOCUMENT ← prompts/approve_merged.md
                            (fidelity of the merge, NOT the code); A revises on rejection; MAX 3 rounds.
                            Append BOTH post-cross-read drafts + the merged doc: "invented finding"
                            means traceable to NEITHER draft, which a voter seeing only its own
                            draft cannot check.
                            each round → history/verify/phase4-approval/round-NN/
```

Throughout: **VERIFY every cited `file:line` against the real repo** before trusting a finding
(reviewers hallucinate). Respect `inputs/verify.md` deviations/OOS — do not re-flag ratified items.

## Scoring (report both, agora-style)

- **Reviewer-blocker score** — sum P0/P1 across A + B per phase (not deduped).
- **Doc-derived score** — unique findings counted in the finished `code_review_final.md`.
- The end-of-run summary prints both so the numbers match the document.

## Outputs

Each worker subagent **writes its own** per-reviewer draft (`review_a_draft.md`, `review_b_draft.md`); the
**agent-A** subagent also writes the merged `code_review_final.md`. A subagent wrapping a read-only CLI
captures its stdout, cleans + verifies it, and writes the file. Each snapshots to `history/` and returns a
verdict; the orchestrator drives the phases but persists nothing else.

## Convergence & guards

- **Early exit** (phase 1): if BOTH A and B approve with **zero blockers**, write a clean
  `code_review_final.md` and stop.
- **Approval loop** (phase 4): both vote on the merged draft; A revises on rejection; **max 3 rounds**
  (a lower `agora.json.max_rounds` caps it further). If not both-approved after the cap, save the merged
  `code_review_final.md` as-is, note the unresolved A-vs-B disputes, and report.
- Honor `inputs/verify.md` **intentional-deviations / out-of-scope** — never re-flag ratified items.

<!-- shared:amend-path-sdd -->
## Amending an approved upstream artifact

A later stage regularly **disproves** something an earlier, already-approved artifact asserted — the
codebase scan shows an AC's premise is false, or upstream shipped something that needs a new FR.
This is the normal case, not an exception. Do **not** hand-edit the approved artifact (that destroys
the record of what the reviewers approved) and do **not** proceed on a spec you know is wrong.

Use **`amend`** (on PATH from the plugin's `bin/`). It appends to the artifact's `## Amendments`
section and marks the superseded text in place, leaving the approved body intact. `--artifact`
takes whichever approved artifact is wrong — `outputs/spec.md` or `outputs/design.md`:

```
amend --artifact outputs/spec.md --title "<what is wrong>" \
      --class correction|scope-change --raised-by "<this stage/task>" \
      --supersedes "<verbatim text being replaced>" --change "<what is true instead>" \
      --evidence "<file:line>" --impact "<downstream artifacts now stale>"
```

- **`correction`** — the artifact stated something factually wrong about the codebase. Requires
  `--evidence` (the `file:line` that disproves it). Apply it and tell the user.
- **`scope-change`** — required *behaviour* changes (an AC, a new FR, a scope boundary). That is
  the product owner's decision, not yours: `amend` **refuses** it without `--approved-by`. Ask the
  user, then record their sign-off.

Then **propagate**: state explicitly what you did about every artifact listed in `--impact`. A scope
change usually needs the affected stage re-run rather than a task patched by hand.

## Exit — where the findings go

Verify is the last *review* stage, not the end of the work: it must not terminate holding a document
full of P0s with nothing to consume them. On convergence, take exactly one of three exits and say which:

**1. Clean — `stage = done`.** `code_review_final.md` has zero P0 and zero P1. The pipeline is complete —
but if P2s remain, **recommend `/eureka:sdd-verify-fix`** to disposition them: a real run's clean exit still
carried four P2s with four different correct answers, and recommendations left in prose dead-end.

**2. Open P0/P1 — hand to `/eureka:sdd-verify-fix` (mandatory).** Do **not** compose a remediation task
here: adjudication comes first. sdd-verify-fix analyzes each finding, the **user** decides
fix / reject / ratify / defer per finding (with a recommendation + confidence), and it composes the
remediation task `outputs/tasks/task-fix-NN.md` from the **accepted** findings only, increments
`verify_cycles`, and prints the next command (`/eureka:sdd-implement --only-tasks fix-NN`). The
**cycle cap** lives there too: after 2 remediation cycles
(`verify_cycles >= 2`), another loop is not the answer — report what is open instead.

**3. Disputed findings, or fixes that would change required behaviour** — also `/eureka:sdd-verify-fix`:
its judgment-call lane exists precisely for disputes, and behaviour changes route through
`amend --class scope-change` there with the user's sign-off.

**Never** advance to `done` with open P0/P1, and never rewrite findings away to reach it.

### Next step

Whichever of the three exits above applies, PRINT the exact next command to the user (with the
real feature name) — do not leave it in prose only:
- **Any findings at all** (open P0/P1, a clean exit with leftover P2s or a non-empty `## Needs proof`,
  or disputed findings) →
  `/eureka:sdd-verify-fix <feature>`.
- **A fully clean exit — zero findings of any severity** → tell the user the feature is done, and
  remind them to review the diff and commit it themselves (this stage never commits).

## Reviewer-output hygiene

B runs read-only (A is the in-session orchestrator, or a spawned Claude). Strip CLI preamble from B's
stdout, then slice by phase:

| Phase | Prompt | Slice from | Tail |
|---|---|---|---|
| 1 independent | `prompts/independent.md` | `## Verify Review` | `VERDICT:` / `BLOCKERS:` (P0 + P1 at L3+) |
| 2 cross-read | `prompts/cross_read.md` | `## Verify Review` | `VERDICT:` / `BLOCKERS:` (P0 + P1 at L3+) |
| 4 approval | `prompts/approve_merged.md` | `## Verify Approval` | `VERDICT:` / `BLOCKERS:` (**document** defects) |

If the anchors are missing, re-run once (else treat the round as NEEDS REVISION — never silent-approve).
Save the cleaned per-reviewer drafts (`review_a_draft.md`, `review_b_draft.md`); keep raw in the phase's
`history/` snapshot.

**Phase-4 blocker counts are not code findings.** A faithful `code_review_final.md` still lists P0 code
findings; those must not be read as approval blockers, or the loop can never converge. A phase-4
`BLOCKERS: <n>` counts defects in the *document* (lost / invented / mis-severity / re-flagged-ratified
findings, unresolvable citations, disputes recorded as settled).
- **Proof levels.** A P0, P1 or blocker with no `Proof: L<n>`: re-run that reviewer once, reminding it of
  the "Proof level" block. Still missing: count the finding (fail closed) and say so in the round
  summary. A P1 or blocker at L1–L2 is a lead: it does not block, and goes to the follow-ups at sign-off.

<!-- shared:reviewer-stats -->
### Check the reviewers are actually reviewing

At convergence (and at the end of the stage), run:

```
reviewer-stats --feature-dir docs/agora/<feature>
```

It reads the reviews already on disk — no extra model calls — and flags a reviewer that raised **zero
blockers** while **approving artifacts the other reviewer blocked**. That reviewer is not adding
information, and "both approved" then means one reviewer approved. Surface the warning to the user and
recommend a stronger model for that role; do **not** treat a rubber-stamp approval as convergence
evidence. An empty or unparseable review is never an approval.

<!-- shared:backgrounding -->
### Long model calls must not run in a capped foreground

A big review can take many minutes, and a
harness that caps foreground commands (Claude Code caps Bash at 10 minutes) will kill it mid-flight,
leaving a truncated or 0-byte artifact. Dispatch long calls in the background and poll, and give
`run-model.sh --timeout` a value below the point you would give up. `run-model.sh` enforces that
timeout itself (killing the whole process tree) and exits **124** on a kill and **6** on empty output —
neither is a verdict. Never record a killed or empty call as an approval; re-run it.

<!-- shared:completion-evidence -->
## Evidence before claims

Adapted from `superpowers:verification-before-completion` and `superpowers:executing-plans`:

```
If you have not run the verification command in this message, you cannot claim it passes.
```

A diff that looks right is not evidence. Neither is a test that was run two steps ago, on different
code, nor a suite someone else reported green.

Before reporting a task, a step or a stage complete, all of these must hold **with output you read
in this session**:

- the test command the brief names was actually run here, and you read what it printed
- that run passed. **A failing run records nothing** — the work is in progress, not complete
- every expectation the brief states was compared against real output, not assumed from the change
- every deviation from the brief is recorded with its reason

If any line is missing, name which one and report the work as **in progress**. Rounding a partial
result up to complete is worse than stopping, because nobody returns to check a thing already marked
done.

<!-- shared:converging-rounds -->
## Making rounds converge instead of repeat

A review loop goes endless for one reason: **every round is allowed to be a first round.** The
reviewer looks at the whole artifact again, finds things it did not mention before, and the author
answers by adding text — so the artifact grows, the new text gives the next round more to find, and
the blocker count never falls. A real run went 6 → 6 → 4 blockers across three rounds while the
draft grew from 264 to 345 lines, and stopped only when a human killed it.

Three rules end that. They cost nothing and they apply to every stage with a reviewer.

**1. Round 1 is the only round that may find new things.**
Tell the reviewer its round number. Round 1: find everything, this is your one pass over the whole
artifact. **Round 2 and after: check only whether your OWN prior findings were addressed.** Anything
new you notice is written under `### Late observations` and goes to follow-ups — it is not a blocker
and it does not gate this stage. A finding that genuinely blocks shipping is rare enough to be worth
saying so explicitly; everything else can wait for the next stage, which will see the same code.

**2. A revision that grows the artifact is not a revision.**
Tell the author: a finding is usually answered by **deleting an over-claim, narrowing a scope, or
correcting a fact** — not by appending a qualification. Report the line count before and after. If
the artifact grew and the blocker count did not fall, say so plainly and stop the stage: the loop is
bloating, and another round makes it worse.

**3. Count, do not judge.**
Each finding carries a stable id (`B-3`) that survives rounds, so "fixed" is checkable rather than
asserted. Before each round, state: open blockers last round, how many the author claims fixed, how
many the reviewer confirms fixed, how many remain. Those four numbers decide whether to continue —
not an impression that progress is being made.

**Stop rules, applied mechanically:**

| Condition | Action |
|---|---|
| Blockers do not **net-decrease** between two consecutive rounds | stop the stage, report the counts |
| **Round 3** ends without convergence | stop the stage |
| The artifact grew while blockers held level | stop; name it as bloat |
| A reviewer raises a blocker it could have raised in round 1 | accept it this once, record that the round-1 pass was incomplete |

Stopping is a result, not a failure. It hands a human a short, specific question — which is cheaper
than a fourth round that produces a longer artifact and the same four blockers.

## Artifacts

- `outputs/code_review_final.md` — the deliverable.
- `outputs/artifacts/verify/{review_a_draft.md,review_b_draft.md}` — per-reviewer drafts (keep line numbers/quotes).
- `history/verify/{phase1-independent,phase2-cross-review,phase3-merge,phase4-approval/round-NN}/` — permanent record.

## TODO — owner input pending

- **Dispute policy** — how a disputed finding should be escalated beyond "a human decides"
  (early exit, the 3-round approval cap and the 2-cycle remediation cap are specified above).
- **Scoring** — exact reviewer-blocker vs doc-derived counting.
- **Memory** — cross-run memory (deferred suite-wide).
