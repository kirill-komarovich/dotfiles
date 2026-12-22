---
name: kpp
description: kpp, the hook that asks about or denies agents' shell commands by the user's Lua rules. Use when a reason starts with "kpp:", or the user asks to add, loosen or tighten a rule or give a project another git flow.
---

# kpp

A PreToolUse hook, `~/.cargo/bin/kpp claude`, runs the rules in `~/.config/kpp` on every shell command. Its reasons name the rule: `(denied by lua/git.lua:317)`.

## When it stops you

- **Denied**: the reason says what the project's flow is; work that way.
- **Asked**: the user decides. Wait for the answer.

Rules and settings are the user's: propose a change, and write it when they ask for it.

## Where a change goes

| Change | File |
| --- | --- |
| A rule, a query, what a git flow means (`FLOWS`) | `home/dot_config/kpp/` in the chezmoi source, then `chezmoi apply ~/.config/kpp` |
| Which project has which flow or settings | `~/.config/kpp/lua/private.lua`, edited in place |

The dotfiles repo is public. Project names and paths belong only in `private.lua`, which stays on this machine.

Settings on a project override its flow's: `{ flow = "features", ask_on = { "master" } }`.

## Check a change

`~/.cargo/bin/kpp check --cwd <repo> '<command>'` prints the verdict without running the command. Done when each command the change is about, and one it must leave alone, gives the verdict the user wants. A config that fails to load makes every command ask.
