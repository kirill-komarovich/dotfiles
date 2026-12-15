#!/bin/sh
# Ardia's control socket reaches every profile, so agents get only `ardia browse`
# in tabs their session opens in the agents' profile; the rest asks or is denied.
# Ardia opens no tab for --profile <name> (0.9.0), only for the id, so the hook
# puts the id on every tab-opening command.
in=$(cat)
[ "$(printf '%s' "$in" | jq -r .tool_name)" = Bash ] || exit 0
cmd=$(printf '%s' "$in" | jq -r '.tool_input.command // ""')
case $cmd in *[Aa][Rr][Dd][Ii][Aa]*) ;; *) exit 0 ;; esac

profile=${ARDIA_AGENT_PROFILE:-sky}
pid=
if printf '%s\n' "$cmd" | grep -Eq 'browse[[:space:]].*(open|goto|navigate|visit|tab[[:space:]]+new)|ardia[[:space:]]+repl'; then
  cache=${TMPDIR:-/tmp}/ardia-guard/$(printf '%s' "$in" | jq -r '.session_id // "none"')-$profile
  pid=$(cat "$cache" 2>/dev/null)
  if [ -z "$pid" ]; then
    pid=$(ardia call profiles.list --json 2>/dev/null |
      jq -r --arg n "$profile" '.[] | select((.name | ascii_downcase) == ($n | ascii_downcase)) | .id' | head -n1)
    [ -n "$pid" ] && mkdir -p "${cache%/*}" && printf '%s' "$pid" >"$cache"
  fi
fi

result=$(printf '%s\n' "$cmd" | awk -v P="$profile" -v pid="$pid" '
function decide(kind, reason) { print kind "\t" reason }
function unquote(w) { gsub(/^["'\''`]+|["'\'';`)]+$/, "", w); return w }
function has(list, w) { return index(" " list " ", " " w " ") > 0 }

function opening(seg, verb,    i, v, at, rest, m) {
  v = ""
  for (i = 1; i <= nw; i++) {
    if (word[i] == "--profile" && i < nw) v = word[i + 1]
    else if (word[i] ~ /^--profile=/) v = substr(word[i], 11)
  }
  if (v != "" && tolower(v) != tolower(P) && v != pid) {
    decide("D", "ardia browse opens tabs only in the agents profile (" P "); leave --profile out")
    return seg
  }
  if (pid == "") {
    decide("D", "ardia-guard could not find the " P " profile in Ardia to open the tab in")
    return seg
  }
  if (v != "") {
    if (!match(seg, /--profile[= \t]+/)) return seg
    at = RSTART + RLENGTH
    if (substr(seg, at, 1) ~ /["'\'']/) at++
    return substr(seg, 1, at - 1) pid substr(seg, at + length(v))
  }
  at = index(seg, "browse") + 6
  rest = substr(seg, at)
  if (!match(rest, (verb == "tab" ? "(^|[ \t])tab[ \t]+new" : "(^|[ \t])" verb) "([ \t;&|]|$)")) return seg
  m = RSTART + RLENGTH - 1
  if (substr(rest, m, 1) ~ /[ \t;&|]/) m--
  return substr(seg, 1, at - 1) substr(rest, 1, m) " --profile " pid substr(rest, m + 1)
}

function browse(seg, from,    i, verb, sub2) {
  for (i = from; i <= nw; i++) {
    if (word[i] == "-h" || word[i] == "--help") return seg
    if (word[i] ~ /^-/) { if (has(BVAL, word[i])) i++; continue }
    if (word[i] ~ /^[0-9]*[<>]/) { if (word[i] ~ /[<>]$/) i++; continue }
    if (verb == "") { verb = word[i]; continue }
    sub2 = word[i]; break
  }
  if (verb == "") return seg
  if (verb == "here") decide("D", "ardia browse here takes the user tab; open one with ardia browse open <url>")
  else if (verb == "tab") {
    if (sub2 == "new") return opening(seg, "tab")
    if (sub2 != "close") decide("D", "ardia browse tab " (sub2 == "" ? "list" : sub2) " reaches the user tabs; use the tab your session opened")
  }
  else if (has("open goto navigate visit", verb)) return opening(seg, verb)
  else if (has("read a11y vitals", verb) && sub2 != "") decide("A", "ardia browse " verb " <url> may open tabs outside the agents profile")
  else if (has("read a11y vitals", verb)) return seg
  else if (verb == "diff" && sub2 == "url") decide("A", "ardia browse diff url opens tabs outside the agents profile")
  else if (verb != "diff" && !has(OWN, verb)) decide("A", "ardia browse " verb " may reach beyond the agents profile")
  return seg
}

function repl(seg) {
  if (!match(seg, /[^ \t;&|(]*ardia[ \t]+repl([ \t]|$)/)) { decide("A", "ardia repl with flags before repl skips the agents profile prelude"); return seg }
  if (pid == "") { decide("D", "ardia-guard could not find the " P " profile in Ardia for the repl"); return seg }
  return substr(seg, 1, RSTART - 1) "env ARDIA_AGENT_PROFILE_ID=" pid " bash \"$HOME/.agent-shared/ardia-repl.sh\"" substr(seg, RSTART + RLENGTH - (substr(seg, RSTART + RLENGTH - 1, 1) ~ /[ \t]/))
}

function segment(seg,    n, w, i, j, first, sub1, sub2) {
  n = split(seg, w, /[ \t]+/)
  nw = 0
  for (i = 1; i <= n; i++) if (w[i] != "") word[++nw] = unquote(w[i])
  for (i = 1; i <= nw; i++) {
    if (word[i] ~ /^[A-Za-z_][A-Za-z0-9_]*=/ || has(WRAP, word[i]) || (i > 1 && word[i] ~ /^-/)) continue
    first = word[i]; break
  }
  if (first == "") return seg
  sub(/.*\//, "", first)
  if (first != "ardia") { if (!has(FILTER, first)) decide("O", first); return seg }
  for (j = i + 1; j <= nw; j++) {
    if (has("-h --help --version --skill", word[j])) return seg
    if (word[j] ~ /^-/) { if (has(GVAL, word[j])) j++; continue }
    if (sub1 == "") { sub1 = word[j]; if (sub1 == "browse") return browse(seg, j + 1); if (sub1 == "repl") return repl(seg); continue }
    if (word[j] == "-h" || word[j] == "--help") return seg
    if (sub2 == "") sub2 = word[j]
  }
  if (sub1 == "" || has("methods commands", sub1) || (sub1 == "skills" && has("get list", sub2)) ||
      (sub1 == "config" && has("get list path check", sub2))) return seg
  decide("A", "ardia " sub1 " reaches every Ardia profile, not just " P)
  return seg
}

function line_(s,    out, ops, start, len) {
  out = ""
  gsub(/>&/, ">\001", s); gsub(/<&/, "<\001", s)
  ops = "(&&|\\|\\||;|\\||&|\\$\\(|`|\\(|\\))"
  while (match(s, ops)) {
    start = RSTART; len = RLENGTH
    out = out segment(substr(s, 1, start - 1)) substr(s, start, len)
    s = substr(s, start + len)
  }
  out = out segment(s)
  gsub(/\001/, "\\&", out)
  return out
}

BEGIN {
  WRAP = "env command exec time nohup xargs sudo nice"
  GVAL = "--data-dir --port --ws --timeout"
  BVAL = "--session --namespace --data-dir --port --cdp --ws --max-output --idle-timeout --screenshot-dir --screenshot-format --screenshot-quality --init-script --profile --label --enable --timeout -s --selector --links --limit --filter --block --fields --where --match --out --tags"
  FILTER = "head tail grep rg sort uniq wc cut tr jq echo printf sleep cd true"
  OWN = "text perf react flow read-urls links click dblclick type fill press key keydown keyup keyboard hover focus check uncheck select drag edit-cell upload download scroll scrollintoview wait screenshot shot pdf snapshot snap eval evaluate js close quit exit back forward reload refresh pushstate get is form query find mouse set network storage cookies state frame dialog console errors issues styles logpoint highlight trace profiler record session"
}
{
  if (delim != "") {
    print "L\t" $0
    t = $0; gsub(/^[ \t]+|[ \t]+$/, "", t)
    if (t == delim) delim = ""
    next
  }
  print "L\t" line_($0)
  if (match($0, /<<-?[ \t]*["'\'']?[A-Za-z_][A-Za-z0-9_]*/)) {
    delim = substr($0, RSTART, RLENGTH); gsub(/^<<-?[ \t]*["'\'']?/, "", delim)
  }
}')

if printf '%s\n' "$cmd" | grep -Eqi 'com\.ardia\.browser|ArdiaControl|ardia-core|ardia-libc|ProgramsV3|Application Support/Ardia'; then
  result=$(printf '%s\nD\tArdia data folder, control socket and core binary are off limits; use ardia browse' "$result")
fi

reasons() { printf '%s\n' "$result" | awk -F '\t' -v k="$1" '$1 == k && !seen[$2]++ { printf "%s%s", (n++ ? "; " : ""), $2 }'; }
denied=$(reasons D)
asked=$(reasons A)
rewritten=$(printf '%s\n' "$result" | sed -n 's/^L	//p')
others=$(reasons O)

if [ -n "$denied" ]; then
  decision=deny reason=$denied
elif [ -n "$asked" ]; then
  decision=ask reason=$asked
elif [ "$rewritten" != "$cmd" ]; then
  # Rewriting needs a decision: allow only what runs nothing but ardia.
  decision=allow reason="runs in Ardia's $profile profile"
  [ -n "$others" ] && decision=ask
else
  exit 0
fi

jq -n --arg d "$decision" --arg r "ardia-guard: $reason" --arg c "$rewritten" --argjson in "$in" '
  {hookSpecificOutput: ({hookEventName: "PreToolUse", permissionDecision: $d, permissionDecisionReason: $r}
    + (if $d != "deny" and $c != $in.tool_input.command then {updatedInput: ($in.tool_input + {command: $c})} else {} end))}'
