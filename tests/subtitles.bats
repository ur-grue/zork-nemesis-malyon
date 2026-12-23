#!/usr/bin/env bats
# subtitles/get-subtitles.sh without network: the script is sourced (its main part only runs when it
# is started directly) and its steps are tested one by one with fake tools.

load helpers

setup() {
  setup_environment
  SCRIPT="$REPO/subtitles/get-subtitles.sh"
  TOOLS="$TMP/tools"
  mkdir -p "$TOOLS"
}

# Puts a fake tool into $TOOLS that prints <text>. Usage: fake_tool <name> <text>
fake_tool() {
  printf '#!/bin/sh\nprintf "%%s\\n" "%s"\n' "$2" > "$TOOLS/$1"
  chmod +x "$TOOLS/$1"
}

@test "get-subtitles.sh names the missing tools (unzip, shasum or sha256sum)" {
  fake_tool curl ""
  run bash -c 'source "$1"; PATH="$2"; check_tools' _ "$SCRIPT" "$TOOLS"
  [ "$status" -eq 1 ]
  [[ "$output" == *"unzip"* ]]
  [[ "$output" == *"shasum or sha256sum"* ]]
}

@test "get-subtitles.sh accepts sha256sum when shasum is missing" {
  fake_tool curl ""
  fake_tool unzip ""
  fake_tool sha256sum "abc123  file"
  ln -s "$(command -v cut)" "$TOOLS/cut"
  run bash -c 'source "$1"; PATH="$2"; check_tools && sha256_of /some/file' _ "$SCRIPT" "$TOOLS"
  [ "$status" -eq 0 ]
  [ "$output" = abc123 ]
}

@test "get-subtitles.sh allows curl only https, also for redirects" {
  printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "%s"\nwhile [ "$#" -gt 0 ]; do [ "$1" = -o ] && : > "$2"; shift; done\n' \
    "$TMP/curl.args" > "$TOOLS/curl"
  chmod +x "$TOOLS/curl"
  PATH="$TOOLS:$PATH" run bash "$SCRIPT" "$TMP/extras"
  [ "$status" -eq 1 ]
  [[ "$output" == *"ZIP checksum does not match"* ]]
  grep -Fx -- "--proto" "$TMP/curl.args"
  grep -Fx -- "--proto-redir" "$TMP/curl.args"
  [ "$(grep -c -Fx -- "=https" "$TMP/curl.args")" -eq 2 ]
  [ ! -e "$TMP/extras" ]
}

@test "every patch file has its own checksum in the script" {
  run bash -c 'source "$1"; for entry in "${ADDON_SHA256[@]}"; do echo "$entry"; done' _ "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 9 ]
  [[ "$output" == *"subpatch.zfs 6bac79f91f86e61002eb4170e43731b07d9957b690ca77fa431df8d740af8e54"* ]]
  [[ "$output" == *"TL1EQ2TC.RAW 3cc70fe8a0340613a06e2923862ddd1a4dd663e83f4928a7b3d8e27f37f602ad"* ]]
}

@test "the extracted files are checked one by one: a wrong checksum, a missing or an unknown file stops the copy" {
  addon="$TMP/addon"
  mkdir -p "$addon"
  printf 'one' > "$addon/a.raw"
  printf 'two' > "$addon/b.raw"
  check='source "$1"; ADDON_SHA256=("a.raw $2" "b.raw $3"); verify_addon "$4"'
  hash_a="$(shasum -a 256 "$addon/a.raw" | cut -d' ' -f1)"
  hash_b="$(shasum -a 256 "$addon/b.raw" | cut -d' ' -f1)"
  run bash -c "$check" _ "$SCRIPT" "$hash_a" "$hash_b" "$addon"
  [ "$status" -eq 0 ]
  run bash -c "$check" _ "$SCRIPT" "$hash_a" "$hash_a" "$addon"
  [ "$status" -ne 0 ]
  [[ "$output" == *"b.raw: checksum does not match"* ]]
  : > "$addon/extra.exe"
  run bash -c "$check" _ "$SCRIPT" "$hash_a" "$hash_b" "$addon"
  [ "$status" -ne 0 ]
  [[ "$output" == *"extra.exe: not part of the patch"* ]]
  rm "$addon/extra.exe" "$addon/b.raw"
  run bash -c "$check" _ "$SCRIPT" "$hash_a" "$hash_b" "$addon"
  [ "$status" -ne 0 ]
  [[ "$output" == *"b.raw: missing"* ]]
}

# Fakes a download that delivers the nine patch files with the right checksums. Like the real archive,
# TL1EQ2TC.RAW comes out read-only.
fake_download() {
  bash -c 'source "$1"; printf "%s\n" "znpatch.zip $ZIP_SHA256" "${ADDON_SHA256[@]}"' _ "$SCRIPT" > "$TMP/checksums"
  cat > "$TOOLS/curl" <<'FAKE'
#!/bin/bash
echo called >> "$TMP/curl.log"
while [ "$#" -gt 0 ]; do [ "$1" = -o ] && : > "$2"; shift; done
exit 0
FAKE
  cat > "$TOOLS/unzip" <<'FAKE'
#!/bin/bash
addon="${*: -1}/znpatch/Addon"
mkdir -p "$addon"
while read -r name _; do
  [ "$name" = znpatch.zip ] || : > "$addon/$name"
done < "$TMP/checksums"
chmod 0400 "$addon/TL1EQ2TC.RAW"
FAKE
  cat > "$TOOLS/shasum" <<'FAKE'
#!/bin/bash
file="${*: -1}"
if [ "$(cat "$file" 2> /dev/null)" = damaged ]; then
  echo "0000  $file"
  exit 0
fi
while read -r name sum; do
  [ "$name" = "${file##*/}" ] && echo "$sum  $file"
done < "$TMP/checksums"
exit 0
FAKE
  chmod +x "$TOOLS/curl" "$TOOLS/unzip" "$TOOLS/shasum"
  export TMP
}

@test "get-subtitles.sh installs the patch, also over the read-only file of an earlier, incomplete install" {
  fake_download
  PATH="$TOOLS:$PATH" run bash "$SCRIPT" "$TMP/extras"
  [ "$status" -eq 0 ]
  [ "$(find "$TMP/extras" -type f | wc -l)" -eq 9 ]
  rm "$TMP/extras/subpatch.zfs"
  PATH="$TOOLS:$PATH" run bash "$SCRIPT" "$TMP/extras"
  [ "$status" -eq 0 ]
  [ -f "$TMP/extras/subpatch.zfs" ]
}

@test "get-subtitles.sh --help and -h show the usage, download nothing and create nothing" {
  fake_download
  cd "$TMP"
  for option in --help -h; do
    PATH="$TOOLS:$PATH" run bash "$SCRIPT" "$option"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Usage: get-subtitles.sh [extras-folder]"* ]]
  done
  [ ! -e "$TMP/curl.log" ]
  [ ! -e "$TMP/--help" ]
}

@test "get-subtitles.sh refuses an unknown option instead of taking it for a folder" {
  fake_download
  PATH="$TOOLS:$PATH" run bash "$SCRIPT" --nonsense
  [ "$status" -eq 2 ]
  [[ "$output" == *"Usage: get-subtitles.sh"* ]]
  [ ! -e "$TMP/curl.log" ]
}

@test "get-subtitles.sh names the reason of a failed download, waits between attempts and suggests a check" {
  printf '#!/bin/sh\necho "curl: (6) Could not resolve host" >&2\nexit 6\n' > "$TOOLS/curl"
  printf '#!/bin/sh\necho "$1" >> "%s"\n' "$TMP/sleep.log" > "$TOOLS/sleep"
  chmod +x "$TOOLS/curl" "$TOOLS/sleep"
  PATH="$TOOLS:$PATH" run bash "$SCRIPT" "$TMP/extras"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Could not resolve host"*"Download attempt 1 of 3 failed."* ]]
  [[ "$output" == *"Download attempt 3 of 3 failed."* ]]
  [[ "$output" == *"Check your internet connection"* ]]
  [ "$(cat "$TMP/sleep.log")" = "2"$'\n'"2" ]
  [ ! -e "$TMP/extras" ]
}

@test "get-subtitles.sh stops before the download when a tool is missing" {
  fake_tool curl ""
  printf '#!/bin/sh\necho called >> "%s"\n' "$TMP/curl.log" > "$TOOLS/curl"
  chmod +x "$TOOLS/curl"
  for tool in bash mktemp rm cut uname cat; do
    ln -s "$(command -v "$tool")" "$TOOLS/$tool"
  done
  run env PATH="$TOOLS" bash "$SCRIPT" "$TMP/extras"
  [ "$status" -eq 1 ]
  [[ "$output" == *"unzip"* ]]
  [ ! -e "$TMP/curl.log" ]
  [ ! -e "$TMP/extras" ]
}

@test "\"already in\" needs every patch file intact, not only subpatch.zfs" {
  fake_download
  PATH="$TOOLS:$PATH" run bash "$SCRIPT" "$TMP/extras"
  [ "$status" -eq 0 ]
  : > "$TMP/extras/own-file.txt"
  rm "$TMP/curl.log"
  PATH="$TOOLS:$PATH" run bash "$SCRIPT" "$TMP/extras"
  [[ "$output" == *"Subtitle patch is already in"* ]]
  [ ! -e "$TMP/curl.log" ]
  rm "$TMP/extras/tj4eh3sc.raw"
  PATH="$TOOLS:$PATH" run bash "$SCRIPT" "$TMP/extras"
  [ "$status" -eq 0 ]
  [ -e "$TMP/curl.log" ]
  [ -f "$TMP/extras/tj4eh3sc.raw" ]
  rm "$TMP/curl.log"
  echo damaged > "$TMP/extras/tj4eh5sc.raw"
  PATH="$TOOLS:$PATH" run bash "$SCRIPT" "$TMP/extras"
  [ "$status" -eq 0 ]
  [ -e "$TMP/curl.log" ]
  [ ! -s "$TMP/extras/tj4eh5sc.raw" ]
}
