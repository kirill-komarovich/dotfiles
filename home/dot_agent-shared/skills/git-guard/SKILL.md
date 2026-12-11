---
name: git-guard
description: The git-guard hook that asks or denies agent git commands, and its per-repo git config. Use when the user asks to configure, loosen or tighten it in a repo, or asks why a git command was asked or denied.
---

# git-guard

A PreToolUse hook, `~/.agent-shared/git-guard.sh` (chezmoi source: `home/dot_agent-shared/executable_git-guard.sh`). By default it asks before `git commit`, `git checkout`/`switch`, and `git worktree add` (also `EnterWorktree` and worktree-isolated agents).

## Per-repo config

Plain `git config` in the repo: shared by all its worktrees, read on every call, no restart. Values are space- or comma-separated.

| Key | Values | Effect |
| --- | --- | --- |
| `agent.allow` | `commit`, `checkout`, `worktree` | Those run without asking. |
| `agent.askBranches` | branch globs, e.g. `master release/*` | With `commit` allowed, commits on these branches (and on a detached HEAD) still ask. |
| `agent.squashOnly` | branch names, e.g. `master` | On these branches only `git merge --squash <branch>` then `git commit` is allowed; merge, rebase, cherry-pick, reset, pull and moving the branch by `update-ref`/`branch -f` are denied; pushing to them asks. |

`AGENT_GIT_ALLOW` in a repo's `.claude/settings.local.json` `env` is the older form of `agent.allow`; both count.

Typical feature-branch setup:

```sh
git config agent.allow "commit checkout"
git config agent.askBranches "master main"
```

## Suggesting config

Propose the `git config` lines and let the user choose; write them only when the user asks. A guard prompt is the user's decision to approve, so answer it by waiting, never by changing the config.
