#!/usr/bin/env python3
import json
import os
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

CONFIG = Path(__file__).resolve().parent.parent / "home/dot_config/kpp"
KPP = os.environ.get("KPP", "kpp")
GITCONFIG = """[user]
name = t
email = t@example.invalid
[init]
defaultBranch = master
[alias]
ci = commit
fph = push --force-with-lease
undo = reset --soft HEAD^
wip = !git add . && git commit -m wip
loop = loop
"""
ALL = "commit checkout worktree reset force-push clean restore"

CASES = {
    ("plain", "ask"): [
        "git commit -m x", '"git" commit -m x', "/usr/bin/git commit -m x",
        'git -c user.name="a b" commit -m x', "git --git-dir .git commit -m x",
        "git \\\ncommit -m x", "g=git; $g commit -m x", "$g commit -m x", "git $verb",
        'sh -c "git commit -m x"', 'git commit -m "unclosed', "git checkout feat",
        "git switch -c new", "git worktree add ../w", "git reset --hard", "git reset --har HEAD^",
        "git push --force", "git push -uf origin feat",
        "git push --force-with-lease=feat origin feat", "git push origin +feat",
        "git clean -fdx", "git restore .", "git restore --staged --worktree .",
        "git ci -m x", "git fph", "git wip", "git -c alias.x=commit x", "git loop",
        "git --git-dir .git ci -m x",
    ],
    ("plain", "pass"): [
        'echo "git commit"', 'grep -rn "git commit" .', "git log --grep commit",
        "git log --oneline # then git checkout", "cat <<EOF\ngit commit\nEOF", "git status; ls",
        "git commit --help", "git reset HEAD file", "git push origin feat",
        "git push --dry-run --force", "git clean -nfd", "git restore --staged file",
        "git worktree list", "git merge feat", '$tool "$file"', 'echo "unclosed', "git nonsense",
    ],
    ("allowed", "pass"): [
        "git commit -m x", "git checkout feat", "git worktree add ../w", "git reset --hard",
        "git push -f", "git clean -fdx", "git restore .",
    ],
    ("allowed", "ask"): ["cd ROOT/empty && git commit -m x", "cd $x && git commit -m x"],
    ("empty", "pass"): ["git -C ../allowed commit -m x", "cd ../allowed && git commit -m x"],
    ("branches", "ask"): [
        "git commit -m x", "git checkout --detach && git commit -m x",
        "git switch -c release/1 && git commit -m x", "git switch $b && git commit -m x",
    ],
    ("branches", "pass"): [
        "git switch feat && git commit -m x", "git checkout -b new; git commit -m x",
    ],
    ("squash", "deny"): [
        "git commit -m x", "git merge feat", "git merge feat; echo merge --squash",
        "git -C ROOT/plain status; git commit -m x",
        "git switch feat && git switch master && git commit -m x",
        "git merge --squash feat && git commit -m x && git commit -m y", "git rebase feat",
        "git pull", "git reset HEAD^", "git update-ref refs/heads/master feat",
        "git branch -f master feat", "git branch -D master", "git branch -m old",
        "git switch feat; git checkout -B master", "git fetch . feat:master", "git undo", "git wip",
    ],
    ("squash", "pass"): [
        "git merge --squash feat && git commit -m x", "git merge --abort", "git reset --merge",
        "git switch feat && git commit -m x",
        "git switch -c new && git commit -m x && git rebase master", "git branch -f feat master",
        "git branch -d feat", "git push origin feat", "git fetch",
    ],
    ("squash", "ask"): [
        "git push", "git push origin master", "git push origin feat:master",
        "git push origin HEAD", "git push --all", "git push origin $b", "$g merge feat",
        "cd $x && git merge feat",
    ],
    ("started", "pass"): ["git commit -m x"],
}


def main():
    with tempfile.TemporaryDirectory() as root:
        root = Path(os.path.realpath(root))
        (root / "gitconfig").write_text(GITCONFIG)
        env = os.environ | {
            "GIT_CONFIG_GLOBAL": str(root / "gitconfig"),
            "GIT_CONFIG_NOSYSTEM": "1",
            "KPP_CONFIG": str(CONFIG),
            "CLAUDE_CODE_SHELL": "/bin/zsh",
        }
        env.pop("AGENT_GIT_ALLOW", None)

        def git(repo, *args):
            subprocess.run(["git", "-C", root / repo, *args], env=env, check=True)

        (root / "empty").mkdir()
        for repo in ["plain", "allowed", "branches", "squash", "started"]:
            (root / repo).mkdir()
            git(repo, "init", "-q")
            git(repo, "commit", "-q", "--allow-empty", "-m", "first")
            git(repo, "branch", "feat")
        git("allowed", "config", "agent.allow", ALL)
        git("branches", "config", "agent.allow", "commit checkout")
        git("branches", "config", "agent.askBranches", "master release/*")
        for repo in ["squash", "started"]:
            git(repo, "config", "agent.squashOnly", "master")
            git(repo, "config", "agent.allow", "commit,checkout")
        (root / "started/.git/SQUASH_MSG").write_text("x")

        def check(case):
            repo, expected, command = case
            command = command.replace("ROOT", str(root))
            event = {"tool_name": "Bash", "cwd": str(root / repo), "tool_input": {"command": command}}
            out = subprocess.run(
                [KPP, "claude"], input=json.dumps(event), env=env, capture_output=True, text=True
            )
            answer = json.loads(out.stdout)["hookSpecificOutput"] if out.stdout else {}
            got = answer.get("permissionDecision", "pass")
            reason = answer.get("permissionDecisionReason", "")
            broken = any(s in reason for s in ("failed on", "didn't load")) and "loop" not in command
            ok = got == expected and out.returncode == 0 and not broken
            return ok, f"{repo}: {command!r}: expected {expected}, got {got} {reason}{out.stderr}"

        cases = [(repo, want, c) for (repo, want), cs in CASES.items() for c in cs]
        with ThreadPoolExecutor(8) as pool:
            failed = [text for ok, text in pool.map(check, cases) if not ok]
    print("\n".join(failed) or f"{len(cases)} cases pass")
    sys.exit(bool(failed))


main()
