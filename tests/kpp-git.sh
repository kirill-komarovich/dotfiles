#!/bin/sh
set -eu
export KPP_CONFIG="$(cd "$(dirname "$0")/.." && pwd)/home/dot_config/kpp"
root=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$root"' EXIT
export GIT_CONFIG_GLOBAL="$root/gitconfig" GIT_CONFIG_NOSYSTEM=1
unset AGENT_GIT_ALLOW
failed=0

check() {
  repo=$1 want=$2
  shift 2
  for command; do
    got=$("${KPP:-kpp}" check --shell zsh --cwd "$root/$repo" "$command")
    case $got in
      *"failed on"* | *"didn't load"*) [ "$command" = "git loop" ] && continue ;;
      "$want"*) continue ;;
    esac
    printf '%s: %s\n  want %s, got %s\n' "$repo" "$command" "$want" "$got"
    failed=1
  done
}

git config --global user.name t
git config --global user.email t@example.invalid
git config --global init.defaultBranch master
git config --global alias.ci commit
git config --global alias.fph 'push --force-with-lease'
git config --global alias.undo 'reset --soft HEAD^'
git config --global alias.wip '!git add . && git commit -m wip'
git config --global alias.loop loop
mkdir "$root/empty"
for repo in plain allowed branches squash started; do
  git init -q "$root/$repo"
  git -C "$root/$repo" commit -q --allow-empty -m first
  git -C "$root/$repo" branch feat
done
git -C "$root/allowed" config agent.allow 'commit checkout worktree reset force-push clean restore'
git -C "$root/branches" config agent.allow 'commit checkout'
git -C "$root/branches" config agent.askBranches 'master release/*'
for repo in squash started; do
  git -C "$root/$repo" config agent.squashOnly master
  git -C "$root/$repo" config agent.allow commit,checkout
done
echo x >"$root/started/.git/SQUASH_MSG"

check plain ask \
  'git commit -m x' '"git" commit -m x' '/usr/bin/git commit -m x' \
  'git -c user.name="a b" commit -m x' 'git --git-dir .git commit -m x' \
  'git \
commit -m x' \
  'g=git; $g commit -m x' '$g commit -m x' 'git $verb' 'sh -c "git commit -m x"' \
  'git commit -m "unclosed' 'git checkout feat' 'git switch -c new' 'git worktree add ../w' \
  'git reset --hard' 'git reset --har HEAD^' 'git push --force' 'git push -uf origin feat' \
  'git push --force-with-lease=feat origin feat' 'git push origin +feat' 'git clean -fdx' \
  'git restore .' 'git restore --staged --worktree .' 'git ci -m x' 'git fph' 'git wip' \
  'git -c alias.x=commit x' 'git loop' 'git --git-dir .git ci -m x'
check plain pass \
  'echo "git commit"' 'grep -rn "git commit" .' 'git log --grep commit' \
  'git log --oneline # then git checkout' \
  'cat <<EOF
git commit
EOF' \
  'git status; ls' 'git commit --help' 'git reset HEAD file' 'git push origin feat' \
  'git push --dry-run --force' 'git clean -nfd' 'git restore --staged file' 'git worktree list' \
  'git merge feat' '$tool "$file"' 'echo "unclosed' 'git nonsense'

check allowed pass \
  'git commit -m x' 'git checkout feat' 'git worktree add ../w' 'git reset --hard' 'git push -f' \
  'git clean -fdx' 'git restore .'
check allowed ask "cd $root/empty && git commit -m x" 'cd $x && git commit -m x'
check empty pass 'git -C ../allowed commit -m x' 'cd ../allowed && git commit -m x'

check branches ask \
  'git commit -m x' 'git checkout --detach && git commit -m x' \
  'git switch -c release/1 && git commit -m x' 'git switch $b && git commit -m x'
check branches pass 'git switch feat && git commit -m x' 'git checkout -b new; git commit -m x'

check squash deny \
  'git commit -m x' 'git merge feat' 'git merge feat; echo merge --squash' \
  "git -C $root/plain status; git commit -m x" \
  'git switch feat && git switch master && git commit -m x' \
  'git merge --squash feat && git commit -m x && git commit -m y' 'git rebase feat' 'git pull' \
  'git reset HEAD^' 'git update-ref refs/heads/master feat' 'git branch -f master feat' \
  'git branch -D master' 'git branch -m old' 'git switch feat; git checkout -B master' \
  'git fetch . feat:master' 'git undo' 'git wip'
check squash pass \
  'git merge --squash feat && git commit -m x' 'git merge --abort' 'git reset --merge' \
  'git switch feat && git commit -m x' \
  'git switch -c new && git commit -m x && git rebase master' 'git branch -f feat master' \
  'git branch -d feat' 'git push origin feat' 'git fetch'
check squash ask \
  'git push' 'git push origin master' 'git push origin feat:master' 'git push origin HEAD' \
  'git push --all' 'git push origin $b' '$g merge feat' 'cd $x && git merge feat'
check started pass 'git commit -m x'

[ "$failed" = 0 ] && echo 'kpp git rules pass'
exit "$failed"
