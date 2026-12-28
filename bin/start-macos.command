#!/usr/bin/env bash
# Starts Zork Nemesis on macOS (double-click in Finder): ScummVM, falling back to DOSBox Staging.
set -euo pipefail

app_dir="${ZN_APP_DIR:-/Applications}"
support="$HOME/Library/Application Support"
steam="$support/Steam/steamapps/common"
app_data="$support/Zork Nemesis"

ZN_PLATFORM=macos
# Saves go to iCloud Drive only if it is set up; otherwise next to the other app data.
icloud="$HOME/Library/Mobile Documents/com~apple~CloudDocs"
if [ -d "$icloud" ]; then
  ZN_SAVE_DIR="$icloud/Zork Nemesis/Saves"
  ZN_OTHER_SAVE_DIR="$app_data/Saves"
else
  ZN_SAVE_DIR="$app_data/Saves"
  ZN_OTHER_SAVE_DIR="$icloud/Zork Nemesis/Saves"
fi
ZN_EXTRAS_DIR="$app_data/extras"
ZN_RUNTIME_DIR="$app_data/runtime"
ZN_VIEW_DIR="$app_data/view"
ZN_CONFIG_DIR="$app_data"
ZN_SEARCH_ROOTS=(
  "$HOME/GOG Games"
  "$HOME/Games"
  "$HOME/Applications"
  "$app_dir"
  "$steam"
  "$HOME"
)
ZN_SCUMMVM_CANDIDATES=(scummvm "$app_dir/ScummVM.app/Contents/MacOS/scummvm")
ZN_DOSBOX_CANDIDATES=(dosbox "$app_dir/DOSBox Staging.app/Contents/MacOS/dosbox")
ZN_SUBTITLES_LATER="double-click subtitles/get-subtitles.command"
ZN_SCUMMVM_INSTALL_HINT="  brew install scummvm
  or download it from https://www.scummvm.org/downloads/"
ZN_INSTALL_HINT="  brew install scummvm
  Fallback: brew install --cask dosbox-staging"
ZN_DOSBOX_INSTALL_HINT="  brew install --cask dosbox-staging"

# On an error, keep the Finder window open so the message stays readable.
pause_on_error() {
  local code=$?
  if [ "$code" -ne 0 ] && [ -t 0 ]; then
    read -r -p "Error (code $code). Press Enter to close." _ || true
  fi
}
trap pause_on_error EXIT

# shellcheck source=bin/zn-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/zn-lib.sh"
zn_main "$@"
