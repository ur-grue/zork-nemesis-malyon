#!/usr/bin/env bash
# Double-click starter for macOS: runs get-subtitles.sh and keeps the window open for its message.
set -uo pipefail

code=0
bash "$(dirname "${BASH_SOURCE[0]}")/get-subtitles.sh" "$@" || code=$?
if [ -t 0 ]; then
  read -r -p "Press Enter to close." _ || true
fi
exit "$code"
