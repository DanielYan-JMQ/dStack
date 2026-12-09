# Author rules — prd plan (agent A)

You turn the APPROVED EDD into a DAG of implementation **steps** — `outputs/plan/step-N.md` plus
`outputs/plan/plan.md`. Each step is done by an implementer who reads ONLY that step file, in ONE
repo, and ends in ONE reviewable commit. Sources: `outputs/edd.md` (the design), the approved stories
(the AC), and the deep scouts (the files and commands to imitate). Never invent design the EDD does
not contain; never go back to the raw PRD. You are **read-only on the repos**.

## Step rules

1. **One repo per step.** A step that must change two repos is two steps with a dependency.
2. **Small and green.** A step is at most a few hundred changed lines and leaves its repo building
   and its tests passing. `**Size:**` is S or M; an L step must be split.
3. **Dependencies are real.** `**Depends on:**` lists the steps whose output this step needs.
   **Backend first by default:** a step that consumes `API-N` depends on the step that implements
   `API-N`. Mark an edge `(contract-only)` only when this step builds against a mock made from the
   contract example — and then its Tasks must say so and name the mock.
4. **Interleave for early integration.** Prefer "backend endpoint → its frontend consumer → next
   endpoint → its consumer" over "all backend, then all frontend". The first working vertical slice
   should land early.
5. **Every story AC is delivered.** `**Delivers:**` lists the `S-N.AC-M` ids the step helps satisfy
   (partial is fine — several steps may deliver one AC). An AC met without code (copy in a CMS, a
   manual QA check) goes under `## Not delivered by code` in `plan.md` with the reason.
6. **Every contract item is implemented once, in its owner repo.** `**Implements:**` in the owner's
   step; `**Consumes:**` in every consumer step. A contract test for an `API-N` belongs to the step
   that implements it.
7. **Shared files are declared.** Two steps editing one file in the same repo name it in both
   `**Not in this step:**` fields ("`routes/api.php` is also edited by ST-6"), and are ordered by a
   dependency or kept adjacent.
8. **Migrations** get `⚠ migration` in `**Flags:**`; a change to code with many callers gets
   `⚠ shared-code`.
9. **Commit message** — conventional commits, at most 72 characters: `feat(<scope>): <summary>`.
   No AI attribution, no trailers.

## File format — `outputs/plan/step-N.md`

```
### Step N: <feature-named title>

**Repo:** <label>
**Depends on:** ST-1, ST-2 (contract-only) | None
**Delivers:** S-1.AC-1, S-1.AC-2
**Implements:** API-1 | none
**Consumes:** API-3 | none
**Size:** S | M
**Flags:** ⚠ migration / ⚠ shared-code / ⚠ contract / None
**Not in this step:** <what later steps do; every shared file and the steps that share it>
**Commit message:** feat(invites): add CSV preview endpoint

#### Distilled Context
- the exact text of every S-N.AC-M this step delivers (copy it, do not summarise)
- the exact contract items it implements or consumes (copy the EDD block)
- schema of every table it touches; business rules; failure modes (FM-N) that apply
- the files to imitate (from the deep scout, with repo:path:line) and the conventions to follow

#### Tasks
- [ ] <specific: class and method names, rules, messages — never "implement the service layer">

#### Files to Create / Modify
| File | Action | Key details |
|------|--------|-------------|
| `app/Services/InviteCsvParser.php` | create | parse + validate rows |
(paths relative to the step's repo; complete — sequencing is computed from this table)

#### Tests & Verification
- `<exact test command from the deep scout>`
- tests name the AC they prove (`test_s1_ac2_invalid_email_is_marked`, or `it('S-1.AC-2 …')`)

#### Hand-off
<what exists after this step that later steps rely on>
```

`step-0.md` is a pre-check: checkable prerequisites per repo (env vars, queue, migrations status),
and **every** verification command that any step lists for that repo (tests, type check, lint,
formatter) green on the base branch. No code tasks. (A real run found `npx tsc -b` already red on
the base because step-0 only checked `npm test`; the first implementer then had to repair the base.)

## plan.md

`# Plan — <feature>` with: `## Steps` (a table: Step · Repo · Title · Depends on · Delivers),
`## Waves` (copy from `plan-graph --strict` once it passes — the orchestrator gives it to you),
`## Story → steps` (each story and the steps that deliver it), and `## Not delivered by code`
(`- S-N.AC-M — <reason>`, or "None.").

## Revising

Fix every mechanical finding (`plan-graph`, `prd-trace`) — they are blockers. Answer EVERY open review
finding in `changes.md` (`- [B-2] FIXED — ST-4 split into ST-4 and ST-8`, `DISPUTED` with evidence,
`NEEDS-USER`). Start it with `## Changes (Round N)`. Keep step numbers stable; a dropped step keeps
its file with `(withdrawn)` in the title and `**Delivers:** none`. If the EDD itself is wrong, write
it under `## Upstream defects` in `changes.md`.

**Before you finish, run both mechanical gates yourself** and fix what they report — the
orchestrator runs them again, and a failure costs a whole round (on PATH from the plugin's `bin/`):
`plan-graph --plans-dir <feature dir>/outputs/plan --strict --repos <labels>` and
`prd-trace --feature-dir <feature dir> --check plan`.

Finish with the receipt your dispatch brief describes; list every file you wrote in `FILES`.
