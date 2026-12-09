---
name: fix
description: Use for a defect — a bug ticket, a reported misbehaviour, something that used to work. Runs the five phases a bug actually needs: understand from evidence and code, reproduce with a failing test, agree a short fix plan, fix it, verify end to end. One skill, not a staged pipeline. Invoked as /eureka:fix. Triggers on "fix PROJ-123", "agora fix this bug", "this is a bug, run agora", "debug and fix <description>".
---

# fix — the five phases a defect needs

## Why this exists instead of the sdd pipeline

A defect has no product ambiguity. It has a cause, and the cause is in the code. Running it through
a spec-driven pipeline asks the wrong question at every stage: the requirements loop debates what the
system *should* do while nobody has yet found the line that makes it do the wrong thing.

The evidence is in this repo. A real run spent **four rounds and 27 minutes** growing a requirements
document from 264 to 345 lines for a checkbox that did not save, blockers going 6 → 6 → 4, and never
converged. Not one of those rounds named the responsible line.

This skill inverts that: find the line first, and let the reproduction prove you found it.

## The five phases

```
0 scaffold  →  1 understand  →  2 reproduce  →  3 fix plan  →  4 fix  →  5 verify end to end
  (seconds)       (alone)          (alone)        (1 review)    (B + C)      (alone)
                      ↑
         this is what PROVES phase 1 was right
```

## Who does the work in each phase

Review costs a round trip, so it is spent only where judgement is involved. Phases 1, 2 and 5 are
**self-checking**: a root cause either reproduces or it does not, and a test either goes red or it
does not. A reviewer adds opinion to a question the code already answers.

| Phase | Agents | Why |
|---|---|---|
| 1 understand | **you alone.** Dispatch a subagent only for a broad search across many files | The finding is checked by phase 2, not by a reviewer |
| 2 reproduce | **you alone** | The test's own result is the verdict |
| 3 fix plan | **one review pass**, then the user's agreement | The only judgement call: is this the right fix, and what else does it touch |
| 4 fix | **full code review** — reviewers B and C on the diff | Risk lives in the change |
| 5 verify | **you alone.** Dispatch `browser-e2e-verify` when the proof needs a browser | Evidence, not opinion |

Dispatch a subagent in 1, 2 or 5 when the work is genuinely wide — a search across an unfamiliar
area, a long browser run — not to get a second opinion on something a test settles.

**Phase 2 is the gate, not a formality.** A failing test that fails *for the reason you predicted*
is the only cheap proof that the root cause is correct. If you cannot make it fail, you have not
found the cause — go back to phase 1. That property is what lets this skill move fast without a
review round validating the diagnosis: the test does that job, and it does it better.

## Preconditions

- A git repo with `docs/agora/`. If absent, run `/eureka:setup` first.
- **Resolve the config with `resolve-config`** — never read `agora.json` directly:
  ```
  resolve-config --feature-dir docs/agora/<slug> --validate --explain
  ```
  `agent_a_cmd` must resolve to a Claude variant. `agent_b_cmd` / `agent_c_cmd` review the diff in
  phase 4.
- `agora.json` carries `"suite": "fix"`. The `sdd-*` and `prd-*` stages refuse a fix feature, and
  this skill refuses a feature belonging to them.

**There is no `fix-init`, and that is deliberate.** A defect is one continuous activity; splitting
its setup into a separate gated stage would rebuild the ceremony this suite exists to avoid. This
skill scaffolds its own workspace as phase 0, below.

## Arguments

```
/eureka:fix <slug | Jira key | URL | "description of the defect">
```

**First, a folder made by `/eureka:req-clarify`.** When the argument names a folder under
`docs/agora/` whose `agora.json` has `"suite": "fix"` and whose `outputs/requirement.md` exists, the
intake already ran: it fetched and classified the input, ran the freshness gate, wrote
`inputs/report.md` verbatim, and checked whether the work is already done. Do not fetch or classify
again, and skip phase 0 (only create `outputs/evidence/` when it is missing). Read the brief before
phase 1: its Current state section holds the expected and actual behavior, the steps and the
expectation source, and `outputs/code_facts.md` holds the cited code facts. Phase 1 starts from
those and does not repeat them.

Otherwise, a ticket key goes through `jira-to-agora --intake-only` first, exactly as the other suites do: it
owns the fetch path and already classifies bug versus feature. If it classifies the ticket as a
**feature**, stop and say so — this skill is for defects, and the honest answer is `/eureka:sdd-init`.

## Phase 0 — Scaffold *(you alone, seconds)*

Only if `docs/agora/<slug>/` does not already exist. If it does and is non-empty, **stop and ask**
— never clobber another feature's workspace.

1. **Branch freshness gate**, the same one the other inits run. Resolve `git_base_ref` with
   `resolve-config`, best-effort `git fetch`, then report ahead/behind. If behind by 30 or more
   commits, stop and ask whether to rebase first: a fix built on a stale tree is rework waiting to
   happen, and it is worse for a defect, because the defect may already be fixed upstream.
2. **Create** `docs/agora/<slug>/` with `inputs/`, `outputs/`, `outputs/evidence/` and an
   `agora.json` carrying `"feature"`, `"suite": "fix"` and `"stage": "understand"`.
3. **Write the brief** into `inputs/report.md`, verbatim: the ticket text or the description, its
   key or URL, and the date. Never a summary — the exact words someone used to report a defect are
   evidence, and paraphrasing loses the detail that turns out to matter.
4. **Check it is not already fixed.** `git log --oneline --all --grep=<KEY>` and, if there is a key,
   `gh pr list --state all --search <KEY>`. Say so first in the report if something names it.

Update `"stage"` in `agora.json` as each phase completes, so an interrupted run resumes from the
right place rather than from the beginning.

## Phase 1 — Understand, from evidence and code *(you alone)*

```
NO FIX WITHOUT A NAMED file:line
```

Work from both ends: what was observed, and what the code does.

**Start with two lines** at the top of `outputs/fix.md`, before any reading of code:

```
Goal: <what the reporter needs, in your own words>
Smallest change: <the smallest fix that would meet it, as far as you can tell now>
```

Show the two lines to the user in your phase-1 message and go on; do not wait. Revise them after step
4 if the code shows otherwise. They keep the fix from growing into a refactor, and a misread report
costs one message.

1. **Read the evidence exactly.** The error text, the whole stack trace, the screenshot, the log
   lines. Not a paraphrase. Note the line numbers, the file paths, the codes.
2. **Establish what should happen**, in one sentence, and where that expectation comes from — a
   ticket, a test, a product rule. If nobody can say, that is a product question, not a defect: stop.
3. **Read the code path** from the entry point to the symptom. Follow it; do not infer it. Grep finds
   candidates, reading finds the cause.
4. **Name the line.** `file:line`, and one or two sentences on the mechanism: why that line produces
   this symptom.

Write phase 1 into `outputs/fix.md` before going on. A phase-1 section with no `file:line` is not
finished, however confident the prose sounds.

**If you cannot find it, say so and say what you need** — a reproduction, a log, an environment, a
real user's data. Do not proceed to a fix on a guess. A symptom patch is a failure, not a shortcut.

## Phase 2 — Reproduce, as a failing test *(you alone)*

The reproduction is not a paragraph describing steps. It is **a test that fails on the current code**.

1. Write the test at the narrowest level that still shows the defect — unit if the cause is a
   function, feature if it needs the route, browser only if the defect is in the rendering.
2. **Run it. Watch it fail.** Read the failure.
3. **Check the failure matches your phase-1 mechanism.** A test that fails for a different reason —
   a typo, a missing fixture, an unrelated error — has proved nothing. Fix the test, not the code.

This test is the regression test. It stays.

> **If the test passes on the unfixed code, phase 1 is wrong.** Not "close enough". Go back, and say
> in `outputs/fix.md` what you expected to fail and what happened instead. This is the single most
> valuable stop in the whole skill, because it catches a wrong diagnosis before any code changes.

**When a defect genuinely cannot be reproduced** — it needs production data, a third-party system, a
race — say so explicitly, record what you would need, and ask before continuing. A fix without a
failing test is a guess with a commit attached, and nothing will tell you when it regresses.

## Phase 3 — The fix plan, short *(one review pass, then your agreement)*

A few lines in `outputs/fix.md`. Not a design document:

- **The change**: what you will alter, at which `file:line`.
- **Why this and not the alternatives**: the obvious other fix, and why it is worse. Usually one
  sentence.
- **Blast radius**: what else reads this code. Name the callers you checked, not "should be safe".
- **What stays broken**: anything related this fix deliberately does not address.

**One review pass, then the user.** Dispatch a single reviewer (`agent_b_cmd`) with the plan, the
phase-1 root cause and the failing test. Ask it exactly three questions, and nothing else:

1. Does the named `file:line` actually explain the symptom, or is there a likelier cause?
2. Is this the right fix, or does it treat a symptom of something further up?
3. What else reads this code that the blast radius misses?

**One round.** Verify its answers against the code yourself before acting — the **Answering a reviewer** rules below apply here as everywhere. A finding the code refutes is recorded as refuted, with the `file:line`
that refutes it, and the plan does not change.

Then **stop and get the user's agreement.** It is a short read and it is the last cheap moment to
redirect. If the plan has grown past a few lines, or the blast radius reaches several surfaces, this
is not a Quick defect — say so and move it to `/eureka:sdd-init`, which exists for that.

## Phase 4 — Fix *(full code review)*

1. **The minimum change that makes the test pass.** Resist tidying adjacent code; an unrelated
   improvement in a bug fix makes the revert dangerous and the review slower.
2. **Run the test. Watch it pass.** Then run the surrounding suite and read the output.
3. **Dispatch reviewers B and C on the diff**, the same way the other suites do. The code review is
   never shortened — sizing shrinks planning, not review.
4. Apply the **Answering a reviewer** rules below: verify each finding against the code before acting, read
   the whole enclosing block rather than the cited line, and record a refuted finding with the
   `file:line` that refutes it.

## Phase 5 — Verify end to end *(you alone)*

A passing unit test proves the function. It does not prove the user's problem is gone — the defect
was reported from a screen, and that is where it has to be shown fixed.

1. **Exercise the original symptom** by the path it was reported on. If it is a UI defect, use
   `browser-e2e-verify`: it drives a real browser, checks the database and mail sink, and leaves
   screenshots and a recording as evidence.
2. **Check the before state too** where you can. "It works now" is much stronger when you can also
   show it failing without the fix.
3. Apply the **Evidence before claims** rules below: the commands ran in this session, you read the
   output, and a failing run means in progress rather than done.

**If end-to-end verification is not possible**, say which part is unverified and why. That sentence
is the deliverable when the proof is not available — never silence.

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

<!-- shared:test-first -->
## The test must fail first

Adapted from `superpowers:test-driven-development`, whose core principle is:

```
If you didn't watch the test fail, you don't know if it tests the right thing.
```

A test written after the code, or written and never seen red, proves only that it passes. It can
assert the wrong thing, assert nothing, or silently not run at all, and every one of those looks
identical to a passing suite.

So in every task or step that changes behaviour:

1. Write the test first.
2. **Run it and watch it fail**, for the reason you expect. A test that fails with an import error or
   a typo has not demonstrated anything.
3. Write the minimum code that makes it pass.
4. Run it again and watch it pass.

Report the red run as well as the green one. "Tests pass" on its own is not evidence that anything is
covered — it is the same sentence a suite with no relevant test would produce.

**For a bug fix this is not optional.** The regression test must fail on the unfixed code. If it
passes before the fix, it does not test the defect, and the defect can return without anything going
red.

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

<!-- shared:root-cause-first -->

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

## Outputs

- `outputs/fix.md` — the five phases, one short section each. The whole artifact for a defect.
- The regression test, in the repo where tests live.
- The fix.
- `outputs/evidence/` — screenshots, recordings, captured output from phase 5, when there are any.

**Delivery is opt-in.** By default: never commit, never push — the user reviews the diff. When the
user asked for a pull request (or `/eureka:orchestrator` was run with `--pr`), follow that skill's
step 8b: full suite green first, small commits with no AI attribution, a bare `git push`, then
`gh pr create` against the base from `git_base_ref`. A bug PR carries the root cause with its
`file:line` and the regression test — that is the most useful thing it can tell a reviewer.

## Stop conditions

| Situation | Action |
|---|---|
| Phase 1 finds no `file:line` | stop; say what you need |
| The phase-2 test passes on unfixed code | stop; phase 1 is wrong |
| The test fails for a different reason than predicted | fix the test, re-run; do not touch the code |
| The fix plan outgrows a few lines, or spans several surfaces | stop; this is a feature, use `/eureka:sdd-init` |
| The ticket turns out to be a feature request | stop; say so |
| End-to-end verification is impossible | continue, but name the gap in the report |

## What this skill must not do

- **Never fix before phase 1 names a line.** The iron law of `superpowers:systematic-debugging`.
- **Never accept a test that did not fail first.** It proves nothing about the defect.
- **Never tidy unrelated code** in the same change.
- **Never skip the diff review.** Fast planning, full review.
- **Never report done without phase 5**, or without naming why phase 5 was impossible.
