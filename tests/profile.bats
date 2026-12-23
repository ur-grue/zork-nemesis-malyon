#!/usr/bin/env bats
# The runtime copy of scummvm.ini (built afresh from the real template at every start),
# save and extras folders per platform, and the read-only game folder.

load helpers

setup() {
  setup_environment
  fake_scummvm
  TEMPLATE="$REPO/scummvm/scummvm.ini"
  COPY="$XDG_DATA_HOME/zork-nemesis/runtime/scummvm.ini"
}

@test "the template has no ';' at a line start (ScummVM reports 'Config file buggy')" {
  none grep -n '^;' "$TEMPLATE"
}

@test "runtime copy: no placeholder is left in a key line" {
  start_linux
  [ "$status" -eq 0 ]
  none grep -E "^[^#].*@[A-Z_]+@" "$TMP/seen-scummvm.ini"
}

@test "runtime copy: the two paths are filled in, extrapath is gone (the view folder replaces it)" {
  start_linux
  grep -Fx "path=$GAME" "$TMP/seen-scummvm.ini"
  grep -Fx "savepath=$XDG_DATA_HOME/zork-nemesis/saves" "$TMP/seen-scummvm.ini"
  none grep -q '^extrapath=' "$TMP/seen-scummvm.ini"
}

@test "runtime copy: the keys of the template are kept" {
  start_linux
  for line in fullscreen=true gfx_mode=opengl filtering=false aspect_ratio=true \
    output_rate=44100 subtitles=true widescreen=true highquality=true \
    gameid=znemesis engineid=zvision '[scummvm]' '[znemesis]'; do
    grep -Fx "$line" "$TMP/seen-scummvm.ini"
  done
}

@test "runtime copy: spaces, & and backslash in the path stay literal" {
  export ZN_GAME_DIR="$TMP/Game & Co \\ x"
  make_game "$ZN_GAME_DIR"
  start_linux
  [ "$status" -eq 0 ]
  grep -Fx "path=$ZN_GAME_DIR" "$TMP/seen-scummvm.ini"
}

@test "the template in the repo is unchanged after a start (A8)" {
  before="$(shasum "$TEMPLATE")"
  start_linux
  [ "$status" -eq 0 ]
  start_linux --crt
  [ "$status" -eq 0 ]
  [ "$(shasum "$TEMPLATE")" = "$before" ]
  # Only meaningful in a real checkout (mutation copies have no .git of their own).
  if [ -e "$REPO/.git" ]; then
    run git -C "$REPO" status --porcelain -- scummvm
    [ -z "$output" ]
  fi
}

@test "every start builds the copy afresh: old content and old paths vanish" {
  start_linux
  printf 'savepath=/old/path\nforeign=1\n' >> "$COPY"
  other="$TMP/other-game"
  make_game "$other"
  ZN_GAME_DIR="$other" start_linux
  [ "$status" -eq 0 ]
  none grep -q 'old/path' "$TMP/seen-scummvm.ini"
  none grep -q '^foreign=' "$TMP/seen-scummvm.ini"
  grep -Fx "path=$other" "$TMP/seen-scummvm.ini"
}

@test "subtitles: without subpatch.zfs the game still starts and the hint names the fetch script (A9)" {
  start_linux
  [ "$status" -eq 0 ]
  grep -q '^scummvm ' "$FAKE_LOG"
  [[ "$output" == *"subtitles/get-subtitles.sh"* ]]
  [ -d "$XDG_DATA_HOME/zork-nemesis/extras" ]
}

@test "subtitles: with subpatch.zfs there is no hint" {
  mkdir -p "$XDG_DATA_HOME/zork-nemesis/extras"
  : > "$XDG_DATA_HOME/zork-nemesis/extras/subpatch.zfs"
  start_linux
  [ "$status" -eq 0 ]
  [[ "$output" != *"get-subtitles.sh"* ]]
}

@test "save folder on macOS is in iCloud Drive when iCloud Drive exists" {
  mkdir -p "$HOME/Library/Mobile Documents/com~apple~CloudDocs"
  start_macos
  [ "$status" -eq 0 ]
  target="$HOME/Library/Mobile Documents/com~apple~CloudDocs/Zork Nemesis/Saves"
  [ -d "$target" ]
  grep -Fx "savepath=$target" "$TMP/seen-scummvm.ini"
}

@test "save folder on macOS falls back to Application Support without iCloud Drive" {
  start_macos
  [ "$status" -eq 0 ]
  target="$HOME/Library/Application Support/Zork Nemesis/Saves"
  [ -d "$target" ]
  [ ! -e "$HOME/Library/Mobile Documents" ]
  grep -Fx "savepath=$target" "$TMP/seen-scummvm.ini"
}

@test "--dry-run on macOS names the chosen save folder in both cases" {
  start_macos --dry-run
  [[ "$output" == *"Save games: $HOME/Library/Application Support/Zork Nemesis/Saves"* ]]
  mkdir -p "$HOME/Library/Mobile Documents/com~apple~CloudDocs"
  start_macos --dry-run
  [[ "$output" == *"Save games: $HOME/Library/Mobile Documents/com~apple~CloudDocs/Zork Nemesis/Saves"* ]]
}

@test "macOS: a note names the other save folder when it holds save games, also in --dry-run" {
  icloud_saves="$HOME/Library/Mobile Documents/com~apple~CloudDocs/Zork Nemesis/Saves"
  local_saves="$HOME/Library/Application Support/Zork Nemesis/Saves"
  mkdir -p "$HOME/Library/Mobile Documents/com~apple~CloudDocs"
  start_macos --dry-run
  [[ "$output" != *"Note: save games"* ]]
  mkdir -p "$local_saves"
  : > "$local_saves/znemesis.000"
  start_macos --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"Note: save games from an earlier start are in $local_saves"* ]]
  [[ "$output" == *"Save games: $icloud_saves"* ]]
  start_macos
  [ "$status" -eq 0 ]
  [[ "$output" == *"Note: save games from an earlier start are in $local_saves"* ]]
  : > "$icloud_saves/znemesis.001"
  rm -r "$HOME/Library/Mobile Documents"
  start_macos --dry-run
  [[ "$output" != *"Note: save games"* ]]
}

@test "--dry-run with DOSBox names the DOSBox shader, not the ScummVM preset" {
  fake_dosbox
  rm -f "$FAKES/scummvm"
  start_linux --dry-run
  [[ "$output" == *"Runtime: dosbox"* ]]
  [[ "$output" == *"Shader: sharp"* ]]
  [[ "$output" != *glslp* ]]
  start_linux --dry-run --crt
  [[ "$output" == *"Shader: crt-auto"* ]]
}

@test "save folder on Linux follows XDG_DATA_HOME and is created" {
  start_linux
  [ -d "$XDG_DATA_HOME/zork-nemesis/saves" ]
}

@test "save folder on Linux falls back to ~/.local/share without XDG_DATA_HOME" {
  unset XDG_DATA_HOME
  start_linux
  [ "$status" -eq 0 ]
  [ -d "$HOME/.local/share/zork-nemesis/saves" ]
}

@test "extras folder on macOS is in Application Support, on Linux under XDG_DATA_HOME" {
  start_macos
  [ -d "$HOME/Library/Application Support/Zork Nemesis/extras" ]
  start_linux
  [ -d "$XDG_DATA_HOME/zork-nemesis/extras" ]
}

@test "the game folder is untouched by a ScummVM start" {
  before="$(folder_state "$GAME")"
  start_linux
  [ "$status" -eq 0 ]
  [ "$(folder_state "$GAME")" = "$before" ]
}

@test "the game folder is untouched by a DOSBox start" {
  rm "$FAKES/scummvm"
  fake_dosbox
  before="$(folder_state "$GAME")"
  start_linux
  [ "$status" -eq 0 ]
  [ "$(folder_state "$GAME")" = "$before" ]
}

@test "ZN_INI_SET replaces an existing key in its section only" {
  ZN_INI_SET="znemesis.widescreen=false scummvm.vsync=false" start_linux
  grep -Fx "widescreen=false" "$TMP/seen-scummvm.ini"
  none grep -Fx "widescreen=true" "$TMP/seen-scummvm.ini"
  grep -Fx "vsync=false" "$TMP/seen-scummvm.ini"
  grep -Fx "highquality=true" "$TMP/seen-scummvm.ini"
}

@test "ZN_INI_SET leaves the template untouched and is gone on the next start" {
  ZN_INI_SET="scummvm.fullscreen=false" start_linux
  grep -Fx "fullscreen=false" "$TMP/seen-scummvm.ini"
  grep -Fx "fullscreen=true" "$REPO/scummvm/scummvm.ini"
  start_linux
  grep -Fx "fullscreen=true" "$TMP/seen-scummvm.ini"
}

@test "ZN_INI_SET ignores a key of another section" {
  ZN_INI_SET="znemesis.gfx_mode=surfaceSDL" start_linux
  grep -Fx "gfx_mode=opengl" "$TMP/seen-scummvm.ini"
}

@test "ZN_INI_SET is taken literally: a * is not replaced by file names" {
  cd "$TMP"
  : > "scummvm.testkey=file-name"
  ZN_INI_SET="scummvm.testkey=*" start_linux
  [ "$status" -eq 0 ]
  grep -Fx "testkey=*" "$TMP/seen-scummvm.ini"
  none grep -q "file-name" "$TMP/seen-scummvm.ini"
}

@test "stretch_mode is even-pixels: fit_force_aspect would squeeze the 16:10 widescreen surface to 4:3" {
  start_linux
  grep -Fx "stretch_mode=even-pixels" "$TMP/seen-scummvm.ini"
  grep -Fx "widescreen=true" "$TMP/seen-scummvm.ini"
  none grep -Fx "stretch_mode=fit_force_aspect" "$TMP/seen-scummvm.ini"
}
