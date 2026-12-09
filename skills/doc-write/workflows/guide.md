# Guide workflow

The contract is `modules/document/standards/guide/standard.md`. Do the work in this order.

1. **Read every source and take notes with keys.** For each fact, note the key and locator
   (`S1 retry.py:12`, `S2 "quoted phrase"`, `S3 @ 17:57`) and whether it is checked (seen in code or
   a capture) or only stated. Note where two sources disagree.
2. **Check stated claims against the code** when a code source exists. A claim the code contradicts
   is a conflict; a claim the code cannot show stays `(stated: S#)`.
3. **Pick the body** by the topic: how something works, what was decided, or both (standard §
   Sections). Keep only sections with content; list the rest in `meta.json` `omitted`.
4. **Write each fact once**, from the notes. Write nothing the notes do not hold.
5. **Two languages** only when `languages` lists `zh`: add the `**中文。**` blocks last, then
   compare numbers, dates and names in each pair.
6. **Reread as the named reader.** Cut repeated facts and any sentence that does not help that
   reader explain the topic. Then run the standard's ready checklist.

`meta.json` fields for a guide: `topic_status`, `how_sure`, `sources`, `last_checked` (today),
`languages`, `omitted`.
