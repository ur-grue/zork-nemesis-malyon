# shellcheck shell=bash
# The launcher sets ZN_SAVE_DIR and the other ZN_*_DIR variables (SC2153 takes them for typos).
# shellcheck disable=SC2153
# Shared logic of the macOS and Linux launchers (sourced, never run directly).
# The launcher sets these before calling zn_main:
#   ZN_PLATFORM        macos | linux
#   ZN_SAVE_DIR        save games
#   ZN_EXTRAS_DIR      folder for subpatch.zfs (subtitles)
#   ZN_VIEW_DIR        per-start folder of links to the game folder plus the patch (ScummVM path)
#   ZN_RUNTIME_DIR     per-start generated config copies
#   ZN_CONFIG_DIR      remembered user choices (game folder, no to the subtitle patch, picture)
#   ZN_SUBTITLES_LATER how to fetch the subtitle patch after a no ("double-click ...")
#   ZN_SEARCH_ROOTS    array: folders searched for the game
#   ZN_SCUMMVM_CANDIDATES, ZN_DOSBOX_CANDIDATES   arrays: command names or absolute paths
#   ZN_INSTALL_HINT    text shown when no runtime is installed
#   ZN_SCUMMVM_INSTALL_HINT text shown when the native ScummVM is too old
#   ZN_DOSBOX_INSTALL_HINT  text shown when --dosbox finds no DOSBox Staging
#   ZN_OTHER_SAVE_DIR  optional: the save folder of the other choice (macOS: iCloud or not)
#   ZN_USE_FLATPAK     1 = also accept the ScummVM and DOSBox Staging Flatpaks
# Compatible with bash 3.2 (macOS).

ZN_REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly ZN_REPO
readonly ZN_GAME_ID="znemesis"
readonly ZN_ENGINE_ID="zvision"
# DOSBox runs the game by this exact name (dosbox/zork-nemesis.conf, dosbox/mounts.sh).
readonly ZN_DOSBOX_GAME_EXE="ZORKDOS.EXE"
readonly ZN_FLATPAK_SCUMMVM="org.scummvm.ScummVM"
readonly ZN_FLATPAK_DOSBOX="io.github.dosbox-staging"
readonly ZN_MIN_SCUMMVM="2026.3.0"
readonly ZN_VERSION_TIMEOUT_SECONDS=5
# The shader line of dosbox/zork-nemesis.conf; --crt replaces it.
readonly ZN_DOSBOX_SHADER="sharp"
readonly ZN_DOSBOX_CRT_SHADER="crt-auto"
readonly ZN_GAME_PATH_FILE="game-path.txt"
readonly ZN_SUBTITLES_DECLINED_FILE="subtitles-declined"
readonly ZN_PICTURE_FILE="picture"
readonly ZN_DEFAULT_PICTURE="smooth"
readonly ZN_DETECT_TIMEOUT_SECONDS=20
readonly ZN_KILL_GRACE_SECONDS=2
readonly ZN_CHOICE_ATTEMPTS=3
readonly ZN_EXIT_USAGE=2
readonly ZN_EXIT_GAME_DIR=3
readonly ZN_EXIT_NO_RUNTIME=4
readonly ZN_EXIT_TEMPLATE=5

zn_die() {
  local code="$1"
  shift
  printf '%s\n' "$@" >&2
  exit "$code"
}

zn_usage() {
  cat <<'TEXT'
Start Zork Nemesis (ScummVM, falling back to DOSBox Staging).

  --picture   choose the picture again: smooth, soft, pixels or crt (remembered)
  --window    play in a window instead of full screen
  --crt       CRT shader (ScummVM: shader/crt.glslp, DOSBox: crt-auto)
  --no-shader no shader for ScummVM
  --shader NAME  ScummVM shader preset shader/NAME.glslp (names are listed on a wrong NAME)
  --dosbox    force the DOSBox Staging fallback
  --dry-run   show what would start; create, remember and start nothing
  --help      this help

Game folder, first match wins: environment variable ZN_GAME_DIR, file
game-path.txt in the repo, the folder remembered from an earlier start,
automatic search (GOG and Steam locations), folder dialog.

Experiments: ZN_INI_SET="scummvm.vsync=false znemesis.widescreen=false" overrides
keys in the runtime copy only (section.key=value, space separated).
TEXT
}

zn_parse_args() {
  ZN_CRT_ON=0
  ZN_NO_SHADER=0
  ZN_SHADER_NAME=""
  ZN_FORCE_DOSBOX=0
  ZN_DRY_RUN=0
  ZN_ASK_PICTURE=0
  ZN_WINDOW_ON=0
  local arg crt_flag=0
  while [ "$#" -gt 0 ]; do
    arg="$1"
    shift
    case "$arg" in
      --crt) ZN_CRT_ON=1 crt_flag=1 ;;
      --no-shader) ZN_NO_SHADER=1 ;;
      --shader)
        [ -n "${1:-}" ] || zn_die "$ZN_EXIT_USAGE" "--shader needs a preset name." "$(zn_shader_list)"
        ZN_SHADER_NAME="$1"
        shift
        ;;
      --shader=*)
        ZN_SHADER_NAME="${arg#--shader=}"
        [ -n "$ZN_SHADER_NAME" ] || zn_die "$ZN_EXIT_USAGE" "--shader needs a preset name." "$(zn_shader_list)"
        ;;
      --picture) ZN_ASK_PICTURE=1 ;;
      --window) ZN_WINDOW_ON=1 ;;
      --dosbox) ZN_FORCE_DOSBOX=1 ;;
      --dry-run) ZN_DRY_RUN=1 ;;
      --help | -h)
        zn_usage
        exit 0
        ;;
      *)
        zn_usage >&2
        zn_die "$ZN_EXIT_USAGE" "Unknown option: $arg"
        ;;
    esac
  done
  if [ "$crt_flag" = 1 ] && [ "$ZN_NO_SHADER" = 1 ]; then
    zn_die "$ZN_EXIT_USAGE" "--crt and --no-shader exclude each other."
  fi
  if [ -n "$ZN_SHADER_NAME" ]; then
    if [ "$crt_flag" = 1 ] || [ "$ZN_NO_SHADER" = 1 ]; then
      zn_die "$ZN_EXIT_USAGE" "--shader cannot be combined with --crt or --no-shader."
    fi
    zn_check_shader_name "$ZN_SHADER_NAME"
  fi
  if [ "$ZN_ASK_PICTURE" = 1 ] && { [ "$crt_flag" = 1 ] || [ "$ZN_NO_SHADER" = 1 ] || [ -n "$ZN_SHADER_NAME" ]; }; then
    zn_die "$ZN_EXIT_USAGE" "--picture cannot be combined with --crt, --no-shader or --shader."
  fi
  if [ "${ZN_WINDOW:-0}" = 1 ]; then
    ZN_WINDOW_ON=1
  fi
  # ZN_CRT=1 from the environment acts like --crt, but a typed --no-shader, --shader or --picture wins.
  if [ "${ZN_CRT:-0}" = 1 ] && [ "$ZN_ASK_PICTURE" = 0 ] && [ "$ZN_NO_SHADER" = 0 ] && [ -z "$ZN_SHADER_NAME" ]; then
    ZN_CRT_ON=1
  fi
}

# One line: the preset names in shader/ (file name without .glslp).
zn_shader_list() {
  local file names=""
  for file in "$ZN_REPO"/shader/*.glslp; do
    [ -f "$file" ] || continue
    file="${file##*/}"
    names="$names ${file%.glslp}"
  done
  printf 'Available shader presets:%s' "$names"
}

# Dies unless shader/<name>.glslp exists; the name is a bare word, never a path.
zn_check_shader_name() {
  case "$1" in
    *[!A-Za-z0-9._-]* | .* | '')
      zn_die "$ZN_EXIT_USAGE" "Unknown shader preset: $1" "$(zn_shader_list)"
      ;;
  esac
  [ -f "$ZN_REPO/shader/$1.glslp" ] ||
    zn_die "$ZN_EXIT_USAGE" "Unknown shader preset: $1" "$(zn_shader_list)"
}

zn_lower() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]'
}

# Prints a typed or pasted path without surrounding double quotes ("Copy as path" on Windows adds
# them) and with a leading ~/ replaced by the home folder.
zn_clean_path() {
  local path="$1"
  case "$path" in
    '"'*'"')
      path="${path#\"}"
      path="${path%\"}"
      ;;
  esac
  # shellcheck disable=SC2088 # the tilde is text from a file or a prompt, not a path to expand here
  case "$path" in
    '~/'*) path="$HOME/${path:2}" ;;
  esac
  printf '%s' "$path"
}

# First line of a file that is neither empty nor a comment, without spaces, tabs or CR at either end.
# The files hold a path, so it is cleaned like a typed one.
zn_first_value() {
  local file="$1" line
  [ -f "$file" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    case "$line" in
      '' | '#'*) continue ;;
    esac
    zn_clean_path "$line"
    return 0
  done < "$file"
}

# Ends a process after the limit: first politely, then for good (ScummVM ignores SIGTERM while it scans
# a folder). When it is stopped itself, it takes its own sleep along. Usage: zn_watchdog <seconds> <pid>
zn_watchdog() {
  local nap=""
  trap 'kill "$nap"; exit 0' TERM
  sleep "$1" &
  nap=$!
  wait "$nap"
  kill "$2" || exit 0
  sleep "$ZN_KILL_GRACE_SECONDS" &
  nap=$!
  wait "$nap"
  kill -9 "$2"
}

# Runs a command and kills it after the limit. Usage: zn_timeboxed <seconds> <cmd>...
zn_timeboxed() {
  local limit="$1" pid watchdog code=0
  shift
  "$@" &
  pid=$!
  zn_watchdog "$limit" "$pid" > /dev/null 2>&1 &
  watchdog=$!
  wait "$pid" 2> /dev/null || code=$?
  kill "$watchdog" 2> /dev/null || true
  return "$code"
}

# Sets ZN_FOUND to the first candidate that exists (command name or absolute path).
zn_find() {
  local candidate
  ZN_FOUND=""
  for candidate in "$@"; do
    case "$candidate" in
      /*)
        if [ -x "$candidate" ]; then
          ZN_FOUND="$candidate"
        fi
        ;;
      *)
        ZN_FOUND="$(command -v "$candidate" 2> /dev/null || true)"
        ;;
    esac
    [ -n "$ZN_FOUND" ] && return 0
  done
  return 1
}

# True if the folder holds the game executable (any letter case). One pattern, no loop over all files:
# the folder may be a wrong choice with thousands of entries.
zn_has_game_exe() {
  local entry
  for entry in "$1"/[Zz][Oo][Rr][Kk][Dd][Oo][Ss].[Ee][Xx][Ee]; do
    [ -e "$entry" ] && return 0
  done
  return 1
}

# True if DOSBox will run the game: forced with --dosbox, or no ScummVM at all.
zn_dosbox_expected() {
  [ "$ZN_FORCE_DOSBOX" = 1 ] || ! { zn_scummvm_native || zn_flatpak_available; }
}

# True if the folder holds the executable the way the runtime that will start sees it: DOSBox needs
# ZORKDOS.EXE, ScummVM the executable in any letter case.
zn_holds_game() {
  [ -d "$1" ] || return 1
  if zn_dosbox_expected; then
    [ -f "$1/$ZN_DOSBOX_GAME_EXE" ]
    return
  fi
  zn_has_game_exe "$1"
}

# macOS can keep files of Documents, Desktop and iCloud Drive in iCloud only. The game stops at the first
# file that is not there in time, and --detect runs out of time. Says so once; ls -O shows the flag.
zn_cloud_hint() {
  [ "$ZN_PLATFORM" = macos ] && [ "${ZN_CLOUD_HINT_SHOWN:-0}" = 0 ] || return 0
  case "$(ls -lRO "$1" 2> /dev/null || true)" in
    *[[:space:],]dataless[[:space:],]*) ;;
    *) return 0 ;;
  esac
  ZN_CLOUD_HINT_SHOWN=1
  echo "Note: some game files are only in iCloud, so the game may stop or not be recognised: $1" >&2
  echo "  In Finder, right-click this folder, choose Keep Downloaded, wait until it is done and start again." >&2
}

# Confirms a folder as the Zork Nemesis data. Native ScummVM also runs --detect; the cheap test comes
# first because --detect scans a wrong folder (a home folder, say) for minutes.
zn_confirm_game_dir() {
  local dir="$1" output
  zn_holds_game "$dir" || return 1
  zn_cloud_hint "$dir"
  if ! zn_dosbox_expected && zn_scummvm_native; then
    echo "Checking the folder, this can take a few seconds ..." >&2
    output="$(zn_timeboxed "$ZN_DETECT_TIMEOUT_SECONDS" "$ZN_FOUND" --detect "--path=$dir" 2> /dev/null || true)"
    case "$output" in
      # With the engine name: ScummVM also prints the bare id for an unknown variant, which it cannot
      # start, and repeats the path.
      *"$ZN_ENGINE_ID:$ZN_GAME_ID"*) return 0 ;;
    esac
    return 1
  fi
}

# Says why a folder was refused and which one to choose. If the executable is there, the folder is fine
# and ScummVM is the cause (blocked on its first run, too slow, another edition of the game).
zn_not_a_game_dir() {
  if ! zn_dosbox_expected && zn_has_game_exe "$1"; then
    echo "ScummVM could not confirm the game folder: $1" >&2
    # The iCloud note above already names the cause.
    [ "${ZN_CLOUD_HINT_SHOWN:-0}" = 0 ] || return 0
    echo "It did not recognise the game or did not answer in time. Start ScummVM once on its own, then try again." >&2
    return 0
  fi
  echo "Not a Zork Nemesis game folder: $1" >&2
  echo "Choose the folder that contains $ZN_DOSBOX_GAME_EXE (not its parent, not a subfolder)." >&2
  if zn_dosbox_expected; then
    echo "DOSBox needs the file $ZN_DOSBOX_GAME_EXE (in capitals) in this folder." >&2
  fi
}

# True if a path holds a control character (a line break, a tab ...) or a double quote. Such a path
# would break out of its line in the DOSBox mounts conf or the ScummVM ini.
zn_unsafe_path() {
  case "$1" in
    *[[:cntrl:]]* | *'"'*) return 0 ;;
  esac
  return 1
}

zn_refuse_unsafe_path() {
  if zn_unsafe_path "$1"; then
    zn_die "$ZN_EXIT_GAME_DIR" "A path with a control character or a double quote is not supported:" \
      "$(printf '%q' "$1")" "Rename the folder and start again."
  fi
}

# Sets ZN_GAME to the first confirmed game folder below the search roots (letter case ignored).
zn_search_game() {
  local root dir found=1
  shopt -s nocaseglob
  for root in "${ZN_SEARCH_ROOTS[@]}"; do
    # innoextract puts the game either into the folder itself or into its subfolder app.
    for dir in "$root"/*zork*nemesis* "$root"/*zork*nemesis*/app; do
      zn_unsafe_path "$dir" && continue
      if zn_confirm_game_dir "$dir"; then
        ZN_GAME="$dir"
        found=0
        break 2
      fi
    done
  done
  shopt -u nocaseglob
  return "$found"
}

# Opens a folder dialog (or asks on the terminal) and prints the chosen folder.
zn_ask_folder() {
  local prompt="Select your Zork Nemesis game folder" answer=""
  if [ "$ZN_PLATFORM" = macos ] && command -v osascript > /dev/null 2>&1; then
    answer="$(osascript -e "POSIX path of (choose folder with prompt \"$prompt\")" 2> /dev/null || true)"
  elif [ "$ZN_PLATFORM" = linux ] && [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] && command -v zenity > /dev/null 2>&1; then
    answer="$(zenity --file-selection --directory "--title=$prompt" 2> /dev/null || true)"
  elif [ "$ZN_PLATFORM" = linux ] && [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] && command -v kdialog > /dev/null 2>&1; then
    answer="$(kdialog --getexistingdirectory "$HOME" --title "$prompt" 2> /dev/null || true)"
  else
    printf '%s (full path): ' "$prompt" >&2
    IFS= read -r answer || true
  fi
  answer="$(zn_clean_path "$answer")"
  case "$answer" in
    / | '') ;;
    */) answer="${answer%/}" ;;
  esac
  printf '%s' "$answer"
}

zn_remember_game_dir() {
  mkdir -p "$ZN_CONFIG_DIR"
  printf '%s\n' "$ZN_GAME" > "$ZN_CONFIG_DIR/$ZN_GAME_PATH_FILE"
  echo "Remembered the game folder in $ZN_CONFIG_DIR/$ZN_GAME_PATH_FILE" >&2
}

# Asks for the game folder, again after a wrong choice; a cancelled dialog ends the launcher.
zn_choose_game_dir() {
  local chosen attempt
  for ((attempt = 1; attempt <= ZN_CHOICE_ATTEMPTS; attempt++)); do
    chosen="$(zn_ask_folder)"
    [ -n "$chosen" ] || zn_die "$ZN_EXIT_GAME_DIR" "No game folder selected."
    zn_refuse_unsafe_path "$chosen"
    if zn_confirm_game_dir "$chosen"; then
      ZN_GAME="$(zn_absolute_dir "$chosen")"
      zn_remember_game_dir
      return 0
    fi
    zn_not_a_game_dir "$chosen"
  done
  exit "$ZN_EXIT_GAME_DIR"
}

zn_override_hint() {
  printf 'Fix or remove %s.' "$ZN_GAME_SOURCE"
}

# Prints the absolute form of an existing folder (a typed relative path would break the view links).
zn_absolute_dir() {
  (CDPATH='' cd -- "$1" && pwd)
}

# Sets ZN_GAME and ZN_GAME_SOURCE from an explicit override, if there is one. Order: ZN_GAME_DIR,
# game-path.txt in the repo; the former names ZN_SPIELPFAD and spielpfad.txt are still read after
# them. ZN_PATH_FILE_DIR (tests only) replaces the repo folder that holds the files.
zn_read_override() {
  local folder="${ZN_PATH_FILE_DIR:-$ZN_REPO}" value
  if [ -n "${ZN_GAME_DIR:-}" ]; then
    ZN_GAME="$(zn_clean_path "$ZN_GAME_DIR")"
    ZN_GAME_SOURCE="ZN_GAME_DIR"
  elif [ -n "${ZN_SPIELPFAD:-}" ]; then
    ZN_GAME="$(zn_clean_path "$ZN_SPIELPFAD")"
    ZN_GAME_SOURCE="ZN_SPIELPFAD"
  else
    value="$(zn_first_value "$folder/$ZN_GAME_PATH_FILE")"
    ZN_GAME_SOURCE="$ZN_GAME_PATH_FILE in the repo"
    if [ -z "$value" ]; then
      value="$(zn_first_value "$folder/spielpfad.txt")"
      ZN_GAME_SOURCE="spielpfad.txt in the repo"
    fi
    ZN_GAME="$value"
  fi
}

# Sets ZN_GAME and ZN_GAME_SOURCE. Order: override, remembered, search, dialog.
zn_resolve_game_dir() {
  local value
  ZN_GAME=""
  ZN_REMEMBERED_IS_STALE=0
  zn_read_override
  if [ -n "$ZN_GAME" ]; then
    [ -d "$ZN_GAME" ] || zn_die "$ZN_EXIT_GAME_DIR" "Game folder not found: $ZN_GAME" "$(zn_override_hint)"
    zn_refuse_unsafe_path "$ZN_GAME"
    if ! zn_confirm_game_dir "$ZN_GAME"; then
      zn_not_a_game_dir "$ZN_GAME"
      zn_die "$ZN_EXIT_GAME_DIR" "$(zn_override_hint)"
    fi
    ZN_GAME="$(zn_absolute_dir "$ZN_GAME")"
    return 0
  fi
  value="$(zn_first_value "$ZN_CONFIG_DIR/$ZN_GAME_PATH_FILE")"
  if [ -n "$value" ] && zn_holds_game "$value"; then
    ZN_GAME="$(zn_absolute_dir "$value")"
    ZN_GAME_SOURCE="remembered"
    zn_cloud_hint "$ZN_GAME"
    return 0
  fi
  if [ -n "$value" ]; then
    echo "The remembered folder is not used." >&2
    zn_not_a_game_dir "$value"
  fi
  if zn_search_game; then
    ZN_GAME_SOURCE="found automatically"
    # Saved by zn_main, after the write-target check.
    [ -z "$value" ] || ZN_REMEMBERED_IS_STALE=1
  elif [ "$ZN_DRY_RUN" = 1 ]; then
    ZN_GAME=""
    ZN_GAME_SOURCE="not found, a folder dialog would open"
  else
    zn_choose_game_dir
    ZN_GAME_SOURCE="selected"
  fi
}

# Prints the physical path: links in the existing part resolved (pwd -P), the part that does not
# exist yet appended unchanged. The write-target check compares these, not the typed text.
zn_physical_path() {
  local path="${1%/}" rest="" dir
  while [ -n "$path" ] && [ ! -d "$path" ]; do
    rest="/${path##*/}$rest"
    case "$path" in
      */*) path="${path%/*}" ;;
      *) path="." ;;
    esac
  done
  [ -n "$path" ] || path="/"
  dir="$(cd "$path" 2> /dev/null && pwd -P)" || dir="$path"
  printf '%s%s' "${dir%/}" "$rest"
}

# Refuses a start that could write to the game folder: a write target inside the game folder, or the
# game folder inside a folder the launcher deletes or rewrites (view, runtime copy, extras).
zn_check_write_targets() {
  local target game
  [ -n "$ZN_GAME" ] || return 0
  game="$(zn_physical_path "$ZN_GAME")"
  for target in "$ZN_SAVE_DIR" "$ZN_EXTRAS_DIR" "$ZN_RUNTIME_DIR" "$ZN_CONFIG_DIR" "$ZN_VIEW_DIR"; do
    case "$(zn_physical_path "$target")/" in
      "${game%/}/"*)
        zn_die "$ZN_EXIT_GAME_DIR" \
          "A write target lies inside the game folder, which is never written to: $target"
        ;;
    esac
  done
  for target in "$ZN_VIEW_DIR" "$ZN_RUNTIME_DIR" "$ZN_EXTRAS_DIR"; do
    case "${game%/}/" in
      "$(zn_physical_path "$target")/"*)
        zn_die "$ZN_EXIT_GAME_DIR" \
          "The game folder lies inside $target, which the launcher deletes or rewrites." \
          "Move the game folder somewhere else."
        ;;
    esac
  done
}

# Every path that ends up in a generated config must stay on its own line there.
zn_check_path_chars() {
  local path
  for path in "$ZN_GAME" "$ZN_SAVE_DIR" "$ZN_VIEW_DIR" "$ZN_RUNTIME_DIR"; do
    zn_refuse_unsafe_path "$path"
  done
}

# A Snap does not count: it cannot read hidden folders such as ~/.local/share, where the runtime copy is.
zn_scummvm_native() {
  zn_find "${ZN_SCUMMVM_CANDIDATES[@]}" || return 1
  ! zn_is_snap "$ZN_FOUND"
}

zn_is_snap() {
  case "$1" in
    /snap/* | /var/lib/snapd/snap/*) return 0 ;;
  esac
  return 1
}

# True if the Flatpak app <id> is installed (ScummVM's if no id is given).
zn_flatpak_available() {
  [ "${ZN_USE_FLATPAK:-0}" = 1 ] && command -v flatpak > /dev/null 2>&1 \
    && flatpak info "${1:-$ZN_FLATPAK_SCUMMVM}" > /dev/null 2>&1
}

# A --filesystem option for flatpak run. Flatpak reads ':' as the start of ":ro" and '\' as an escape,
# so both are escaped in the path. Usage: zn_flatpak_grant <path> [:ro]
zn_flatpak_grant() {
  local path="${1//\\/\\\\}"
  path="${path//:/\\:}"
  printf -- '--filesystem=%s%s' "$path" "${2:-}"
}

# Sets ZN_SCUMMVM_CMD (array) for the native binary or the Flatpak.
zn_scummvm_command() {
  if zn_scummvm_native; then
    ZN_SCUMMVM_CMD=("$ZN_FOUND")
  else
    ZN_SCUMMVM_CMD=(flatpak run "$(zn_flatpak_grant "$ZN_GAME" :ro)" "$(zn_flatpak_grant "$ZN_SAVE_DIR")"
      "$(zn_flatpak_grant "$ZN_RUNTIME_DIR")" "$(zn_flatpak_grant "$ZN_EXTRAS_DIR" :ro)"
      "$(zn_flatpak_grant "$ZN_VIEW_DIR")" "$(zn_flatpak_grant "$ZN_REPO/shader" :ro)" "$ZN_FLATPAK_SCUMMVM")
  fi
}

# Sets ZN_DOSBOX_BIN to the first candidate that is DOSBox Staging, or ZN_DOSBOX_FLATPAK=1 if only
# the Flatpak is there. The classic DOSBox (0.74) also answers to "dosbox" but rejects the Staging
# configuration, so --version must name Staging.
zn_find_dosbox_staging() {
  local candidate version
  ZN_DOSBOX_BIN=""
  ZN_DOSBOX_FLATPAK=0
  for candidate in "${ZN_DOSBOX_CANDIDATES[@]}"; do
    zn_find "$candidate" || continue
    version="$(zn_timeboxed "$ZN_DETECT_TIMEOUT_SECONDS" "$ZN_FOUND" --version 2> /dev/null || true)"
    case "$(zn_lower "$version")" in
      *staging*)
        ZN_DOSBOX_BIN="$ZN_FOUND"
        return 0
        ;;
    esac
    echo "Note: $ZN_FOUND is not DOSBox Staging (classic DOSBox cannot read this configuration), skipped." >&2
  done
  if zn_flatpak_available "$ZN_FLATPAK_DOSBOX"; then
    ZN_DOSBOX_FLATPAK=1
    return 0
  fi
  return 1
}

# Chooses the runtime: ZN_RUNTIME = scummvm | dosbox.
zn_choose_runtime() {
  ZN_RUNTIME=""
  if [ "$ZN_FORCE_DOSBOX" = 0 ] && zn_find "${ZN_SCUMMVM_CANDIDATES[@]}" && zn_is_snap "$ZN_FOUND"; then
    echo "Note: $ZN_FOUND is a Snap, which cannot read this launcher's files, skipped. Use the Flatpak." >&2
  fi
  if [ "$ZN_FORCE_DOSBOX" = 0 ] && { zn_scummvm_native || zn_flatpak_available; }; then
    ZN_RUNTIME=scummvm
  elif zn_find_dosbox_staging; then
    ZN_RUNTIME=dosbox
  elif [ "$ZN_FORCE_DOSBOX" = 1 ]; then
    zn_die "$ZN_EXIT_NO_RUNTIME" "DOSBox Staging not found (--dosbox). Install it:" "$ZN_DOSBOX_INSTALL_HINT"
  else
    zn_die "$ZN_EXIT_NO_RUNTIME" \
      "Neither ScummVM nor DOSBox Staging found. Install one of them:" \
      "$ZN_INSTALL_HINT"
  fi
}

# Prints the version (major.minor.patch) of the ScummVM that will start, or nothing if it cannot be
# read. The Flatpak is asked through flatpak list, which does not run it.
zn_scummvm_version() {
  if zn_scummvm_native; then
    zn_timeboxed "$ZN_VERSION_TIMEOUT_SECONDS" "$ZN_FOUND" --version 2> /dev/null |
      sed -n 's/^ScummVM \([0-9]*\.[0-9]*\.[0-9]*\).*/\1/p'
  else
    flatpak list --app --columns=application,version 2> /dev/null |
      sed -n "s/^${ZN_FLATPAK_SCUMMVM}[[:space:]]*\([0-9]*\.[0-9]*\.[0-9]*\).*/\1/p"
  fi
}

# True if version <found> is older than <needed>; both are major.minor.patch.
zn_version_older() {
  local major minor patch need_major need_minor need_patch
  IFS=. read -r major minor patch <<< "$1"
  IFS=. read -r need_major need_minor need_patch <<< "$2"
  if [ "$major" -ne "$need_major" ]; then
    [ "$major" -lt "$need_major" ]
  elif [ "$minor" -ne "$need_minor" ]; then
    [ "$minor" -lt "$need_minor" ]
  else
    [ "$patch" -lt "$need_patch" ]
  fi
}

# Names an outdated ScummVM. Only a note: the game may still run, and an unreadable version says nothing.
zn_scummvm_version_hint() {
  local version
  [ "$ZN_RUNTIME" = scummvm ] || return 0
  version="$(zn_scummvm_version || true)"
  case "$version" in
    [0-9]*.[0-9]*.[0-9]*) ;;
    *) return 0 ;;
  esac
  if zn_version_older "$version" "$ZN_MIN_SCUMMVM"; then
    echo "ScummVM $version found, $ZN_MIN_SCUMMVM or newer is needed. Install it with:" >&2
    if zn_scummvm_native; then
      echo "$ZN_SCUMMVM_INSTALL_HINT" >&2
    else
      echo "  flatpak update $ZN_FLATPAK_SCUMMVM" >&2
    fi
  fi
}

# Replaces the placeholders of a template line (comment lines stay untouched).
zn_fill_line() {
  local line="$1"
  case "$line" in
    '#'*) ;;
    *@GAME_PATH@*) line="${line%%@GAME_PATH@*}${ZN_SCUMMVM_PATH:-$ZN_GAME}${line#*@GAME_PATH@}" ;;
    *@SAVE_PATH@*) line="${line%%@SAVE_PATH@*}${ZN_SAVE_DIR}${line#*@SAVE_PATH@}" ;;
  esac
  printf '%s\n' "$line"
}

# Prints <key=value> for the section scummvm, unless ZN_INI_SET sets the same key: that one wins.
zn_launcher_setting() {
  case " ${ZN_INI_SET:-}" in
    *[[:space:]]"scummvm.${1%%=*}="*) ;;
    *) printf '%s\n' "$1" ;;
  esac
}

# Settings of the runtime copy that follow from the picture and from --window.
zn_launcher_settings() {
  if zn_needs_filtering; then
    zn_launcher_setting filtering=true
  fi
  if [ "$ZN_WINDOW_ON" = 1 ]; then
    zn_launcher_setting fullscreen=false
  fi
}

# Overrides for one-key experiments: ZN_INI_SET="section.key=value ..." (space separated,
# e.g. "scummvm.vsync=false znemesis.widescreen=false"). Applied to the runtime copy only.
# Prints the override lines of a section (key=value, one per line). The body is a subshell, so that
# set -f (a * in a value is no file pattern) ends with it.
zn_overrides_for() (
  set -f
  if [ "$1" = scummvm ]; then
    zn_launcher_settings
  fi
  for item in ${ZN_INI_SET:-}; do
    case "$item" in
      "$1".*=*) printf '%s\n' "${item#"$1".}" ;;
    esac
  done
)

# True if the override list of a section sets the given key.
zn_is_overridden() {
  local entry
  while IFS= read -r entry; do
    [ "${entry%%=*}" = "$2" ] && return 0
  done < <(zn_overrides_for "$1")
  return 1
}

# Builds the runtime copy afresh on every start; the template stays untouched.
zn_write_scummvm_ini() {
  local template="$ZN_REPO/scummvm/scummvm.ini" target="$ZN_RUNTIME_DIR/scummvm.ini" line section=""
  [ -f "$template" ] || zn_die "$ZN_EXIT_TEMPLATE" "Template missing: $template"
  : > "$target"
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      "["*"]")
        section="${line#[}"
        section="${section%]}"
        zn_fill_line "$line" >> "$target"
        zn_overrides_for "$section" >> "$target"
        continue
        ;;
      [A-Za-z]*=*)
        if zn_is_overridden "$section" "${line%%=*}"; then
          continue
        fi
        ;;
    esac
    zn_fill_line "$line" >> "$target"
  done < "$template"
}

# DOSBox: shader line per switch; the read-only mounts come from dosbox/mounts.sh.
zn_write_dosbox_conf() {
  local template="$ZN_REPO/dosbox/zork-nemesis.conf" target="$ZN_RUNTIME_DIR/zork-nemesis.conf" line
  [ -f "$template" ] || zn_die "$ZN_EXIT_TEMPLATE" "Template missing: $template"
  : > "$target"
  while IFS= read -r line || [ -n "$line" ]; do
    if [ "$ZN_CRT_ON" = 1 ] && [ "$line" = "shader = $ZN_DOSBOX_SHADER" ]; then
      line="shader = $ZN_DOSBOX_CRT_SHADER"
    fi
    if [ "$ZN_WINDOW_ON" = 1 ] && [ "$line" = "fullscreen = on" ]; then
      line="fullscreen = off"
    fi
    printf '%s\n' "$line" >> "$target"
  done < "$template"
  "$ZN_REPO/dosbox/mounts.sh" "$ZN_GAME" "$ZN_SAVE_DIR" "$ZN_RUNTIME_DIR/mounts.conf"
}

# Offers to download the subtitle patch. Asks only on a terminal, and never again after a no (kept in the
# config folder). A failed download does not stop the game; the next start asks again.
zn_offer_subtitles() {
  local declined="$ZN_CONFIG_DIR/$ZN_SUBTITLES_DECLINED_FILE" answer=""
  if zn_use_view || [ -e "$declined" ] || [ ! -t 0 ] || [ ! -t 2 ]; then
    return 0
  fi
  # Drop lines typed before the question, such as an impatient Enter during the folder check. One second
  # is the shortest limit of bash 3.2.
  while IFS= read -r -t 1 _; do :; done
  printf 'The game has no subtitles without a small patch from The Zork Library.\n' >&2
  printf 'Download the subtitle patch now? [Y/n] ' >&2
  IFS= read -r answer || return 0
  case "$(zn_lower "$answer")" in
    '' | y | yes)
      bash "$ZN_REPO/subtitles/get-subtitles.sh" "$ZN_EXTRAS_DIR" || true
      ;;
    n | no)
      mkdir -p "$ZN_CONFIG_DIR"
      echo "# The launcher does not offer the subtitle patch while this file exists." > "$declined"
      echo "All right, you will not be asked again. For subtitles later, $ZN_SUBTITLES_LATER." >&2
      ;;
  esac
}

zn_subtitle_hint() {
  if ! zn_use_view; then
    echo "Note: subpatch.zfs is missing, the game starts without the subtitle patch." >&2
    echo "Fetch it with: $ZN_REPO/subtitles/get-subtitles.sh \"$ZN_EXTRAS_DIR\"" >&2
  fi
}

# Sets ZN_PICTURE: empty if a switch or ZN_CRT decides, else the remembered picture, else the default.
zn_read_picture() {
  ZN_PICTURE=""
  ZN_PICTURE_IS_CHOSEN=1
  if [ -n "$ZN_SHADER_NAME" ] || [ "$ZN_CRT_ON" = 1 ] || [ "$ZN_NO_SHADER" = 1 ]; then
    return 0
  fi
  ZN_PICTURE="$(zn_first_value "$ZN_CONFIG_DIR/$ZN_PICTURE_FILE")"
  case "$ZN_PICTURE" in
    smooth | soft | pixels | crt) ;;
    *) ZN_PICTURE="" ;;
  esac
  if [ -z "$ZN_PICTURE" ]; then
    ZN_PICTURE="$ZN_DEFAULT_PICTURE"
    ZN_PICTURE_IS_CHOSEN=0
  fi
}

# Asks which picture to use and remembers the answer. Asks only on a terminal, once or on --picture.
zn_offer_picture() {
  local answer="" choice=""
  if [ -z "$ZN_PICTURE" ] || { [ "$ZN_PICTURE_IS_CHOSEN" = 1 ] && [ "$ZN_ASK_PICTURE" = 0 ]; }; then
    return 0
  fi
  if [ ! -t 0 ] || [ ! -t 2 ]; then
    [ "$ZN_ASK_PICTURE" = 0 ] || echo "Note: --picture can only ask in a terminal. Picture: $ZN_PICTURE" >&2
    return 0
  fi
  while IFS= read -r -t 1 _; do :; done
  cat >&2 <<'TEXT'
The game was drawn at 512x320. How should it look on your screen?
  1  Smooth: rounded edges, keeps detail (recommended)
  2  Soft: a little blurry, hides the pixels best
  3  Pixels: every original pixel crisp and square
  4  CRT: like an old monitor, with scanlines
TEXT
  printf 'Your choice [1-4, Enter = 1] ' >&2
  IFS= read -r answer || return 0
  case "$(zn_lower "$answer")" in
    '' | 1 | smooth) choice=smooth ;;
    2 | soft) choice=soft ;;
    3 | pixels) choice=pixels ;;
    4 | crt) choice=crt ;;
    *)
      echo "That was not 1, 2, 3 or 4. This start uses: $ZN_PICTURE" >&2
      return 0
      ;;
  esac
  ZN_PICTURE="$choice"
  mkdir -p "$ZN_CONFIG_DIR"
  printf '%s\n' "$choice" > "$ZN_CONFIG_DIR/$ZN_PICTURE_FILE"
  echo "Remembered. To choose again, start with --picture or delete $ZN_CONFIG_DIR/$ZN_PICTURE_FILE" >&2
}

# Preset file for ScummVM from the switches, else from the picture; empty = none.
zn_scummvm_shader() {
  if [ -n "$ZN_SHADER_NAME" ]; then
    printf '%s.glslp' "$ZN_SHADER_NAME"
  elif [ "$ZN_CRT_ON" = 1 ] || [ "$ZN_PICTURE" = crt ]; then
    printf 'crt.glslp'
  elif [ "$ZN_PICTURE" = smooth ]; then
    printf 'catmull-rom.glslp'
  fi
}

# True if ScummVM has to filter the game picture. ScummVM ignores filter_linear0 of a preset and takes
# its own setting for the first pass; without it Catmull-Rom shows blocks. "Soft" is that filter alone.
zn_needs_filtering() {
  local preset
  [ "$ZN_RUNTIME" = scummvm ] || return 1
  [ "$ZN_PICTURE" != soft ] || return 0
  preset="$(zn_scummvm_shader)"
  [ -n "$preset" ] && grep -Eq '^filter_linear0 *= *"?true' "$ZN_REPO/shader/$preset"
}

# True if ScummVM gets the view folder: the subtitle patch is in the extras folder.
zn_use_view() {
  [ -f "$ZN_EXTRAS_DIR/subpatch.zfs" ]
}

# Deletes the view folder; refuses (status 1) unless it is named "view", so a wrongly set folder is
# never deleted. rm -rf removes the links themselves, never what they point to.
zn_remove_view() {
  [ "${ZN_VIEW_DIR##*/}" = view ] || return 1
  rm -rf "${ZN_VIEW_DIR:?}"
}

# Links every entry of <source> into <target>, except entries whose lower-case name is <skip>.
zn_link_entries() {
  local source="$1" target="$2" skip="${3:-}" entry name
  for entry in "$source"/* "$source"/.[!.]* "$source"/..?*; do
    [ -e "$entry" ] || [ -L "$entry" ] || continue
    name="${entry##*/}"
    if [ -n "$skip" ] && [ "$(zn_lower "$name")" = "$skip" ]; then
      continue
    fi
    ln -s "$entry" "$target/$name" || return 1
  done
}

# Builds the view folder afresh: links to each entry of the game folder, plus addon/ holding links to
# the game's own addon entries and the files of the extras folder. ScummVM calls ZVision's initializePath
# before it adds extrapath, and that only reads *.zfs from the game folder and addon/, so the
# patch has to appear there. Only the view folder is written; the game folder never is.
zn_build_view() {
  local game_addon="" entry
  zn_remove_view || return 1
  mkdir -p "$ZN_VIEW_DIR/addon" || return 1
  zn_link_entries "$ZN_GAME" "$ZN_VIEW_DIR" addon || return 1
  for entry in "$ZN_GAME"/*; do
    if [ -d "$entry" ] && [ "$(zn_lower "${entry##*/}")" = addon ]; then
      game_addon="$entry"
    fi
  done
  if [ -n "$game_addon" ]; then
    zn_link_entries "$game_addon" "$ZN_VIEW_DIR/addon" || return 1
  fi
  for entry in "$ZN_EXTRAS_DIR"/*; do
    [ -f "$entry" ] || continue
    ln -sfn "$entry" "$ZN_VIEW_DIR/addon/${entry##*/}" || return 1
  done
}

# Sets ZN_SCUMMVM_PATH to the view folder, or leaves it unset (game folder) if there is no patch or linking fails.
zn_prepare_view() {
  ZN_SCUMMVM_PATH=""
  zn_use_view || return 0
  if zn_build_view; then
    ZN_SCUMMVM_PATH="$ZN_VIEW_DIR"
  else
    zn_remove_view || true
    echo "Note: could not link the subtitle patch into $ZN_VIEW_DIR, the game starts without subtitles." >&2
  fi
}

zn_start_scummvm() {
  zn_offer_subtitles
  zn_offer_picture
  zn_prepare_view
  zn_write_scummvm_ini
  zn_subtitle_hint
  zn_scummvm_command
  local argv=("${ZN_SCUMMVM_CMD[@]}" "--config=$ZN_RUNTIME_DIR/scummvm.ini")
  if [ -n "$(zn_scummvm_shader)" ]; then
    argv+=("--shader=$ZN_REPO/shader/$(zn_scummvm_shader)")
  fi
  argv+=("$ZN_GAME_ID")
  exec "${argv[@]}"
}

zn_start_dosbox() {
  zn_write_dosbox_conf
  local command=("$ZN_DOSBOX_BIN")
  if [ "$ZN_DOSBOX_FLATPAK" = 1 ]; then
    command=(flatpak run "$(zn_flatpak_grant "$ZN_GAME" :ro)" "$(zn_flatpak_grant "$ZN_SAVE_DIR")"
      "$(zn_flatpak_grant "$ZN_RUNTIME_DIR" :ro)" "$ZN_FLATPAK_DOSBOX")
  fi
  exec "${command[@]}" --conf "$ZN_RUNTIME_DIR/mounts.conf" \
    --conf "$ZN_RUNTIME_DIR/zork-nemesis.conf" --noprimaryconf --nolocalconf
}

zn_show_plan() {
  printf 'Game folder: %s(%s)\n' "${ZN_GAME:+$ZN_GAME }" "$ZN_GAME_SOURCE"
  printf 'Runtime: %s\n' "$ZN_RUNTIME"
  printf 'Save games: %s\n' "$ZN_SAVE_DIR"
  printf 'Extras: %s\n' "$ZN_EXTRAS_DIR"
  if [ "$ZN_RUNTIME" = scummvm ] && zn_use_view; then
    printf 'View folder: %s\n' "$ZN_VIEW_DIR"
  else
    printf 'View folder: not used\n'
  fi
  printf 'Runtime copy: %s\n' "$ZN_RUNTIME_DIR"
  printf 'CRT: %s\n' "$ZN_CRT_ON"
  if [ "$ZN_RUNTIME" = dosbox ]; then
    printf 'Shader: %s\n' "$(zn_dosbox_shader)"
  else
    printf 'Shader: %s\n' "$(zn_scummvm_shader)"
    [ -z "$ZN_PICTURE" ] || printf 'Picture: %s\n' "$ZN_PICTURE"
  fi
  printf 'Window: %s\n' "$ZN_WINDOW_ON"
}

# Shader name DOSBox gets from the conf: crt-auto on request, else sharp.
zn_dosbox_shader() {
  if [ "$ZN_CRT_ON" = 1 ]; then
    printf '%s' "$ZN_DOSBOX_CRT_SHADER"
  else
    printf '%s' "$ZN_DOSBOX_SHADER"
  fi
}

# macOS picks the save folder at every start (iCloud Drive or not). Says so when the other folder
# holds files, so saves from before the switch are not taken for lost.
zn_saves_elsewhere_hint() {
  local other="${ZN_OTHER_SAVE_DIR:-}" entry
  [ -n "$other" ] && [ "$other" != "$ZN_SAVE_DIR" ] && [ -d "$other" ] || return 0
  for entry in "$other"/* "$other"/.[!.]*; do
    if [ -e "$entry" ]; then
      echo "Note: save games from an earlier start are in $other" >&2
      echo "  This start uses $ZN_SAVE_DIR. Copy the files over to keep playing them." >&2
      return 0
    fi
  done
}

zn_main() {
  zn_parse_args "$@"
  # Before the folder: without a runtime nobody has to pick one first.
  zn_choose_runtime
  zn_read_picture
  zn_resolve_game_dir
  zn_check_path_chars
  zn_check_write_targets
  zn_scummvm_version_hint
  zn_saves_elsewhere_hint
  if [ "$ZN_DRY_RUN" = 1 ]; then
    zn_show_plan
    exit 0
  fi
  [ "$ZN_REMEMBERED_IS_STALE" = 0 ] || zn_remember_game_dir
  mkdir -p "$ZN_SAVE_DIR" "$ZN_EXTRAS_DIR" "$ZN_RUNTIME_DIR"
  if [ "$ZN_RUNTIME" = scummvm ]; then
    zn_start_scummvm
  else
    zn_start_dosbox
  fi
}
