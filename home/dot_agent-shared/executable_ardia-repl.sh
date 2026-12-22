#!/bin/bash
# kpp runs agents' `ardia repl` and `ardia browse script` through here. Repl's globals are frozen, so the
# prelude shadows them with top-level consts that open tabs in the agents' profile; it shares
# the code's first line so Ardia's line numbers still match the agent's code.
set -euo pipefail
pid=${ARDIA_AGENT_PROFILE_ID:?ardia-repl: run ardia repl; kpp names the agents profile}
case ${1-} in
  repl) run=(ardia repl) ;;
  script) run=(ardia browse script) ;;
  *) echo "ardia-repl: first argument must be repl or script" >&2; exit 2 ;;
esac
shift

flags=() code= given=
while (($#)); do
  case $1 in
    -e) code=$2 given=1; shift 2 ;;
    -f) code=$(cat -- "$2") given=1; shift 2 ;;
    --timeout | --out | --session | --namespace | --max-output | --idle-timeout | --data-dir | --port | --cdp | --ws) flags+=("$1" "$2"); shift 2 ;;
    -*) flags+=("$1"); shift ;;
    *) if [ -f "$1" ]; then code=$(cat -- "$1"); else code=$1; fi; given=1; shift ;;
  esac
done
[ -n "$given" ] || [ -t 0 ] || code=$(cat)
[ -n "$code" ] || exec "${run[@]}" ${flags[@]+"${flags[@]}"}

if printf '%s' "$code" | grep -Eq '(^|[^A-Za-z0-9_$])(globalThis|this|eval|Function|constructor|Reflect|require|import|__proto__|__ardia[A-Za-z0-9_]*|__agentTabs)([^A-Za-z0-9_$]|$)'; then
  echo "ardia-repl: code may not name globalThis, this, eval, Function, constructor, Reflect, require, import, __proto__ or the repl's internals" >&2
  exit 2
fi

tmp=$(mktemp "${TMPDIR:-/tmp}/ardia-repl.XXXXXX")
trap 'rm -f "$tmp"' EXIT
{ tr '\n' ' ' <"$(dirname "$0")/ardia-repl-prelude.js" | sed "s/__PID__/$pid/"; printf '%s\n' "$code"; } >"$tmp"
"${run[@]}" ${flags[@]+"${flags[@]}"} -f "$tmp"
