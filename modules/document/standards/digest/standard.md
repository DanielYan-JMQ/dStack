# Digest Standard

The standard for a **session digest**: a short summary of one Claude session, written from its copy
in the record folder. `/eureka:session-digest` writes it through `/eureka:doc-write` (target: a
`file` from `record session path --digest`). It lives in the doc module's central standards folder
(`modules/document/standards/digest/`), next to `skeleton.md`.

**Mode: reference.** A digest is a list of exact facts with pointers, not a story of the session.

**Writing.** Follow `modules/document/standards/writing-rules.md` (English only; rule ids W1–W51).

## 1. When to use it

- Before a handover, a pause or a catch-up: a later session or a person reads the digest instead of
  the whole conversation.
- As an extra source for a doc written from a chat: it shows where the decisions are. The doc still
  cites the chat turns.

**Readers:** the user, and later agents. It stays in the private record folder; it is not published.

## 2. Sections, in this order

1. **Title line** — `# Digest: <session title>`.
2. **Header line** — `Session \`<full id>\` · <first date> to <last date> · <working folder> · <branch>`.
3. **Asked** — each separate request of the user, one line each, in the order asked.
4. **Decided** — each decision: `<decision>. Why: <reason>. (<record id when there is one>; <date>)`.
5. **Changed** — commits, files, settings or documents that changed, with paths or hashes.
6. **Open** — what is still unresolved, or waits on the user.
7. **Corrected** — each time the user corrected the AI: what was wrong, and the rule that came out of it.

Every section is present. An empty section holds the one word `none`.

## 3. Rules

- **Facts only from the sources:** the session copy (`S1`), the records made in the session
  (`record query --session`), the session's index row (`record sessions`: title, dates, working
  folder, branch), the views made from the copy (`record session outline`, `--role user`), and an
  earlier digest of the same session. Never add a fact that is in none of them. A header field the
  row lacks is `unknown`.
- **Read cheaply, miss nothing:** read the outline first, and the user's messages in full (they
  hold Asked and Corrected). Then read the parts of the copy the outline points to (commits, paths,
  decisions), and always the last messages. With an earlier digest, take everything before it from
  that digest and read only the messages after it (`--since last-digest`) in full.
- **A later digest is complete:** it covers the whole session, not only what is new. Items from
  the earlier digest stay when still true; an item the new messages changed is written as the new
  state.
- **Exact:** copy paths, commands, ids, hashes and numbers as the source writes them.
- **Final state:** a decision that changed later is written once, as the final one, with
  `(changed on <date>)`.
- **Records first:** when a record (`DEC-n`, `PRF-n`) holds a decision or a proof, use its words and
  give its id.
- **Short:** one line per item; no section over 15 lines. A long session keeps the items that a
  later reader needs to continue the work.
- **No secrets:** write where a secret lives, never its value.
- **Who:** the user by name or "the user"; the AI as "the agent". No other AI names.
- **No source keys in the text** (`S1`): the header line names the session, and record ids point to
  the records.

## 4. Ready checklist

- [ ] Title line and header line in the exact form of §2, with the full session id.
- [ ] All five sections, in order; an empty one says `none`.
- [ ] Every request of the user appears under Asked, in order.
- [ ] Every decision has a reason and a date; a record id when a record exists.
- [ ] Changed names real paths, commits or settings from the sources.
- [ ] Open lists only what is still open at the end of the session.
- [ ] Every correction by the user is under Corrected, with the rule it gave.
- [ ] No fact that the sources do not hold; no secret value; no story.

## 5. Review

A digest is not reviewed by default. When a caller asks for a review, the reviewers use the checklist
above and check each line against the session copy.
