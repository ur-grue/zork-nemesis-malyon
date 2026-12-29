#!/usr/bin/env bats
# The question of the launcher on the first start without the subtitle patch, and the double-click
# starter for macOS. The launchers run from a copy of the repo whose download script is a fake, so
# nothing is ever fetched from the network.

load helpers

setup() {
  setup_environment
  fake_scummvm
  export FETCH_LOG="$TMP/fetch.log"
  COPY="$TMP/repo"
  mkdir -p "$COPY"
  cp -R "$REPO/bin" "$REPO/scummvm" "$REPO/shader" "$REPO/dosbox" "$REPO/subtitles" "$COPY/"
  cat > "$COPY/subtitles/get-subtitles.sh" <<'FAKE'
#!/bin/bash
echo "[${1:-}]" >> "$FETCH_LOG"
[ "${FETCH_FAILS:-0}" = 0 ] || exit 1
[ -z "${1:-}" ] || { mkdir -p "$1" && : > "$1/subpatch.zfs"; }
FAKE
  LINUX="$COPY/bin/start-linux.sh"
  EXTRAS="$XDG_DATA_HOME/zork-nemesis/extras"
  DECLINED="$XDG_CONFIG_HOME/zork-nemesis/subtitles-declined"
  # The picture is chosen already, so that only the question about the subtitles comes.
  PICTURE="$XDG_CONFIG_HOME/zork-nemesis/picture"
  mkdir -p "${PICTURE%/*}" "$HOME/Library/Application Support/Zork Nemesis"
  echo smooth > "$PICTURE"
  echo smooth > "$HOME/Library/Application Support/Zork Nemesis/picture"
  QUESTION="Download the subtitle patch now? [Y/n]"
}

# Runs a command on a terminal of its own and types <answer> at its question (see on-terminal.bash).
# Usage: on_terminal <answer> <command>...
on_terminal() {
  local answer="$1"
  shift
  TYPE_ANSWER="$answer" run bash "$REPO/tests/on-terminal.bash" "$@"
}

@test "offer: Enter downloads the patch into the extras folder, and this start already uses it" {
  before="$(folder_state "$GAME")"
  on_terminal "" "$LINUX"
  [ "$status" -eq 0 ]
  [[ "$output" == *"$QUESTION"* ]]
  [ "$(cat "$FETCH_LOG")" = "[$EXTRAS]" ]
  grep -Fx "path=$XDG_DATA_HOME/zork-nemesis/view" "$TMP/seen-scummvm.ini"
  [ ! -e "$DECLINED" ]
  [ "$(folder_state "$GAME")" = "$before" ]
}

@test "offer: a no is remembered in the config folder, the game starts and the next start does not ask" {
  before="$(folder_state "$GAME")"
  on_terminal "n" "$LINUX"
  [ "$status" -eq 0 ]
  [[ "$output" == *"$QUESTION"* ]]
  [ ! -e "$FETCH_LOG" ]
  [ -f "$DECLINED" ]
  grep -q '^scummvm ' "$FAKE_LOG"
  on_terminal "" "$LINUX"
  [ "$status" -eq 0 ]
  [[ "$output" != *"$QUESTION"* ]]
  [ ! -e "$FETCH_LOG" ]
  [ "$(folder_state "$GAME")" = "$before" ]
}

@test "offer: without a terminal there is no question, no download and nothing remembered" {
  run "$LINUX" < /dev/null
  [ "$status" -eq 0 ]
  [[ "$output" != *"$QUESTION"* ]]
  [ ! -e "$FETCH_LOG" ]
  [ ! -e "$DECLINED" ]
}

@test "offer: with the messages sent to a file there is no question and no download, although keys work" {
  STDERR_FILE="$TMP/messages" on_terminal "" "$LINUX"
  [ "$status" -eq 0 ]
  grep -q "the game starts without the subtitle patch" "$TMP/messages"
  none grep -F "$QUESTION" "$TMP/messages"
  [[ "$output" != *"$QUESTION"* ]]
  [ ! -e "$FETCH_LOG" ]
  [ ! -e "$DECLINED" ]
}

@test "offer: an Enter pressed before the question does not answer it" {
  TYPE_EARLY=1 on_terminal "n" "$LINUX"
  [ "$status" -eq 0 ]
  [[ "$output" == *"$QUESTION"* ]]
  [ ! -e "$FETCH_LOG" ]
  [ -f "$DECLINED" ]
}

@test "the terminal of these tests stops a command that waits for ever" {
  TERMINAL_LIMIT_SECONDS=1 on_terminal "" sleep 20
  [ "$status" -eq 124 ]
  [[ "$output" == *"no end after 1 seconds"* ]]
}

@test "offer: --dry-run does not ask" {
  on_terminal "" "$LINUX" --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"Runtime: scummvm"* ]]
  [[ "$output" != *"$QUESTION"* ]]
  [ ! -e "$FETCH_LOG" ]
}

@test "offer: with the patch installed there is no question" {
  mkdir -p "$EXTRAS"
  : > "$EXTRAS/subpatch.zfs"
  on_terminal "" "$LINUX"
  [ "$status" -eq 0 ]
  [[ "$output" != *"$QUESTION"* ]]
}

@test "offer: a failed download does not stop the game, and the next start asks again" {
  export FETCH_FAILS=1
  on_terminal "y" "$LINUX"
  [ "$status" -eq 0 ]
  [ -e "$FETCH_LOG" ]
  grep -Fx "path=$GAME" "$TMP/seen-scummvm.ini"
  [ ! -e "$DECLINED" ]
  on_terminal "y" "$LINUX"
  [[ "$output" == *"$QUESTION"* ]]
}

@test "offer: an unclear answer downloads nothing and is not remembered" {
  on_terminal "maybe" "$LINUX"
  [ "$status" -eq 0 ]
  [ ! -e "$FETCH_LOG" ]
  [ ! -e "$DECLINED" ]
  grep -q '^scummvm ' "$FAKE_LOG"
}

@test "offer: DOSBox does not use the patch, so there is no question" {
  rm "$FAKES/scummvm"
  fake_dosbox
  on_terminal "" "$LINUX"
  [ "$status" -eq 0 ]
  [[ "$output" != *"$QUESTION"* ]]
}

@test "offer: macOS keeps the no next to the remembered game folder" {
  on_terminal "no" "$COPY/bin/start-macos.command"
  [ "$status" -eq 0 ]
  [ -f "$HOME/Library/Application Support/Zork Nemesis/subtitles-declined" ]
  [[ "$output" == *"double-click subtitles/get-subtitles.command"* ]]
}

@test "get-subtitles.command runs the download script from any folder and passes its exit code on" {
  [ -x "$REPO/subtitles/get-subtitles.command" ]
  cd /
  run "$COPY/subtitles/get-subtitles.command" < /dev/null
  [ "$status" -eq 0 ]
  [ "$(cat "$FETCH_LOG")" = "[]" ]
  FETCH_FAILS=1 run "$COPY/subtitles/get-subtitles.command" < /dev/null
  [ "$status" -eq 1 ]
}

@test "get-subtitles.command keeps its window open until Enter" {
  on_terminal "" "$COPY/subtitles/get-subtitles.command"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Press Enter to close."* ]]
}
