---
name: sdd-requirements
description: Use to run the SDD requirements stage for a feature scaffolded by /eureka:sdd-init — turn a pasted PM ask / raw notes into a single formalized spec.md (numbered FRs, EARS acceptance criteria) via an author→clarify→review→revise loop with a configurable outside reviewer. Invoked as /eureka:sdd-requirements. Triggers on "sdd requirements", "write the spec for <feature>", "run the sdd requirements stage".
---

# agora-sdd-requirements — the requirements loop (Claude authors, configured model reviews)

The requirements stage of the spec-driven (SDD v2) suite. **Claude is the
author (agent A)**; a configurable model (**agent B**, resolved via the config cascade) is the independent
reviewer, invoked by CLI via the shared runner. Turns the raw ask in `inputs/requirements.md` into
`outputs/spec.md`.

**A folder made by `/eureka:req-clarify`.** When `outputs/requirement.md` exists, the intake already
ran. Read the brief, `outputs/questions.md` and `outputs/code_facts.md` before round 1. The brief's
facts and the ledger's answered and assumed questions are settled input: build on them, cite them,
and never ask the user a question the ledger already answers. Add a new question to the ledger
(`qledger add`) only when the brief does not settle it. The brief stays as it is; `spec.md` becomes the source of truth once it is signed.

## Preconditions

- Run inside a feature scaffolded by `/eureka:sdd-init` or by `/eureka:req-clarify` (a
  `docs/agora/<feature>/` with `agora.json`).
- **Resolve the config with `resolve-config`** (on PATH from the plugin's `bin/`) — never read
  `agora.json` directly. Values cascade **task → project → skill default**:

  ```
  resolve-config --feature-dir docs/agora/<feature> --validate --explain
  ```

  An empty key (`""` / `[]` / `null` / absent) in the feature's `agora.json` **inherits** from
  `docs/agora/agora.project.json`, then from the plugin's built-in default. Show the user the
  `--explain` table on the first round so the models in play are never a surprise.
  - **`agent_a_cmd`** (author) — MUST resolve to a Claude variant. `--validate` enforces this and
    exits 4 naming the offending level; on failure **STOP with an error** ("agent A must be a Claude
    variant"). By default `claude` means the in-session Claude authors directly; a different Claude
    account/version (e.g. `claude-personal`, `claude-opus`) is invoked via `run-model.sh --require-claude`.
  - **`agent_b_cmd`** (reviewer) — any preset.
  - `project_rules_dir`, `git_base_ref`, `max_rounds` — resolved the same way.
- **Suite check:** the resolved config must show "suite": "sdd". If it does not, STOP: this feature
  belongs to the v1 story-based suite — use /eureka:requirements instead.
- **Stage check:** the resolved `"stage"` must be `"requirements"`. If the pipeline has advanced, the
  approved `spec.md` is already consumed by later stages — do NOT re-run this stage to change it:
  route the change through the amend path (`scope-change` on `outputs/spec.md`, user sign-off
  required) and propagate. Re-running here is legitimate only after the user explicitly rolls the
  feature back to `"requirements"` with the reason recorded (see Convergence).
- Before drafting anything, confirm the branch itself is fresh — an artifact authored and approved
  against a stale tree is rework waiting to happen.

### Branch freshness gate

Resolve the base ref: `resolve-config --feature-dir docs/agora/<feature>` → `git_base_ref`
(task level may already be set by now; otherwise this falls back to the project/default value).
Then, per repo in the working set:

1. Best-effort `git fetch <remote> <base>` — skip silently if offline. If `git_base_ref` already
   names a remote-tracking ref (`origin/<branch>`, e.g. `origin/UAT`), use it as-is and fetch its
   underlying branch instead (`git fetch origin UAT`) — `git fetch <remote> origin/<branch>` is an
   invalid refspec and would silently leave `origin/<branch>` stale.
2. `git rev-list --left-right --count origin/<base>...HEAD` (if `<base>` is already
   `origin/`-prefixed, use it directly rather than doubling the prefix — `git_base_ref =
   origin/UAT` must not produce `origin/origin/UAT...HEAD`; otherwise fall back to
   `<base>...HEAD` when there is no `origin/<base>`; if neither resolves, say so and stop — do
   not guess a base).
3. Report the ahead/behind counts to the user every run.
4. **If behind ≥ 30 commits: stop and ask** — rebase/merge first (recommended) or proceed on
   the stale tree; record the choice and the counts in this stage's notes. An artifact
   authored and approved against a stale tree is rework waiting to happen (PROJ-57: 289 behind;
   the mid-design rebase invalidated an approved requirements artifact via Amendment A1).

## Project context (injected)

Build each worker's context slice with `build-context --rules-dir <project_rules_dir>` (default
`docs/agora/context`, from `/eureka:setup`; on PATH from the plugin's `bin/`):
- **author subagent** → `--standards --discovery-menu` (concise standards inlined + a `discovery/` index it reads on demand)
- **reviewer subagent** → `--standards` (concise standards inlined; no discovery)
Pass the output into that worker's prompt. If the dir is absent, `build-context` prints nothing — proceed without it.

## Roles — lean orchestrator + dispatched Claude subagents

- **Orchestrator = the in-session Claude** running this skill, kept **lean**. It resolves `agora.json`;
  builds each worker's exact **context slice** (via `build-context`); **dispatches Claude subagents** for
  the **author (agent A)** and the **reviewer (agent B)** (the Agent tool); collects each subagent's short
  **summary/verdict**; decides convergence; and owns **user clarification** + advancing `agora.json.stage`.
  It holds **paths + summaries, not full drafts/reviews** (workers write content to files).
- **Each worker is a native Claude subagent** in isolated context (construct exactly what it needs — never
  your session history). Given its role model `agent_X_cmd`, the subagent:
  - **a Claude on the session account** → does the work **directly** (author / review with its own tools);
  - **codex / antigravity / a different Claude account** → runs
    `run-model.sh --preset <agent_X_cmd> --prompt-file <assembled>`, then **cleans + verifies** the output
    (strip CLI preamble; check every cited `file:line` against the real repo — models hallucinate). This
    replaces a separate orchestrator triage pass.
  - **writes its own artifact** (`outputs/artifacts/requirements/{draft.md,review.md}`) + the round's
    `history/` snapshot, and returns a short summary/verdict.
- **Model per role**: pass each subagent its `agent_X_cmd`. A subagent that only *wraps* a CLI can run on a
  cheap Claude tier; a Claude-native author can be Opus.
- Worker subagents are non-interactive — they **cannot ask the user**; clarification stays with the orchestrator.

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

## The loop

```
inputs/requirements.md ─▶ 1. LOAD    read input + agora.json + project context (+ project_rules_dir) + prior draft
                              │
                              ▼
                        2. UNDERSTAND  synthesize (what/users/flows/success/constraints/OOS); list Open Questions
                              │
        ┌── blocking open questions? ──yes──▶ 3. ASK USER  (interactive: AskUserQuestion / discuss)
        │                                          │  persist each exchange as "## User Response — Round N"
        │                                          │  in inputs/requirements.md, then ─▶ back to 2. UNDERSTAND
        │ no
        ▼
   4. DRAFT   write/update outputs/spec.md per prompts/author.md + the Spec Standard
              (flat numbered FRs with EARS acceptance criteria, 1–6 each; [TBD] + Open Questions; strict
               traceability — every FR traceable to the input or a User Response). Maintain a
               `## Changes (Round N)` header at the top of the working copy outputs/artifacts/requirements/draft.md,
               describing ONLY this round's changes ("Initial draft" on round 1). Working copy →
               outputs/artifacts/requirements/draft.md
              (DRAFT is performed by the **author subagent** the orchestrator dispatches — never by the
               orchestrator itself. Inside that subagent: a session-account Claude authors directly with its
               own tools; any other model runs `run-model.sh --preset <agent_a_cmd>`. See Roles above.)
              │
              ▼
   5. REVIEW  assemble the review prompt = prompts/review.md + the Spec Standard + the current draft
              + inputs/requirements.md. From round 2 on, append **the reviewer's own previous review** so
              it can tell which of its blockers were addressed, plus the draft's `## Changes (Round N)`
              header the orchestrator extracts from outputs/artifacts/requirements/draft.md (the prompt
              holds prior unresolved blockers at their original severity — without this the rule is
              unenforceable) → write to a temp file, then:
              run-model.sh --preset <agent_b_cmd> --prompt-file <temp>   (on PATH from bin/; reviewer READ-ONLY)
              capture stdout → outputs/artifacts/requirements/review.md
              │
              ▼
   6. TRIAGE  Claude VERIFIES each finding against the real input/repo (reviewers hallucinate). Classify:
              ├─ needs user input ─▶ 3. ASK USER
              ├─ valid blocker(s) ─▶ 4. DRAFT (revise)
              └─ no blockers ──────▶ 7. CONVERGE
              each round → history/requirements/round-NN/ snapshot (draft + review + triage);
              round cap + stagnation guard (agora-style) — stop & report if not converging.
              │
              ▼
   7. CONVERGE  reviewer approves (VERDICT: APPROVED, BLOCKERS: 0) AND user explicitly approves spec.md
              → set agora.json "stage" = "design". Done.
```

**2. UNDERSTAND opens with two lines** (from pstack's `in-your-own-words`), shown to the user
before the first draft (show them and go on; do not wait for an answer) and copied to the top of the
round-1 `## Changes` header:

```
Goal: <the user's goal, in your own words>
Smallest change: <the smallest change that meets it>
```

A requirement beyond the smallest change needs a reason that traces to the input or a User
Response. This is the check that a 345-line spec for a checkbox bug would have failed.

## Prompts & standard (bundled — self-contained)

Found via this skill's base directory (provided when the skill is invoked):
- `../../modules/document/standards/spec/standard.md` — the **Spec Standard**, kept in the doc module's central standards folder (flat numbered FRs; behavior-only, testable, specific EARS
  acceptance criteria, 1–6 per FR; traceability; no invented behavior). The authoritative bar.
- `prompts/author.md` — the author (agent A) rules, layered on the standard.
- `prompts/review.md` — the reviewer (agent B) rubric + the stdout output format (ends with parseable
  `VERDICT:` / `BLOCKERS:` lines).

## Outputs

Each worker subagent **writes its own artifact** (`draft.md`, `review.md`) and the round's `history/`
snapshot, then returns a short summary/verdict. A subagent that wraps a read-only CLI (`codex --sandbox
read-only`, `agy --mode plan`) captures the CLI's stdout, cleans + verifies it, and writes the artifact
itself. The orchestrator persists nothing beyond `agora.json`/stage — it works from the summaries + paths.

## Convergence & guards

- **Round** = one DRAFT → REVIEW → TRIAGE cycle.
- **`max_rounds`** (resolved via the cascade): hard cap. On reaching it without agreement, save the
  current `spec.md`, append a short "no full agreement after N rounds — open issues: …"
  note, and **stop + report**.
- **Stagnation**: if across **2 consecutive rounds** the reviewer's blockers do not net-decrease (nothing
  resolved, or resolved ones replaced at equal/higher count), **stop + report** — don't spin.
- Converge when the reviewer returns VERDICT: APPROVED (BLOCKERS: 0) and there are no open
  Questions-for-User. Then STOP and ask the user to approve spec.md explicitly (AskUserQuestion or
  equivalent) — approval is part of convergence, and the stage never sets agora.json.stage = "design"
  without it. Reviewer approval alone, or the user simply invoking the next stage, is not a sign-off.
  (Changing the spec AFTER sign-off is not a silent re-run: once the stage has advanced, the approved
  `spec.md` is a consumed artifact — record the change through the amend path (`scope-change`, user
  sign-off required) and propagate to the downstream artifacts it staled. Only if the user explicitly
  rolls the feature back — `stage = "requirements"`, with the reason recorded as a
  `## User Response — Round N` in `inputs/requirements.md` — does this stage run new rounds.)

### Next step

When the stage converges (reviewer approves AND the user explicitly signs off on `spec.md`) and
`agora.json.stage` is set to `design`, tell the user the exact next command (with the real feature
name): `/eureka:sdd-design <feature>` — optionally fill `inputs/design.md` with constraints first.

## Reviewer-output hygiene

A reviewer's raw stdout may include CLI preamble / log lines around the actual review. Before saving:
- **Slice** the review from its `## Requirements Review` heading to the end; drop anything before it.
- Read the machine-readable tail — the last `VERDICT:` and `BLOCKERS:` lines — for the decision + count.
- If those anchors are **missing** (reviewer ignored the format), do NOT silently treat it as approved:
  re-run the reviewer once reminding it to follow the format; if still malformed, save the raw output,
  treat the round as **NEEDS REVISION**, and surface it.
- Save the cleaned review to `outputs/artifacts/requirements/review.md`; keep the raw in the round's `history/` snapshot.
- **Proof levels.** A P0, P1 or blocker with no `Proof: L<n>`: re-run that reviewer once, reminding it of
  the "Proof level" block. Still missing: count the finding (fail closed) and say so in the round
  summary. A P1 or blocker at L1–L2 is a lead: it does not block, and goes to the follow-ups at sign-off.

<!-- shared:backgrounding -->
### Long model calls must not run in a capped foreground

A big review can take many minutes, and a
harness that caps foreground commands (Claude Code caps Bash at 10 minutes) will kill it mid-flight,
leaving a truncated or 0-byte artifact. Dispatch long calls in the background and poll, and give
`run-model.sh --timeout` a value below the point you would give up. `run-model.sh` enforces that
timeout itself (killing the whole process tree) and exits **124** on a kill and **6** on empty output —
neither is a verdict. Never record a killed or empty call as an approval; re-run it.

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

<!-- shared:root-cause-first -->
## If the work is a bug: root cause before anything else

Adapted from `superpowers:systematic-debugging`, whose iron law is:

```
NO FIXES WITHOUT ROOT CAUSE INVESTIGATION FIRST
```

A bug has no product ambiguity to resolve. It has a cause, and the cause is in the code. Writing a
specification for a defect before anyone has found why it happens produces a long document about
symptoms — a real run spent four rounds growing a 345-line requirements artifact for a checkbox that
did not save, without once naming the line responsible.

So when the input is a **bug**, before any artifact is drafted:

1. **Read the error exactly.** The message, the whole stack trace, the line numbers. Not a summary
   of it.
2. **Reproduce it**, or state plainly that you could not and what you would need to.
3. **Find the line.** Name the file and line where the behaviour diverges from what was expected.
4. **Explain the mechanism** in one or two sentences: why that line produces this symptom.

Only then write the artifact, and keep it proportional: the defect, the root cause with its
`file:line`, the fix, and a regression test that **fails before the fix**. A bug artifact that does
not name a `file:line` is not finished, however many review rounds it has survived.

**A symptom fix is a failure, not a shortcut.** If the investigation cannot find the cause, say that,
and say what you would need — a reproduction, a log, access to an environment. Do not patch the place
the symptom appears and call it done.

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

## Artifacts (from the agora-sdd-init layout)

- `outputs/spec.md` — the deliverable.
- `outputs/artifacts/requirements/{draft.md,review.md}` — working memory (overwritten each round).
- `history/requirements/round-NN/` — permanent per-round snapshots.

## TODO — owner input pending

- **Memory** — cross-run memory (deferred suite-wide).
