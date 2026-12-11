#!/bin/sh
# Permission rules can't do this: a user-level deny or ask beats any repo-level
# allow, and allow rules are ignored in bypassPermissions. A hook "ask" still
# prompts in bypass mode, and repos opt out through their settings `env`.
# A repo opts into squash-only branches with `git config agent.squashOnly master`
# (git config, not settings env, so it holds in every worktree and needs no restart).
# `git config agent.allow commit` adds to AGENT_GIT_ALLOW for that repo, and
# `git config agent.askBranches 'master release/*'` keeps allowed commits asking
# on those branches; a detached HEAD asks too.
in=$(cat)

allowed() {
  case " $AGENT_GIT_ALLOW $(git -C "$(repo_dir)" config --get agent.allow 2>/dev/null | tr ',' ' ') " in *" $1 "*) return 0 ;; esac
  return 1
}

git_runs() {
  printf '%s\n' "$cmd" | grep -Eq "(^|[^[:alnum:]_.-])git([[:space:]]+(-[Cc][[:space:]]+[^[:space:]]+|-[^[:space:]]+))*[[:space:]]+$1([^[:alnum:]-]|\$)"
}

has() { printf '%s\n' "$cmd" | grep -Eq "$1"; }

gated=
gate() { allowed "$1" || gated="$gated $1"; }

denied=
deny() { denied="${denied:+$denied; }$1"; }

asked=
ask() { asked="${asked:+$asked; }$1"; }

repo_dir() {
  cwd=$(printf '%s' "$in" | jq -r '.cwd // empty')
  dir=$(printf '%s\n' "$cmd" | sed -nE 's/.*(^|[[:space:]])git[[:space:]]+-C[[:space:]]+([^[:space:];&|]+).*/\2/p' | head -n1)
  [ -n "$dir" ] || dir=$(printf '%s\n' "$cmd" | grep -oE '(^|[;&|(][[:space:]]*)cd[[:space:]]+[^[:space:];&|)]+' | tail -n1 | sed -E 's/.*cd[[:space:]]+//')
  dir=${dir#\"}; dir=${dir%\"}; dir=${dir#\'}; dir=${dir%\'}
  case $dir in
    '') dir=$cwd ;;
    "~"*) dir=$HOME${dir#"~"} ;;
    /*) ;;
    *) dir=$cwd/$dir ;;
  esac
  printf '%s' "$dir"
}

on_ask_branch() {
  globs=$(git -C "$(repo_dir)" config --get agent.askBranches 2>/dev/null)
  [ -n "$globs" ] || return 1
  branch=$(git -C "$(repo_dir)" symbolic-ref --short -q HEAD 2>/dev/null) || return 0
  set -f
  for glob in $(printf '%s' "$globs" | tr ',' ' '); do
    case $branch in $glob) set +f; return 0 ;; esac
  done
  set +f
  return 1
}

gate_commit() {
  if ! allowed commit; then
    gated="$gated commit"
  elif on_ask_branch; then
    ask "commit on ${branch:-detached HEAD}"
  fi
}

squash_only() {
  dir=$(repo_dir)
  protected=$(git -C "$dir" config --get agent.squashOnly 2>/dev/null) || return 0
  [ -n "$protected" ] || return 0
  branch=$(git -C "$dir" symbolic-ref --short -q HEAD 2>/dev/null)
  pattern=$(printf '%s' "$protected" | tr ' ,' '||')

  if has "(^|[^[:alnum:]_.-])push([[:space:]]+[^;&|]*)?[[:space:]:]($pattern)([[:space:];&|]|\$)"; then
    ask "pushing $protected"
  fi
  if has "update-ref[[:space:]]+([^;&|]*[[:space:]])?(refs/heads/)?($pattern)([[:space:];&|]|\$)" ||
    has "branch[[:space:]]+([^;&|]*[[:space:]])?-([fMmDd]|-force|-move|-delete)[[:space:]]+([^;&|]*[[:space:]])?($pattern)([[:space:];&|]|\$)"; then
    deny "$protected moves only by git merge --squash <branch> && git commit"
  fi

  printf '%s\n' "$protected" | tr ' ,' '\n\n' | grep -qxF "$branch" || return 0

  squashing=
  has "merge([[:space:]]+[^;&|]*)?[[:space:]]--squash" && squashing=1
  squash_msg=$(git -C "$dir" rev-parse --git-path SQUASH_MSG 2>/dev/null)
  case $squash_msg in /*) ;; *) squash_msg=$dir/$squash_msg ;; esac
  [ -f "$squash_msg" ] && squashing=1

  if git_runs merge && ! has "merge([[:space:]]+[^;&|]*)?[[:space:]]--(squash|abort)"; then
    deny "on $branch, merge only with git merge --squash <branch>, then git commit -m '<subject>'"
  fi
  if git_runs commit && [ -z "$squashing" ]; then
    deny "on $branch, commit only a squash: git merge --squash <branch> first; commit on a branch otherwise"
  fi
  if git_runs '(rebase|cherry-pick|revert|am|pull)' ||
    { git_runs reset && ! has "reset[[:space:]]+--merge"; }; then
    deny "on $branch, only git merge --squash and its commit (git reset --merge drops a squash)"
  fi
}

case $(printf '%s' "$in" | jq -r .tool_name) in
  Bash)
    cmd=$(printf '%s' "$in" | jq -r '.tool_input.command // ""')
    git_runs commit && gate_commit
    git_runs '(checkout|switch)' && gate checkout
    git_runs 'worktree[[:space:]]+add' && gate worktree
    squash_only
    ;;
  EnterWorktree) gate worktree ;;
  Agent)
    printf '%s' "$in" | jq -e '.tool_input.isolation == "worktree"' >/dev/null && gate worktree
    ;;
esac

if [ -n "$denied" ]; then
  jq -n --arg r "$denied" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
  exit 0
fi

reason=
[ -n "$gated" ] && reason="git${gated} needs approval. Allow per repo with git config agent.allow."
[ -n "$asked" ] && reason="${reason:+$reason }$asked needs approval."
[ -n "$reason" ] || exit 0
jq -n --arg r "$reason" \
  '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask", permissionDecisionReason: $r}}'
