---
name: no-comments
description: Hunt alibi comments, the ones that justify a shortcut, a workaround or a path not taken, and do the work they excuse. Use before committing a diff that adds comments or lint/type suppressions, and when the user asks to sweep a diff, files or a repo for them.
---

# No comments

The code is the proof. An **alibi** is a comment that argues for the code because the code can't stand alone: why the right fix was skipped, why a case is unhandled, why a workaround is fine. The right thing was usually the hard one. The next session reads the alibi as a decision and skips the hard thing again, so an alibi is unfinished work: finish it, and the comment has nothing left to say.

## Recognising one

- **It argues.** "For now", "simpler to", "would require", "out of scope", "good enough", "intentionally not", "should never happen", "kept for compatibility", "instead of X, because".
- **It is long.** The more reasons a comment gives, the less the code proves.
- **It is syntax.** `eslint-disable`, `@ts-expect-error`, `rubocop:disable`, `#[allow]`, a skipped test, a swallowed error: each silences a check that was right until shown otherwise.
- **It explains our own code's surprise.** We can reshape our code, so a surprise in it is a rename, a type or a redesign waiting to happen.

What survives is a **foreign fact**: behaviour of a dependency, platform or protocol we can't change, on a live path, that you confirmed today by running it or reading its source or docs. It states the fact in a sentence and leaves the argument out. License headers, generated blocks, public API docs and formats the repo's own rules require also stay.

## Steps

1. **List.** Take the files the user named, or the diff against the base branch with uncommitted and untracked files. List every comment and suppression in scope; for a diff, those on added lines. Done when each one is on the list with its `file:line`. An empty list ends the run.
2. **Judge.** Read the code with the comment covered, then give each entry one verdict: **foreign fact** with its evidence, **echo** (the code already says it), or **alibi** with the hard path it avoids. You probably wrote some of these, and their reasons will sound right to you, so evidence decides. A claim you can't confirm is an alibi. Done when no entry lacks a verdict.
3. **Do the hard path.** Delete the echoes. For each alibi, make the root-cause fix it argued against, remove the workaround, and delete the comment. A claimed constraint ("must run before X", "do not remove") becomes a type, a test, a runtime check or a lint. Rewording, shortening or moving an alibi to a doc or commit message leaves the work undone. Done when each alibi's code would pass review with no explanation.
4. **Surface what is left.** An alibi stays open only when its fix needs the user's decision or reaches beyond the task. Delete the comment and put it to the user instead, so it is seen once by the person who decides rather than obeyed by every later session.
5. **Report**, open ones first: `file:line`, the hard path skipped, what it would take, and your recommendation. Then what you fixed, and each foreign fact kept with its evidence. Echoes are a count.
