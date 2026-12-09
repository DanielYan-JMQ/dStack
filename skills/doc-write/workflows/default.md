# Default workflow — any type without its own workflow

1. **Gather the sources.** Read every file source in full. For a repo, record the branch and the
   short commit (`git rev-parse --short HEAD`) and read the code the doc describes. For a Jira key,
   run `fetch-jira <KEY>`. Give each source a key, `S1`, `S2`, … in the order you use them.
2. **Fill the skeleton in order.** Keep every heading the standard requires. Delete conditional
   sections that do not apply, and list each one in `meta.json` under `omitted` with a one-line reason.
3. **State only what the sources support.** When a fact is missing, write `Unknown — <who would know>`
   instead of guessing.
4. **Keep the type's own rules.** Ids, exact heading forms and line forms in the standard are read by
   scripts (for example `#### API-N: METHOD /path` in an EDD); copy them exactly.
