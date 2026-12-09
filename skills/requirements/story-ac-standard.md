# Story & Acceptance Criteria Standard

The authoring standard for `/eureka:requirements` (bundled with the plugin so it's self-contained).
Use it when writing Jira-ready stories and AC. It keeps stories testable, behavior-only, and ready
for tech design.

**Core principle:** Keep AC focused on **observable behavioral results**. Offload technical details
(field schemas, API contracts) to specialized docs (OpenAPI/Swagger, Technical Notes).

---

## 1. The core rule for AC

| Story type | AC should specify |
|------------|-------------------|
| **UI or full-stack stories** | Primarily **UI-visible outcomes** plus any critical non-UI observable behavior (audit retention, expiry rules, async side effects). Do **not** include HTTP status or backend error keys. |
| **API-only stories** | Expected **behavior** including **HTTP status code** and **specific business error key** per failure case (e.g. 422 with key `INSUFFICIENT_FUNDS` vs `EXPIRED_CARD`). Response shape: see OpenAPI. |
| **Async / service-only stories** | Specify **trigger** + **observable effects** (events, emails, DB state, logs/metrics) and **where to verify** (e.g. mail log, queue worker, event store). |

**Field details:** Never copy full response schemas or field-level details into AC. Use a single-line
reference instead (e.g. *"API contract: see OpenAPI spec for POST /payment-proofs"*). Duplicating
Swagger into AC causes redundant maintenance, poor readability, and staleness.

## 2. Story format

- **Title:** Short, verb-led, user-facing (*"Allow user to reset password via email"*, not *"Fix login"* or *"Backend changes for auth"*).
- **Body:** Always *"As a [user], I want [capability], So that [value]."* The **"So that"** is required — it anchors value.
- **Slice by feature/capability, not by layer.** Each story is a user-facing capability that can span
  back- and front-end; tech design produces vertical-slice plans. Avoid "all backend" / "all frontend" phases.
- **Out of scope:** State explicitly what is NOT in the story to prevent scope creep. The AC define what's *in*.

## 3. Acceptance criteria — rules

- **Behavior only.** *What* the user/system does and *what* outcome is observable. No implementation
  (no tech stack, API names, "we'll use X", "pivot table", "S3 folder") — put those in a **Constraints** section.
- **Observable includes system state.** Testable via UI/API response AND persistence/data-integrity
  (e.g. "link expires after 24h") and async side effects (events, queues, emails).
- **Testable.** Every AC is pass/fail verifiable. Avoid "should work correctly" / "appropriate error".
- **Specific.** Concrete values/messages. UI: the exact copy the user sees ("Invalid email or password").
  API-only: "422 with business error key INSUFFICIENT_FUNDS" (shape in OpenAPI).
- **Count.** 3–8 AC per story. >8 → split. <2 → not ready.

## 4. AC formats

- **Given / When / Then** for flows with preconditions → action → outcome.
- **Checklist / bullets** for simple additive behavior.
- Mix both when it improves clarity.

## 5. What AC must cover

| Layer | Priority |
|-------|----------|
| **Happy path** | Must — ≥1 AC for the main success scenario. |
| **Error / failure** | Must (UI & API) — ≥1 AC (validation / permission / not-found / stale). |
| **Edge cases** | Should (selective) — when non-obvious, business-critical, or security-sensitive. |
| **Non-functional** | When the story has specific perf/security/a11y targets. |
| **Async side effects** | Must when present — state what happens after the main action (events, emails, queue jobs) + where to verify. |
| **Persistence / data integrity** | When relevant — non-UI state that's testable (temporary URLs expiring, audit retention). |

**Calculations/derivations** belong **in the AC** (Swagger gives types; AC gives the logic), including
rounding/precision/timezone rules. Example: *"Total Payable = Subtotal + Tax − Discount; if negative, default to 0."*

**UI / full-stack:** AC describe only what the tester sees (success prompts, disabled buttons, the exact
user-visible error). No HTTP codes / backend error keys in AC.
**API-only:** HTTP status + a **specific** business error key per failure case (not a generic "422").

## 6. INVEST

Stories are **I**ndependent, **N**egotiable, **V**aluable, **E**stimable, **S**mall, **T**estable. Not
testable from AC alone → sharpen AC. Too big → split.

## 7. Good vs bad (quick)

- **Bad (leakage):** "follows Laravel pivot conventions", "uploaded to S3 folder", "soft-delete supported".
- **Bad (AC as API doc):** "returns 200 with { …30 fields… }".
- **Good (outcome):** "User sees 'Created successfully' and the record appears in the list."
- **Good (integrity):** "Deleted records remain available for audit; excluded from list and uniqueness checks."
- **Good (async):** "After payment success, a PaymentSucceeded event is dispatched and a confirmation email is queued."
- **Bad split:** Phase 1 "Backend APIs", Phase 2 "…UI". **Good split:** one capability slice ("KA can create/list/filter/export payment proofs; edit/delete only when no allocations exist").

## 8. Per-story ready checklist

- [ ] Title user-facing and action-oriented.
- [ ] Body "As a … I want … So that …" with a clear "So that".
- [ ] ≥1 happy-path AC and ≥1 error/failure AC.
- [ ] AC behavior-only (no implementation detail).
- [ ] 3–8 AC; each testable and specific.
- [ ] Out-of-scope stated where ambiguity exists.
- [ ] Figma/design reference included when applicable.
- [ ] No full schemas/field lists in AC; API contract referenced where relevant.
- [ ] Async side effects & persistence/data-integrity called out when they exist.
- [ ] UI/full-stack: user-visible copy only. API-only: specific business error keys.
- [ ] Calculation/derivation logic in AC; field types in Swagger.
- [ ] **References** field filled and traces to source material.
