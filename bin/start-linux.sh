#!/usr/bin/env bash
# Starts Zork Nemesis on Linux: ScummVM, falling back to DOSBox Staging (see --help).
set -euo pipefail

data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
app_data="$data_home/zork-nemesis"

ZN_PLATFORM=linux
ZN_SAVE_DIR="$app_data/saves"
ZN_EXTRAS_DIR="$app_data/extras"
ZN_RUNTIME_DIR="$app_data/runtime"
ZN_VIEW_DIR="$app_data/view"
ZN_CONFIG_DIR="$config_home/zork-nemesis"
ZN_SEARCH_ROOTS=(
  "$HOME/GOG Games"
  "$HOME/Games"
  "$data_home/Steam/steamapps/common"
  "$HOME/.steam/steam/steamapps/common"
  "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/common"
  "$HOME/.wine/drive_c/GOG Games"
  "$HOME"
)
ZN_SCUMMVM_CANDIDATES=(scummvm)
ZN_DOSBOX_CANDIDATES=(dosbox-staging dosbox)
ZN_USE_FLATPAK=1
ZN_SUBTITLES_LATER="run subtitles/get-subtitles.sh"
ZN_SCUMMVM_INSTALL_HINT="  flatpak install flathub org.scummvm.ScummVM
  Then remove the older package, the launcher takes it first."
ZN_INSTALL_HINT="  flatpak install flathub org.scummvm.ScummVM
  or, check the version (2026.3.0 or newer is needed):
      sudo apt install scummvm   (Debian, Ubuntu)
      sudo dnf install scummvm   (Fedora)
      sudo pacman -S scummvm     (Arch)
  Fallback: flatpak install flathub io.github.dosbox-staging"
ZN_DOSBOX_INSTALL_HINT="  flatpak install flathub io.github.dosbox-staging"

# shellcheck source=bin/zn-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/zn-lib.sh"
zn_main "$@"
