import json
import os
import re
import shlex
import sys

# Ardia's control socket reaches every profile, so agents get only `ardia browse`
# on tabs their session opened in the agents' profile; the rest asks or is denied.
# Ardia resolves --profile by id; by name it fails to open the tab (Ardia 0.9.0).
PROFILE = os.environ.get("ARDIA_AGENT_PROFILE", "p-mxnx63v1dp2b-8")
PROFILE_NAMES = {PROFILE, "sky"}

PROTECTED = re.compile(
    r"com\.ardia\.browser|ArdiaControl|ardia-core|ardia-libc|ProgramsV3|Application Support/Ardia",
    re.I,
)

GLOBAL_VALUE_OPTS = {"--data-dir", "--port", "--ws", "--timeout"}
BROWSE_VALUE_OPTS = {
    "--session", "--namespace", "--data-dir", "--port", "--cdp", "--ws", "--max-output",
    "--idle-timeout", "--screenshot-dir", "--screenshot-format", "--screenshot-quality",
    "--init-script", "--profile", "--label", "--enable", "--timeout",
}
WRAPPERS = {"env", "command", "exec", "time", "nohup", "xargs", "sudo", "nice"}
OPERATORS = {";", "&&", "||", "|", "&", "(", ")", "|&", ";;"}

READ_ONLY = {
    ("methods", None), ("skills", "get"), ("skills", "list"), ("config", "get"),
    ("config", "list"), ("config", "path"), ("config", "check"), ("commands", None),
}

OPENS_URL = {"open", "goto", "navigate", "visit"}
OWN_TAB = {
    "read-urls", "links", "click", "dblclick", "type", "fill", "press", "key", "keydown", "keyup",
    "keyboard", "hover", "focus", "check", "uncheck", "select", "drag", "edit-cell", "upload",
    "download", "scroll", "scrollintoview", "wait", "screenshot", "shot", "pdf", "snapshot", "snap",
    "eval", "evaluate", "js", "close", "quit", "exit", "back", "forward", "reload", "refresh",
    "pushstate", "get", "is", "form", "query", "find", "mouse", "set", "network", "storage",
    "cookies", "state", "frame", "dialog", "console", "errors", "issues", "styles", "logpoint",
    "highlight", "trace", "profiler", "record", "session",
}

decisions = []


def decide(kind, reason):
    decisions.append((kind, reason))


def strip_heredocs(text):
    lines, out, delim = text.split("\n"), [], None
    for line in lines:
        if delim is not None:
            if line.strip() == delim:
                delim = None
            continue
        out.append(line)
        m = re.search(r"<<-?\s*['\"]?([A-Za-z_][A-Za-z0-9_]*)['\"]?", line)
        if m:
            delim = m.group(1)
    return out


def split_words(line):
    lex = shlex.shlex(line, posix=True, punctuation_chars=";&|()")
    lex.whitespace_split = True
    lex.commenters = "#"
    return list(lex)


def invocations(words):
    at_start = True
    for i, w in enumerate(words):
        if w in OPERATORS or w.endswith("$") or w in {"`", "$("}:
            at_start = True
            continue
        if not at_start:
            continue
        if re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*=.*", w) or w in WRAPPERS or (w.startswith("-") and i):
            continue
        at_start = False
        if os.path.basename(w.strip("`")) == "ardia":
            rest = []
            for x in words[i + 1:]:
                if x in OPERATORS:
                    break
                rest.append(x)
            yield rest


def option_value(args, name):
    for i, a in enumerate(args):
        if a == name and i + 1 < len(args):
            return args[i + 1]
        if a.startswith(name + "="):
            return a.split("=", 1)[1]
    return None


def positionals(args, value_opts):
    out, skip = [], False
    for a in args:
        if skip:
            skip = False
            continue
        if a.startswith("-"):
            if a in value_opts:
                skip = True
            continue
        out.append(a)
    return out


def in_profile(args, what):
    profile = option_value(args, "--profile")
    if profile in PROFILE_NAMES:
        return True
    decide("deny", f"{what} opens tabs only in the agents' profile: add --profile {PROFILE}")
    return False


def check_browse(args):
    if not args or "-h" in args or "--help" in args:
        return
    pos = positionals(args, BROWSE_VALUE_OPTS)
    if not pos:
        return
    verb, rest = pos[0], pos[1:]
    if verb == "here":
        decide("deny", f"ardia browse here takes the user's tab; open one with ardia browse open <url> --profile {PROFILE}")
    elif verb == "tab":
        sub = rest[0] if rest else "list"
        if sub == "new":
            in_profile(args, "ardia browse tab new")
        elif sub != "close":
            decide("deny", f"ardia browse tab {sub} reaches the user's tabs; use the session's own tab, opened with --profile {PROFILE}")
    elif verb in OPENS_URL:
        in_profile(args, f"ardia browse {verb}")
    elif verb == "diff" and rest[:1] == ["url"]:
        decide("ask", "ardia browse diff url opens tabs outside the agents' profile")
    elif verb not in OWN_TAB and verb != "diff":
        decide("ask", f"ardia browse {verb} may reach beyond the agents' profile")


def check(args):
    pos = positionals(args, GLOBAL_VALUE_OPTS)
    if not pos or {"-h", "--help", "--version", "--skill"} & set(args[: args.index(pos[0])] if pos else args):
        return
    sub, rest = pos[0], pos[1:]
    if sub == "browse":
        check_browse(args[args.index("browse") + 1:])
    elif (sub, rest[0] if rest else None) in READ_ONLY or (sub, None) in READ_ONLY or "--help" in rest or "-h" in rest:
        return
    else:
        decide("ask", f"ardia {sub} reaches every Ardia profile, not just the agents' profile")


def main():
    data = json.load(sys.stdin)
    if data.get("tool_name") != "Bash":
        return
    cmd = data.get("tool_input", {}).get("command", "")
    if "ardia" not in cmd.lower():
        return
    if PROTECTED.search(cmd):
        decide("deny", "Ardia's data folder, control socket and core binary are off limits; use ardia browse in the agents' profile")
    for line in strip_heredocs(cmd):
        if "ardia" not in line:
            continue
        try:
            words = split_words(line)
        except ValueError:
            decide("ask", "couldn't parse a command that mentions ardia")
            continue
        for args in invocations(words):
            check(args)

    for kind in ("deny", "ask"):
        reasons = [r for k, r in decisions if k == kind]
        if reasons:
            print(json.dumps({"hookSpecificOutput": {
                "hookEventName": "PreToolUse",
                "permissionDecision": kind,
                "permissionDecisionReason": "ardia-guard: " + "; ".join(dict.fromkeys(reasons)),
            }}))
            return


main()
