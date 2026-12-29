#!/bin/bash
# Runs a command on a terminal of its own (made by script) and types an answer as soon as the command
# asks a question. Prints what the terminal showed and passes the exit code on; code 124 after the time
# limit, so that a question nobody answers fails a test instead of blocking the whole run.
# Usage: bash on-terminal.bash <command>...
#   TYPE_ANSWER   the line to type at the question (default: only Enter)
#   TYPE_SECOND   the line to type at a second question (default: only Enter)
#   TYPE_EARLY    1 = also press Enter before the command starts
#   STDERR_FILE   send the standard error of the command to this file, not to the terminal
#   TERMINAL_LIMIT_SECONDS   time limit (default 60)
set -uo pipefail

readonly QUESTIONS='\[Y/n\]|\[1-4, Enter = 1\]|Press Enter'
readonly EXIT_TIMEOUT=124
limit="${TERMINAL_LIMIT_SECONDS:-60}"

work="$(mktemp -d)"
trap 'rm -rf "${work:?}"' EXIT
mkfifo "$work/keyboard"
# Open for reading and writing: the keyboard never reports its end while this script runs.
exec 9<> "$work/keyboard"
screen="$work/screen"
: > "$screen"

command=("$@")
shown=("$screen")
if [ -n "${STDERR_FILE:-}" ]; then
  : > "$STDERR_FILE"
  # shellcheck disable=SC2016 # the inner bash expands its own arguments
  command=(bash -c 'exec "$@" 2> "$0"' "$STDERR_FILE" "$@")
  shown+=("$STDERR_FILE")
fi

if [ "${TYPE_EARLY:-0}" = 1 ]; then
  printf '\n' >&9
fi
# script on macOS refuses a named pipe as its input, so cat passes the keys on; cat ends with this script,
# the only writer. Descriptor 3 belongs to bats, which would wait for a left-over process that holds it.
# shellcheck disable=SC2002 # cat is needed, see above
if [ "$(uname -s)" = Darwin ]; then
  cat "$work/keyboard" 3>&- 9>&- | script -q /dev/null "${command[@]}" > "$screen" 2>&1 3>&- 9>&- &
else
  cat "$work/keyboard" 3>&- 9>&- | script -qec "$(printf '%q ' "${command[@]}")" /dev/null > "$screen" 2>&1 3>&- 9>&- &
fi
terminal=$!

typed=0
while kill -0 "$terminal" 2> /dev/null; do
  if [ "$(cat "${shown[@]}" | grep -oE "$QUESTIONS" | wc -l)" -gt "$typed" ]; then
    if [ "$typed" = 0 ]; then
      printf '%s\n' "${TYPE_ANSWER:-}" >&9
    else
      printf '%s\n' "${TYPE_SECOND:-}" >&9
    fi
    typed=$((typed + 1))
  fi
  if [ "$SECONDS" -ge "$limit" ]; then
    kill "$terminal"
    cat "$screen"
    echo "on-terminal: no end after $limit seconds, stopped" >&2
    exit "$EXIT_TIMEOUT"
  fi
  sleep 0.1
done
code=0
# Without the writer cat ends, too; wait would wait for it.
exec 9>&-
wait "$terminal" || code=$?
cat "$screen"
exit "$code"
