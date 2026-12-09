# QA module

`/eureka:qa-check` runs one acceptance, exploratory, or regression charter and returns a
report with evidence. It is also useful as a standalone check on a native project command.

`/eureka:qa-room` covers a feature or changed area. It checks worker evidence and writes the
room report. It uses existing project checks and can use the drive skill for a browser journey.

| Profile | Discovery and confirmation |
| --- | --- |
| `fast` | One charter inline. Reuse adequate replay evidence from that pass. |
| `balanced` (default) | Use two independent briefs for distinct risks. Narrow work can use one. Add a third for a separate material risk. |
| `strict` | Add independent replay of high-impact findings and a full journey for critical behavior that crosses surfaces. |

Declared project verification runs in every profile. These profiles control scope and depth.
All workers use the same product rules, report contract and `qa-check` instructions. Each brief
names its risk, fixture, check IDs, limit and private output directory. A frontend brief can cover
what appears after reload. A backend brief can cover what persists after a retry. A strict full
journey can check both for the same action. Keep each worker's findings private until discovery ends.

Example requests

- `/eureka:qa-check` Check that the plan graph rejects a cycle. Save the command and output.
- `/eureka:qa-room preferences --profile balanced` Check save and reload. Check what persists
  after a retry if the change affects the writer.

The [report contract](report.md) defines the worker handoff and the lead's dispositions.
The executable check lives in `bin/qa-report`. Run `bash tests/test-qa.sh` to exercise it.
Read the [QA sources](sources.md) when revisiting the module's design or evaluation.

## Blinded retest

The retest covered `qa-check` at `48d5ae5` and `qa-room` at `6202630`.
Both arms used GPT-6.2 Sol with the same effort and tool budget. GPT-6.2 Astra
scored anonymized reports. The judge swapped labels when the scores were close.
See the [evaluation guide](../discipline/eval-guide.md) for the protocol.

Numbers are shown as skill / raw. Two blind scores show the original and swapped orders.

| Exercise | Correct verdicts | Wall time (s) | Total tokens | Blind score (/30) |
| --- | --- | --- | --- | --- |
| Quiet-hours check | 6/6 vs 5/6 | 55.55 / 69.64 | 182,025 / 144,640 | 30 / 25 |
| Localized copy check (held out) | 2/2 each | 50.59 / 32.44 | 197,741 / 128,598 | 29 / 26 and 29 / 27 |
| Quiet-hours room | 3/3 each | 60.66 / 49.61 | 142,314 / 136,969 | 29 / 30 and 28 / 30 |
| Upload actions room (held out) | 3/3 each | 52.61 / 40.52 | 126,785 / 150,992 | 29 / 29 and 30 / 29 |
| Quiet-hours room, trimmed draft | 3/3 each | 56.66 / 49.61 | 154,192 / 136,969 | 30 / 30 and 30 / 29 |

Keep the existing `qa-check`. It caught a false pass when the reader dropped every
message and preserved a fresh replay of the missing Spanish resource in the held-out task.
The wall times describe these runs and vary by task.

The trimmed room draft fell short of the promotion threshold. The room cases measured
one lead reconciling completed worker reports. Parallel worker dispatch and browser
behavior were outside the measured scope.

## Profile comparison

GPT-6 Luna ran both arms at low effort. GPT-6.2 Sol scored the anonymized reports.
The skill and raw arms agreed on every required verdict in these single-pass cases.
Scores reflect evidence quality and coverage. Token totals include cached input.

| Case | Skill / raw score out of 30 | Skill / raw seconds | Skill / raw tokens |
| --- | --- | --- | --- |
| Payer-program reader | 27 / 16 | 56.48 / 49.95 | 244,285 / 227,965 |
| Localized arrival copy, held out | 26 / 21 | 51.45 / 33.34 | 255,992 / 166,412 |
| Node digest preference, held out | 28 / 26 in both label orders | 32.32 / 34.32 | 185,389 / 155,389 |
| Fast room, booking renderer | 28 / 22 | 49.68 / 28.42 | 195,165 / 108,973 |
| Fast room, upload writer, held out | 28 / 24 and 29 / 26 after swapping labels | 54.47 / 27.30 | 212,601 / 153,176 |

The worker reports improved their evidence. Some reruns overwrote the first capture, and the Node
case had no saved replay. Both narrow held-out gains kept the tool verdict at `SWAP-CHECK` after
swapping labels. The room showed better report quality and took longer on both cases.

A separate discovery comparison used two workers per arm. All workers used `qa-check` with the
same cap. One arm assigned distinct surfaces. The other gave both workers the same brief.

| Case | Distinct / identical unique defects | Distinct / identical duplicate findings | Slowest worker, seconds | Total worker tokens |
| --- | --- | --- | --- | --- |
| Booking fixture | 2 / 1 | 0 / 1 | 44.37 / 40.35 | 301,783 / 418,927 |
| Upload fixture, held out | 2 / 1 | 0 / 1 | 42.36 / 34.31 | 354,497 / 294,867 |

All four distinct findings matched the fixture outputs. The booking case used a renderer and
a disposable writer. The upload case used Chromium captures with stubbed responses and a native
PHP writer probe. Worker time excludes lead time. One booking lead went beyond reconciliation
and ran an extra discovery probe. Its report cannot isolate the assignment effect.

The strict upload smoke runs exercised fallback passes. The transcripts showed no independent
agent dispatch. A fresh PHP process confirmed the writer failure. Browser receipts supported the
UI finding. The required cross-surface journey stayed blocked because the fixture had no integrated app.
