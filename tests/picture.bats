#!/usr/bin/env bats
# The picture (smooth, soft, pixels, crt): the question on the first start, what it remembers and what
# ScummVM gets; and --window.

load helpers

setup() {
  setup_environment
  fake_scummvm
  CONFIG="$XDG_CONFIG_HOME/zork-nemesis"
  PICTURE="$CONFIG/picture"
  INI="$TMP/seen-scummvm.ini"
  LINUX="$REPO/bin/start-linux.sh"
  QUESTION="How should it look on your screen?"
  mkdir -p "$CONFIG"
  : > "$CONFIG/subtitles-declined"
}

on_terminal() {
  local answer="$1"
  shift
  TYPE_ANSWER="$answer" run bash "$REPO/tests/on-terminal.bash" "$@"
}

@test "picture: Enter takes smooth, remembers it and the next start does not ask" {
  on_terminal "" "$LINUX"
  [ "$status" -eq 0 ]
  [[ "$output" == *"$QUESTION"* ]]
  [ "$(cat "$PICTURE")" = smooth ]
  grep -q 'catmull-rom.glslp' "$FAKE_LOG"
  grep -Fx "filtering=true" "$INI"
  on_terminal "" "$LINUX"
  [[ "$output" != *"$QUESTION"* ]]
}

@test "picture: every number gives its shader and filter" {
  while read -r number name shader filter; do
    rm -f "$PICTURE" "$FAKE_LOG"
    on_terminal "$number" "$LINUX"
    [ "$status" -eq 0 ]
    [ "$(cat "$PICTURE")" = "$name" ]
    if [ "$shader" = none ]; then
      none grep -e '--shader' "$FAKE_LOG"
    else
      grep -q "/$shader.glslp" "$FAKE_LOG"
    fi
    grep -Fx "filtering=$filter" "$INI"
    [ "$(grep -c '^filtering=' "$INI")" = 1 ]
  done <<'TABLE'
1 smooth catmull-rom true
2 soft none true
3 pixels none false
4 crt crt false
TABLE
}

@test "picture: a brand new start asks for the subtitles first, then for the picture" {
  rm "$CONFIG/subtitles-declined"
  TYPE_SECOND=4 on_terminal "n" "$LINUX"
  [ "$status" -eq 0 ]
  [[ "$output" == *"subtitle patch now?"*"$QUESTION"* ]]
  [ -e "$CONFIG/subtitles-declined" ]
  [ "$(cat "$PICTURE")" = crt ]
}

@test "picture: --picture asks again and wins over ZN_CRT" {
  echo crt > "$PICTURE"
  ZN_CRT=1 on_terminal "3" "$LINUX" --picture
  [ "$status" -eq 0 ]
  [ "$(cat "$PICTURE")" = pixels ]
  none grep -e '--shader' "$FAKE_LOG"
}

@test "picture: an unclear answer starts smooth and is not remembered" {
  on_terminal "7" "$LINUX"
  [ "$status" -eq 0 ]
  [[ "$output" == *"This start uses: smooth"* ]]
  [ ! -e "$PICTURE" ]
  grep -q 'catmull-rom.glslp' "$FAKE_LOG"
}

@test "picture: no question without a terminal, in a dry run, with a shader switch or with ZN_CRT" {
  start_linux --picture
  [ "$status" -eq 0 ]
  [[ "$output" == *"can only ask in a terminal"* ]]
  on_terminal "" "$LINUX" --dry-run
  [[ "$output" != *"$QUESTION"* ]]
  on_terminal "" "$LINUX" --shader sharp-simple
  [[ "$output" != *"$QUESTION"* ]]
  ZN_CRT=1 on_terminal "" "$LINUX"
  [[ "$output" != *"$QUESTION"* ]]
  [ ! -e "$PICTURE" ]
}

@test "picture: a switch wins over the remembered picture and leaves it alone" {
  echo soft > "$PICTURE"
  start_linux --crt
  grep -q '/crt.glslp' "$FAKE_LOG"
  grep -Fx "filtering=false" "$INI"
  start_linux --no-shader
  grep -Fx "filtering=false" "$INI"
  start_linux --shader sharp-bilinear
  grep -Fx "filtering=true" "$INI"
  [ "$(cat "$PICTURE")" = soft ]
}

@test "picture: a damaged file counts as no choice" {
  echo "../../evil" > "$PICTURE"
  start_linux --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"Picture: smooth"* ]]
}

@test "picture: --picture refuses the other picture switches" {
  for other in --crt --no-shader "--shader=crt"; do
    start_linux --picture "$other"
    [ "$status" -eq 2 ]
  done
}

@test "picture: ZN_INI_SET wins over the settings of the launcher" {
  ZN_INI_SET="scummvm.filtering=false scummvm.fullscreen=true" start_linux --window
  grep -Fx "filtering=false" "$INI"
  grep -Fx "fullscreen=true" "$INI"
  [ "$(grep -c '^fullscreen=' "$INI")" = 1 ]
}

@test "window: --window and ZN_WINDOW=1 leave full screen, in DOSBox too" {
  start_linux --window
  grep -Fx "fullscreen=false" "$INI"
  start_linux
  grep -Fx "fullscreen=true" "$INI"
  ZN_WINDOW=1 start_macos
  grep -Fx "fullscreen=false" "$INI"
  start_linux --window --dry-run
  [[ "$output" == *"Window: 1"* ]]
  fake_dosbox
  start_linux --dosbox --window
  grep -Fx "fullscreen = off" "$TMP/seen-dosbox-2.conf"
}
