---
name: drive-setup
description: Use to set up a project so any agent can drive its real app the way a user does — any language, framework or platform (Laravel, Spring Boot, Python, a CLI, an API). Reads the repo and writes a project-local skill, .claude/skills/drive-<app>/, with Launch, Doctor, Drive, Evidence and Cleanup sections and a feature map, then proves it once end to end. Invoked as /eureka:drive-setup. Triggers on "set up a drive skill", "make a control skill for this repo", "teach agents to run this app", or when a project has no scripted way to prove UI, CLI or service behaviour.
---

# drive-setup — make a project's app drivable by agents

**Level:** bigger skill of the drive module (`modules/drive/README.md`). It asks the user what the
code cannot answer, and it calls no other skill. Other skills use the drive skill it writes through
`drive-run`, the small skill of the module.

Adapted from pstack's `create-verification-skill` (MIT, Lauren Tan; source commit `4d765844`; license
in `third_party/pstack/LICENSE`). The text below is pstack's, with these changes for Claude Code (and one
addition, the Outbound question and Safety section): the
skill lands in `.claude/skills/drive-<app>/` and is named `drive-<app>`, questions go through the
question dialog, the upkeep skill is `/eureka:drive-maintain`, and nothing is committed.

Every serious project needs a scripted way to drive the real app and prove behavior: launch it, exercise a feature the way a user would, and capture evidence. This skill generates that as a project-local Claude Code skill (`.claude/skills/drive-<app>/`) tailored to the repo. You write the generator's output for the next agent, not for a human: it will be read cold, mid-task, by an agent that has never seen the app.

## 1. Interview the repo, not the user

Answer these from the codebase and only ask the user what you cannot observe, through the question dialog (`AskUserQuestion`):

- **Surface:** what does a user actually touch? A web UI, a CLI/TUI, a desktop app, an API, a mobile app, a library? A repo can have several; pick the primary one and note the rest.
- **Run:** how does the app start locally? Prefer the repo's own documented dev command (package scripts, Makefile, README quickstart). Note ports, env vars, seed data, auth.
- **Drive:** how can an agent interact with it programmatically? Existing harnesses first — Playwright/Cypress specs, expect scripts, PTY helpers, curl-able endpoints, a debug port. Only then pick a generic recipe: browser/CDP for web and Electron, a tmux/PTY harness for CLI/TUI, plain HTTP for services.
- **Observe:** what evidence can be captured? Screenshots, terminal transcripts, response bodies, logs, exit codes, DB state.
- **Isolate:** can two instances run side by side (ports, data dirs, profiles)? If not, say so in the generated skill: refusing to double-drive a shared instance beats corrupting the user's session.
- **Outbound:** what can reach a real person or system (mail, SMS, push, webhooks, partner APIs, remote storage)? A verification instance often reads the developer's real env and keys, so one drive can send a real message. Send mail to a local sink (for example Mailpit) so it can still be proven. For a host set by an env key, override that key to an empty or dead value in the instance's own config. Use a hosts-file block only for hosts hard-coded in the code. Write the result into the generated skill as a **Safety** section: what goes to a sink, what is blocked, and what stays uncovered and must not be claimed as verified.

If the checkout doesn't build or start as-is, fix that first (or report it precisely) before generating; a skill written against a broken base teaches wrong steps. When an irrelevant missing asset blocks startup (a static dir the API never serves, a sample config), the generated skill may create it, clearly marked as verification scaffolding, and remove it in cleanup.

## 2. Generate the skill

Write `.claude/skills/drive-<app>/SKILL.md` with YAML frontmatter (`name: drive-<app>` and a `description` that names the app, the surface, and when to reach for it, with trigger words such as "run the app", "prove it works", "repro this" — without frontmatter the skill never registers) and these sections, each grounded in what the interview actually found (no placeholders left):

- **Safety:** the outbound guard from step 1, and a Doctor check that the main guard is active (for example: the mailer points at the sink).

- **Launch:** the exact command that starts the app for verification, and how to tell it's ready (a log line, a prompt). Launch must reach a usable state from an empty data dir, including any migrations and seed data. Ready means usable, not just that a process answers. A database health check can pass while its init scripts are still running. Include teardown. For a short-lived CLI or TUI there is no server to keep alive: launch means build the binary (or install deps) once, then start each drive in its own isolated PTY or tmux session.
- **Doctor:** one read-only check that answers "is this instance worth driving?" — process up, right version/build, port owned by us, auth valid. An agent runs this first whenever anything looks off.
- **Drive:** the harness recipe with real selectors/commands from this repo, not examples. Prefer stable handles (ARIA labels, data attributes, prompt strings, route paths) over coordinates and tab order.
- **Evidence:** what to capture for a proof and where it goes. State the proof standards: exercise the real user path, not internal setters or test-only endpoints; capture the action and the resulting state, not just the final screen; verify side effects (files written, rows inserted, messages sent) alongside what's visible; mocks only where a production boundary already isolates the external system. When the safe path is a dry-run or test mode, verify what it actually skips by observing (files, network, git refs) rather than trusting its name: some dry-runs still touch the network or open a browser.
- **Cleanup:** how to tear down instances the run created. Never kill by process name; kill what you started. Cleanup removes instances and scratch state, never the evidence: proof artifacts survive the teardown, in a location the skill names.
- **Helpers:** any script the skill ships is executable and its invocation is shown in the skill body. A helper the reader has to reverse-engineer is not a helper.

## 3. Seed the feature map

Create `.claude/skills/drive-<app>/features/README.md` plus one file per user-facing feature you can identify (aim for the top 3-5 to start, from routes, commands, menus, or docs). Follow the shape in [`references/feature-map-example/`](references/feature-map-example/), with a README index and one file per feature. Each file answers, from the user's point of view: what the feature is, how to reach it, how to drive it with the harness, and what observable end state proves it works. The four H2s are `Sub-features`, `How to get to it (user POV)`, `Driving it with <harness>`, and `Gotchas`. If the seed data lacks a precondition that a journey needs, the journey reports a failure and the reason goes in that feature's `Gotchas`. Never weaken the journey to make it pass. The map is the repo's maintained verification source; a proof that drives one convenient entry point is incomplete when the map lists others.

## 4. Prove the generated skill before handing it over

Run its own instructions end to end once: launch, doctor, drive ONE mapped feature (one is enough; the map exists so later runs can cover the rest), capture evidence, clean up. After cleanup, confirm the evidence still exists at the named location — a cleanup that eats the proof fails this step. Fix what fails, and run the generated cleanup after every failed iteration too, so broken attempts don't strand processes and ports. A generated skill that was never executed is a draft, not a deliverable. If you proved it in a stand-in for the real target (a container in place of a fresh VM, a local stack in place of a remote one), list every setup step the stand-in did that the target will not. Those steps stay unverified until a run on the real target covers them.

## 5. Offer the maintenance loop

Point the user at `/eureka:drive-maintain` for keeping the map honest as the app changes. Suggest a cadence only if they ask.

## 6. Hand it over uncommitted

Leave every generated file uncommitted. Report the files written, the feature proven in step 4, where its evidence is, and any stand-in steps still unverified. The user decides what to commit. Follow the target repo's `CLAUDE.md` for anything else it says about files and tests.
