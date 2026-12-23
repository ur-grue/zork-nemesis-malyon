#!/usr/bin/env bats
# What a reader of the README on GitHub depends on: no invisible placeholders, no dead links into the
# page, and every file the quickstart tells people to double-click exists.

load helpers

setup() {
  README="$REPO/README.md"
}

# Prints the anchors GitHub gives the headings of the README.
heading_anchors() {
  grep -E '^#+ ' "$README" | sed -E 's/^#+ //' | tr '[:upper:]' '[:lower:]' |
    sed -E 's/[^a-z0-9 _-]//g; s/ /-/g'
}

@test "README: no placeholder in angle brackets (GitHub would hide it)" {
  none grep -nE '<[A-Z][A-Z_-]+>' "$README"
}

@test "README: the project page and the releases page are linked" {
  grep -qF '](https://github.com/ur-grue/zork-nemesis-malyon)' "$README"
  [ "$(grep -cF '](https://github.com/ur-grue/zork-nemesis-malyon/releases)' "$README")" -eq 3 ]
}

@test "README: every link to a section of the page has its heading" {
  anchors="$(heading_anchors)"
  links="$(grep -oE '\]\(#[^)]+\)' "$README" | sed -E 's/^\]\(#(.*)\)$/\1/' | sort -u)"
  [ -n "$links" ]
  while IFS= read -r link; do
    grep -Fxq -- "$link" <<< "$anchors" || { echo "no heading for #$link"; return 1; }
  done <<< "$links"
}

@test "README: the files to double-click exist" {
  for file in bin/start-macos.command bin/start-windows.bat subtitles/get-subtitles.command subtitles/get-subtitles.bat; do
    grep -qF "${file##*/}" "$README"
    [ -f "$REPO/$file" ]
  done
}

@test "README: each quickstart has at most five steps" {
  steps="$(awk '/^## /{on = ($0 == "## Quickstart")} on && /^[0-9]+\. /{print $1}' "$README" | sort -n | tail -1)"
  [ "$steps" = "5." ]
}
