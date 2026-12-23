#!/usr/bin/env bats
# Runtime detection, fallback, switches and the install hint.

load helpers

setup() {
  setup_environment
}

@test "ScummVM on the PATH starts with the runtime copy and the game id" {
  fake_scummvm
  start_linux
  [ "$status" -eq 0 ]
  runtime="$XDG_DATA_HOME/zork-nemesis/runtime"
  [ "$(cat "$FAKE_LOG")" = "scummvm [--config=$runtime/scummvm.ini] [--shader=$REPO/shader/catmull-rom.glslp] [znemesis]" ]
}

@test "ScummVM wins over DOSBox" {
  fake_scummvm
  fake_dosbox
  start_linux
  [ "$status" -eq 0 ]
  grep -q '^scummvm ' "$FAKE_LOG"
  none grep -q '^dosbox ' "$FAKE_LOG"
}

@test "without ScummVM, DOSBox starts with mounts conf, profile and no default confs" {
  fake_dosbox
  start_linux
  [ "$status" -eq 0 ]
  runtime="$XDG_DATA_HOME/zork-nemesis/runtime"
  [ "$(cat "$FAKE_LOG")" = "dosbox [--conf] [$runtime/mounts.conf] [--conf] [$runtime/zork-nemesis.conf] [--noprimaryconf] [--nolocalconf]" ]
}

@test "DOSBox mounts the game folder read-only and redirects writes to the save folder" {
  fake_dosbox
  start_linux
  grep -Fx "mount c \"$GAME\" -ro" "$TMP/seen-dosbox-1.conf"
  grep -Fx "mount c \"$XDG_DATA_HOME/zork-nemesis/saves\" -t overlay" "$TMP/seen-dosbox-1.conf"
}

@test "mounts.sh called directly refuses a path with a line break or a double quote and writes nothing" {
  for bad in "$TMP/game"$'\n'"mount d x" "$TMP/say \"hi\""; do
    make_game "$bad"
    run "$REPO/dosbox/mounts.sh" "$bad" "$TMP/saves" "$TMP/mounts.conf"
    [ "$status" -eq 2 ]
    run "$REPO/dosbox/mounts.sh" "$GAME" "$bad" "$TMP/mounts.conf"
    [ "$status" -eq 2 ]
  done
  [[ "$output" == *"control character or a double quote"* ]]
  [ ! -e "$TMP/mounts.conf" ]
  [ ! -e "$TMP/saves" ]
}

@test "--dosbox forces the fallback although ScummVM exists" {
  fake_scummvm
  fake_dosbox
  start_linux --dosbox
  [ "$status" -eq 0 ]
  grep -q '^dosbox ' "$FAKE_LOG"
  none grep -q '^scummvm ' "$FAKE_LOG"
}

@test "--dosbox without DOSBox does not silently start ScummVM" {
  fake_scummvm
  start_linux --dosbox
  [ "$status" -eq 4 ]
  [ ! -e "$FAKE_LOG" ]
}

@test "--dosbox without DOSBox names only DOSBox Staging and its install command" {
  fake_scummvm
  start_linux --dosbox
  [ "$status" -eq 4 ]
  [[ "$output" == *"DOSBox Staging not found"* ]]
  [[ "$output" == *"dosbox-staging"* ]]
  [[ "$output" != *"Neither"* ]]
  [[ "$output" != *"org.scummvm.ScummVM"* ]]
  start_macos --dosbox
  [ "$status" -eq 4 ]
  [[ "$output" == *"brew install --cask dosbox-staging"* ]]
  [[ "$output" != *"brew install scummvm"* ]]
}

@test "a classic DOSBox is not taken for DOSBox Staging" {
  fake_dosbox
  FAKE_VERSION="DOSBox version 0.74-3, copyright 2002-2019 DOSBox Team." start_linux
  [ "$status" -eq 4 ]
  [[ "$output" == *"is not DOSBox Staging"* ]]
  [ ! -s "$FAKE_LOG" ]
}

@test "no runtime on macOS: install commands, code 4, nothing started" {
  start_macos
  [ "$status" -eq 4 ]
  [[ "$output" == *"brew install scummvm"* ]]
  [[ "$output" == *"brew install --cask dosbox-staging"* ]]
}

@test "no runtime on Linux: install commands, code 4" {
  start_linux
  [ "$status" -eq 4 ]
  [[ "$output" == *"flatpak install flathub org.scummvm.ScummVM"* ]]
}

@test "macOS finds ScummVM and DOSBox in /Applications without a PATH entry" {
  fake_runtime "$ZN_APP_DIR/ScummVM.app/Contents/MacOS/scummvm" scummvm
  start_macos
  [ "$status" -eq 0 ]
  grep -q '^scummvm ' "$FAKE_LOG"
  rm "$FAKE_LOG" "$ZN_APP_DIR/ScummVM.app/Contents/MacOS/scummvm"
  fake_runtime "$ZN_APP_DIR/DOSBox Staging.app/Contents/MacOS/dosbox" dosbox
  start_macos
  [ "$status" -eq 0 ]
  grep -q '^dosbox ' "$FAKE_LOG"
}

@test "Linux uses the ScummVM Flatpak when no native one exists" {
  cat > "$FAKES/flatpak" <<'FAKE'
#!/bin/bash
printf 'flatpak' >> "$FAKE_LOG"
for a in "$@"; do printf ' [%s]' "$a"; done >> "$FAKE_LOG"
printf '\n' >> "$FAKE_LOG"
exit 0
FAKE
  chmod +x "$FAKES/flatpak"
  start_linux
  [ "$status" -eq 0 ]
  runtime="$XDG_DATA_HOME/zork-nemesis/runtime"
  grep -F "[run]" "$FAKE_LOG"
  grep -F "[--filesystem=$GAME:ro]" "$FAKE_LOG"
  grep -F "[--filesystem=$XDG_DATA_HOME/zork-nemesis/saves]" "$FAKE_LOG"
  grep -F "[org.scummvm.ScummVM] [--config=$runtime/scummvm.ini] [--shader=$REPO/shader/catmull-rom.glslp] [znemesis]" "$FAKE_LOG"
}

@test "an older ScummVM is named with the version that is needed, and the game still starts" {
  fake_scummvm
  FAKE_VERSION="ScummVM 2.9.1 (Mar  1 2025 10:00:00)" start_linux
  [ "$status" -eq 0 ]
  [[ "$output" == *"ScummVM 2.9.1 found, 2026.3.0 or newer is needed."* ]]
  [[ "$output" == *"flatpak install flathub org.scummvm.ScummVM"* ]]
  grep -q '^scummvm ' "$FAKE_LOG"
  FAKE_VERSION="ScummVM 2026.2.9" start_macos --dry-run
  [[ "$output" == *"ScummVM 2026.2.9 found"* ]]
  [[ "$output" == *"brew install scummvm"* ]]
}

@test "a current or newer ScummVM, or an unreadable version, gives no version note" {
  fake_scummvm
  for version in "ScummVM 2026.3.0 (Jun  1 2026 10:00:00)" "ScummVM 2026.10.0" "ScummVM 2027.1.0git-123" "something else"; do
    FAKE_VERSION="$version" start_linux --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" != *"or newer is needed"* ]]
  done
}

@test "the version of the ScummVM Flatpak is checked without running it" {
  cat > "$FAKES/flatpak" <<'FAKE'
#!/bin/bash
echo "$1" >> "$FAKE_LOG"
[ "$1" = list ] && printf 'org.gnome.Maps\t49.0\norg.scummvm.ScummVM\t2.8.0\n'
exit 0
FAKE
  chmod +x "$FAKES/flatpak"
  start_linux --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"ScummVM 2.8.0 found, 2026.3.0 or newer is needed."* ]]
  # An installed Flatpak is updated, not installed again, and there is no older package to remove.
  [[ "$output" == *"flatpak update org.scummvm.ScummVM"* ]]
  [[ "$output" != *"remove the older package"* ]]
  none grep -Fx run "$FAKE_LOG"
}

@test "the Linux install hint names the packages of the common distributions" {
  start_linux
  [ "$status" -eq 4 ]
  for command in "sudo apt install scummvm" "sudo dnf install scummvm" "sudo pacman -S scummvm" "check the version"; do
    [[ "$output" == *"$command"* ]]
  done
}

@test "by default ScummVM gets the Catmull-Rom preset" {
  fake_scummvm
  start_linux
  [ "$status" -eq 0 ]
  grep -F "[--shader=$REPO/shader/catmull-rom.glslp]" "$FAKE_LOG"
  [ -f "$REPO/shader/catmull-rom.glslp" ]
}

@test "--no-shader starts ScummVM without any shader" {
  fake_scummvm
  start_linux --no-shader
  [ "$status" -eq 0 ]
  grep -q '^scummvm ' "$FAKE_LOG"
  none grep -q -- '--shader' "$FAKE_LOG"
}

@test "--crt passes the CRT preset instead of the default one" {
  fake_scummvm
  start_linux --crt
  [ "$status" -eq 0 ]
  grep -F "[--shader=$REPO/shader/crt.glslp]" "$FAKE_LOG"
  none grep -q 'catmull-rom' "$FAKE_LOG"
  [ -f "$REPO/shader/crt.glslp" ]
}

@test "--crt together with --no-shader is a usage error" {
  fake_scummvm
  start_linux --crt --no-shader
  [ "$status" -eq 2 ]
  [ ! -e "$FAKE_LOG" ]
}

@test "--shader NAME passes shader/NAME.glslp, also as --shader=NAME" {
  fake_scummvm
  start_linux --shader sharp-bilinear
  [ "$status" -eq 0 ]
  grep -F "[--shader=$REPO/shader/sharp-bilinear.glslp]" "$FAKE_LOG"
  none grep -q "catmull-rom" "$FAKE_LOG"
  start_linux --shader=sharp-simple
  [ "$status" -eq 0 ]
  grep -F "[--shader=$REPO/shader/sharp-simple.glslp]" "$FAKE_LOG"
}

@test "--shader with an unknown name lists the presets and starts nothing" {
  fake_scummvm
  start_linux --shader nope
  [ "$status" -eq 2 ]
  [[ "$output" == *"Unknown shader preset: nope"* ]]
  [[ "$output" == *"Available shader presets:"*"catmull-rom"*"crt"*"sharp-bilinear"*"sharp-simple"* ]]
  [ ! -e "$FAKE_LOG" ]
}

@test "--shader refuses a path instead of a name" {
  fake_scummvm
  start_linux --shader ../shader/crt
  [ "$status" -eq 2 ]
  [ ! -e "$FAKE_LOG" ]
}

@test "--shader without a name lists the presets" {
  fake_scummvm
  start_linux --shader
  [ "$status" -eq 2 ]
  [[ "$output" == *"Available shader presets:"* ]]
  [ ! -e "$FAKE_LOG" ]
}

@test "--shader together with --crt or --no-shader is a usage error" {
  fake_scummvm
  start_linux --shader sharp-simple --crt
  [ "$status" -eq 2 ]
  start_linux --no-shader --shader sharp-simple
  [ "$status" -eq 2 ]
  [ ! -e "$FAKE_LOG" ]
}

@test "--shader wins over ZN_CRT=1 from the environment, and --shader= with no name is an error" {
  fake_scummvm
  ZN_CRT=1 start_linux --shader sharp-simple
  [ "$status" -eq 0 ]
  grep -F "[--shader=$REPO/shader/sharp-simple.glslp]" "$FAKE_LOG"
  rm -f "$FAKE_LOG"
  start_linux --shader=
  [ "$status" -eq 2 ]
  [ ! -e "$FAKE_LOG" ]
}

@test "ZN_CRT=1 with --shader NAME: the plan says CRT 0, and DOSBox keeps sharp" {
  fake_scummvm
  fake_dosbox
  ZN_CRT=1 start_linux --dry-run --shader sharp-simple
  [ "$status" -eq 0 ]
  [[ "$output" == *"CRT: 0"* ]]
  [[ "$output" == *"Shader: sharp-simple.glslp"* ]]
  ZN_CRT=1 start_linux --dry-run --dosbox --shader sharp-simple
  [ "$status" -eq 0 ]
  [[ "$output" == *"CRT: 0"* ]]
  [[ "$output" == *"Shader: sharp"$'\n'* || "$output" == *"Shader: sharp" ]]
}

@test "every preset in shader/ points at shader files that exist" {
  for preset in "$REPO"/shader/*.glslp; do
    while IFS= read -r line; do
      file="${line#*= }"
      file="${file%$'\r'}"
      [ -f "$REPO/shader/$file" ]
    done < <(grep -E '^shader[0-9]+ *=' "$preset")
  done
}

@test "ZN_CRT=1 acts like --crt" {
  fake_scummvm
  ZN_CRT=1 start_linux
  grep -F "[--shader=$REPO/shader/crt.glslp]" "$FAKE_LOG"
}

@test "ZN_CRT=1 with --no-shader: the switch wins, no usage error" {
  fake_scummvm
  ZN_CRT=1 start_linux --no-shader
  [ "$status" -eq 0 ]
  grep -q '^scummvm ' "$FAKE_LOG"
  none grep -q -- '--shader' "$FAKE_LOG"
  ZN_CRT=1 start_linux --dry-run --no-shader
  [[ "$output" == *"CRT: 0"* ]]
}

@test "DOSBox keeps sharp without --crt and uses crt-auto with it" {
  fake_dosbox
  start_linux
  grep -Fx "shader = sharp" "$TMP/seen-dosbox-2.conf"
  start_linux --crt
  grep -Fx "shader = crt-auto" "$TMP/seen-dosbox-2.conf"
  none grep -Fx "shader = sharp" "$TMP/seen-dosbox-2.conf"
}

@test "the exit code of the runtime is passed through" {
  fake_scummvm 7
  start_linux
  [ "$status" -eq 7 ]
}

@test "an unknown option ends with code 2 and shows the usage" {
  fake_scummvm
  start_linux --nonsense
  [ "$status" -eq 2 ]
  [[ "$output" == *"--crt"* ]]
  [ ! -e "$FAKE_LOG" ]
}

@test "--help lists the switches and starts nothing" {
  fake_scummvm
  start_linux --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"--crt"* ]]
  [[ "$output" == *"--dosbox"* ]]
  [[ "$output" == *"--no-shader"* ]]
  [[ "$output" == *"--shader NAME"* ]]
  [ ! -e "$FAKE_LOG" ]
}

@test "--dry-run shows the plan, starts nothing and creates no folders" {
  fake_scummvm
  start_linux --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"Runtime: scummvm"* ]]
  [ ! -e "$FAKE_LOG" ]
  [ ! -e "$XDG_DATA_HOME/zork-nemesis" ]
}

# A flatpak that has only the DOSBox Staging app installed and logs what it runs.
fake_dosbox_flatpak() {
  cat > "$FAKES/flatpak" <<'FAKE'
#!/bin/bash
if [ "$1" = info ]; then
  [ "$2" = io.github.dosbox-staging ]
  exit
fi
[ "$1" = run ] || exit 0
printf 'flatpak' >> "$FAKE_LOG"
for a in "$@"; do printf ' [%s]' "$a"; done >> "$FAKE_LOG"
printf '\n' >> "$FAKE_LOG"
FAKE
  chmod +x "$FAKES/flatpak"
}

@test "the Linux hint for DOSBox Staging names its Flatpak, no apt package that does not exist" {
  start_linux
  [ "$status" -eq 4 ]
  [[ "$output" == *"flatpak install flathub io.github.dosbox-staging"* ]]
  [[ "$output" != *"apt install dosbox"* ]]
  start_linux --dosbox
  [ "$status" -eq 4 ]
  [[ "$output" == *"flatpak install flathub io.github.dosbox-staging"* ]]
  [[ "$output" != *"apt install dosbox"* ]]
}

@test "Linux starts the DOSBox Staging Flatpak when no native one exists" {
  fake_dosbox_flatpak
  runtime="$XDG_DATA_HOME/zork-nemesis/runtime"
  for option in "" --dosbox; do
    rm -f "$FAKE_LOG"
    start_linux $option
    [ "$status" -eq 0 ]
    grep -Fx "flatpak [run] [--filesystem=$GAME:ro] [--filesystem=$XDG_DATA_HOME/zork-nemesis/saves] [--filesystem=$runtime:ro] [io.github.dosbox-staging] [--conf] [$runtime/mounts.conf] [--conf] [$runtime/zork-nemesis.conf] [--noprimaryconf] [--nolocalconf]" "$FAKE_LOG"
  done
}

@test "a native DOSBox Staging comes before the Flatpak; macOS never asks flatpak" {
  fake_dosbox_flatpak
  fake_dosbox
  start_linux
  [ "$status" -eq 0 ]
  grep -q '^dosbox ' "$FAKE_LOG"
  none grep '^flatpak' "$FAKE_LOG"
  rm "$FAKES/dosbox"
  start_macos
  [ "$status" -eq 4 ]
}

@test "without ScummVM and DOSBox the launcher says so at once and does not ask for the folder" {
  unset ZN_GAME_DIR
  for option in "" --dosbox; do
    start_linux_typing "$GAME" $option
    [ "$status" -eq 4 ]
    [[ "$output" != *"Select your Zork Nemesis game folder"* ]]
  done
  [ ! -e "$XDG_CONFIG_HOME/zork-nemesis" ]
}

@test "an empty shader name ends with code 2 and lists the presets, however it is written" {
  fake_scummvm
  for form in separate joined missing; do
    case "$form" in
      separate) start_linux --shader "" ;;
      joined) start_linux --shader= ;;
      missing) start_linux --shader ;;
    esac
    [ "$status" -eq 2 ]
    [[ "$output" == *"--shader needs a preset name."* ]]
    [[ "$output" == *"Available shader presets:"*"catmull-rom"* ]]
  done
  [ ! -e "$FAKE_LOG" ]
}

@test "a colon or backslash in a path is escaped for the Flatpak sandbox" {
  export ZN_GAME_DIR="$TMP/Zork: Nemesis \\ GOG"
  make_game "$ZN_GAME_DIR"
  escaped="$TMP/Zork\\: Nemesis \\\\ GOG"
  fake_dosbox_flatpak
  start_linux
  [ "$status" -eq 0 ]
  grep -F "[--filesystem=$escaped:ro]" "$FAKE_LOG"
  printf '#!/bin/bash\n[ "$1" = run ] && printf " [%%s]" "$@" >> "%s"\nexit 0\n' "$FAKE_LOG" > "$FAKES/flatpak"
  rm "$FAKE_LOG"
  start_linux
  [ "$status" -eq 0 ]
  grep -F "[--filesystem=$escaped:ro]" "$FAKE_LOG"
  grep -F "[org.scummvm.ScummVM]" "$FAKE_LOG"
}

@test "every Flatpak grant escapes a colon or backslash, for ScummVM and DOSBox" {
  copy="$TMP/re:po \\ x"
  mkdir -p "$copy"
  cp -R "$REPO/bin" "$REPO/scummvm" "$REPO/shader" "$REPO/dosbox" "$copy/"
  export XDG_DATA_HOME="$TMP/da:ta \\ x"
  repo="$TMP/re\\:po \\\\ x"
  data="$TMP/da\\:ta \\\\ x/zork-nemesis"
  printf '#!/bin/bash\n[ "$1" = run ] && printf " [%%s]" "$@" >> "%s"\nexit 0\n' "$FAKE_LOG" > "$FAKES/flatpak"
  chmod +x "$FAKES/flatpak"
  run "$copy/bin/start-linux.sh" < /dev/null
  [ "$status" -eq 0 ]
  for grant in "$data/saves" "$data/runtime" "$data/extras:ro" "$data/view" "$repo/shader:ro"; do
    grep -F "[--filesystem=$grant]" "$FAKE_LOG"
  done
  rm "$FAKE_LOG"
  fake_dosbox_flatpak
  run "$copy/bin/start-linux.sh" < /dev/null
  [ "$status" -eq 0 ]
  for grant in "$data/saves" "$data/runtime:ro"; do
    grep -F "[--filesystem=$grant]" "$FAKE_LOG"
  done
}
