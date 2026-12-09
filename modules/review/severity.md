# Review severity scale (P0 to P3 and question)

One severity scale for every code and design review in `eureka-stack`. `bin/ledger` enforces these gating rules mechanically.

| Level | Name | Gates sign-off? | Code review | Design or doc review |
|---|---|---|---|---|
| **P0** | Critical | Yes, always *(cite `Proof: L<n>`)* | Security hole, secret leak, data loss, broken build, crash on a primary path | Contradicts real code or schema so it cannot build; security or data-loss flaw; breaks a live contract |
| **P1** | Major | Yes, at `Proof: L3+` *(L1–L2 is a non-blocking lead)* | Wrong business logic, unhandled error on a required path, missing test for required behavior, hot-path perf bug, unsafe concurrency | Missing required behavior or FR, mismatched `Consumes`/`Produces` interface across units, unsafe parallel `Shared state`, missing failure handling on an explicit requirement |
| **P2** | Moderate | No *(fix if cheap, else follow-up)* | Suboptimal structure, duplication, weak naming, rare edge case, optional logging | Cleaner alternative shape, minor risk, non-required optimization or polish |
| **P3** | Nit | No *(optional)* | Style preference, comment typo, formatting tweak with zero functional impact | Prose polish or minor wording preference |
| **`question`** | Owner call | Pauses for user *(never loops author)* | Spec is silent or contradictory; only the owner can decide | Ambiguous product or ownership call that code cannot settle |

## Calibration rules
- **Borderline P1 vs. P2:** file as `P2`. Reserve `P1` for defects that break a requirement, contract, or safe execution.
- **Never inflate to P0:** do not mark a `P1` as `P0` to bypass the `L3+` proof requirement.
- **Round 2+ discipline:** `bin/ledger` marks new `P2`/`P3` findings after a reviewer's first round as `late-minor` (routed to `follow_ups.md`, never gating). Raise a new `P0`/`P1` in Round 2+ only for a defect introduced by the Round 1 delta, with `file:line` evidence.
