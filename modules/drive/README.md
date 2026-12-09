# drive — start a project's real app and use it like a user

`drive` makes a project's app something an agent can start, use and stop, with proof. Each project
gets its own drive skill, `.claude/skills/drive-<app>/`, with Launch, Doctor, Drive, Evidence,
Cleanup and Safety parts and a feature map. Eureka's skills make that skill, keep it in line with
the app, and run it for other skills.

Design background: `docs/modules-design.md` §5.15. The `prove` module (§5.8) uses `drive-run` for
its "drive the app" ability; `drive` itself judges nothing beyond the journey it drove.

## Skills

| Skill | Level | What it does |
|---|---|---|
| `/eureka:drive-setup` | bigger | Reads the repo, asks the user only what the code cannot answer, writes the project's drive skill and its feature map, and proves it once end to end. Leaves it uncommitted |
| `/eureka:drive-maintain` | bigger | Checks the drive skill against the app after changes: one read-only subagent per feature, then one live pass over every feature. Fixes drift in the drive skill only, uncommitted |
| `/eureka:drive-run` | small | Runs the drive skill for a caller: start, health-check, drive one journey, keep the evidence, stop. Modes `once`, `up`, `drive`, `down`. Asks nothing |

A bigger skill that must see the app work (a verify, qa or reproduce step, a demo run) calls
`drive-run`. It never calls `drive-setup` or `drive-maintain`: a bigger skill never calls another
bigger skill. When `drive-run` returns `no-drive-skill` or drift, the caller points the user to the
right bigger skill.

## Why one instance and four modes

A Docker stack can take a minute to start. A verify step that checks ten acceptance criteria calls
`drive-run` with `up` once, `drive` ten times on the same instance, and `down` once. A single proof
uses `once`. `up` writes `drive-instance.json` in the run folder: what was started, the cleanup
commands, and each journey's result. `drive` and `down` read it, so the instance belongs to that
run and to nothing else.

## The module contract

| Field | For `drive` |
|---|---|
| **Abilities** | make the drive skill (`drive-setup`); keep it in line with the app (`drive-maintain`); run it for a caller (`drive-run`) |
| **Inputs** | the repo; its `.claude/skills/drive-<app>/` (SKILL.md, `features/`, helpers); for `drive-run`: `mode`, `journey`, `expect`, `instance`, `out`, `claim`, `refs` |
| **Outputs** | the project's drive skill and feature map (uncommitted); per run a folder with evidence files and `drive-instance.json`; `drive-run`'s block (`DRIVE:` lines, `RESULT: pass \| fail \| blocked \| no-drive-skill \| needs input`) |
| **Records** | `drive-run` writes one `evidence` record per driven journey, pass or fail, level `L5`, with `--copy` of the main file, when `record` is set up. A blocked journey writes none |
| **Settings** | none of its own. The drive skill names its own settings (ports, slot, evidence root such as `DRIVE_EVIDENCE`) |
| **Mechanical checks** | the drive skill's Doctor before the first drive and after any failed one; the evidence still exists after cleanup |
| **Stops** | `drive-run`: no drive skill, no outbound guard, a failed Doctor, an instance already up that it did not start. `drive-setup`: a repo that does not build. `drive-maintain`: a feature that cannot be reached, with its prerequisite |
| **Tests** | `tests/test-plugin-structure.sh`: the three skills exist, and their levels follow the rule. A live drive needs a real project, so it is proven by `drive-setup` step 4 and `drive-maintain`'s live pass, not offline |

## Rules every part keeps

- **Safety first.** No drive runs without an outbound guard: mail to a local sink, other sends
  blocked, and the rest listed as not covered. A send that is not covered is never reported as
  verified.
- **The real user path.** No internal routes, setters or test-only endpoints to cause the effect
  being proven.
- **Kill only what you started.** Never by process or container name. The user's own instance (a
  dev stack) is never driven.
- **Evidence outlives cleanup,** in the location the drive skill names, outside the repo.
- **Nothing is committed.** `drive-setup` and `drive-maintain` leave their files for the user;
  `drive-run` edits no file in the repo.

## Origin

`drive-setup` and `drive-maintain` are adapted from pstack's `create-verification-skill` and
`maintain-verification-skill` (MIT, Lauren Tan; license in `third_party/pstack/LICENSE`).
`drive-run` is new: it gives other skills one way to run a drive skill, instead of each stage
describing it in its own words.
