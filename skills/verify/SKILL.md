---
name: verify
description: DEPRECATED (v1 SDLC, retired). Do NOT use for new work — use /eureka:sdd-* for one repo, /eureka:prd-* for several repos or a PM PRD. Kept only to finish features already on the v1 suite (the v1 verification loop). Invoke explicitly as /eureka:verify; no trigger phrases.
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


# verify — the verification loop (A + B deliberate)

Claude-native port of agora's `verify-sdlc`. A **2-agent deliberation**: **Claude (agent A)** and one
configurable reviewer (**agent B**, resolved via the config cascade, via `run-model.sh`, read-only) each review the
implementation independently, then cross-read, then Claude merges into `code_review_final.md`, then both
approve. Produces the consolidated final review.

> **STATUS:** All four phase prompts are written — `prompts/independent.md` (phase 1),
> `prompts/cross_read.md` (phase 2), `prompts/merge.md` (phase 3), `prompts/approve_merged.md`
> (phase 4) — including the P0/P1/P2 rubric, the consolidation rules, and the phase-4
> document-fidelity contract. See **TODO**.

## Preconditions

- Run inside a feature after `/eureka:implement`. **Resolve the config with `resolve-config`** (on
  PATH from the plugin's `bin/`) — never read `agora.json` directly. Values cascade
  **task → project → skill default**; an empty key inherits:

  ```
  resolve-config --feature-dir docs/agora/<feature> --validate --explain
  ```

  - **`agent_a_cmd`** — MUST resolve to a Claude variant; `--validate` enforces it (exit 4), else
    STOP with an error. Agent A: independent reviewer + merger (see Roles).
  - **`agent_b_cmd`** (reviewer B, read-only).
  - **`project_dir`** + **`git_base_ref`** — the diff under review; `requirements_final.md` /
    `tech_design_final.md` / `implementation_plans/` as the spec; `inputs/verify.md` for the
    verification focus + intentional-deviations + out-of-scope lists (do NOT re-flag those).

## Project context (injected)

Build the context slice with `build-context --rules-dir <project_rules_dir> --standards` (default
`docs/agora/context`; on PATH) — concise standards inlined; `discovery/` is NOT injected here (kept lean).
Pass it into agent A's and reviewer B's prompts. If the dir is absent, `build-context` prints nothing.

## Multi-repo working set

Same resolution as implement: `agora.json.repos` (each `{label, path, base_ref}`, `repos[0]` primary) if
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

## The deliberation

```
   PHASE 1 — INDEPENDENT   both review the diff BLIND (each unaware of the other):
     • A: Claude reviews  → outputs/artifacts/verify/review_a_draft.md
     • B: run-model.sh --preset <agent_b_cmd> ← prompts/independent.md → outputs/artifacts/verify/review_b_draft.md
     └─ EARLY EXIT: if BOTH approve with zero blockers → write a clean code_review_final.md, done.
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

## Exit — where the findings go

Verify is the last *review* stage, not the end of the work: it must not terminate holding a document
full of P0s with nothing to consume them. On convergence, take exactly one of three exits and say which:

**1. Clean — `stage = done`.** `code_review_final.md` has zero P0 and zero P1. The SDLC is complete —
but if P2s remain, **recommend `/eureka:verify-fix`** to disposition them: a real run's clean exit still
carried four P2s with four different correct answers, and recommendations left in prose dead-end.

**2. Open P0/P1 — hand to `/eureka:verify-fix` (mandatory).** Do **not** compose a remediation plan
here: adjudication comes first. verify-fix analyzes each finding, the **user** decides
fix / reject / ratify / defer per finding (with a recommendation + confidence), and it composes the
remediation plan `fix-NN` from the **accepted** findings only, increments `verify_cycles`, and prints
the next commands. The **cycle cap** lives there too: after 2 remediation cycles
(`verify_cycles >= 2`), another loop is not the answer — report what is open instead.

**3. Disputed findings, or fixes that would change required behaviour** — also `/eureka:verify-fix`:
its judgment-call lane exists precisely for disputes, and behaviour changes route through
`amend --class scope-change` there with the user's sign-off.

**Never** advance to `done` with open P0/P1, and never rewrite findings away to reach it.

### Next step

Whichever of the three exits above applies, PRINT the exact next command to the user (with the
real feature name) — do not leave it in prose only:
- **Any findings at all** (open P0/P1, a clean exit with leftover P2s, or disputed findings) →
  `/eureka:verify-fix <feature>`.
- **A fully clean exit — zero findings of any severity** → tell the user the feature is done, and
  remind them to review the diff and commit it themselves (this stage never commits).

## Reviewer-output hygiene

B runs read-only (A is the in-session orchestrator, or a spawned Claude). Strip CLI preamble from B's
stdout, then slice by phase:

| Phase | Prompt | Slice from | Tail |
|---|---|---|---|
| 1 independent | `prompts/independent.md` | `## Verify Review` | `VERDICT:` / `BLOCKERS:` (P0+P1) |
| 2 cross-read | `prompts/cross_read.md` | `## Verify Review` | `VERDICT:` / `BLOCKERS:` (P0+P1) |
| 4 approval | `prompts/approve_merged.md` | `## Verify Approval` | `VERDICT:` / `BLOCKERS:` (**document** defects) |

If the anchors are missing, re-run once (else treat the round as NEEDS REVISION — never silent-approve).
Save the cleaned per-reviewer drafts (`review_a_draft.md`, `review_b_draft.md`); keep raw in the phase's
`history/` snapshot.

**Phase-4 blocker counts are not code findings.** A faithful `code_review_final.md` still lists P0 code
findings; those must not be read as approval blockers, or the loop can never converge. A phase-4
`BLOCKERS: <n>` counts defects in the *document* (lost / invented / mis-severity / re-flagged-ratified
findings, unresolvable citations, disputes recorded as settled).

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

## Artifacts

- `outputs/code_review_final.md` — the deliverable.
- `outputs/artifacts/verify/{review_a_draft.md,review_b_draft.md}` — per-reviewer drafts (keep line numbers/quotes).
- `history/verify/{phase1-independent,phase2-cross-review,phase3-merge,phase4-approval/round-NN}/` — permanent record.

## TODO — owner input pending

- **Dispute policy** — how a disputed finding should be escalated beyond "a human decides"
  (early exit, the 3-round approval cap and the 2-cycle remediation cap are specified above).
- **Scoring** — exact reviewer-blocker vs doc-derived counting.
- **Memory** — cross-run memory (deferred suite-wide).
