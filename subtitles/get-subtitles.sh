#!/usr/bin/env bash
# Downloads the Zork Nemesis subtitle patch (subpatch.zfs and companion files)
# into an extras folder outside the repository and outside the game folder.
# Usage: get-subtitles.sh [extras-folder]
# The launcher links the files into a per-start view folder for ScummVM.
# Needs curl, unzip and shasum or sha256sum.
set -euo pipefail

readonly ZIP_URL="https://web.archive.org/web/20260212100732id_/https://www.thezorklibrary.com/installguides/znpatch.zip"
readonly ZIP_SHA256="98a5fdd765ab1306900bbb967fdeae695b00e61d79f57bcee497d893c3b6937d"
readonly ZFS_SHA256="6bac79f91f86e61002eb4170e43731b07d9957b690ca77fa431df8d740af8e54"
readonly DOWNLOAD_RETRIES=3
readonly DOWNLOAD_TIMEOUT_SECONDS=120
readonly RETRY_PAUSE_SECONDS=2

# Every file of znpatch/Addon/ with its SHA-256 ("name checksum"). Only these files are copied.
ADDON_SHA256=(
  "subpatch.zfs $ZFS_SHA256"
  "tj4eh1sc.raw 5f1dfe981326553e33b3854dad08d337a02918b6268d8d02eb30544ad3ecf594"
  "tj4eh2sc.raw 5f1dfe981326553e33b3854dad08d337a02918b6268d8d02eb30544ad3ecf594"
  "tj4eh3sc.raw 5f1dfe981326553e33b3854dad08d337a02918b6268d8d02eb30544ad3ecf594"
  "tj4eh4sc.raw 5f1dfe981326553e33b3854dad08d337a02918b6268d8d02eb30544ad3ecf594"
  "tj4eh5sc.raw 5f1dfe981326553e33b3854dad08d337a02918b6268d8d02eb30544ad3ecf594"
  "tj4eh6sc.raw 5f1dfe981326553e33b3854dad08d337a02918b6268d8d02eb30544ad3ecf594"
  "tj4eh7sc.raw 5f1dfe981326553e33b3854dad08d337a02918b6268d8d02eb30544ad3ecf594"
  "TL1EQ2TC.RAW 3cc70fe8a0340613a06e2923862ddd1a4dd663e83f4928a7b3d8e27f37f602ad"
)

standard_extras() {
  case "$(uname -s)" in
    Darwin) echo "$HOME/Library/Application Support/Zork Nemesis/extras" ;;
    *) echo "${XDG_DATA_HOME:-$HOME/.local/share}/zork-nemesis/extras" ;;
  esac
}

usage() {
  cat <<TEXT
Download the subtitle patch for Zork Nemesis.
Usage: get-subtitles.sh [extras-folder]
Default extras folder: $(standard_extras)
TEXT
}

# Stops with the list of missing tools before anything is downloaded.
check_tools() {
  local missing="" tool
  for tool in curl unzip; do
    command -v "$tool" > /dev/null 2>&1 || missing="$missing $tool"
  done
  if ! command -v shasum > /dev/null 2>&1 && ! command -v sha256sum > /dev/null 2>&1; then
    missing="$missing, shasum or sha256sum"
  fi
  if [ -n "$missing" ]; then
    echo "Missing tools:$missing. Install them first (Debian, Ubuntu: sudo apt install curl unzip)." >&2
    return 1
  fi
}

sha256_of() {
  if command -v shasum > /dev/null 2>&1; then
    shasum -a 256 "$1" | cut -d' ' -f1
  else
    sha256sum "$1" | cut -d' ' -f1
  fi
}

# True if <name> is listed in ADDON_SHA256.
is_addon_file() {
  local entry
  for entry in "${ADDON_SHA256[@]}"; do
    [ "${entry%% *}" = "$1" ] && return 0
  done
  return 1
}

# Checks the extracted folder: every listed file present as a regular file with its checksum, nothing
# else in it. Names each problem; status 1 if there is one.
verify_addon() {
  local folder="$1" entry name file problems=0
  for entry in "${ADDON_SHA256[@]}"; do
    name="${entry%% *}"
    if [ ! -f "$folder/$name" ] || [ -L "$folder/$name" ]; then
      echo "$name: missing" >&2
      problems=1
    elif [ "$(sha256_of "$folder/$name")" != "${entry#* }" ]; then
      echo "$name: checksum does not match" >&2
      problems=1
    fi
  done
  for file in "$folder"/* "$folder"/.[!.]* "$folder"/..?*; do
    [ -e "$file" ] || [ -L "$file" ] || continue
    if ! is_addon_file "${file##*/}"; then
      echo "${file##*/}: not part of the patch" >&2
      problems=1
    fi
  done
  return "$problems"
}

# True if every patch file is in <folder> with its checksum; other files there do not matter.
patch_installed() {
  local entry file
  for entry in "${ADDON_SHA256[@]}"; do
    file="$1/${entry%% *}"
    [ -f "$file" ] && [ "$(sha256_of "$file")" = "${entry#* }" ] || return 1
  done
}

manual_steps() {
  cat >&2 <<TEXT
Automatic download failed. Manual steps:
  1. Download the ZIP: $ZIP_URL
     (original: https://www.thezorklibrary.com/installguides/znpatch.zip)
  2. SHA-256 of the ZIP must be: $ZIP_SHA256
  3. Copy every file from znpatch/Addon/ into the extras folder:
     $extras
  4. subpatch.zfs must have SHA-256 $ZFS_SHA256
TEXT
}

# Downloads the ZIP into <file>, with a pause between the attempts; curl itself prints the reason of a
# failure. https only, also after a redirect: the checksum is the real guard, this keeps plain http out.
download_zip() {
  local file="$1" attempt
  for ((attempt = 1; attempt <= DOWNLOAD_RETRIES; attempt++)); do
    [ "$attempt" -eq 1 ] || sleep "$RETRY_PAUSE_SECONDS"
    if curl -fsSL --proto =https --proto-redir =https --max-time "$DOWNLOAD_TIMEOUT_SECONDS" \
      -o "$file" "$ZIP_URL"; then
      return 0
    fi
    echo "Download attempt $attempt of $DOWNLOAD_RETRIES failed." >&2
  done
  echo "Check your internet connection, then try again." >&2
  return 1
}

main() {
  case "${1:-}" in
    -h | --help)
      usage
      exit 0
      ;;
    -*)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
  extras="${1:-$(standard_extras)}"
  check_tools || exit 1
  work_dir="$(mktemp -d)"
  trap 'rm -rf "${work_dir:?}"' EXIT

  if patch_installed "$extras"; then
    echo "Subtitle patch is already in: $extras"
    exit 0
  fi

  echo "Downloading the subtitle patch ..."
  if ! download_zip "$work_dir/znpatch.zip"; then
    manual_steps
    exit 1
  fi

  if [ "$(sha256_of "$work_dir/znpatch.zip")" != "$ZIP_SHA256" ]; then
    echo "ZIP checksum does not match, aborting." >&2
    manual_steps
    exit 1
  fi

  unzip -oq "$work_dir/znpatch.zip" 'znpatch/Addon/*' -d "$work_dir"

  if ! verify_addon "$work_dir/znpatch/Addon"; then
    echo "The patch files do not match the expected checksums, aborting." >&2
    exit 1
  fi

  mkdir -p "$extras"
  # -f: TL1EQ2TC.RAW is read-only in the ZIP, so a copy from an earlier install could not be replaced.
  cp -f "$work_dir"/znpatch/Addon/* "$extras/"
  echo "Subtitle patch installed in: $extras"
}

# Sourced by the tests: only the functions above are defined then.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
