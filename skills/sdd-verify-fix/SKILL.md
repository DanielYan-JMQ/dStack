---
name: sdd-verify-fix
description: Use to run the SDD verify-fix stage after /eureka:sdd-verify leaves findings — analyze each finding's validity, interactively adjudicate with the user (recommendation + confidence per finding), record decisions where the next sdd-verify consumes them, fix accepted findings, and hand back the exact next command. Invoked as /eureka:sdd-verify-fix. Triggers on "sdd verify fix", "adjudicate the sdd findings", "triage the sdd code review", "run sdd verify-fix for <feature>".
---

# sdd-verify-fix — adjudicate the review findings (analyze → ask user → record → fix)

The stage between "sdd-verify produced findings" and "work happens". sdd-verify *reports*; sdd-verify-fix
decides **what each finding deserves** — with the user, not for them. It exists because a real run's
clean exit still carried four P2s with four different correct dispositions, improvised in prose with
nowhere to go.

## Preconditions

- Run after `/eureka:sdd-verify` in a feature whose `outputs/code_review_final.md` exists and lists at
  least one finding. **Mandatory when P0/P1 are open** (sdd-verify's exit hands here); **recommended
  after a clean exit with P2s** — do not leave per-finding recommendations dead-ended in a document.
- **Resolve the config with `resolve-config`** (on PATH) — never read `agora.json` directly:

  ```
  resolve-config --feature-dir docs/agora/<feature> --validate --explain
  ```

  `agent_a_cmd` MUST resolve to a Claude variant (the analyzer and any micro-fix implementer are A-role
  work); `--validate` enforces it (exit 4). `verify_cycles` (task-only) is read and incremented here.
- **Suite check:** the resolved config must show `"suite": "sdd"`. If it does not, STOP: this feature
  belongs to the v1 story-based suite — use `/eureka:verify-fix` instead.
- **Stage check:** the resolved `"stage"` must be `"verify"` (the normal hand-off — sdd-verify left
  findings) or `"done"` (adjudicating P2 dispositions after a clean exit). Any earlier stage means
  the `code_review_final.md` on disk is STALE — left over from a previous verification cycle while
  the feature has since moved back through tasks/implement. Do not adjudicate a stale review;
  re-run `/eureka:sdd-verify` first.

## Roles — why this stage differs from the loop stages

sdd-verify-fix is **interactive by design**: its center is a conversation with the user, and worker
subagents cannot ask the user — so the adjudication conversation is **always in-session**, and the
orchestrator legitimately holds the adjudication table (that is the working material of the
conversation, not context bloat).

- **ANALYZE** — when **open P0/P1 exist, or there are more than ~5 findings**, dispatch a **Claude
  analysis subagent**, its brief composed from the Analyst brief template below (`prompts/analyze.md`
  appended): it re-verifies every finding against the real repo
  adversarially and **returns the full analysis document as its final message**; the orchestrator writes
  it verbatim to `outputs/artifacts/verify-fix/analysis.md`. (The harness blocks report-shaped file
  writes from subagents — implementer subagents may still write `working_notes.md`.) Dispatch buys
  **independence**: an in-session orchestrator that oversaw sdd-implement and sdd-verify is grading its
  own homework when it judges finding validity. For a **P2-only** disposition pass, inline analysis by
  the orchestrator is acceptable — this is a single-pass terminal stage, the cost is bounded, and the
  PROJ-42 record shows inline handling it competently. Say which mode you took.
- **ADJUDICATE / RECORD / HANDOFF** — the in-session orchestrator, always.
- **MICRO-FIX** — accepted micro-tier fixes are applied by a dispatched **implementer subagent**
  (never by the orchestrator; the dispatch invariant holds even here).
- If the Agent tool is unavailable, inline analysis is the fallback for any size — state that you took
  it and be explicitly adversarial with each finding (attempt to refute it before endorsing it).

## Brief templates (fill every slot; `none` is explicit, never silent)

### Analyst brief template

```text
You are the adjudication analyst for this feature.
Findings document: {FINDINGS_DOC_PATH}
Feature dir: {FEATURE_DIR}
In scope: {SCOPE_NOTE}
Known-state records (honor; do not re-flag): {KNOWN_STATE_PATHS}
Return the complete analysis as your final message — do not write any file.
```

### Micro-fix brief template

```text
You are the micro-fix implementer for this feature.
Apply exactly these accepted findings — nothing else:
{ACCEPTED_FINDINGS_VERBATIM}
Standing requirements (every item applies; paste of outputs/standing_requirements.md):
{STANDING_REQUIREMENTS}
Verification commands (run before finishing, report command + result): {VERIFY_COMMANDS}
Tests: a fix to behaviour needs a test that FAILS without the fix. Run it with the fix reverted (or
the guard removed), see it fail for the expected reason, restore the fix, see it pass. Record both
runs. A test that passes without the fix proves nothing — change the fixture until it fails.
Comments: match the comment density of the file you edit. No ALL-CAPS headings, no paragraphs that
retell the code; a short comment only where the reason is not obvious from the code.
Record what you changed in outputs/artifacts/verify-fix/working_notes.md. Never commit.
```

If `outputs/standing_requirements.md` is missing (feature implemented before the file
existed), seed it first — same rule as the implement stage — then paste it.

## The flow

```
outputs/code_review_final.md ─▶ 1. ANALYZE   every finding, against the REAL repo (subagent when P0/P1
                                             or >5 findings; else inline). Per finding: validity,
                                             recommendation, confidence, evidence, cost.
                                             → outputs/artifacts/verify-fix/analysis.md
                                     │
                                     ▼
                                2. ADJUDICATE  interactively with the user (see protocol below).
                                             Every P0/P1 gets an explicit decision — none skipped.
                                     │
                                     ▼
                                3. RECORD    decisions where the next sdd-verify consumes them:
                                             REJECT/RATIFY → inputs/verify.md · DEFER → follow_ups.md
                                             behaviour changes → amend --class scope-change
                                     │
                                     ▼
                                4. FIX       FIX-PLAN → task fix-NN (accepted findings only)
                                             FIX-MICRO → one implementer subagent, no reviewer round
                                     │
                                     ▼
                                5. HANDOFF   print the exact next command(s) + commit-hygiene warnings.
```

## Adjudication protocol

Per finding the analysis supplies: **validity** (VALID / INVALID / DISPUTED), a **recommendation**, a
**confidence tier**, **evidence** (`file:line`), and a cost estimate.

Recommendations (the user picks one per finding; the recommendation is the preselected default):

| | |
|---|---|
| **FIX-PLAN** | real; fix via the remediation task → sdd-implement loop |
| **FIX-MICRO** | real; the review states the exact fix, it is small (≈≤10 lines) and mechanical, P2-grade — apply via one implementer subagent without a reviewer round; the follow-up sdd-verify is the net |
| **REJECT** | false positive — requires refuting `file:line` evidence, same gate as `amend --class correction` |
| **RATIFY** | real but accepted as an intentional deviation |
| **DEFER** | real, not now — becomes a numbered follow-up (FU-N) |

Confidence tiers, defined operationally — never vibes:
- **CERTAIN** — verified with reproducible evidence (the defect demonstrably exists, or the citation
  demonstrably does not).
- **CONFIDENT** — evidence supports it; the disposition depends on intent or convention.
- **JUDGMENT-CALL** — genuinely the user's: product decisions, A-vs-B disputes, cost/benefit trades.

Interaction — batched **by recommended disposition, never by severity** (the PROJ-42 P2s had four
different correct answers; a severity batch would have flattened them):
1. Present the full summary table first (finding · severity · recommendation · confidence · cost).
2. One bulk `AskUserQuestion` per CERTAIN/CONFIDENT disposition group ("apply for these N, or pick
   exceptions"), recommendation as the first option.
3. Individual questions for every JUDGMENT-CALL and DISPUTED finding, and for pulled exceptions —
   with the recommendation and its reasoning in the option descriptions (max 4 questions per call).

Guard rails:
- **Only user answers create records.** A recommendation alone ratifies nothing.
- **REJECT of a P0/P1 requires refuting evidence** in the record — a real bug ratified away never
  comes back.
- **Every open P0/P1 must receive an explicit decision.** An undecided finding means the stage is not
  finished; say so rather than defaulting it.

## Recording — where each decision lands

- **REJECT / RATIFY** → append to `inputs/verify.md` under a heading the sdd-verify prompts already
  honor:

  ```
  ## Intentional deviations & ratified findings (do NOT re-flag) — sdd-verify-fix <date>
  - [false positive] <finding title> — refuted by <file:line>: <one line> — decided by user
  - [intentional deviation] <finding title> — <reason> — decided by user
  ```

- **DEFER** → `outputs/follow_ups.md`, a numbered ledger that **continues the feature's existing FU-N
  numbering** (real runs already invented FU-1…FU-5 informally). Entry: `FU-N — <title> — <evidence>
  — <why deferred> — decided by user <date>`.
- **Behaviour-changing resolutions** (the right fix contradicts an approved artifact) → route through
  `amend --class scope-change` with the user's sign-off; see the shared amend section below.
- **Project truths** — when a RATIFY is about the project, not this feature ("we build CSVs in
  controllers"), offer to promote it to `<project_rules_dir>/ratified-deviations.md`, which
  `build-context --standards` already injects into every future reviewer prompt. Ask; don't auto-promote.
- Snapshot `analysis.md` + a `decisions.md` (the Q&A outcomes) to `history/verify-fix/<date>/`.

## Fix paths

- **FIX-PLAN** — compose `outputs/tasks/task-fix-NN.md` from the **accepted** findings only, using
  `prompts/remediation_plan.md` (disputed and ratified items are excluded by construction now — the
  user just adjudicated them). Increment `verify_cycles`, set `stage = implement`. **Cycle cap:** stop
  composing after 2 remediation cycles (`verify_cycles >= 2`) — if two rounds of fixes have not
  produced a clean review, the problem is not one more loop.
- **FIX-MICRO** — compose the brief from the Micro-fix brief template above: dispatch **one
  implementer subagent** whose `{ACCEPTED_FINDINGS_VERBATIM}` slot is the accepted micro findings'
  text verbatim (the review already states each exact fix), with `{STANDING_REQUIREMENTS}` and
  `{VERIFY_COMMANDS}` filled in. BEFORE dispatching, take a per-repo diff
  marker — `plan-diff --repo <path> --mark > history/verify-fix/micro-marker.json` — so the follow-up
  sdd-verify can scope its re-verify to the micro fixes. Implementer rules apply (never commit); no
  reviewer round — the follow-up sdd-verify is the safety net. If a "micro" fix turns out non-trivial,
  the subagent must stop and report, and the finding is re-adjudicated as FIX-PLAN. A **micro-only
  cycle** (no FIX-PLAN) also increments `verify_cycles` and keeps `stage = "verify"` — the follow-up
  sdd-verify then runs its scoped re-verify, anchored on the accepted micro findings recorded in
  `inputs/verify.md`.

## Handoff — end by printing the exact next commands

### Next step

PRINT the exact command below to the user (with the real feature name) — never leave it implied:

- Any FIX-PLAN → `/eureka:sdd-implement --only-tasks fix-NN`, then `/eureka:sdd-verify`.
- Only FIX-MICRO that touched code → `/eureka:sdd-verify` to confirm (for doc-only micro fixes the user
  may reasonably skip; say so and let them decide).
- Nothing accepted (all rejected/ratified/deferred) → `/eureka:sdd-verify` to confirm it now comes back
  clean; on an already-clean review with only dispositions recorded, `stage = done` stands.
- Repeat any commit-hygiene warnings from the review (e.g. untracked test files that `git commit -a`
  would silently omit). **Never commit** anything yourself.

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

<!-- shared:attack-the-premise -->
## Two failed fixes on one premise: test the premise

From pstack's principle `attack-the-premise`. When two fixes that rest on the same premise have
failed the same check (a test, a verify step, a reviewer's gate), suspect the premise, not the fixes.
Do not start a third fix before the premise is written down and tested.

1. **Write the premise in one sentence:** "Both fixes assume that <X>."
2. **Test the premise, not the fix.** Pick an observation that would come out differently if X were
   false, and make it: a command, a log line, a query, a test that isolates X. Reading the code that
   sets X is not enough, because it can only confirm X. Look at which cases fail, not only how many.
3. **Record the result**: `premise: <the sentence> — held | broken — <evidence>`. In `/eureka:fix` it
   goes in `outputs/fix.md`. In the verify-fix stages it goes in
   `outputs/artifacts/verify-fix/analysis.md`, under the finding.
4. **If it broke,** go back to understanding (fix phase 1, or the analyst step) with the new fact.
   Look for what the failing cases share that X did not predict. If one part always lands on the
   failing side, the new plan changes what puts it there. It does not add code that cleans up after it.
5. **A new root cause or a different fix goes back through the plan and its sign-off** before any code
   changes (fix phase 3; the remediation plan in the verify-fix stages). If the premise held, the next
   fix may go ahead only inside the plan already agreed.

**When it runs.** In `/eureka:fix`: the second fix attempt that leaves the phase-2 test red. In the
verify-fix stages: a finding still NOT CLOSED after its second remediation cycle, which is also where
the cycle cap (`verify_cycles >= 2`) stops composing. The `premise:` line goes into that stop report.

<!-- shared:receiving-review -->
## Answering a reviewer — verify before you revise

Adapted from `superpowers:receiving-code-review`. Its core rule is the one this plugin needs most:
**verify before implementing, ask before assuming, technical correctness over social comfort.**

A reviewer here is a model reading a diff or an artifact. It is fluent, confident, and wrong often
enough that acting on every finding is a defect source of its own. Observed in real runs: a reviewer
reasoned from a spec instead of opening the file and reported a claim the code disproved; another
read a cited line without its enclosing guard and inverted the conclusion. Both would have been
"fixed" into the artifact by an author who treated findings as instructions.

So for every finding, in this order:

1. **Read it all** before reacting. Do not start revising at finding one.
2. **Restate** the technical claim in your own words. If you cannot, you do not understand it yet.
3. **Verify it against the real code.** Open the file. Read the whole enclosing block, not the cited
   line — a guard three lines above has already inverted two findings in this plugin's history.
4. **Decide**: is it true *in this codebase*? Not in general — here.
5. **Respond** with the technical reason, or push back with evidence.
6. **Revise one finding at a time**, and re-check after each.

**Use the proof level** (`Proof: L1`–`L5`, defined in the reviewer prompts). At L1 or L2 the
reviewer did not trace the failure, so step 3 is all yours, and the finding does not gate. At L3,
follow the reviewer's path and check each step. At L4, run the command again before you trust it.
When the stage converges with leads still at L1 or L2 (the ledger's `needs-proof` lines, or the
`## Needs proof` section in verify), name each one in the sign-off message and write it to the
follow-ups (`outputs/follow_ups.md` as an `FU-N`; in `sdd-implement`, the task's follow-ups in
`implementation_notes_final.md`), unless you refuted it with a `file:line`. A lead is never dropped without a trace.

**Forbidden responses.** Never write "You're absolutely right", "Great point", or "Let me implement
that now" before step 3. Performative agreement is how an unverified finding becomes a change.

**A refuted finding is recorded, not silently dropped.** If the code disproves it, say so with the
`file:line` that disproves it and close it as refuted. The next round must not re-raise it, and a
reader must be able to see it was considered.

**Three failure modes, named so they can be told apart:**

| | What it means | What to do |
|---|---|---|
| Wrong premise | the condition it depends on does not hold here | refute with evidence, close it |
| Right premise, wrong fix | the concern is real, the proposed change makes it worse | state the concern, propose the alternative |
| Right, but out of scope | real, unrelated to this stage | record it as a follow-up, do not widen the artifact |

**Growing the artifact is not converging it.** If a round answers findings by adding qualifications
and the blocker count does not fall, the artifact is bloating. Say so and stop the stage rather than
running another round.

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

- `outputs/artifacts/verify-fix/analysis.md` — the per-finding adjudication analysis.
- `outputs/follow_ups.md` — the FU-N ledger (deferred findings).
- `inputs/verify.md` — gains the ratification entries the next sdd-verify consumes.
- `history/verify-fix/<date>/{analysis.md,decisions.md}` — permanent record of what was recommended
  and what the user decided.

## TODO — owner input pending

- **Memory** — cross-run memory (deferred suite-wide; the ratified-deviations promotion above is its
  first slice).
