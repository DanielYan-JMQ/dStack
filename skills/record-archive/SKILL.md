---
name: record-archive
description: Compress old files in the eureka record folder (session copies, digests and event months older than a number of days) into its archive folder. Only the user starts this; the records stay readable by every record command. Invoked as /eureka:record-archive [days].
disable-model-invocation: true
---

# record-archive — compress old records, only when the user asks

**Level:** bigger skill (it uses the `record` skill's setup step, then the `record` script).

Only the user starts this skill. Never run it, or `record archive --apply`, on your own or as a step
of another skill.

1. First set up what is missing: follow section 1 of the `record` skill (`skills/record/SKILL.md` in
   the plugin), then continue here.
2. Days: the argument, else ask with the question dialog (`header: "Older than"`): 180 days
   (Recommended), 90 days, 365 days, Other.
3. `record archive --older-than <days>` (no `--apply`): it lists what would be compressed, prints a
   token, and changes nothing. Show the user the count and the list (the first 20 lines and the
   total, when it is long). Nothing to compress: say so and stop.
4. Ask with the question dialog (`header: "Archive"`): "Compress these <n> files?" Options:
   "Compress them" and "Cancel". The description says: each file is replaced by a `.gz` copy under
   `archive/`, only after the copy reads back the same; `record query`, `record search` and the session
   tools still read it; a session that continues later is restored automatically.
5. On "Compress them": `record archive --older-than <days> --apply --token <token from step 3>`.
   The token works for one hour, only for the same number of days, and only while the list of files
   is the same; when it is refused, list again (step 3) and ask again. Report what it printed. Exit 1 means some files could not be
   compressed: name them; they stay where they were and are still read.

Never delete files, and never compress anything outside the record folder.
