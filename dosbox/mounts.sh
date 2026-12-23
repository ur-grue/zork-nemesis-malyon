#!/usr/bin/env bash
# Writes a DOSBox Staging conf that mounts the game folder read-only as C:
# and redirects writes (save games, INI) to the save folder through an
# overlay. The game folder is never written to.
# Usage: mounts.sh <game-path> <save-path> <output-conf>
set -euo pipefail

if [ "$#" -ne 3 ]; then
  echo "Usage: $0 <game-path> <save-path> <output-conf>" >&2
  exit 2
fi

game_dir="$1"
save_dir="$2"
output="$3"

if [ ! -f "$game_dir/ZORKDOS.EXE" ]; then
  echo "ZORKDOS.EXE not found in: $game_dir" >&2
  exit 1
fi

# Either would break out of its line in the conf (a line break could add a mount command).
case "$game_dir$save_dir" in
  *[[:cntrl:]]* | *'"'*)
    echo "A path with a control character or a double quote is not allowed." >&2
    exit 2
    ;;
esac

mkdir -p "$save_dir"
printf '[autoexec]\nmount c "%s" -ro\nmount c "%s" -t overlay\n' \
  "$game_dir" "$save_dir" > "$output"
