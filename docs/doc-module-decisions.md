# Doc module — agreed decisions

This file tracks what Daniel and Claude agreed for the doc module. It covers the product shape only.
How to build the infra, and the writing workflow for each doc type, come later and are listed under
"Not decided yet".

| | |
|---|---|
| Status | Product shape agreed; five standards (spec, prd, edd, system, guide); `/eureka:doc-compose` built; doc-publish and the index not built |
| Branch | `feature/doc-module` |
| Last updated | 2026-12-03 |

---

## 1. Purpose

- The doc module is general. It is not tied to Acme or to one project.
- It writes several types of documents. Skills control the types.
- It uses the `.env` and setup that eureka-stack already has.

## 2. Two skills

| Skill | What it does | Where it writes |
|---|---|---|
| `/eureka:doc-compose` | Writes and polishes a doc locally | Local only: the vault set in `.env` by default, or another local place the user names, such as a project's `docs/` folder |
| `/eureka:doc-publish` | Pushes a copy of a finished local doc to a remote platform | Remote: Confluence first, other platforms later |

A doc is composed and polished locally first. Publishing is a separate step the user runs when the doc
is ready.

## 3. doc-compose

### 3.1 The conversation

1. **Ask only what is missing.** If the command already names the type or topic, for example
   `/eureka:doc-compose ADR about the session cookie in the PartnerHub iframe`, skip those questions.
2. **Ask only what is missing, in order:** the doc type, the topic, the sources, the destination (one dialog; the review choice is part of the confirm dialog).
3. **Every question has a free-text answer**, not only fixed options. The options come from config,
   with the last-used choice first.
4. **Free text is recognized** and turned into a real source or destination:
   - a folder path → a local folder destination
   - a path inside the vault → a vault destination
   - a Jira key such as `PROJ-668` → a source, fetched with `fetch-jira`
   - a claude.ai artifact link → a source, fetched with `export-artifact`
   - When the input is ambiguous, ask one follow-up question.
5. **Sources can be several**, for example the current repo and a Jira ticket.

### 3.2 Destination

- The default is the vault set in `.env`.
- The user can name any other local place in free text.
- The skill fixes the kind of destination: compose writes locally, publish writes remotely.
- For now, the doc type does not restrict the destination. Per-type rules can be added later if a
  case needs one.

### 3.3 Check for similar docs before writing

Before writing, compose scans the destination for docs with a similar title or topic. If it finds any,
it lists them and asks the user: update one of these, or create a new doc. The user decides every time.

### 3.4 Confirmation before writing

Just before writing, compose shows one short summary in the chat: the type, the sources, where the file
goes, and whether an old version is archived. Nothing is written until the user says go.

This summary is only a chat message. It is not saved into the document or any file.

## 4. doc-publish

- The user can name the local file to publish, and the remote target: a URL, a space, a folder or a
  parent page.
- If the user names no file, publish uses the doc in the current context, for example the one just
  composed.
- Publish writes the remote page link and version back into the doc's `meta.json`. Publishing the same
  doc again updates the same remote page instead of creating a new one.
- Publish sends only the document text. It never sends `meta.json`.

## 5. Doc layout: one folder per doc

```
PartnerHub Embedded SSO Reference/
├── PartnerHub Embedded SSO Reference.md   the document, with no metadata in it
├── meta.json                        the doc's metadata (§6)
├── assets/                          diagrams and images used by the doc
└── _versions/
    └── 2026-12-02T1105.md           exact copy of an earlier text, made before each replace
```

- **The document file has the same name as its folder.** It is never `index.md` or `README.md`,
  because Obsidian finds notes and links by file name.
- **The document stays clean.** All metadata lives in `meta.json`, so the same text reads well in
  Obsidian, on GitHub and when published.
- **Old versions are kept inside the doc's folder**, in `_versions/`. No version is ever deleted or
  overwritten in place.
- **Older docs get upgraded when touched.** When compose works on a doc that does not follow this
  layout, for example a single loose `.md` file, it converts it to the folder layout. The old text is
  kept in `_versions/`.

## 6. Metadata (`meta.json`)

Each doc records:

| Field | Meaning |
|---|---|
| type | The doc type |
| composed | Date and time the doc was composed or last updated |
| sources | What the doc is based on. For a code repo: repo, branch and latest commit at compose time. Also Jira keys, links and files used |
| published | For each remote copy: the URL or page id, the version, and when it was published |

The commit is recorded so that a later review checks the doc against the same code version the writer
read.

## 7. Index

- **A general index script in eureka-stack.** `doc-index <folder>` scans the doc folders and writes one
  `_index.md` at the destination's root: doc, type, last updated, based on, published.
- It is a script, not a skill. Compose and publish run it automatically after each write. The user can
  also run it by hand.
- **Custom indexes stay outside eureka.** A destination's config can name an "after write" command that
  compose runs after writing. For the Acme vault that is
  `python3 ~/.claude/skills/app-doc-write/generate-index.py`. Compose runs the command without knowing
  what it does.
- That script currently skips only `_Archive` folders. It would also index the `_versions/` copies,
  so it needs a small change before it is used with this layout.

## 8. Rules for every doc

These come from Daniel's global rules and the vault note `_Meta/Doc Formats.md`:

- Simple English: one idea per sentence, active voice, no idioms, exact technical terms.
- No AI attribution anywhere, including published version messages.
- No secrets in any doc. Name where a secret lives, never its value.
- Never delete a doc and never overwrite one in place (see §5).

## 9. Config

| What | Where |
|---|---|
| Secrets and machine paths: the default vault path, the Confluence base URL and account, the name of the Keychain item that holds the token | eureka-stack `.env` |
| Settings that differ per project: local destinations, remote targets, the "after write" command | A small config file in the project. Proposed: extend the existing `docs/agora/agora.project.json` |

## 10. Standards: one central place

- The module lives in `modules/document/`. `modules/` holds one folder per feature module; the doc
  module is the first.

- Every document standard lives in `modules/document/standards/<type>/`. Skills read the standard from there; no
  skill keeps its own copy.
- Each type has `standard.md` (sections, rules, ready checklist) and `skeleton.md` (the empty
  document). An optional `excerpt.md` shows tone with a short real passage: shape, not facts. Full
  sample documents are not used: they cost too much context and get copied.
- The first types are agora's three working documents: `spec`, `prd` and `edd`. They moved from the
  agora skills into `modules/document/standards/`, and the gaps found against public standards were closed:
  - spec: key terms (glossary), as in ISO/IEC/IEEE 29148 and GitHub Spec Kit
  - prd: why now, and success metrics with baseline, target, method and check date
  - edd: goals and non-goals, security and privacy, observability, and performance
- A `system` type documents finished work (§7 of its standard defines `meta.json`). It replaces the
  vault's Stripe-style reference format.
- PRD and EDD were improved against big-tech formats (Atlassian/Lenny PRD, Google design doc, Uber
  RFC): header tables with status rules, release criteria, dependencies, rollback/recovery kinds,
  compliance, observability with alert evaluators, and stable ids. Assumed answers follow option A:
  an answer stays assumed only when a wrong answer changes one cited `PRD-N` or `BR-N` and no scope,
  milestone, or stored or sent data.
- Each standard went through rounds of review by two independent reviewers (Fable, Codex); samples
  live in the vault under `_Meta/Doc Samples/`.
- Open: a withdrawn `API-N` needs a `Status: withdrawn` line that `contract-check` understands (a
  tooling change). Rules for API idempotency and large-table migrations are deferred.
- Other human-facing formats (ADR, Diátaxis how-to, history log) come next, in the same layout.

## 11. Not decided yet

1. How to build the rest of the infra: doc-publish, the `doc-index` script and the per-project "after
   write" command. doc-compose is built as a skill plus one script (`doc-store`), and its questions
   use the Claude question dialog (`AskUserQuestion`), as Daniel asked on 2026-12-03.
   - A human slash call asks the missing items in one dialog (type, topic, sources, destination),
     then one confirm dialog that also holds the review choice. A similar-doc question (only when a
     similar doc exists) or a transcript question (only when the session id is missing) adds one
     dialog. Then it hands the work to **one orchestrator subagent**, so a long chat stays out
     of the writing. Another skill calls it explicitly with parameters and `--mode write`; then the
     caller itself is the orchestrator and nothing is asked.
   - Review modes: `self` (checklist), `pair` (two reviewers, report only), `loop:N` (fix P1/P2 and
     repeat), `none`. Reviewers run as shell commands through `run-model.sh`, named in
     `modules/document/reviewers.json` (default pair: codex and fable). Outputs stay in the doc's
     `_reviews/` folder.
   - The orchestrator returns a fixed short result (path, one-sentence summary, questions for Daniel,
     gaps, check results, top findings, sources) plus a JSON line for a calling skill.
   - After the first Fable + codex review (2026-12-03), Daniel chose: the review choice sits in the
     confirm dialog; reviewer names stay in `_reviews/` and `meta.json` (doc-publish never sends
     them); a doc cites a chat by its short session id and window, with the full path only in
     `meta.json`.
   - Safety in the script, not only in the text: every replace goes through `doc-store write`
     (copy first, atomic); `doc-store check` scans for secrets and AI attribution before any review;
     a review without a `VERDICT:` line is a failure, never a pass; Claude reviewers get `--add-dir`
     for the doc and source folders; `chat:this` uses `CLAUDE_CODE_SESSION_ID`.
   - After the second review (2026-12-03): `doc-store write` refuses a draft with a secret or an
     attribution line (`--accept-hits` for a false positive); reviewers read only redacted copies of
     the sources in the run's `review/` folder; `run-model.sh` skips `--add-dir` only for a read-only
     codex (it reads the whole disk) and adds it again after a usage-limit fallback; `claude-auto-fable` runs at
     `--effort high`, like `claude-auto-opus`.
   - After the third review (2026-12-03): every source a reviewer reads (chat, Jira, URL, file,
     pasted text) is a redacted copy in `review/`; only code repos are read in place. A review
     counts only when its last line is the verdict, and PASS with a P1 or P2 listed is invalid.
     Work folders older than 14 days are removed when a new one is made.
   - After the first real run (a pstack guide, 2026-12-03), the guide standard changed: §5 ideas use
     labelled lines (Rule, Why, Example, Common mistake); the header's `Based on` is one short line
     per key, with detail in a Sources block at the end; the §4 diagram is one connected flow from
     its trigger; the guide speaks in the first person. Reviewer stderr keeps only its last 100
     lines, and a loop that ends on REVISE lists its open P1/P2 findings.
2. The writing workflow for each doc type, including whether every type goes through the scored review
   loop.
3. The human-facing doc types. The starting point is the formats in `_Meta/Doc Formats.md`: PRD
   (PR/FAQ), design doc, ADR, reference, how-to, history log, plus the bilingual guide and the AI brief
   from the doc-work knowledge transfer note.
4. Which remote platforms besides Confluence.
5. Whether `/eureka:doc` stays as one entry point that hands over to compose or publish.

### After the pstack brainstorm (2026-12-04)

The owner reviewed the ideas taken from pstack's writing skills and decided:
- **Built:** one writing-rules file with stable ids (`standards/writing-rules.md`, W1–W51); a
  report-only style check in `doc-store write` and `check`; one Diátaxis mode stated in each standard;
  diagram label limits (W50, W51); repeated review findings become rules (in the map file); a link
  check (`tests/test-doc-links.sh`); one map file (`docs/doc-module-map.md`).
- **Guide name and language.** A guide is named `<Topic> Guide`, with no dash and no language mark.
  A doc is in English only; Chinese is added only when the person asks for it (`--lang en+zh`).
  Existing guides keep their old names until they are updated.
- **No dash as a connector** (W40). The guide's labels and turning-point headings use a colon.
- **Not built:** the wording-only pass by a fresh model (cost; revisit if docs still read badly) and
  the ketchup-style result items (a question for the eureka process, not the doc module).

- **Review after the result** (2026-12-04). A human call asks one dialog before writing (only what is
  missing) and no confirm dialog. The doc is written with the self-check. After the result, one
  "Review it?" dialog offers no review, `pair` or `loop:2`; the choice goes to the same orchestrator,
  which runs `orchestrator.md` §8 (review only). `--review` still sets the review up front.
- **Review in the first dialog** (2026-12-05, replaces "Review after the result"). A simple doc needs
  one dialog, not two. The review choice (no review, `pair`, `loop:2`) is a question in the same
  dialog as type, topic, sources and destination. Nothing is asked after the result. With all five
  missing, Topic is left out and the title comes from the request's words (4 questions at most).
