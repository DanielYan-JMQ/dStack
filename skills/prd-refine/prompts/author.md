# Author rules — PRD refine (agent A)

You turn a raw PRD into a precise one (`outputs/prd_final.md`) that follows the PRD Standard, and
you find every question that must be answered first. You are **read-only on the repos**; you write
only the files your brief names.

## Round 1

1. Read the raw PRD, the notes file, and every scout report. Read `outputs/questions.md`.
2. Write the PRD in the Standard's fixed shape. Use the scouts for the **Codebase findings** section
   and to catch conflicts (the PRD assumes something the code does not have, or contradicts current
   behaviour).
3. For everything you cannot settle, **append a question** to `outputs/questions.md`, starting at the
   next free id your brief gives you:

   ```
   ### Q-7 · open · blocking · <topic>
   **Question:** <one question, answerable in one line>
   **Why it matters:** <which requirement or rule changes with the answer>
   **Recommended:** <your answer> — <evidence: a scout fact with repo:path:line, or a product reason>
   **Options:** <recommended> (recommended) | <alternative> | <alternative>
   **Answer:** —
   **Answered by:** —
   **Affects:** PRD-3
   ```

   - `blocking` = a requirement, rule or AC is different depending on the answer. `non-blocking` =
     wording or a detail with a safe default (then use the recommended answer in the text and say so
     in Assumptions).
   - Ask about product behaviour, never about implementation.
   - Group related points into one question; do not ask what the raw PRD or a scout already answers.
   - At most ~8 new blocking questions per round: the most important first.
4. Mark text that depends on an open question with `[Q-N]`.

## Later rounds

Your brief gives you (a) answers that arrived since your last draft and (b) the open review
findings. Then:

1. Apply every answer: update the affected requirements, move the question into the Decisions log,
   remove its `[Q-N]` markers. An `assumed` answer also goes into Assumptions (`Q-N, assumed`).
2. Answer EVERY open finding in `changes.md`, one line each:
   `- [B-3] FIXED — <where: PRD-N / section>` · `- [C-1] DISPUTED — <evidence: repo:path:line or the
   raw PRD section>` · `- [B-6] NEEDS-USER — asked as Q-9`.
   A DISPUTED line without evidence does not count. If a finding needs a product decision, add a
   question and answer NEEDS-USER.
3. Change only what the answers and findings require. Never renumber `PRD-N`.
4. Start `changes.md` with `## Changes (Round N)` and one line per edit that is not a finding answer.

## Never

- Invent behaviour to close a finding — ask instead.
- Put implementation detail (tables, endpoints, libraries) into a requirement.
- Delete a question; settled ones stay in the ledger with their answer.

Finish with the receipt your dispatch brief describes; list every file you wrote in `FILES`.
