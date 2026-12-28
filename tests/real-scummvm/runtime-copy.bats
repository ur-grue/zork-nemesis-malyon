#!/usr/bin/env bats
# Real ScummVM, but no game start: the runtime copy built by the launcher must survive
# `--list-targets` without "Config file buggy" and list znemesis.
# Runs only when tests/dod.sh finds a ScummVM (see there).

load ../helpers

setup() {
  REAL="$(command -v scummvm)"
  TIMEOUT="$(command -v timeout)"
  [ -n "$REAL" ]
  [ -n "$TIMEOUT" ]
  setup_environment
  # Wrapper: same --config= copy, but --list-targets instead of starting the game. The empty test game
  # cannot pass the real --detect, so the wrapper confirms it.
  cat > "$FAKES/scummvm" <<WRAPPER
#!/bin/bash
case "\$1" in
  --detect) echo "zvision:znemesis  Zork Nemesis"; exit 0 ;;
  --version) exec "$REAL" --version ;;
esac
for a in "\$@"; do
  case "\$a" in --config=*) cfg="\$a" ;; esac
done
exec "$TIMEOUT" 20 "$REAL" "\$cfg" --list-targets
WRAPPER
  chmod +x "$FAKES/scummvm"
}

@test "runtime copy from the real template: --list-targets without 'buggy', with znemesis" {
  start_linux
  [ "$status" -eq 0 ]
  [[ "$output" != *"buggy"* ]]
  [[ "$output" == *"znemesis"* ]]
}
