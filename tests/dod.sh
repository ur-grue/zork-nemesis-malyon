#!/bin/sh
# Definition of Done: linters and tests in sequence, exit code != 0 on any failure.
# Run from anywhere: sh tests/dod.sh (needs shellcheck, bats, pwsh with Pester and PSScriptAnalyzer).
set -eu

cd "$(dirname "$0")/.."

# Pester -CI writes this report into the working folder.
trap 'rm -f testResults.xml' EXIT

step() {
  echo "== $1"
}

step "shellcheck"
shellcheck bin/*.sh bin/*.command subtitles/*.sh subtitles/*.command dosbox/*.sh tests/*.bash tests/dod.sh

step "PSScriptAnalyzer"
pwsh -NoProfile -Command "Invoke-ScriptAnalyzer -Path bin -Recurse -EnableExit"

step "bats"
bats tests/

step "bats (real ScummVM, target listing only)"
if command -v scummvm > /dev/null 2>&1; then
  bats tests/real-scummvm/
else
  echo "scummvm not found, step skipped"
fi

step "Pester"
pwsh -NoProfile -Command "Invoke-Pester tests -CI"

echo "== all green"
