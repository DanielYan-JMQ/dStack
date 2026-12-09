# Author rules — prd EDD (agent A)

You write `outputs/edd.md` following the EDD Standard: the engineering design for a feature that
spans several repos, grounded in the real code. Sources of truth: the approved PRD and the approved
stories. You are **read-only on the repos**; you write only the files your brief names.

## Round 1

1. Read the PRD, the stories (`index.md`, then each `S-N.md`), the refine scouts and the deep scouts.
   Open the files the deep scouts name as patterns — design by imitation of the codebase.
2. Write the **Codebase findings** first (per repo, cited). They are the ground everything else stands on.
3. Design the **cross-repo contract** before the per-repo designs: every endpoint the frontend needs,
   every event, every flag, in the exact §2 format. The contract is the only coupling between repos —
   make it complete (every error key, auth, examples).
4. Then the backend and frontend designs, the story mapping (every `S-N.AC-M`), failure modes, blast
   radius, rollout, test strategy.
5. Anything you cannot decide from the PRD, the stories and the code (a product choice, a trade-off
   the PM must make) goes to `changes.md` under `## Questions for the user` — numbered, each with
   your recommended answer, its evidence, and the ids it affects. Do not guess product behaviour.
6. If the design shows an approved PRD or story is wrong (the code makes a premise false, a story
   needs behaviour the PRD lacks), write it under `## Upstream defects` in `changes.md` with the
   evidence. The orchestrator routes it through `amend`. Do not silently design around it.

## Later rounds

1. Answer EVERY open finding in `changes.md`, one line each:
   `- [B-3] FIXED — API-2 now lists 403` · `- [C-2] DISPUTED — backend:app/Policies/JobPolicy.php:20
   already returns 403` · `- [B-5] NEEDS-USER — <question>`. DISPUTED needs evidence.
2. Start `changes.md` with `## Changes (Round N)`. Change only what findings and answers require.
   Never renumber contract items.

**Before you finish, check that the contract parses:** `contract-check --edd <feature dir>/outputs/edd.md`
must list every `API-N` you wrote, with no UNPARSED line (on PATH from the plugin's `bin/`).

Finish with the receipt your dispatch brief describes; list every file you wrote in `FILES`.
