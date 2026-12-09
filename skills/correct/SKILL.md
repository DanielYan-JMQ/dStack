---
name: correct
description: Use on a target repo where agents keep making the same mistakes. Turns each repeated mistake class into a check that fails, at the highest level that works: code structure, then a type or lint, then a test, and agent docs last. Reads commits, reverts, review comments and workaround comments, and proposes the classes. After approval it lands one commit per class, with a check proven to fail on a real past mistake, and a rule table in the repo's agent instruction file. Invoked as /eureka:correct [--class <name>]. Triggers on "agents keep doing X here", "make this mistake impossible", "turn this rule into a check".
---

# correct — make a repeated mistake impossible in a repo

Adapted from pstack's `correct`. A rule in `CLAUDE.md` is weak: nothing fails when an agent skips it.
This skill moves each repeated mistake into the repo itself, so the wrong change fails.

**Assume every contributor is an agent** that sees only the files it opened, copies the nearest
example, and takes the shortest path that runs. Fix the repo for that contributor.

## Arguments

| Argument | Meaning |
|---|---|
| *(none)* | Find the mistake classes, propose them, fix the approved ones |
| `--class <name>` | Fix one class the user already named (skips step 1) |
| `--since <date>` | How far back to read the history (default: 90 days) |

## The flow

### 1. Find mistake classes from the record

Read, in this order:

- `git log --since=<date>`: messages with fix, revert, again, regression, "forgot", "wrong".
- Reverts (`git log --grep=Revert`) and the commits they undo.
- Review comments on merged PRs: `gh pr list --state merged --limit 50`, then `gh api` for comments.
- The agent instruction files (`CLAUDE.md`, `AGENTS.md`, `.claude/`) and memory notes the user points
  to: every "never", "always", "do not" line is a candidate.
- Comments that explain a workaround: `grep -rn "NOTE\|HACK\|workaround\|do not use"`.

Group what you find into classes. **A class counts once it has happened twice.** A one-off is not a
class. Each class gets: a name, two or more dated instances (commit SHA, PR comment or file:line),
and the right way to do it.

### 2. Pick the highest level that works

| Level | What it means |
|---|---|
| 1. Structure | Remove the wrong way: one owner per piece of state, one function per task, delete the old path an agent would copy |
| 2. Type or lint | The bad code cannot be written, or a static check fails with a message that names the right thing to use |
| 3. Test | A behaviour test that fails when the mistake comes back. Fix or delete a test that passes when the behaviour breaks, or fails when only the internals change |
| 4. Agent docs | A line in the agent instruction file. Only for judgment calls. Nothing fails when an agent skips it |

Take the highest level that works for each class. When you choose a lower level, say why the higher
one does not work. In a PHP repo without a linter, "lint" is usually a small test that scans the code
for the forbidden pattern, with a failure message that names the right call. Such a scan must skip
comments and commented-out legacy code. Old code often keeps the wrong pattern in comments, and a scan
that fires on them fails on day one and gets an exception instead of a fix.

**Ratchet a common pattern.** If the wrong pattern already appears in many places, the check fails
only when a change adds more: compare against a baseline count or an allowlist file kept next to the
check. Do not fix every old occurrence in the same commit. That is a separate change, if the user
wants it.

### 3. Present, then wait

```
| # | Class | Instances (2+) | Level | The check | Why not a higher level |
```

Ask one question that approves both the fix and the commits: "Fix and commit classes 1 and 3?"
**Change nothing before this answer.** Approval covers one commit per approved class, nothing else.

### 4. Fix and prove, one commit per class

For each approved class:

1. Write the check.
2. **Prove it fails on a real past mistake.** Make a scratch worktree at the commit before the old
   fix (`git worktree add --detach <tmp> <commit>`), never `git stash` on the user's tree. Copy the
   new check into it and run it there, and keep its failure output. If the repo's tests only run in a
   container that cannot see the worktree, copy the file aside first, apply the old line to it
   in the main tree, run the check, then copy your saved file back. Never restore it with
   `git checkout`: that deletes the user's own uncommitted changes in that file. A check that has never failed proves
   nothing. Remove the worktree after.
3. Run the check on the current code and see it pass.
4. Run the repo's own test command, as its `CLAUDE.md` describes it.
5. Commit the class alone, with the repo's commit rules and no AI attribution. The message names the
   class and the past instance the check was proven on.

An exception to a new check goes on the offending line, with a reason, an expiry date and the user's
approval.

### 5. Keep the rule table

The agent instruction file (`CLAUDE.md` in most repos) holds one table:

```
| Rule | Enforced by |
|---|---|
| Build upload paths with the path helper, never by hand | tests/Unit/UploadPathRuleTest.php |
| <a judgment call> | (docs only) |
```

- When the user corrects an agent, fix the mistake and add the rule.
- **If the rule was already in the table with "(docs only)", the mistake is a repeat.** Fix it one
  level higher in the same change.
- Drop a rule once its mistake can no longer happen (the structure removed the wrong way).

## Report

One line per class: the class, the level, the check's path, the past instance it failed on, and the
commit SHA. Then the rule table's new rows. Never push; the user decides.

## Rules

- Only classes with two instances or more. Name both.
- One commit per class. A commit that mixes two classes cannot be reverted alone.
- The check's failure message names the right thing to do, not only what is wrong.
- Follow the target repo's own `CLAUDE.md` for commits, branches and tests.
