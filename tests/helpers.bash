# Shared helpers for the bats tests of the launchers.
# Runtimes (scummvm, dosbox, flatpak) and dialogs are fakes in $FAKES; PATH holds only
# that folder and the system tools, never a real scummvm.

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export REPO

setup_environment() {
  TMP="$BATS_TEST_TMPDIR"
  FAKES="$TMP/fakes"
  GAME="$TMP/game"
  mkdir -p "$FAKES" "$GAME" "$TMP/home" "$TMP/xdg" "$TMP/xdgc" "$TMP/apps"
  : > "$GAME/ZORKDOS.EXE"
  export HOME="$TMP/home"
  export XDG_DATA_HOME="$TMP/xdg"
  export XDG_CONFIG_HOME="$TMP/xdgc"
  export ZN_GAME_DIR="$GAME"
  # The repo's own game-path.txt or spielpfad.txt must not leak into a test.
  export ZN_PATH_FILE_DIR="$TMP/path-files"
  mkdir -p "$ZN_PATH_FILE_DIR"
  export ZN_APP_DIR="$TMP/apps"
  PATH="$FAKES:$(system_tools)"
  export PATH
  export FAKE_LOG="$TMP/fake.log"
  export DETECT_LOG="$TMP/detect.log"
  export DIALOG_LOG="$TMP/dialog.log"
  unset ZN_CRT ZN_SPIELPFAD ZN_INI_SET DISPLAY WAYLAND_DISPLAY
}

# Prints the PATH of the system tools. On Linux that is a folder of links without the runtimes and dialogs,
# which packages put into /usr/bin; it is made once per run.
system_tools() {
  local folder="$BATS_RUN_TMPDIR/system-tools" name
  if [ "$(uname -s)" = Darwin ]; then
    printf '/usr/bin:/bin'
    return
  fi
  if [ ! -d "$folder" ]; then
    mkdir "$folder"
    ln -sf /bin/* /usr/bin/* "$folder/"
    for name in scummvm dosbox dosbox-staging flatpak zenity kdialog; do
      rm -f "${folder:?}/$name"
    done
  fi
  printf '%s' "$folder"
}

# Creates a fake runtime that logs its arguments to $FAKE_LOG and keeps copies of the
# config files it is given. `--detect --path=<dir>` answers like ScummVM when the
# folder holds ZORKDOS.EXE; `--version` prints $FAKE_VERSION (default: a DOSBox Staging
# version line). Usage: fake_runtime <file> <name> [exit code]
fake_runtime() {
  local target="$1" name="$2" code="${3:-0}"
  mkdir -p "$(dirname "$target")"
  cat > "$target" <<FAKE
#!/bin/bash
if [ "\$1" = --version ]; then
  printf '%s\n' "\${FAKE_VERSION:-dosbox-staging, version 0.83.1}"
  exit 0
fi
detect=0
for a in "\$@"; do
  case "\$a" in
    --detect) detect=1 ;;
    --path=*) dir="\${a#--path=}" ;;
  esac
done
if [ "\$detect" = 1 ]; then
  echo "\$dir" >> "$DETECT_LOG"
  [ -e "\$dir/ZORKDOS.EXE" ] && echo "zvision:znemesis  Zork Nemesis: The Forbidden Lands (DOS/English)"
  exit 0
fi
{
  printf '%s' "$name"
  for a in "\$@"; do printf ' [%s]' "\$a"; done
  printf '\n'
} >> "$FAKE_LOG"
for a in "\$@"; do
  case "\$a" in
    --config=*) cp "\${a#--config=}" "$TMP/seen-$name.ini" ;;
  esac
done
prev=""
n=0
for a in "\$@"; do
  if [ "\$prev" = "--conf" ]; then
    n=\$((n + 1))
    cp "\$a" "$TMP/seen-$name-\$n.conf"
  fi
  prev="\$a"
done
exit $code
FAKE
  chmod +x "$target"
}

fake_scummvm() { fake_runtime "$FAKES/scummvm" scummvm "${1:-0}"; }
fake_dosbox() { fake_runtime "$FAKES/dosbox" dosbox "${1:-0}"; }

# Creates a fake folder dialog that prints <answer>. Usage: fake_dialog <name> <answer>
fake_dialog() {
  cat > "$FAKES/$1" <<FAKE
#!/bin/bash
echo "$1" >> "$DIALOG_LOG"
printf '%s\n' "$2"
FAKE
  chmod +x "$FAKES/$1"
}

# Makes a game folder that ScummVM would detect. Usage: make_game <dir>
make_game() {
  mkdir -p "$1"
  : > "$1/ZORKDOS.EXE"
}

# stdin is /dev/null so a launcher never waits for input by accident.
start_macos() { run "$REPO/bin/start-macos.command" "$@" < /dev/null; }
start_linux() { run "$REPO/bin/start-linux.sh" "$@" < /dev/null; }

# Starts the Linux launcher with <answer> typed on the terminal prompt.
start_linux_typing() {
  local answer="$1"
  shift
  run bash -c 'printf "%s\n" "$1" | "$2"' _ "$answer" "$REPO/bin/start-linux.sh" "$@"
}

# Checksum of a folder listing with sizes and times, without reading contents.
folder_state() {
  find "$1" -ls | sort | shasum | cut -d' ' -f1
}

# Like `! cmd`, but fails the test for real (bats does not check `!` mid-test).
none() {
  if "$@" > /dev/null 2>&1; then
    return 1
  fi
}
