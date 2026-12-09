---
name: archify
description: "Create validated architecture, workflow, sequence, data-flow, lifecycle/state, ERD, class, tree, timeline and waterfall diagrams as explorable standalone HTML (with SVG export), traced to repository source when drawing a real codebase. Accepts a description, a codebase or Mermaid. Use when visualizing systems, API call chains, sign-in or integration flows, pipelines, schemas, state machines, histories or timings. Also for repository architecture analysis (coupling, cycles, hotspots). Not for dashboards. Invoked as /eureka:archify. Runs the upstream Archify skill (tt-a1i/archify, Apache-2.0), installed per device by eureka-deps."
---

# archify (installed on demand)

This skill is a stub. The real skill is the upstream Archify package, pinned in the plugin's
`deps.json` and installed per device outside this repo. Do these steps first, then follow the
upstream instructions.

1. **Install or locate the package.** Run:

   ```bash
   eureka-deps ensure archify
   ```

   The last line of stdout is the package directory, for example
   `~/.local/share/eureka/vendor/archify@v3.3.4`. Call it `<ARCHIFY_DIR>` below. The first run on a
   device downloads about 24 MB. A non-zero exit means the install failed: report the message and
   stop. Do not fetch Archify any other way.

2. **Pass on an update notice.** If `ensure` printed `archify <tag> is available` on stderr, tell
   the user once, with its command (`eureka-deps update archify <tag>`). Never run the update
   yourself: it changes the pin in `deps.json`, and the user decides and commits that.

3. **Read and follow `<ARCHIFY_DIR>/SKILL.md`.** Apply these changes to its instructions:
   - Wherever it says `bin/archify.mjs`, run `node <ARCHIFY_DIR>/bin/archify.mjs`. The same holds for
     every other `bin/…` script it names.
   - Resolve its `references/…`, `schemas/…` and `examples/…` paths against `<ARCHIFY_DIR>`.
   - Prefix every `archify.mjs` command with `ARCHIFY_UPDATE_CHECK_DISABLED=1`. `eureka-deps`
     already checks for updates, so Archify's own check would only repeat it over the network.
   - Its "Update awareness" section does not apply: update notices come from step 2, and updates
     go through `eureka-deps update`.
   - Do not edit files under `<ARCHIFY_DIR>`. It is a verified, pinned copy that `eureka-deps`
     replaces on update.

4. **Where output goes.** Follow the upstream rule: a new `.archify/<type>-<slug>-<timestamp>/`
   folder in the working directory, unless the user names another place. Inside a project repo,
   ask before leaving `.archify/` folders there if the repo does not ignore them.
