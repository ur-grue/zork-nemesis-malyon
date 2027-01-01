# Changelog

## 1.0.1 (2026-12-30)

- **You choose the picture.** On the first start the launcher asks once: smooth, soft, crisp pixels or an old CRT monitor. `--picture` (`-Picture` on Windows) asks again.
- **The smooth picture is really smooth now.** ScummVM did not filter the game picture before the shader, so the default looked blocky.
- **Play in a window** with `--window` (`-Window`), or always with the environment variable `ZN_WINDOW=1`.
- **On a Mac the launcher says so when game files are only in iCloud** and how to download them.
- **The launcher finds the folder that innoextract makes.** On macOS and Linux it now also looks in your home folder, and in the subfolder `app`.
- **Unknown game versions are refused right away.** ScummVM names the game even for a version it cannot start. The launcher used to accept that folder, and ScummVM then failed.
- **A Snap of ScummVM is skipped** with a note, because it cannot read the launcher's files.
- **Clearer Linux instructions.** Ubuntu's own ScummVM package is too old, so the README points to the Flatpak, and says what to do if innoextract is too old for the installer.
- Tests no longer depend on the programs installed on the machine.

## 1.0.0 (2026-12-22)

First release of *Zork Nemesis: Malyon*. Play your own copy of *Zork Nemesis: The Forbidden Lands* full screen on a current Mac, Windows PC or Linux machine.

### What you get

- **One launcher per system.** Double-click it on macOS or Windows, or run it in a terminal on Linux. It starts the game in ScummVM, or in DOSBox Staging if ScummVM is not installed.
- **Your game is found for you.** The launcher searches the usual GOG and Steam folders. If it finds nothing, it asks for the folder and remembers your choice.
- **Your game stays as it is.** The launcher never writes to the game folder and never touches your own ScummVM settings.
- **Subtitles.** The launcher offers to download the subtitle patch from The Zork Library, checks it and loads it in ScummVM.
- **A sharper picture.** The Catmull-Rom shader is the default. Switches select a CRT look, two other presets or no shader.
- **Clean sound.** ScummVM plays at 44.1 kHz, exactly twice the rate of the game's audio, which avoids scratchy music.
- **Safe save games.** Saves have their own folder. On a Mac with iCloud Drive they go there.
- **Linux without hassle.** The launcher also finds the Flatpak builds of ScummVM and DOSBox Staging, and passes folder names with `:` or `\` safely to them.
- **Help when something is missing.** The launcher names the install command if ScummVM is missing or too old, and says why it refuses a folder. If a remembered game folder no longer holds the game, the launcher says so and remembers the new one it finds. `--dry-run` (`-DryRun` on Windows) shows what would start.

### Good to know

- You need your own copy of the game, in English, and ScummVM 2026.3.0 or newer (or DOSBox Staging).
- Subtitles work only in ScummVM, not in DOSBox Staging.
- On Windows, subtitles need the game on the same drive as your user folder.
- The launcher writes a fresh ScummVM configuration at every start, so changes in the ScummVM menu do not last.
- ScummVM has two known bugs in this game; see the [README](README.md#known-scummvm-bugs).

To begin, follow the [quickstart](README.md#quickstart).
