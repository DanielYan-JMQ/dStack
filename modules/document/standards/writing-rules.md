# Writing Rules

The rules every document type follows, whoever writes or reviews it. Each standard cites this file
instead of repeating it. Reviewers cite a broken rule by its id: `[P3] §5.2 — breaks W13 — …`.

**Rule ids are stable.** A removed rule leaves a gap; never renumber. A new rule takes the next free id.

Rules marked *(checked)* are also found by `doc-store check` as report-only warnings. A warning
never blocks a write. When a rule makes a sentence worse, fix the sentence another way.

## Language

- **W1. English by default.** A doc is written in English only. A second language (today only
  中文) is added only when the person asks for it explicitly (`--lang en+zh`, or "in English and
  Chinese" in the request). The doc type's standard then says how the two languages are paired.
- **W2. Rules for 中文 text.** The rules below are for English. 中文 text follows W10, W11, W12
  and W13: the same facts, the same names, technical terms kept in English, code in code format.

## Sentences

- **W10. One idea per sentence.** Split a sentence over 25 words into two. *(checked)*
- **W11. Active voice with a real actor.** "The hook blocks the commit", not "The commit is
  blocked". Passive is fine only when the actor is unknown or does not matter.
- **W12. Answer first, reason second.** Do not build up to the point.
- **W13. One name per thing.** Repeat it. Do not switch to a synonym for variety.
- **W14. Whole sentences** in prose, with their articles and verbs. Tables, labels and evidence
  cells may be short.
- **W15. Short paragraphs** of 2–4 sentences. Use a list or a table for three or more items, or for
  any comparison.

## Words

- **W20. The common word.** use (not utilize, leverage), help (not facilitate), start (not commence),
  many (not myriad), look at (not delve into), about (not regarding), so (not hence), also (not
  furthermore). *(checked)*
- **W21. Exact technical terms.** Keep a term in its exact form: symlink, middleware, migration,
  idempotent, foreign key. Never swap it for "simpler" words. A term the reader may not know gets a
  short definition in brackets on first use.
- **W22. Code format** for file paths, commands, flags, identifiers and values.
- **W23. No AI vocabulary:** additionally, crucial, delve, enhance, foster, landscape, pivotal,
  robust, seamless, showcase, testament, underscore, vibrant. *(checked)*
- **W24. Say "is" or "has",** not "serves as", "stands as", "boasts". *(checked)*
- **W25. No abstract metaphor nouns:** substrate, wedge, vector, nexus, harness (as a figure),
  scaffolding (as a figure), paradigm, north star, flywheel. Use the concrete word.

## Phrasing

- **W30. Literal, not figurative.** No metaphor, idiom or flourish where a literal phrase exists:
  "a parameter worth varying", not "a dial worth turning"; no "low-hanging fruit", "boils down to".
- **W31. No will of their own.** Code, docs, tests and tools do not "know" or "defend". Name the
  real actor: "the assertion fails".
- **W32. No "not just X, but Y".** State the point. *(checked)*
- **W33. No filler:** "in order to" (write "to"), "it is important to note that", "it's worth
  noting", "as you may know", "interestingly". *(checked)*
- **W34. One hedge at most,** and prefer "may".
- **W35. No vague attribution** ("experts believe"). Name the source or delete the claim.
- **W36. No trailing "-ing" phrase that adds no fact** ("…, ensuring reliability").
- **W37. No generic conclusion.** End with a specific fact, plan or decision.
- **W38. No chatbot phrases or praise openers** ("I hope this helps", "Great question").

## Punctuation and format

- **W40. Dashes.** No em dash or en dash as a connector between clauses; use a period or a comma.
  Allowed: number and date ranges (`5–10`, `14:30–20:19`), and the fixed owner form in lists and
  tables (`Check the log — Daniel`). *(checked)*
- **W41. A colon goes before a list or an example,** never as a connector in the middle of a sentence.
- **W42. Sentence-case headings.**
- **W43. Bold only what the reader must not miss.** No bold label that restates its line.
- **W44. No decorative emoji.**

## Diagrams

- **W50. One connected flow** from what triggers it. Every box is reached from the trigger. Separate
  pairs of boxes are not a flow; use a table for a side-by-side comparison.
- **W51. At most 6 boxes, at most 8 words per label,** in plain words a person would say. No status
  tags such as "Tests: pass". A fact that needs a sentence goes in the text.
