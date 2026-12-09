---
name: verify-fix
description: DEPRECATED (v1 SDLC, retired). Do NOT use for new work — use /eureka:sdd-* for one repo, /eureka:prd-* for several repos or a PM PRD. Kept only to finish features already on the v1 suite (the v1 verify-fix stage). Invoke explicitly as /eureka:verify-fix; no trigger phrases.
---

> [!warning] DEPRECATED — v1 SDLC is closed to new features
> This suite is retired. **New work uses `/eureka:sdd-*` (one repo) or `/eureka:prd-*` (several
> repos, a PM's PRD, or anything that needs publishing).** See the plugin README for the chooser.
>
> This skill is kept ONLY so features already part-way through v1 can be finished:
> run it explicitly by name, with the feature that is already on this suite. It no longer
> advertises trigger phrases, so it will not be selected automatically.
>
> To retire it completely once those features are done, delete this banner and the skill
> directory. To bring v1 back, restore the original `description:` line from git or the backup.


# verify-fix — adjudicate the review findings (analyze → ask user → record → fix)

The stage between "verify produced findings" and "work happens". Verify *reports*; verify-fix decides
**what each finding deserves** — with the user, not for them. It exists because a real run's clean exit
still carried four P2s with four different correct dispositions, improvised in prose with nowhere to go.

> **STATUS:** New stage. Design grounded in the PROJ-42 record (a clean exit whose `## Exit` section was
> an improvised proto-verify-fix with dead-ended recommendations). Not yet exercised end-to-end.

## Preconditions

- Run after `/eureka:verify` in a feature whose `outputs/code_review_final.md` exists and lists at least
  one finding. **Mandatory when P0/P1 are open** (verify's exit hands here); **recommended after a clean
  exit with P2s** — do not leave per-finding recommendations dead-ended in a document.
- **Resolve the config with `resolve-config`** (on PATH) — never read `agora.json` directly:

  ```
  resolve-config --feature-dir docs/agora/<feature> --validate --explain
  ```

  `agent_a_cmd` MUST resolve to a Claude variant (the analyzer and any micro-fix implementer are A-role
  work); `--validate` enforces it (exit 4). `verify_cycles` (task-only) is read and incremented here.

## Roles — why this stage differs from the loop stages

verify-fix is **interactive by design**: its center is a conversation with the user, and worker
subagents cannot ask the user — so the adjudication conversation is **always in-session**, and the
orchestrator legitimately holds the adjudication table (that is the working material of the
conversation, not context bloat).

- **ANALYZE** — when **open P0/P1 exist, or there are more than ~5 findings**, dispatch a **Claude
  analysis subagent**, its brief composed from the Analyst brief template below (`prompts/analyze.md`
  appended): it re-verifies every finding against the real repo
  adversarially and **returns the full analysis document as its final message**; the orchestrator writes
  it verbatim to `outputs/artifacts/verify-fix/analysis.md`. (The harness blocks report-shaped file
  writes from subagents — implementer subagents may still write `working_notes.md`.) Dispatch buys
  **independence**: an in-session orchestrator that oversaw implement and verify is grading its own
  homework when it judges finding validity. For a **P2-only** disposition pass, inline analysis by the
  orchestrator is acceptable — this is a single-pass terminal stage, the cost is bounded, and the PROJ-42
  record shows inline handling it competently. Say which mode you took.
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
Ratified decisions & FU ledger (honor; do not re-flag — inputs/verify.md, outputs/follow_ups.md): {KNOWN_STATE_PATHS}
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
                                3. RECORD    decisions where the next verify consumes them:
                                             REJECT/RATIFY → inputs/verify.md · DEFER → follow_ups.md
                                             behaviour changes → amend --class scope-change
                                     │
                                     ▼
                                4. FIX       FIX-PLAN → plan fix-NN (accepted findings only)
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
| **FIX-PLAN** | real; fix via the remediation plan → implement loop |
| **FIX-MICRO** | real; the review states the exact fix, it is small (≈≤10 lines) and mechanical, P2-grade — apply via one implementer subagent without a reviewer round; the follow-up verify is the net |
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

- **REJECT / RATIFY** → append to `inputs/verify.md` under a heading the verify prompts already honor:

  ```
  ## Intentional deviations & ratified findings (do NOT re-flag) — verify-fix <date>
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

- **FIX-PLAN** — compose `outputs/implementation_plans/story-backend-implementation-plan-fix-NN.md`
  from the **accepted** findings only, using `prompts/remediation_plan.md` (disputed and ratified items
  are excluded by construction now — the user just adjudicated them). Increment `verify_cycles`, set
  `stage = implement`. **Cycle cap:** stop composing after 2 remediation cycles (`verify_cycles >= 2`)
  — if two rounds of fixes have not produced a clean review, the problem is not one more loop.
- **FIX-MICRO** — compose the brief from the Micro-fix brief template above: dispatch **one
  implementer subagent** whose `{ACCEPTED_FINDINGS_VERBATIM}` slot is the accepted micro findings'
  text verbatim (the review already states each exact fix), with `{STANDING_REQUIREMENTS}` and
  `{VERIFY_COMMANDS}` filled in. Implementer rules apply (never commit); no reviewer round — the
  follow-up verify is the safety net. If a "micro" fix turns out non-trivial, the subagent must stop
  and report, and the finding is re-adjudicated as FIX-PLAN.

## Handoff — end by printing the exact next commands

### Next step

PRINT the exact command below to the user (with the real feature name) — never leave it implied:

- Any FIX-PLAN → `/eureka:implement --only-plans fix-NN`, then `/eureka:verify`.
- Only FIX-MICRO that touched code → `/eureka:verify` to confirm (for doc-only micro fixes the user may
  reasonably skip; say so and let them decide).
- Nothing accepted (all rejected/ratified/deferred) → `/eureka:verify` to confirm it now comes back
  clean; on an already-clean review with only dispositions recorded, `stage = done` stands.
- Repeat any commit-hygiene warnings from the review (e.g. untracked test files that `git commit -a`
  would silently omit). **Never commit** anything yourself.

<!-- shared:amend-path -->
## Amending an approved upstream artifact

A later stage regularly **disproves** something an earlier, already-approved artifact asserted — the
codebase scan shows an AC's premise is false, or upstream shipped something that needs a new story.
This is the normal case, not an exception. Do **not** hand-edit the approved artifact (that destroys
the record of what the reviewers approved) and do **not** proceed on a spec you know is wrong.

Use **`amend`** (on PATH from the plugin's `bin/`). It appends to the artifact's `## Amendments`
section and marks the superseded text in place, leaving the approved body intact:

```
amend --artifact outputs/requirements_final.md --title "<what is wrong>" \
      --class correction|scope-change --raised-by "<this stage/plan>" \
      --supersedes "<verbatim text being replaced>" --change "<what is true instead>" \
      --evidence "<file:line>" --impact "<downstream artifacts now stale>"
```

- **`correction`** — the artifact stated something factually wrong about the codebase. Requires
  `--evidence` (the `file:line` that disproves it). Apply it and tell the user.
- **`scope-change`** — required *behaviour* changes (an AC, a new story, a scope boundary). That is
  the product owner's decision, not yours: `amend` **refuses** it without `--approved-by`. Ask the
  user, then record their sign-off.

Then **propagate**: state explicitly what you did about every artifact listed in `--impact`. A scope
change usually needs the affected stage re-run rather than a plan patched by hand.

## Artifacts

- `outputs/artifacts/verify-fix/analysis.md` — the per-finding adjudication analysis.
- `outputs/follow_ups.md` — the FU-N ledger (deferred findings).
- `inputs/verify.md` — gains the ratification entries the next verify consumes.
- `history/verify-fix/<date>/{analysis.md,decisions.md}` — permanent record of what was recommended
  and what the user decided.

## TODO — owner input pending

- **Memory** — cross-run memory (deferred suite-wide; the ratified-deviations promotion above is its
  first slice).
