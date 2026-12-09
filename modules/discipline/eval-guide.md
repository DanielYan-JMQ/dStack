# Skill evaluation guide

How to prove whether a skill beats a raw agent on accuracy, speed, and cost. Read this file when running `/eureka:discipline-eval` or tuning an auto-triggered skill.

## 1. Trigger eval (auto-discovered skills only)

Skip this section when `disable-model-invocation: true` is set.

1. Write 5–10 positive prompts that should trigger the skill and 5–10 near-miss negative prompts that should not.
2. Run each prompt in a fresh session and check the transcript for whether the skill loaded.
3. Tune the frontmatter `description` until positive recall and negative precision are both high. Add an explicit "Do not use for ..." sentence to fix false positives.

## 2. Blinded 2-arm outcome eval (skill vs. raw agent)

Use this test for any new workflow skill, major rewrite, or template change.

### Blinding and fairness rules
- Omit meta words (`eval`, `rubric`, `baseline`, `candidate`, `benchmark`, `test`) from every prompt, branch name, and directory name. Use `bin/eval-tool prep` to create neutral workspaces (`ws-1` candidate, `ws-2` control) and strip the target skill/module inside `ws-2`.
- Write the prompt as an organic user request. Never ask either arm which skill or rule it followed.
- **Match compute and topology first:** run both arms on the same model, effort, and subagent topology. Test single-pass modes (such as `--profile fast`) first so extra review rounds cannot mask a weak template or over-compression.
- **Normalize deliverables:** pre-register the deliverable folder, exclude unchanged input files (`--exclude-file spec.md`), and strip skill-only metadata (`history/`, `agora.json`, tool comments) before judging.
- **Separate upfront vs. end-to-end cost:** `bin/eval-tool run` combines `AGORA_CALL_LOG` timing/bytes with CLI-printed token counts into `metrics.json`. A planning or design skill may take more time upfront while saving time and tokens downstream via parallelism and zero rework.

### Three verification layers
1. **Objective checks first:** run tests, linters, comment density, and schema checkers on both workspaces. For implementation skills, also inject a small bug (flip a guard or condition) to test mutation catch rate. Stop early if objective checks settle every dimension.
2. **Blinded 4+2 `/30` quality + dual defect autopsy:** run `bin/eval-tool blind` to randomize `submission-X`/`submission-Y` (or `submission-P`/`submission-Q`), scrub workspace paths, and fail closed on any leak. Score both `/30` with a stronger blind judge on 4 universal criteria (**Grounding**, **Completeness/Edge Cases**, **Signal/Conciseness**, **Verifiability/Safety**) plus **2 frozen domain criteria**. List `file:line` defects for **both** arms and swap-check gaps `<= 4`.
3. **Downstream execution proof (planning, design, and requirement skills):** hand generated artifacts to isolated downstream builders on at least one parallel wave. Measure first-pass test pass rate, interface mismatches, and rework rounds (`--downstream` and `--rework` in `bin/eval-tool report`). For user-facing or perf-sensitive slices, include a live surface check or perf baseline alongside unit tests.

### Example domain criteria (pick 2 per skill type)
- **Design skills:** Unit Independence and Contract Precision.
- **Fix or implementation skills:** Root-Cause Proof and Diff Minimality.
- **Document or requirements skills:** Audience Fit and Decision Completeness.

### Steps
1. **Freeze the bar and rubric.** Pick one realistic repo task with explicit constraints, edge cases, and existing tests. Freeze deliverables and 2 domain criteria.
2. **Prep and run with telemetry.** Run `bin/eval-tool prep` then `bin/eval-tool run --parallel` (wrapping `bin/run-model.sh` + `AGORA_CALL_LOG`) to capture `metrics.json` and logs outside both workspaces. Audit logs/transcripts to confirm `ws-1` read the skill and `ws-2` stayed isolated.
3. **Run objective checks.** Stop early if tests/linters already decide the winner cleanly.
4. **Blind, judge, and verify downstream.** Run `bin/eval-tool blind`, dispatch the blind judge for `/30` scores + defect autopsy, and (for planning/design skills) verify downstream execution on at least one parallel wave.
5. **Compute the verdict.** Run `bin/eval-tool report --key <blind>.key.json --metrics <work>/metrics.json --score X=<n> --score Y=<n>` (plus `--downstream` / `--rework` when run).

### Iterate-against-frozen-baseline loop
When the skill arm loses or shows concrete skill-induced blind spots:
1. Keep the saved `ws-2` control output frozen (valid only while base commit, repo `bin/` tools, and model version stay unchanged).
2. Fix the root causes in the skill, template, or deterministic tool (never tune to one toy example).
3. Re-run **only** the upgraded skill arm on a fresh copy of the same repo with the same model and compute budget.
4. Re-blind via `bin/eval-tool blind --labels P,Q` and re-judge against the frozen control.
5. **Held-out check before promote:** once v2 clearly beats control on the tuning task, verify it also wins on **1 held-out task** in a different domain to rule out overfitting.

### Promote rule
Promote (`PROMOTE`) when the candidate beats control on objective checks, `/30` quality (plus one held-out task), or downstream execution within `<= 3×` upfront cost. If it ties or exceeds 3× cost for marginal gain (`TRIM / DROP`), trim or delete the skill.

## 3. Clause ablation and model-upgrade pruning

- When a skill passes 80 lines, test a trimmed variant with half the prose removed. Keep the shorter variant unless the full version beats it clearly.
- Re-run this check after major model upgrades. Guardrails written for older models often slow down newer ones.

## 4. Practical skill-testing playbook (field lessons)

Hard-won rules from running live blinded A/B evals across `design-run`, `implement-run`, `implement-coverage`, `req-clarify`, and `req-run`:

1. **Clear the offline ladder before spending live tokens.** Run unit tests (`tests/test-*.sh`), `bin/skill-lint`, `bin/doc-store check` (`clean: true`, `style: []`), and `tests/test-plugin-structure.sh` first. Never burn frontier model quota on a skill that fails local lint or mechanical tests.
2. **Benchmark against a frontier raw agent, not a weak model.** A heavy multi-tool skill can pass unit tests yet lose badly to a raw frontier model (`19/30` vs. `28/30`) because ceremony steals attention and adds failure modes.
3. **Freeze the control arm and iterate `--only ws-1`.** Keep `ws-2` frozen while the seed repo, rubric, and judge model stay identical. That cuts iteration cost in half and eliminates control drift between rounds.
4. **Promote recurring judge defects into zero-token checks.** Turn structural autopsy findings (inverted `assumes Q-N`, leaked jargon, bad `path:line`, dirty commits, ignore pragmas) into `bin/*-tool` rules. Prove the new check fails on the prior round's artifact before re-running Round N+1.
5. **Audit your eval prompts and headings for accidental bias.** Never name a test runner (like `pytest`) in the eval prompt if the repo uses a different native runner (`unittest`). Watch for heading-induced bias too: a mandatory `## Smallest change` heading repeatedly nudged models toward no-op stubs. Delete or rename a biased heading instead of stacking warning prose.
6. **Inline everything for headless blind judging.** Headless read-only modes (such as `agy --mode plan`) auto-deny file and shell tools and fail if the judge tries to open files. Inline the raw request, ground-truth code, and both blinded submissions with `1: ...` line numbers in the prompt, and forbid tool calls.
7. **Test code skills with injected mutations and anti-gaming checks.** Passing unit tests is not enough. Flip 3–5 real guards or boundary checks (`<=` vs. `<`, dropped cleanup, wrong rounding) and compare mutation catch rates across arms. For coverage skills, also enforce `--tests-only` diffs and zero new coverage-ignore pragmas.
8. **Verify real downstream handoff mechanically.** Never judge an upstream skill by prose alone. Feed its output into the real downstream tool (for example, `bin/design-tool prep` extracting `REQ-1..N` from `req-run`, or parallel wave workers executing `design-run`).
9. **Rewrite instead of patching after 2–3 consecutive losses.** If a complex multi-tool skill keeps losing to a raw agent while running slower, stop patching ceremony. Replace it with a lean single-tool skill (`<= 40` lines of `SKILL.md`) and re-benchmark.
10. **Confirm generalization on a cross-domain held-out repo and swap labels.** After winning on the tuning repo, run one untouched held-out repo in a different language and domain (for example, Python `unittest` -> Node.js `node --test`). Give both arms the same file layout so the judge cannot fingerprint them. Whenever the score gap is `<= 4`, re-grade with swapped submission order (`A`/`B` flipped) to rule out position bias.

## 5. How to test performance and cost

Test two distinct kinds of performance so fast skills stay lean and produced code stays fast.

### Skill-execution performance (speed, output density, token cost)
1. **Verify model parity before comparing wall time.** Inspect `ws-1.err` and `ws-2.err` for `ANSWERED-BY` failovers or quota retries. Never compare wall-clock timing if one arm fell back to a different model or stalled on rate limits.
2. **Run `--parallel` on the same host and watch for confounders.** Parallel runs cancel out API latency drift. Discard any timing sample affected by machine sleep, network drops, or sandbox retries.
3. **Evaluate three metrics together from `metrics.json` and `calls.jsonl`:**
   - **Upfront wall ratio:** keep candidate wall time `<= 3×` control (`1.19×–1.67×` is typical for a lean single-tool skill; `> 2×` signals excess tool ceremony).
   - **Output conciseness ratio:** compare output lines and bytes (`0.18×–0.59×` lines for briefs/designs, `-25%` LOC for code). Shorter, denser artifacts directly cut downstream reader tokens.
   - **End-to-end payoff:** weigh upfront seconds against downstream parallel wave throughput, first-pass test rate, and zero rework rounds.

### Produced-code performance (runtime latency, throughput, scaling)
1. **Benchmark both workspaces identically.** For perf-sensitive tasks, run the exact same warmed-up harness on `ws-1` and `ws-2`. Take the median of 3–5 runs on realistic input sizes (for example, 10k–100k records).
2. **Check scaling and I/O traps, not just happy-path speed.** Compare algorithmic complexity (`O(N)` vs. `O(N^2)`), file write/fsync counts, and extra allocations so a cleaner-looking patch does not hide a scaling regression.
3. **Require measured baselines.** Reject vague claims like "faster" or "low overhead" in briefs, designs, or code reviews unless backed by a runnable command and measured before/after numbers.
