# Spec Standard (SDD)

The authoring standard for `/eureka:sdd-requirements`. It lives in the doc module's central
standards folder (`modules/document/standards/spec/`), next to `skeleton.md`. It produces a single flat
`spec.md` — no story slicing. The v1 suite's story-ac-standard.md does NOT apply here.

**Mode: reference.** A spec lists exact, testable requirements. Reasons stay short; there are no design or build steps.

**Writing.** Follow `modules/document/standards/writing-rules.md` (English only unless two languages were asked for; rule ids W1–W51). Reviewers cite a broken rule by its id.

**Core principle:** capture WHAT, not how. Requirements are observable behavior; technical
details (field schemas, API shapes) live in specialized docs (OpenAPI, the design).

## 1. Document structure (in this order)

1. **Problem statement & goal** — one paragraph: the problem, who has it, what done looks like.
2. **Assumptions** — everything the author had to assume rather than ask. If an assumption
   would change the requirements were it wrong, it is a blocking open question instead.
3. **Key terms** — each domain term the FRs use, with one line on what it means in this feature
   (for example "linked user: an ATS user with an PartnerHub identity link"). Use each term with exactly
   this meaning in every FR. "None" when the feature uses no special terms.
4. **Functional requirements** — numbered `FR-1 … FR-n`, each with EARS acceptance criteria
   (see §2). Group related FRs under `##` capability headings when there are more than ~6.
5. **Non-functional constraints** — only those that actually apply here (performance, auth,
   tenancy, data retention, a11y). No boilerplate lists.
6. **Out of scope** — explicit list of what this feature does NOT do.
7. **Open questions** — or "None".

## 2. EARS acceptance criteria

Every FR carries 1–6 AC in EARS form:

> When `<trigger/condition>`, the system shall `<observable behavior>`.

Variants allowed: "While <state>, when <trigger>, the system shall …" (state-dependent) and
"If <unwanted condition>, the system shall …" (error handling). Each FR needs at least one
happy-path AC and at least one failure/error AC where failure is possible.

- **Behavior only.** No implementation detail (no tech stack, table names, "we'll use X") —
  put those in a **Constraints** note, not an AC.
- **Observable includes system state**: persistence effects ("the link expires after 24h"),
  async side effects (events, emails, queue jobs — plus where to verify them).
- **Testable and specific.** Pass/fail decidable; concrete values and exact user-visible copy.
  No "should work correctly" / "appropriate error".
- **Calculations/derivations belong in AC** (rounding, precision, timezone rules), e.g.
  "When the order total is computed, the system shall set Total = Subtotal + Tax − Discount,
  floored at 0."

## 3. FR rules

- **Numbered and stable**: `FR-1`, `FR-2`, … Never renumber on revision; retire with
  "(withdrawn)" and add new numbers at the end. Downstream stages (design coverage, task
  `Satisfies:` lines) reference these numbers.
- **Traceable**: every FR traces to `inputs/requirements.md` or a recorded
  `## User Response — Round N`. No invented behavior.
- **One requirement per FR.** An FR whose AC cover two unrelated behaviors splits.

## 4. Per-spec ready checklist

- [ ] Problem statement is one paragraph and names the user and the outcome.
- [ ] Assumptions listed at the top (or "None").
- [ ] Key terms listed (or "None"), and every FR uses them with that meaning.
- [ ] Every FR: numbered, traceable, 1–6 EARS AC, ≥1 happy path, ≥1 failure where applicable.
- [ ] AC behavior-only, testable, specific; calculations in AC; no schemas/field dumps.
- [ ] Non-functional constraints are real constraints of THIS feature, not boilerplate.
- [ ] Out-of-scope list present and explicit.
- [ ] Open questions section present (or "None").
