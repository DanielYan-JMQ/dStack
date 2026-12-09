# Guide Standard

A guide helps one person understand a bounded topic well enough to explain it to the reader the
request names: their team, their manager, or themselves. It explains what the topic is, how it works,
where it stands, and what is still open. It is not a reference: config tables, every error code and
troubleshooting go to the `system` doc or a runbook.

## The rules that matter most

1. **Facts only from the sources.** Never add a person, date, place, tool, number or environment the
   sources do not give. A fact the guide needs and the sources lack is `Unknown — <who would know>`.
2. **Say each fact once.** A conflict or an open item is written out only under "Conflicts and open
   questions"; a table cell or another section says "open, see below" and nothing more. Shorter
   wins: a reader should finish the guide in one sitting.
3. **Never make a claim stronger than its source.** Each claim carries a label (below). A stated
   claim is never written as checked; a proposal or a proposed date is never written as set, in the
   header, a table cell or anywhere else; one person's opinion stays that person's ("Ben thinks …");
   a decision names who decided only when the source names them. Keep the source's own words for
   decisions, dates and limits rather than a stronger paraphrase.
4. **Write for the named reader.** "Explain to my team" gets no manager section. "Report to my
   manager" gets a short "What to tell your manager" part. Nothing named: write for the requester.
5. **No empty sections.** Leave out any section the sources give nothing for. Never write a heading
   with filler, a legend nobody uses, or a `[unknown]` marker in place of a sentence.

## Sources and labels

Each source gets a key, `S1`, `S2`, …. Cite it with a locator: `S1 retry.py:12`,
`S2 "never retry 4xx"`, `S3 @ 17:57` (a chat turn time). A code source names repo, branch and short
commit once in the Sources block. Put the citation at the end of a line or table cell, not inside a
sentence. With a single source, a plain fact from it needs no label: label only what is checked,
decided, proposed, planned or your reading. General knowledge that is not in any source (what a tool
is, who makes it) is left out, or marked `(not from the sources)`.

| Label | Meaning |
|---|---|
| `(checked)` | seen in code, a capture or a test run |
| `(stated: S#)` | written or said in a source, not checked |
| `(decided: <person>)` | a named person accepted it; an agent's proposal alone is never a decision |
| `(proposed: <who>)` | suggested, not accepted |
| `(planned: <owner>)` | decided, not built yet |
| `(my reading)` | your own conclusion; it never supports a status alone |

**When sources disagree:** code wins for what is built; a dated capture wins for what runs in an
environment; the latest acceptance by the person who decides wins for a decision. State the conflict
once, in "Conflicts and open questions", with both sides and their keys.

**Place.** A claim that something works or runs names where (`sandbox`, `staging`, `production`;
or `local`, `pushed`, `merged`) when a source says it. When no source says it, say nothing about it.

## Sections

Title `<Topic> Guide`. Header line: `Status:` one word (Idea, Planned, In progress, Built, Live,
Dropped, Mixed), with a detail only when it is decided or checked · `Sources:` keys · `Checked:` date.

Then **In short**: 3–5 sentences on what it is, why, where it stands and the biggest open problem,
ending with one bold sentence. It does not restate rows of a table below.

Pick the body by what the topic is. Leave out any section with no content.

| Topic | Body sections, in order |
|---|---|
| **How something works** (code, a system, a process) | **How it works**: numbered steps, plain words, a Mermaid diagram only when it helps (one flow from the trigger, at most 6 boxes, 8 words per label). **Key rules**: 2–6 rules that explain the behaviour, each with an example from the sources. **Where things stand**: table of item, status, how we know, next and owner, only for work in progress |
| **What was decided** (a meeting, a thread, a planning chat) | **Decided**: each decision, who decided when the source says, and its reason. **Options weighed**: every option that was put forward, who proposed it, what happened to it. **Not decided yet**: each open point and proposed date, who checks it. **Next steps**: action, owner, date only when given |
| **Both** | the "how" sections first, then the "decided" ones |

Then, for any topic, each only when it has content:
- **Conflicts and open questions**: what is open or in conflict, both sides with keys, who can answer.
  For a decision topic this merges into "Not decided yet".
- **What to tell your manager**: 3–4 sentences to say aloud, then what is needed from whom. Only when
  the request names a manager.
- **Terms**: a short table of words the reader may not know, explained only from the sources.
- **Sources**: one line per key with the full citation. Required.

Keep lines short and scannable: one fact per line or bullet, not a paragraph of many facts.

A two-language guide (only when asked: `languages` lists `zh`) adds a `**中文。**` block after each
English block, with the same facts, numbers, dates and names; technical terms stay in English.

## Size

Aim for 40–100 lines. A topic with one or two source files needs no more than 80. Go longer only
when the sources hold that much distinct content.

## Ready checklist

- [ ] Every fact traces to a source key with a locator; nothing is invented to fill a section.
- [ ] Every conflict between sources is stated once, with both sides.
- [ ] No claim is stronger than its source: stated is not checked, proposed is not set, an opinion keeps its owner.
- [ ] The reader is the one the request named; no manager section unless asked.
- [ ] No empty heading, unused legend, leftover placeholder or repeated fact.
- [ ] The writing rules hold (`doc-store check` shows no style warning a rewrite could fix).

## Review

The reviewer reads the guide cold, then against its sources. A P1: a fact not in the sources, a
stated claim written as checked, a conflict left out, or a wrong status. A P2: a fact repeated, an
unclear step, a missing locator. Pass = no P1 and no P2.

## `meta.json`

The guide folder holds a `meta.json`: `type`, `topic_status`, `how_sure` (a list of
`{part, level, reason}`), `sources` (`key`, `kind`, `ref`, `date`; for a chat also `transcript`,
`read`, `topic`, `people`), `last_checked`, `languages`, `omitted` (sections left out, with a reason).
