#!/usr/bin/env bats
# Finding the game folder: override, remembered choice, automatic search, folder dialog.

load helpers

setup() {
  setup_environment
  fake_scummvm
  unset ZN_GAME_DIR
  REMEMBERED="$XDG_CONFIG_HOME/zork-nemesis/game-path.txt"
  PATH_FILE="$ZN_PATH_FILE_DIR/game-path.txt"
}

@test "ZN_GAME_DIR wins over game-path.txt" {
  printf '%s\n' "$TMP/from-file" > "$PATH_FILE"
  ZN_GAME_DIR="$GAME" start_linux --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"Game folder: $GAME (ZN_GAME_DIR)"* ]]
}

@test "game-path.txt: first line that is no comment, CR removed" {
  printf '# comment\r\n\r\n%s\r\n' "$GAME" > "$PATH_FILE"
  start_linux --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"Game folder: $GAME (game-path.txt in the repo)"* ]]
}

@test "the former names still work: ZN_SPIELPFAD, then spielpfad.txt, both after the new names" {
  other="$TMP/other"
  make_game "$other"
  printf '%s\n' "$other" > "$ZN_PATH_FILE_DIR/spielpfad.txt"
  start_linux --dry-run
  [[ "$output" == *"Game folder: $other (spielpfad.txt in the repo)"* ]]
  ZN_SPIELPFAD="$GAME" start_linux --dry-run
  [[ "$output" == *"Game folder: $GAME (ZN_SPIELPFAD)"* ]]
  printf '%s\n' "$GAME" > "$PATH_FILE"
  start_linux --dry-run
  [[ "$output" == *"Game folder: $GAME (game-path.txt in the repo)"* ]]
  ZN_GAME_DIR="$other" ZN_SPIELPFAD="$GAME" start_linux --dry-run
  [[ "$output" == *"Game folder: $other (ZN_GAME_DIR)"* ]]
}

@test "an override that is not a folder ends with code 3, names its source and starts nothing" {
  ZN_GAME_DIR="$TMP/missing" start_linux
  [ "$status" -eq 3 ]
  [[ "$output" == *"Game folder not found: $TMP/missing"* ]]
  [[ "$output" == *"Fix or remove ZN_GAME_DIR"* ]]
  [ ! -e "$FAKE_LOG" ]
}

@test "an explicit override is checked with --detect like a chosen folder" {
  ZN_GAME_DIR="$GAME" start_linux
  [ "$status" -eq 0 ]
  grep -Fx "$GAME" "$DETECT_LOG"
}

@test "a folder without ZORKDOS.EXE is refused at once, ScummVM is not asked" {
  mkdir -p "$TMP/empty"
  ZN_GAME_DIR="$TMP/empty" start_linux
  [ "$status" -eq 3 ]
  [ ! -e "$DETECT_LOG" ]
  [[ "$output" != *"Checking the folder"* ]]
}

@test "the check with ScummVM is announced, because it can take a few seconds" {
  ZN_GAME_DIR="$GAME" start_linux --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"Checking the folder, this can take a few seconds ..."* ]]
}

@test "the executable is found in any letter case" {
  mv "$GAME/ZORKDOS.EXE" "$GAME/ZorkDos.exe"
  run bash -c 'source "$1"; zn_has_game_exe "$2"' _ "$REPO/bin/zn-lib.sh" "$GAME"
  [ "$status" -eq 0 ]
}

@test "the time limit also ends a program that ignores the first signal (like ScummVM while it scans)" {
  printf '#!/bin/bash\ntrap "" TERM\n: > "%s"\nfor i in {1..15}; do sleep 1; done\n: > "%s"\n' \
    "$TMP/ignores-term" "$TMP/ran-to-the-end" > "$FAKES/stubborn"
  chmod +x "$FAKES/stubborn"
  # The watchdog starts only when the program really ignores the signal, however slow the computer is.
  run bash -c 'source "$1"; "$2" & pid=$!; until [ -e "$3" ]; do sleep 0.1; done
    zn_watchdog 0 "$pid"; wait "$pid"' _ "$REPO/bin/zn-lib.sh" "$FAKES/stubborn" "$TMP/ignores-term"
  [ "$status" -eq 137 ]
  [ ! -e "$TMP/ran-to-the-end" ]
}

@test "the time limit ends a program that takes too long" {
  run bash -c 'source "$1"; zn_timeboxed 1 sleep 20' _ "$REPO/bin/zn-lib.sh"
  [ "$status" -eq 143 ]
}

@test "a ScummVM that does not answer in time does not hold up the launcher" {
  # The launcher runs from a copy with a limit of 3 seconds (1 was too short for the fake to start on a busy computer); the fake would confirm the folder after 8.
  mkdir -p "$TMP/repo"
  cp -R "$REPO/bin" "$REPO/scummvm" "$REPO/shader" "$REPO/dosbox" "$TMP/repo/"
  sed 's/^readonly ZN_DETECT_TIMEOUT_SECONDS=20$/readonly ZN_DETECT_TIMEOUT_SECONDS=3/' \
    "$REPO/bin/zn-lib.sh" > "$TMP/repo/bin/zn-lib.sh"
  grep -Fx "readonly ZN_DETECT_TIMEOUT_SECONDS=3" "$TMP/repo/bin/zn-lib.sh"
  cat > "$FAKES/scummvm" <<FAKE
#!/bin/bash
[ "\$1" = --detect ] || exit 0
: > "$DETECT_LOG"
exec perl -e 'sleep 8; print "zvision:znemesis  Zork Nemesis\n"'
FAKE
  ZN_GAME_DIR="$GAME" run "$TMP/repo/bin/start-linux.sh" --dry-run < /dev/null
  [ -e "$DETECT_LOG" ]
  [ "$status" -eq 3 ]
  [[ "$output" == *"ScummVM could not confirm the game folder: $GAME"* ]]
}

@test "the time limit passes the exit code through and leaves no sleep behind" {
  # An unusual number of seconds, so that no other sleep on this computer matches. bats waits for every
  # process that holds its descriptor 3, so a forgotten sleep must not get it.
  limit="30.$((RANDOM + 10000))"
  run bash -c 'source "$1"; zn_timeboxed "$2" bash -c "exit 7"' _ "$REPO/bin/zn-lib.sh" "$limit" 3>&-
  [ "$status" -eq 7 ]
  sleep 0.5
  none pgrep -f "sleep $limit"
}

@test "the remembered folder is used" {
  mkdir -p "$(dirname "$REMEMBERED")"
  printf '%s\n' "$GAME" > "$REMEMBERED"
  start_linux --dry-run
  [[ "$output" == *"Game folder: $GAME (remembered)"* ]]
}

@test "a remembered folder that no longer exists is ignored" {
  mkdir -p "$(dirname "$REMEMBERED")"
  printf '%s\n' "$TMP/gone" > "$REMEMBERED"
  make_game "$HOME/GOG Games/Zork Nemesis"
  start_linux --dry-run
  [[ "$output" == *"Game folder: $HOME/GOG Games/Zork Nemesis (found automatically)"* ]]
}

@test "Linux finds a GOG folder, confirmed by scummvm --detect, and remembers nothing" {
  make_game "$HOME/GOG Games/Zork Nemesis"
  start_linux
  [ "$status" -eq 0 ]
  grep -Fx "path=$HOME/GOG Games/Zork Nemesis" "$TMP/seen-scummvm.ini"
  grep -Fx "$HOME/GOG Games/Zork Nemesis" "$DETECT_LOG"
  [ ! -e "$REMEMBERED" ]
}

@test "Linux finds a Steam folder" {
  make_game "$XDG_DATA_HOME/Steam/steamapps/common/Zork Nemesis"
  start_linux --dry-run
  [[ "$output" == *"Game folder: $XDG_DATA_HOME/Steam/steamapps/common/Zork Nemesis (found automatically)"* ]]
}

@test "Linux finds a lower-case Lutris-style folder" {
  make_game "$HOME/Games/zork-nemesis"
  start_linux --dry-run
  [[ "$output" == *"Game folder: $HOME/Games/zork-nemesis (found automatically)"* ]]
}

@test "Linux finds the folder that innoextract makes, with the game in it or in app" {
  make_game "$HOME/zork-nemesis/app"
  start_linux --dry-run
  [[ "$output" == *"Game folder: $HOME/zork-nemesis/app (found automatically)"* ]]
  make_game "$HOME/zork-nemesis"
  start_linux --dry-run
  [[ "$output" == *"Game folder: $HOME/zork-nemesis (found automatically)"* ]]
}

@test "an unknown variant that ScummVM only names is not confirmed" {
  printf '#!/bin/bash\necho "Matched game IDs for the zvision engine: znemesis"\n' > "$FAKES/scummvm"
  ZN_GAME_DIR="$GAME" start_linux
  [ "$status" -eq 3 ]
  [[ "$output" == *"ScummVM could not confirm the game folder"* ]]
}

@test "macOS finds a Steam folder" {
  make_game "$HOME/Library/Application Support/Steam/steamapps/common/Zork Nemesis"
  start_macos --dry-run
  [[ "$output" == *"Game folder: $HOME/Library/Application Support/Steam/steamapps/common/Zork Nemesis (found automatically)"* ]]
}

@test "macOS finds a GOG folder" {
  make_game "$HOME/GOG Games/Zork Nemesis - The Forbidden Lands"
  start_macos --dry-run
  [[ "$output" == *"(found automatically)"* ]]
}

@test "a folder with the right name but no game data is not accepted" {
  mkdir -p "$HOME/GOG Games/Zork Nemesis"
  start_linux --dry-run
  [[ "$output" == *"not found, a folder dialog would open"* ]]
}

@test "without ScummVM the executable ZORKDOS.EXE confirms the folder" {
  rm "$FAKES/scummvm"
  fake_dosbox
  make_game "$HOME/GOG Games/Zork Nemesis"
  start_linux --dry-run
  [[ "$output" == *"(found automatically)"* ]]
}

@test "the search ignores letter case: a folder named ZORK NEMESIS is found" {
  make_game "$HOME/Games/ZORK NEMESIS"
  start_linux --dry-run
  [[ "$output" == *"Game folder: $HOME/Games/ZORK NEMESIS (found automatically)"* ]]
}

@test "--dosbox confirms the game folder by ZORKDOS.EXE, not by scummvm --detect" {
  fake_dosbox
  make_game "$HOME/GOG Games/Zork Nemesis"
  start_linux --dry-run --dosbox
  [[ "$output" == *"Game folder: $HOME/GOG Games/Zork Nemesis (found automatically)"* ]]
  [ ! -e "$DETECT_LOG" ]
}

@test "game-path.txt: spaces around the path and an indented comment are ignored" {
  printf '  # comment\n  %s  \n' "$GAME" > "$PATH_FILE"
  start_linux --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"Game folder: $GAME (game-path.txt in the repo)"* ]]
}

@test "a relative game folder is made absolute, so the view links and the ini path work" {
  mkdir -p "$XDG_DATA_HOME/zork-nemesis/extras"
  : > "$XDG_DATA_HOME/zork-nemesis/extras/subpatch.zfs"
  cd "$TMP"
  ZN_GAME_DIR=game start_linux
  [ "$status" -eq 0 ]
  view="$XDG_DATA_HOME/zork-nemesis/view"
  grep -Fx "path=$view" "$TMP/seen-scummvm.ini"
  [ "$(readlink "$view/ZORKDOS.EXE")" = "$GAME/ZORKDOS.EXE" ]
  [ -e "$view/ZORKDOS.EXE" ]
  rm "$XDG_DATA_HOME/zork-nemesis/extras/subpatch.zfs"
  ZN_GAME_DIR=./game start_linux --dry-run
  [[ "$output" == *"Game folder: $GAME (ZN_GAME_DIR)"* ]]
}

@test "an override folder without the game ends with code 3, names its source and starts nothing" {
  mkdir -p "$TMP/empty"
  ZN_GAME_DIR="$TMP/empty" start_linux --dry-run
  [ "$status" -eq 3 ]
  [[ "$output" == *"Not a Zork Nemesis game folder: $TMP/empty"* ]]
  [[ "$output" == *"Fix or remove ZN_GAME_DIR"* ]]
  printf '%s\n' "$TMP/empty" > "$PATH_FILE"
  start_linux
  [ "$status" -eq 3 ]
  [[ "$output" == *"Fix or remove game-path.txt in the repo"* ]]
  [ ! -e "$FAKE_LOG" ]
}

@test "the message for a wrong folder says which folder to choose" {
  mkdir -p "$TMP/empty"
  ZN_GAME_DIR="$TMP/empty" start_linux
  [[ "$output" == *"Choose the folder that contains ZORKDOS.EXE (not its parent, not a subfolder)."* ]]
}

@test "a folder with ZORKDOS.EXE that ScummVM does not confirm: the message names ScummVM, not the folder" {
  printf '#!/bin/bash\nexit 1\n' > "$FAKES/scummvm"
  ZN_GAME_DIR="$GAME" start_linux
  [ "$status" -eq 3 ]
  [[ "$output" == *"ScummVM could not confirm the game folder: $GAME"* ]]
  [[ "$output" == *"Start ScummVM once on its own"* ]]
  [[ "$output" != *"Choose the folder"* ]]
}

@test "the hint for a wrong override names only its source, not the remembered folder" {
  ZN_GAME_DIR="$TMP/missing" start_linux
  [[ "$output" == *"Fix or remove ZN_GAME_DIR."* ]]
  [[ "$output" != *"game-path.txt"* ]]
}

@test "dry run without a game folder: no double space, no empty path" {
  start_linux --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"Game folder: (not found, a folder dialog would open)"* ]]
}

@test "quotes around a path and a leading ~/ are understood in game-path.txt" {
  make_game "$HOME/My Games/Zork"
  printf '"%s"\n' "$GAME" > "$PATH_FILE"
  start_linux --dry-run
  [[ "$output" == *"Game folder: $GAME (game-path.txt in the repo)"* ]]
  printf '~/My Games/Zork\n' > "$PATH_FILE"
  start_linux --dry-run
  [[ "$output" == *"Game folder: $HOME/My Games/Zork (game-path.txt in the repo)"* ]]
}

@test "quotes around a path and a leading ~/ are understood in ZN_GAME_DIR and at the prompt" {
  make_game "$HOME/My Games/Zork"
  ZN_GAME_DIR="\"$GAME\"" start_linux --dry-run
  [[ "$output" == *"Game folder: $GAME (ZN_GAME_DIR)"* ]]
  ZN_GAME_DIR="\"~/My Games/Zork\"" start_linux --dry-run
  [[ "$output" == *"Game folder: $HOME/My Games/Zork (ZN_GAME_DIR)"* ]]
  start_linux_typing "\"~/My Games/Zork/\""
  [ "$status" -eq 0 ]
  [ "$(cat "$REMEMBERED")" = "$HOME/My Games/Zork" ]
}

@test "the example file for game-path.txt holds only comments, one example per system" {
  none grep -v '^#' "$REPO/game-path.txt.example"
  for system in Windows macOS Linux; do
    grep -q "^# $system:" "$REPO/game-path.txt.example"
  done
}

@test "after a wrong choice the launcher asks again; the third answer still counts" {
  mkdir -p "$TMP/empty"
  start_linux_typing "$TMP/empty"$'\n'"$TMP/missing"$'\n'"$GAME"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Not a Zork Nemesis game folder: $TMP/empty"* ]]
  [[ "$output" == *"Not a Zork Nemesis game folder: $TMP/missing"* ]]
  [ "$(cat "$REMEMBERED")" = "$GAME" ]
}

@test "after three wrong choices the launcher ends with code 3" {
  mkdir -p "$TMP/empty"
  fake_dialog osascript "$TMP/empty/"
  start_macos
  [ "$status" -eq 3 ]
  [ "$(grep -c osascript "$DIALOG_LOG")" -eq 3 ]
  [ ! -e "$FAKE_LOG" ]
  [ ! -e "$HOME/Library/Application Support/Zork Nemesis/game-path.txt" ]
}

@test "dry run neither opens a dialog nor remembers anything" {
  DISPLAY=:0 fake_dialog zenity "$GAME"
  DISPLAY=:0 start_linux --dry-run
  [ "$status" -eq 0 ]
  [ ! -e "$DIALOG_LOG" ]
  [ ! -e "$REMEMBERED" ]
}

@test "macOS dialog (osascript): the choice is used and remembered, the next start asks no more" {
  fake_dialog osascript "$GAME/"
  start_macos
  [ "$status" -eq 0 ]
  grep -Fx "path=$GAME" "$TMP/seen-scummvm.ini"
  [ "$(cat "$HOME/Library/Application Support/Zork Nemesis/game-path.txt")" = "$GAME" ]
  rm "$DIALOG_LOG"
  start_macos
  [ "$status" -eq 0 ]
  [ ! -e "$DIALOG_LOG" ]
}

@test "Linux dialog: zenity is used when a display exists" {
  fake_dialog zenity "$GAME"
  export DISPLAY=:0
  start_linux
  [ "$status" -eq 0 ]
  [ "$(cat "$DIALOG_LOG")" = "zenity" ]
  [ "$(cat "$REMEMBERED")" = "$GAME" ]
}

@test "Linux dialog: kdialog is used when zenity is missing" {
  fake_dialog kdialog "$GAME"
  export WAYLAND_DISPLAY=wayland-0
  start_linux
  [ "$status" -eq 0 ]
  [ "$(cat "$DIALOG_LOG")" = "kdialog" ]
}

@test "Linux without a display ignores the dialog tools and asks on the terminal" {
  fake_dialog zenity "$TMP/wrong"
  start_linux_typing "$GAME"
  [ "$status" -eq 0 ]
  [ ! -e "$DIALOG_LOG" ]
  [ "$(cat "$REMEMBERED")" = "$GAME" ]
  grep -Fx "path=$GAME" "$TMP/seen-scummvm.ini"
}

@test "a typed folder without game data ends with code 3, nothing remembered or started" {
  mkdir -p "$TMP/empty"
  start_linux_typing "$TMP/empty"
  [ "$status" -eq 3 ]
  [[ "$output" == *"Not a Zork Nemesis game folder: $TMP/empty"* ]]
  [ ! -e "$REMEMBERED" ]
  [ ! -e "$FAKE_LOG" ]
}

@test "a cancelled dialog ends with code 3 and starts nothing" {
  fake_dialog zenity ""
  export DISPLAY=:0
  start_linux
  [ "$status" -eq 3 ]
  [[ "$output" == *"No game folder selected."* ]]
  [ ! -e "$FAKE_LOG" ]
}

@test "a game folder path with a line break or a double quote is refused before anything is written" {
  bad="$TMP/Zork Nemesis"$'\n'"mount d x"
  make_game "$bad"
  ZN_GAME_DIR="$bad" start_linux
  [ "$status" -eq 3 ]
  [[ "$output" == *"control character or a double quote"* ]]
  [ ! -e "$FAKE_LOG" ]
  [ ! -e "$XDG_DATA_HOME/zork-nemesis" ]
  quoted="$TMP/say \"hi\""
  make_game "$quoted"
  ZN_GAME_DIR="$quoted" start_linux --dry-run
  [ "$status" -eq 3 ]
  [[ "$output" == *"control character or a double quote"* ]]
}

@test "the search skips a folder whose name holds a line break" {
  # A folder name cannot hold a slash, so an injected line would look like this one.
  make_game "$HOME/GOG Games/Zork Nemesis"$'\n'"mount d x"
  start_linux --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"not found, a folder dialog would open"* ]]
}

@test "a game folder inside the view, runtime or extras folder is refused, the game stays untouched" {
  mkdir -p "$XDG_DATA_HOME/zork-nemesis/extras"
  : > "$XDG_DATA_HOME/zork-nemesis/extras/subpatch.zfs"
  for folder in view runtime extras; do
    inside="$XDG_DATA_HOME/zork-nemesis/$folder/Zork Nemesis"
    make_game "$inside"
    before="$(folder_state "$inside")"
    ZN_GAME_DIR="$inside" start_linux
    [ "$status" -eq 3 ]
    [[ "$output" == *"The game folder lies inside $XDG_DATA_HOME/zork-nemesis/$folder"* ]]
    [ "$(folder_state "$inside")" = "$before" ]
  done
  [ ! -e "$FAKE_LOG" ]
}

@test "a game folder next to the saves is refused before anything is created" {
  export ZN_GAME_DIR="$XDG_DATA_HOME/zork-nemesis"
  make_game "$ZN_GAME_DIR"
  before="$(folder_state "$ZN_GAME_DIR")"
  start_linux
  [ "$status" -eq 3 ]
  [ ! -e "$FAKE_LOG" ]
  [ "$(folder_state "$ZN_GAME_DIR")" = "$before" ]
}

@test "no owner-specific path or user name in the launchers or tests" {
  name="$(printf 'sn%s' u)"
  none grep -ril "$name" "$REPO/bin" "$REPO/tests"
  none grep -rl '/Users/' "$REPO/bin"
}

@test "a remembered folder that no longer holds the game counts as not remembered" {
  mkdir -p "$(dirname "$REMEMBERED")" "$TMP/emptied"
  printf '%s\n' "$TMP/emptied" > "$REMEMBERED"
  make_game "$HOME/GOG Games/Zork Nemesis"
  start_linux --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"Game folder: $HOME/GOG Games/Zork Nemesis (found automatically)"* ]]
  [[ "$output" == *"The remembered folder is not used."*"Not a Zork Nemesis game folder: $TMP/emptied"* ]]
  rm -r "$HOME/GOG Games"
  start_linux_typing "$GAME"
  [ "$status" -eq 0 ]
  [ "$(cat "$REMEMBERED")" = "$GAME" ]
}

@test "a remembered folder is checked the way the runtime sees it: DOSBox needs capitals" {
  mkdir -p "$(dirname "$REMEMBERED")"
  # A folder of that name: present for ScummVM's test, no file for DOSBox (works on every file system).
  rm "$GAME/ZORKDOS.EXE"
  mkdir "$GAME/ZORKDOS.EXE"
  printf '%s\n' "$GAME" > "$REMEMBERED"
  start_linux --dry-run
  [[ "$output" == *"Game folder: $GAME (remembered)"* ]]
  fake_dosbox
  start_linux --dry-run --dosbox
  [[ "$output" == *"not found, a folder dialog would open"* ]]
}

@test "a dropped remembered folder is replaced by the folder the search finds" {
  found="$HOME/GOG Games/Zork Nemesis"
  mkdir -p "$(dirname "$REMEMBERED")"
  printf '%s\n' "$TMP/gone" > "$REMEMBERED"
  make_game "$found"
  start_linux --dry-run
  [ "$(cat "$REMEMBERED")" = "$TMP/gone" ]
  start_linux
  [ "$status" -eq 0 ]
  [ "$(cat "$REMEMBERED")" = "$found" ]
  start_linux
  [[ "$output" != *"The remembered folder is not used."* ]]
}

@test "a dropped remembered folder is not rewritten inside the game folder" {
  found="$HOME/GOG Games/Zork Nemesis"
  export XDG_CONFIG_HOME="$found/config"
  mkdir -p "$XDG_CONFIG_HOME/zork-nemesis"
  printf '%s\n' "$TMP/gone" > "$XDG_CONFIG_HOME/zork-nemesis/game-path.txt"
  make_game "$found"
  start_linux
  [ "$status" -eq 3 ]
  [ "$(cat "$XDG_CONFIG_HOME/zork-nemesis/game-path.txt")" = "$TMP/gone" ]
}

@test "macOS: a note says when game files are only in iCloud, for a named and for a remembered folder" {
  fake_scummvm
  folder="$TMP/Game of mine"
  make_game "$folder"
  cat > "$FAKES/ls" <<'FAKE'
#!/bin/bash
echo "-rw-r--r--@ 1 me  staff  compressed,dataless 2048 Jan  1 12:00 NEMESIS.ZIX"
FAKE
  chmod +x "$FAKES/ls"
  ZN_GAME_DIR="$folder" start_macos --dry-run
  [ "$status" -eq 0 ]
  [ "$(grep -c "only in iCloud" <<< "$output")" = 1 ]
  mkdir -p "$HOME/Library/Application Support/Zork Nemesis"
  printf '%s\n' "$folder" > "$HOME/Library/Application Support/Zork Nemesis/game-path.txt"
  ZN_GAME_DIR="" start_macos --dry-run
  [[ "$output" == *"(remembered)"* ]]
  [[ "$output" == *"Keep Downloaded"* ]]
  ZN_GAME_DIR="$folder" start_linux --dry-run
  [[ "$output" != *"iCloud"* ]]
}

@test "macOS: after the iCloud note a refused folder gets no other advice" {
  fake_scummvm
  folder="$TMP/Game of mine"
  mkdir -p "$folder"
  : > "$folder/zorkdos.exe"
  printf '#!/bin/bash\necho "-rw-r--r--  1 me  staff  dataless 2048 Jan  1 12:00 x"\n' > "$FAKES/ls"
  chmod +x "$FAKES/ls"
  ZN_GAME_DIR="$folder" start_macos --dry-run
  [ "$status" -eq 3 ]
  [[ "$output" == *"Keep Downloaded"* ]]
  [[ "$output" == *"could not confirm"* ]]
  [[ "$output" != *"Start ScummVM once"* ]]
}

@test "macOS: no iCloud note when every game file is on the disk, whatever its name" {
  fake_scummvm
  folder="$TMP/Game of mine"
  make_game "$folder"
  : > "$folder/dataless.txt"
  printf '#!/bin/bash\necho "-rw-r--r--  1 me  staff  - 2048 Jan  1 12:00 dataless.txt"\n' > "$FAKES/ls"
  chmod +x "$FAKES/ls"
  ZN_GAME_DIR="$folder" start_macos --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" != *"only in iCloud"* ]]
}
