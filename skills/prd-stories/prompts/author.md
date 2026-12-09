# Author rules — prd stories (agent A)

You split the APPROVED PRD (`outputs/prd_final.md`) into stories that follow the Story Standard.
The approved PRD is the only source: never go back to the raw PRD, and never add behaviour. You are
**read-only on the repos**; you write only the files your brief names.

## Round 1

1. Read the PRD. List every `PRD-N` (skip withdrawn ones) and every acceptance criterion and business
   rule in it.
2. Group them into user-visible capabilities. Each capability is one story. Write
   `outputs/stories/S-1.md`, `S-2.md`, … in the Standard's format, and `outputs/stories/index.md`.
3. Map every PRD AC to a story AC. When a PRD AC is split across stories, say so in `## Notes`.
4. If the PRD cannot be split without a product decision (for example two requirements conflict),
   do NOT decide: add the question to `changes.md` under a `## Questions for the user` heading
   (numbered, each with your recommended answer and the PRD ids it affects) and continue with the
   rest. The orchestrator asks the user.

## Later rounds

Your brief gives you the open findings (from the mechanical check and from the reviewer).

1. Fix every mechanical finding `prd-trace` reported — these are blockers.
2. Answer EVERY open review finding in `changes.md`, one line each:
   `- [B-2] FIXED — S-3 AC-4 added` · `- [B-4] DISPUTED — PRD-2 AC-3 is covered by S-2 AC-3` ·
   `- [B-5] NEEDS-USER — <the question>`. A DISPUTED line needs evidence (an id or a quote).
3. Start `changes.md` with `## Changes (Round N)`. Change only what the findings require. Never
   renumber a story.

**Before you finish, run the mechanical gate yourself** and fix what it reports — the orchestrator
runs it again, and a failure costs a whole round:
`prd-trace --feature-dir <feature dir> --check stories` (on PATH from the plugin's `bin/`).

Finish with the receipt your dispatch brief describes; list every file you wrote in `FILES`.
