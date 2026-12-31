#!/bin/bash
# bin/ardia runs agents' `ardia repl`, `ardia browse script` and `ardia browse read <url>` through here. Repl's
# globals are frozen, so the prelude shadows them with top-level consts that open tabs in the agents'
# profile; it shares the code's first line so Ardia's line numbers still match the agent's code.
set -euo pipefail
pid=${ARDIA_AGENT_PROFILE_ID:?ardia-repl: run ardia repl, which names the agents space}
here=$(dirname "$0")

clean_up() {
  rm -r "$work"
  [ -z "$session" ] || ardia browse --session "$session" close >/dev/null 2>&1 </dev/null || true
}

make_work() {
  work=$(mktemp -d "${TMPDIR:-/tmp}/ardia-repl.XXXXXX")
  trap clean_up EXIT
}

run_code() {
  { tr '\n' ' ' <"$here/ardia-repl-prelude.js" | sed "s/__PID__/$pid/"; printf '%s\n' "$code"; } >"$work/code.js"
  "${run[@]}" ${flags[@]+"${flags[@]}"} -f "$work/code.js"
}

refuse_read() {
  echo "ardia-read: $1. In the agents' profile, read <url...> takes -s, --nav, --full, --max-chars, --max-output, --timeout and --stdin; for the rest, ardia browse open <url> first, then read without a url, or read --http <url> for a page that needs no login" >&2
  exit 2
}

read_pages() {
  local args=("$@") urls=() options='{}' chars=0 stdin=
  while (($#)); do
    case $1 in
      --http | --auto) exec ardia browse read "${args[@]}" ;;
      -s | --selector) options=$(jq -c --arg s "${2-}" '.selector = $s' <<<"$options"); shift 2 || refuse_read "$1 needs a value" ;;
      --nav) options=$(jq -c '.nav = true' <<<"$options"); shift ;;
      --full) options=$(jq -c '.full = true' <<<"$options"); shift ;;
      --max-chars)
        [[ ${2-} =~ ^[1-9][0-9]*$ ]] || refuse_read "--max-chars needs a number"
        chars=$2; shift 2 ;;
      --session) shift 2 || refuse_read "$1 needs a value" ;;
      --max-output | --timeout) flags+=("$1" "${2-}"); shift 2 || refuse_read "$1 needs a value" ;;
      --stdin | -) stdin=1; shift ;;
      -*) refuse_read "$1 isn't supported with a url" ;;
      http://* | https://*) urls+=("$1"); shift ;;
      *) refuse_read "$1 isn't a full http(s) url" ;;
    esac
  done
  if [ -n "$stdin" ]; then
    while IFS= read -r url || [ -n "$url" ]; do
      case $url in
        '') ;;
        http://* | https://*) urls+=("$url") ;;
        *) refuse_read "$url isn't a full http(s) url" ;;
      esac
    done
  fi
  [ ${#urls[@]} -gt 0 ] || exec ardia browse read "${args[@]}"
  session=agent-read-$$
  run=(ardia browse --session "$session" script --close)
  code="await readPages($(jq -cn '$ARGS.positional' --args -- "${urls[@]}"), $options, $chars);"
  make_work
  run_code | tee "$work/out"
  ! grep -Eq "^✗ [0-9]+ of [0-9]+ pages failed;" "$work/out"
}

mode=${1-}
flags=() code= given= session=
case $mode in
  repl) run=(ardia repl) ;;
  script) run=(ardia browse script) ;;
  read) shift; read_pages "$@"; exit ;;
  *) echo "ardia-repl: first argument must be repl, script or read" >&2; exit 2 ;;
esac
shift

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

make_work
run_code
