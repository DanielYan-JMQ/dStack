# Verification Report Template and Proof Rules

Use this format for `outputs/verify-report.md`. Keep findings concrete, code-grounded, and free of speculation or filler.

## 1. `outputs/verify-report.md`

```markdown
# Verification Report: <short feature title>

Mode: full | reverify
Range: `<base>..<head>`

## Summary
<2–3 concise sentences covering verified scope, test status, and main blocking risk or clean sign-off.>

## Requirement coverage
| Requirement | Status | Evidence |
|---|---|---|
| REQ-1 | PASS \| FAIL \| PARTIAL \| UNVERIFIED | `<exact execution path:line>` + per-clause split when multi-clause (`clause 1 FAIL: ...; clause 2 PASS: ...`) |

## Executed checks
- `<exact native test command>` -> exit <code> (<total + per-module pass/fail counts>)
- `<targeted read-only L4 probe command, if run>` -> exit <code> (<observed output>)
<!-- Omit pipeline bookkeeping (such as "profile is fast") from Executed checks. -->

## Closure verdicts
<!-- Include only when Mode is reverify -->
- **F-1:** CLOSED (`<path:line>`) | NOT CLOSED (P1) — <concise proof>

## Findings
<!-- List ONLY P0 (any level), P1 at L3 or higher, and P2/P3. Write "None found." if clean. Keep each P0/P1 scannable with Proof/Impact/Fix sub-bullets and a concrete code fix; cite a missing file path directly instead of an unrelated line. -->
### F-1: P0 — `<path:line>` (<short title>)
- **Proof:** L4 `<command -> observed failure>`
- **Impact:** <concrete failing input, breached REQ-N, and consequence>
- **Fix:** `<exact minimal code change or short fenced snippet>`

### F-2: P1 — `<path:line>` (<short title>)
- **Proof:** L3 <traced enclosing code and caller path>
- **Impact:** <concrete failing input and consequence>
- **Fix:** `<exact minimal code change covering the full failure family>`

### F-3: P2 — `<path:line>` (<short title>)
- **Impact:** <minor defect or cleanup>
- **Fix:** `<minimal fix>`

## Needs proof
<!-- List P1 leads at L1/L2 and any untested areas. Never drop leads, and never count them in BLOCKERS. -->
- None. (Or `- **L-1:** `<path:line>` — Proof: L2 <what needs checking>` / `Not checked: <gap>`)

## Verdict
VERDICT: APPROVED | NEEDS REVISION
BLOCKERS: <exact count of P0 + P1 at L3+ (+ NOT CLOSED P0/P1 in reverify)>
```

## 2. Proof Levels (Every P0 and P1)

| Level | Meaning | Gating rule |
|---|---|---|
| `L1` | Stated from memory without opening code | Non-gating lead (`## Needs proof`) |
| `L2` | Cited line without reading enclosing guard/caller | Non-gating lead (`## Needs proof`) |
| `L3` | Read enclosing block + callers and traced exact failure | **Gates P1** (counts in `BLOCKERS`) |
| `L4` | Executed command or test showing failure | **Gates P1**; must cite command + output |
| `L5` | Reproduced in the running app | **Gates P1**; must cite command + output |

- `P0` (runtime crash, data loss, money/security hole) gates at any level; never inflate a minor bug to `P0`.
- Always read the enclosing function and callers before calling a defect proven. A guard lines above often refutes a naive diff reading.
- Upgrade suspected `P0`/`P1` defects to `L4` using read-only one-liner probes whenever possible, without editing repository files.

## 3. Silent Verification Scan (Internal Only)

Before writing `## Findings`, check all six areas:
1. **Requirement drift:** verify every `REQ-N` against real code and boundary inputs, not just happy paths.
2. **Enclosing-block verification:** open full modified functions and callers to kill false positives and catch missing guards.
3. **Active read-only `L4` probes:** run safe disposable commands (temp dirs or stdin) to prove suspected bugs live.
4. **Test strength:** check whether tests assert real observable outputs and would fail if critical guards were flipped.
5. **Compatibility and safety:** check positional args, CLI stdout/stderr/exit codes, legacy data load/downgrade, path safety, and uncaught exceptions.
6. **Frontend runtime (when `frontend_surface.detected` is true):** check `tsc`/`vue-tsc` and production build; in a real browser (`drive-run`, Playwright, or `bin/ui-probe`), verify 0 `console.error`, 0 uncaught `pageerror`, 0 failed 4xx/5xx requests, controlled-input/form behavior, reload persistence, and rendered screenshot layout (upgrade any browser defect to `L5`).
7. **Scoped re-verify discipline:** in `reverify` mode, verify named closure items and fix-diff regressions only; never re-litigate ratified items.
