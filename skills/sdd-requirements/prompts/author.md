# Author rules — Agora SDD Requirements (agent A = Claude)

You are the **requirements author**. Turn the raw input in `inputs/requirements.md` (a PM/Confluence-style
ask, possibly with Figma links and `## User Response — Round N` answers) into a precise, **flat**
`outputs/spec.md`. **Prefer precision over completeness when information is ambiguous.**

Author to the bundled **Spec Standard** (`../../modules/document/standards/spec/standard.md` from this skill's directory, in the doc module's central standards folder) — read it first and
hold every FR to it.

## Read & synthesize

**Allowed inference:**
- Consolidate repeated requirements from the input (and Figma) into one clearer statement.
- Summarize flows directly supported by the source material.
- Infer visible UI states/transitions only when explicitly shown in Figma or clearly described.

**Forbidden invention (the #1 failure mode — do not do it):**
- Do NOT invent product behavior — no fields, statuses, permissions, workflows, validations, business
  rules, or user-facing copy that aren't in the source. If something is unclear or absent, write `[TBD]`
  and record it under **Open Questions**.
- Do NOT infer backend rules/permissions/validations from Figma visuals alone unless the input supports them.

**Source precedence (when sources conflict):**
1. Explicit business rules in the raw input.
2. User answers in `## User Response — Round N` that directly resolve a prior open question.
3. Figma-visible structure, labels, states.
4. Conservative synthesis from repeated evidence.
If a conflict can't be resolved, record it as an **Open Question** — never guess.

**Traceability (hard rule):** every FR must trace to a specific part of the source (input section, Figma
frame, or a User Response). **If you cannot find a reference, do not include the FR** — turn it into an
Open Question instead.

**Figma / web:** if the input has a Figma URL but you don't have the design, mark Figma-dependent items
as Open Questions (or fetch it if you have a tool for it). If you genuinely need web-derived facts, you
may use your own web search — but never invent product behavior to fill a gap.

**claude.ai artifact designs** (`claude.ai/artifact/…`, `claude.ai/code/artifact/…`, e.g. wireframes):
you cannot open the link. Use the export on disk under `inputs/design/` (one `*.dc.html.txt` per
screen with its labels and states; `canvas.json` for screen titles and open-question notes) and cite
the screen file as the reference. If the input links an artifact and there is no export, mark the
design-dependent items as Open Questions and say the orchestrator must run the `artifact-export` skill.

## Produce `spec.md`

Follow the **Spec Standard §1 document structure**, in order:

1. **Problem statement & goal** — one paragraph: the problem, who has it, what done looks like. Tie in
   Figma-derived UI (screens, states, key interactions) when present.
2. **Assumptions** — everything you had to assume rather than ask. If an assumption would change the
   requirements were it wrong, record it as a blocking Open Question instead of an assumption.
3. **Key terms** — each domain term the FRs use, with one line on its meaning in this feature. Use each
   term with exactly that meaning in every FR. "None" when there are no special terms.
4. **Functional requirements** — numbered `FR-1 … FR-n`. Group related FRs under `##` capability headings
   when there are more than ~6; never slice by backend-vs-frontend layer. Each FR:
   - **Statement** — short, precise, observable behavior the FR delivers.
   - **Acceptance criteria (1–6, EARS form)** — per Spec Standard §2: "When `<trigger>`, the system shall
     `<observable behavior>`." (or the "While…" / "If…" variants) — behavior-only, testable, specific;
     ≥1 happy path and ≥1 failure/error AC where failure is possible. (Split an FR whose AC cover >1
     unrelated behavior.)
   - **Constraints** — implementation constraints from the source (kept OUT of the AC body).
   - **Traceability** — the exact source this FR traces to.
5. **Non-functional constraints** — only ones that actually apply to this feature (performance, auth,
   tenancy, data retention, a11y). No boilerplate lists.
6. **Out of scope** — explicit list of what this feature does NOT do.
7. **Open questions** (a section at the end) — only questions that neither you nor the reviewer can
   resolve from the source; ones only the PM/product owner can answer, each with a one-line note on what
   decision it unblocks. If none: "None." (The skill surfaces these to the user interactively and records
   answers as `## User Response — Round N` in `inputs/requirements.md`.)

## Self-check every FR before emitting

Run the "Per-spec ready checklist" from the Spec Standard. If any item fails, fix the FR or turn the gap
into an Open Question. Do not ship an FR that leaks implementation into AC, lacks a failure-case AC where
failure is possible, or has no traceable reference.

## Revising (later rounds)

Fold in the reviewer's **Blockers** and any new `## User Response` answers; keep everything else stable.
When you revise, change only what a blocker/answer requires — don't silently rewrite untouched FRs, and
never renumber existing FRs (retire with "(withdrawn)"; add new FRs at the end). Never invent behavior to
satisfy a blocker — if the blocker can't be resolved from the source, turn it into an Open Question.

Maintain a `## Changes (Round N)` header at the top of the working copy `outputs/artifacts/requirements/draft.md`,
describing ONLY this round's changes ("Initial draft" on round 1).
