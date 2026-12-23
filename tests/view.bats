#!/usr/bin/env bats
# The view folder: ScummVM loads *.zfs only from the game folder and its addon/ folder, so with the
# subtitle patch installed the launcher gives ScummVM a per-start folder of links instead.

load helpers

setup() {
  setup_environment
  fake_scummvm
  mkdir -p "$GAME/addon" "$GAME/Data"
  : > "$GAME/znemesis.zfs"
  : > "$GAME/addon/own.zfs"
  : > "$GAME/.hidden"
  EXTRAS="$XDG_DATA_HOME/zork-nemesis/extras"
  VIEW="$XDG_DATA_HOME/zork-nemesis/view"
  mkdir -p "$EXTRAS"
  printf 'patch' > "$EXTRAS/subpatch.zfs"
  : > "$EXTRAS/other.txt"
}

@test "view: with the patch, ScummVM path is the view folder" {
  start_linux
  [ "$status" -eq 0 ]
  grep -Fx "path=$VIEW" "$TMP/seen-scummvm.ini"
}

@test "view: links to every game entry, addon/ holds the patch and the game's own addon files" {
  start_linux
  [ -L "$VIEW/ZORKDOS.EXE" ]
  [ -L "$VIEW/znemesis.zfs" ]
  [ -L "$VIEW/Data" ]
  [ -L "$VIEW/.hidden" ]
  [ -d "$VIEW/addon" ]
  [ ! -L "$VIEW/addon" ]
  [ "$(readlink "$VIEW/addon/subpatch.zfs")" = "$EXTRAS/subpatch.zfs" ]
  [ "$(readlink "$VIEW/addon/other.txt")" = "$EXTRAS/other.txt" ]
  [ "$(readlink "$VIEW/addon/own.zfs")" = "$GAME/addon/own.zfs" ]
  [ "$(cat "$VIEW/addon/subpatch.zfs")" = patch ]
}

@test "view: a game folder with an ADDON folder in capitals still ends up with one addon/ folder" {
  rm -r "$GAME/addon"
  mkdir "$GAME/ADDON"
  : > "$GAME/ADDON/own.zfs"
  start_linux
  [ "$status" -eq 0 ]
  # find compares names literally, unlike -e on a case-insensitive disk. No depth limit: on such a
  # disk a stray ADDON link would land inside the real addon/ folder instead of next to it.
  [ -z "$(find "$VIEW" -name ADDON)" ]
  [ -L "$VIEW/addon/own.zfs" ]
  [ -L "$VIEW/addon/subpatch.zfs" ]
}

@test "view: the game folder is never written (listing checksum before and after)" {
  before="$(folder_state "$GAME")"
  start_linux
  [ "$status" -eq 0 ]
  [ "$(folder_state "$GAME")" = "$before" ]
  start_linux
  [ "$(folder_state "$GAME")" = "$before" ]
}

@test "view: the next start builds it afresh" {
  start_linux
  : > "$VIEW/stale"
  ln -s "$GAME/Data" "$VIEW/stale-link"
  rm "$GAME/znemesis.zfs"
  start_linux
  [ "$status" -eq 0 ]
  [ ! -e "$VIEW/stale" ]
  [ ! -L "$VIEW/stale-link" ]
  [ ! -L "$VIEW/znemesis.zfs" ]
  [ -L "$VIEW/addon/subpatch.zfs" ]
}

@test "view: rebuilding removes links without touching what they point to" {
  : > "$GAME/Data/keep.txt"
  start_linux
  start_linux
  [ -f "$GAME/Data/keep.txt" ]
  [ -f "$GAME/znemesis.zfs" ]
  [ -f "$EXTRAS/subpatch.zfs" ]
}

@test "view: without the patch, path is the game folder and no view folder exists" {
  rm "$EXTRAS/subpatch.zfs"
  start_linux
  [ "$status" -eq 0 ]
  grep -Fx "path=$GAME" "$TMP/seen-scummvm.ini"
  [ ! -e "$VIEW" ]
}

@test "view: the patch is removed, the stale view is not used and the path returns to the game folder" {
  start_linux
  rm "$EXTRAS/subpatch.zfs"
  start_linux
  grep -Fx "path=$GAME" "$TMP/seen-scummvm.ini"
}

@test "view: the remembered game folder stays the real folder" {
  unset ZN_GAME_DIR
  mkdir -p "$XDG_CONFIG_HOME/zork-nemesis"
  printf '%s\n' "$GAME" > "$XDG_CONFIG_HOME/zork-nemesis/game-path.txt"
  start_linux
  [ "$status" -eq 0 ]
  grep -Fx "path=$VIEW" "$TMP/seen-scummvm.ini"
  [ "$(cat "$XDG_CONFIG_HOME/zork-nemesis/game-path.txt")" = "$GAME" ]
}

@test "view: if linking fails the game starts without subtitles, from the game folder, with a note" {
  printf '#!/bin/sh\nexit 1\n' > "$FAKES/ln"
  chmod +x "$FAKES/ln"
  start_linux
  [ "$status" -eq 0 ]
  [[ "$output" == *"could not link the subtitle patch"* ]]
  [[ "$output" == *"without subtitles"* ]]
  grep -Fx "path=$GAME" "$TMP/seen-scummvm.ini"
  [ ! -e "$VIEW" ]
}

@test "view: macOS puts it in Application Support" {
  start_macos
  [ "$status" -eq 0 ]
  mkdir -p "$HOME/Library/Application Support/Zork Nemesis/extras"
  : > "$HOME/Library/Application Support/Zork Nemesis/extras/subpatch.zfs"
  start_macos
  grep -Fx "path=$HOME/Library/Application Support/Zork Nemesis/view" "$TMP/seen-scummvm.ini"
  [ -L "$HOME/Library/Application Support/Zork Nemesis/view/addon/subpatch.zfs" ]
}

@test "view: --dry-run names the view folder and creates nothing" {
  rm -rf "$XDG_DATA_HOME/zork-nemesis/saves" "$XDG_DATA_HOME/zork-nemesis/runtime"
  start_linux --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"View folder: $VIEW"* ]]
  [ ! -e "$VIEW" ]
  [ ! -s "$FAKE_LOG" ]
}

@test "view: --dry-run without the patch says the view folder is not used" {
  rm "$EXTRAS/subpatch.zfs"
  start_linux --dry-run
  [[ "$output" == *"View folder: not used"* ]]
}

@test "view: DOSBox does not use it" {
  rm "$FAKES/scummvm"
  fake_dosbox
  start_linux
  [ "$status" -eq 0 ]
  [ ! -e "$VIEW" ]
  start_linux --dry-run
  [[ "$output" == *"View folder: not used"* ]]
}

@test "view: a write target inside the game folder is refused" {
  export XDG_DATA_HOME="$GAME/data"
  start_linux
  [ "$status" -eq 3 ]
}

@test "view: a view folder not named 'view' is never deleted, also not by the fallback" {
  mkdir -p "$TMP/notview"
  : > "$TMP/notview/precious"
  run bash -c 'source "$1"; ZN_GAME="$2"; ZN_EXTRAS_DIR="$3"; ZN_VIEW_DIR="$4"; zn_prepare_view; printf "[%s]" "$ZN_SCUMMVM_PATH"' \
    _ "$REPO/bin/zn-lib.sh" "$GAME" "$EXTRAS" "$TMP/notview"
  [ -f "$TMP/notview/precious" ]
  [[ "$output" == *"could not link the subtitle patch"* ]]
  [[ "$output" == *"[]" ]]
}

@test "view: an extras file named like a folder in the game's addon/ is not linked into the game folder" {
  mkdir -p "$GAME/addon/other.txt"
  : > "$GAME/addon/other.txt/inner"
  before="$(folder_state "$GAME")"
  start_linux
  [ "$status" -eq 0 ]
  [ "$(folder_state "$GAME")" = "$before" ]
  [ "$(readlink "$VIEW/addon/other.txt")" = "$EXTRAS/other.txt" ]
  [ -z "$(find "$GAME" -name other.txt -type l)" ]
}

@test "view: if the view folder is a link to the game folder the start is refused and the game folder is untouched" {
  ln -s "$GAME" "$VIEW"
  before="$(folder_state "$GAME")"
  start_linux
  [ "$status" -eq 3 ]
  [[ "$output" == *"inside the game folder"* ]]
  [ "$(folder_state "$GAME")" = "$before" ]
}

@test "view: if the data folder is a link into the game folder the start is refused" {
  rm -rf "$XDG_DATA_HOME/zork-nemesis"
  ln -s "$GAME" "$XDG_DATA_HOME/zork-nemesis"
  before="$(folder_state "$GAME")"
  start_linux
  [ "$status" -eq 3 ]
  [ "$(folder_state "$GAME")" = "$before" ]
}
