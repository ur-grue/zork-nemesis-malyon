# Zork Nemesis: Malyon

Malyon is the spell from Infocom's *Sorcerer* and *Spellbreaker* that brings life to inanimate objects; this project does the same for a 1996 game.

Play your own copy of *Zork Nemesis: The Forbidden Lands* (GOG or Steam) full screen on a current Mac, Windows PC or Linux machine. The launchers start the game in [ScummVM](https://www.scummvm.org/) with sharp scaling, 44.1 kHz sound and subtitles. [DOSBox Staging](https://www.dosbox-staging.org/) is the fallback.

This is an unofficial fan project. It contains **no game files**. You need your own copy of the game. Read the [disclaimer](DISCLAIMER.md).

## What you need

- Your own copy of Zork Nemesis (English version), installed or unpacked into a normal folder (it contains `ZORKDOS.EXE`).
  - GOG sells a Windows installer. On macOS or Linux, unpack it in a terminal with [innoextract](https://constexpr.org/innoextract/) (`brew install innoextract`, `sudo apt install innoextract`): type `innoextract -d ~/zork-nemesis` and a space, drag the downloaded `setup_….exe` into the window and press Enter. The game is then in the new folder `zork-nemesis` in your home folder, and the launcher finds it there. If you have to pick the folder yourself, take the one that contains `ZORKDOS.EXE`: depending on the installer this is `zork-nemesis` itself or the folder `app` in it. If innoextract reports an unsupported installer or "Stream error", your innoextract (1.9 in most distributions) is too old for that installer; use the way without a terminal. Without a terminal: install the game on a Windows PC and copy the folder.
  - [Steam](https://store.steampowered.com/app/571060/) sells it for Windows only. For a Mac, install it on a Windows PC and copy the folder.
  - From the original CD: install it on Windows or in DOSBox first. The CD itself is not enough.
- ScummVM 2026.3.0 or newer. DOSBox Staging alone also works, but without subtitles and shader presets.
- This project as a ZIP file. No Git, no compiler, no admin rights beyond installing ScummVM. Download it only from the project page, [github.com/ur-grue/zork-nemesis-malyon](https://github.com/ur-grue/zork-nemesis-malyon). A copy from elsewhere may carry changed scripts, and the steps below tell you to lift the system's warnings for them.
- For the optional subtitle script on Linux: `curl`, `unzip` and `shasum` or `sha256sum` (on Debian and Ubuntu: `sudo apt install curl unzip`). macOS and Windows already have what it needs.

## Quickstart

### macOS

1. Install ScummVM: download it from <https://www.scummvm.org/downloads/>, open the disk image and drag ScummVM into *Applications*. With Homebrew: `brew install scummvm`.
2. On the [releases page](https://github.com/ur-grue/zork-nemesis-malyon/releases) click the newest **`zork-nemesis-malyon-v….zip`** to download it, then double-click the ZIP to unpack it.
3. Open the unpacked folder, then `bin`, and double-click **`start-macos.command`**. macOS will refuse the first time ("Apple could not verify ..."). Click **Done**, open *System Settings → Privacy & Security*, scroll down, click **Open Anyway** next to `start-macos.command` and confirm. Then double-click the file again. This is expected for files from a ZIP; [details and the safer Terminal route](#macos-says-the-file-cannot-be-opened).
4. On the first start the launcher looks for the game in the usual GOG and Steam folders. If it finds nothing, a window asks you to pick the game folder. It remembers your choice.
5. The launcher then asks once: "Download the subtitle patch now?" Press Enter for yes. If you said no and want subtitles later, double-click `subtitles/get-subtitles.command` (macOS refuses it the first time, as in step 3). It also asks once how the [picture](#choose-your-picture) should look; Enter takes the smooth one.

### Windows 10 / 11

1. Install ScummVM: run `winget install ScummVM.ScummVM` in a terminal, or use the installer from <https://www.scummvm.org/downloads/>.
2. On the [releases page](https://github.com/ur-grue/zork-nemesis-malyon/releases) click the newest **`zork-nemesis-malyon-v….zip`** to download it. Right-click the ZIP, choose **Extract All…** and finish the wizard. Do not run anything from inside the ZIP.
3. Open the extracted folder (twice, if Windows made a folder inside a folder), then `bin`, and double-click **`start-windows.bat`**. If a blue "Windows protected your PC" window appears, click **More info → Run anyway**. [Details](#windows-blocks-the-file).
4. On the first start the launcher looks for the game in the usual GOG and Steam folders. If it finds nothing, a window asks you to pick the game folder. It remembers your choice.
5. The launcher then asks once: "Download the subtitle patch now?" Press Enter for yes. If you said no and want subtitles later, double-click `subtitles\get-subtitles.bat` (the blue window may appear again, as in step 3). It also asks once how the [picture](#choose-your-picture) should look; Enter takes the smooth one.

### Linux

1. Install ScummVM: `flatpak install flathub org.scummvm.ScummVM`, or the package of your distribution (`sudo apt install scummvm`, `sudo dnf install scummvm`, `sudo pacman -S scummvm`). The version must be 2026.3.0 or newer, so take the Flatpak on Ubuntu: `apt` has only older versions there (2.8.0 in 24.04, 2026.1.0 in 26.04). If both are installed, the launcher uses the package of your distribution, even an older one. The Snap does not work with this launcher.
2. On the [releases page](https://github.com/ur-grue/zork-nemesis-malyon/releases) download the newest **`zork-nemesis-malyon-v….zip`** and unpack it.
3. Open a terminal in the unpacked folder and run `./bin/start-linux.sh`. If you get "Permission denied", run `chmod +x bin/*.sh dosbox/*.sh subtitles/*.sh` first.
4. On the first start the launcher looks for the game in the usual GOG and Steam folders. If it finds nothing, a dialog (zenity or kdialog) or a text prompt asks for the game folder. It remembers your choice.
5. The launcher then asks once: "Download the subtitle patch now?" Press Enter for yes. If you said no and want subtitles later, run `subtitles/get-subtitles.sh`. It also asks once how the [picture](#choose-your-picture) should look; Enter takes the smooth one.

## Switches

Without a switch the launcher uses ScummVM if it is installed, otherwise DOSBox Staging. If neither is installed, it prints the install command for your system and stops, before it looks for the game.

Add a switch after the launcher name. On Windows, use the PowerShell names and put them behind `start-windows.bat`, for example `.\start-windows.bat -Crt`.

Switches need a terminal. macOS: open *Terminal*, drag `start-macos.command` into the window, type a space and the switch (`--crt`), press Enter. Windows: open a terminal in the `bin` folder and type `.\start-windows.bat -Crt`.

To play in a window every time, set the environment variable `ZN_WINDOW=1`. Windows: run `setx ZN_WINDOW 1` once in a terminal. macOS: add the line `export ZN_WINDOW=1` to the file `.zprofile` in your home folder; the window that a double-click opens reads it. Linux: add the same line to the `.profile` in your home folder and log in again. `ZN_CRT=1` does the same for the CRT look, in ScummVM and in DOSBox.

| macOS / Linux | Windows | Effect |
|---|---|---|
| `--picture` | `-Picture` | Ask again how the picture should look, and remember the answer. Cannot be combined with `--crt`, `--no-shader` or `--shader`; DOSBox ignores it. |
| `--window` | `-Window` | Play in a window instead of full screen. Also on with the environment variable `ZN_WINDOW=1`. |
| `--crt` | `-Crt` | CRT look with scanlines (ScummVM: `shader/crt.glslp`, DOSBox: `crt-auto`). Also on with the environment variable `ZN_CRT=1`; then `--no-shader`, `--shader NAME` and `--picture` still win. |
| `--no-shader` | `-NoShader` | No shader in ScummVM for this start. Cannot be combined with `--crt`; DOSBox ignores it. |
| `--shader NAME` | `-Shader NAME` | Use the ScummVM preset `shader/NAME.glslp` for this start. A wrong name lists the available ones. Cannot be combined with `--crt` or `--no-shader`; DOSBox ignores it. |
| `--dosbox` | `-Dosbox` | Use DOSBox Staging instead of ScummVM. If it is missing, the launcher stops and does not switch to ScummVM. The subtitle patch works only in ScummVM. |
| `--dry-run` | `-DryRun` | Show what would start. Nothing is created, remembered or started. |
| `--help` | `-Help` | List the switches. |

### Choose your picture

The game was drawn at 512x320, and that cannot be raised: a bigger picture is always an enlarged one. How it is enlarged is your choice. On the first start in ScummVM the launcher asks once and remembers the answer:

| Choice | Look |
|---|---|
| 1 Smooth | Rounded edges, keeps detail (Catmull-Rom). The default. |
| 2 Soft | A little blurry, hides the pixels best. |
| 3 Pixels | Every original pixel crisp and square. |
| 4 CRT | Like an old monitor, with scanlines. |

To choose again, start with `--picture` (`-Picture` on Windows). Or delete the file `picture` (macOS: in `~/Library/Application Support/Zork Nemesis`, Windows: in `%APPDATA%\Zork Nemesis`, Linux: in `~/.config/zork-nemesis` or `$XDG_CONFIG_HOME/zork-nemesis`); the next start then asks.

### Shader presets

To try one preset for a single start, start with `--shader NAME` (`-Shader NAME` on Windows):

| Name | Look |
|---|---|
| `catmull-rom` | Bicubic Catmull-Rom: sharper than bilinear, keeps detail. The choice "Smooth". |
| `sharp-bilinear` | Sharp Bilinear: square pixels with softened edges. |
| `sharp-simple` | A simpler Sharp Bilinear. |
| `crt` | Scanlines and mask, the same as `--crt`. |

The licenses are in [`shader/LICENSE-shaders.md`](shader/LICENSE-shaders.md).

### Retina Macs: the picture looks soft

Check the display setting. If System Settings > Displays is on a scaled resolution ("Looks like 2880x1620" on a 5K panel), macOS renders a larger image and shrinks it, and every fullscreen picture gets blurry. The default size ("Looks like 2560x1440" on a 5K panel) gives a sharper picture: 512x320 times 9 is 2880 pixels high, exactly the height of the panel. Shaders cannot fix the scaling by macOS.

## Where the game folder comes from

The launcher takes the first of these that is set or found:

1. The environment variable `ZN_GAME_DIR`.
2. A file `game-path.txt` in the unpacked project folder with the path on one line. Copy `game-path.txt.example`, name the copy `game-path.txt` and edit it. Double quotes around the path and a leading `~/` are fine.
3. The folder you picked in the dialog on an earlier start, if it still holds `ZORKDOS.EXE`.
4. An automatic search in the usual GOG and Steam folders.
5. A folder dialog.

If the folder from 1 or 2 is wrong, the launcher stops with a message and does not try the others.

Your game folder is only read, never changed.

### Choose another game folder

Delete the file with the remembered folder, then start again. The launcher searches the usual folders once more and asks you if it finds nothing. If it finds a copy you do not want, name the right folder in `game-path.txt` (see above).

| System | File to delete |
|---|---|
| macOS | `~/Library/Application Support/Zork Nemesis/game-path.txt` |
| Windows | `%APPDATA%\Zork Nemesis\game-path.txt` |
| Linux | `~/.config/zork-nemesis/game-path.txt` (or `$XDG_CONFIG_HOME/zork-nemesis/game-path.txt`) |

If the remembered folder no longer holds the game and the search finds it elsewhere, the launcher remembers the new folder.

`ZN_GAME_DIR` and the `game-path.txt` in the project folder win over the remembered folder. If you have set one of them, change or remove it.

## Where your save games are

| System | Folder |
|---|---|
| macOS with iCloud Drive | `iCloud Drive/Zork Nemesis/Saves` (on disk: `~/Library/Mobile Documents/com~apple~CloudDocs/Zork Nemesis/Saves`) |
| macOS without iCloud Drive | `~/Library/Application Support/Zork Nemesis/Saves` |
| Windows | `%USERPROFILE%\Saved Games\Zork Nemesis` |
| Linux | `~/.local/share/zork-nemesis/saves` (or `$XDG_DATA_HOME/zork-nemesis/saves`) |

The launcher prints the exact folder with `--dry-run` / `-DryRun` (line "Save games"). Copy the folder to back up your saves.

On macOS the launcher checks at every start whether iCloud Drive is set up and picks the folder accordingly. If you turn iCloud Drive on after playing without it, your earlier saves stay in `~/Library/Application Support/Zork Nemesis/Saves` and the game starts with an empty iCloud folder. The launcher then prints a note that names the other folder. Copy the files from there into the folder of the line "Save games".

## In the game

The game runs full screen; the launcher's window stays open behind it. These are the default keys of ScummVM ([keyboard shortcuts](https://docs.scummvm.org/en/latest/use_scummvm/keyboard_shortcuts.html), [saving and loading](https://docs.scummvm.org/en/latest/use_scummvm/save_load_games.html)):

| What | Keys |
|---|---|
| Save or load a game | Ctrl+F5 (Mac: Ctrl+fn+F5) opens the ScummVM menu, then **Save** or **Load** |
| Leave or enter full screen | Alt+Enter (Mac: Option+Enter); `--window` starts in a window |
| Quit | macOS: Cmd+Q, Windows: Alt+F4, Linux: Ctrl+Q |

## Troubleshooting

### macOS says the file cannot be opened

Files from a downloaded ZIP carry a quarantine mark. macOS cannot check this project's files, so only lift the mark for files you have read. Pick one fix:

- Open *System Settings → Privacy & Security*, scroll down and click **Open Anyway** next to the message about `start-macos.command`, then confirm.
- Or read the two start files first (`bin/start-macos.command` and `bin/zn-lib.sh`, plain text), then in *Terminal*, inside the unpacked folder, run `xattr -d com.apple.quarantine bin/start-macos.command bin/zn-lib.sh`. Ignore a message like "No such xattr". Do not remove the mark from the whole folder. Then double-click the file again.
- If double-clicking opens a text editor or does nothing: `chmod +x bin/start-macos.command bin/zn-lib.sh`.

### Windows blocks the file

- "Windows protected your PC" (SmartScreen): click **More info → Run anyway**. To avoid it, right-click the downloaded ZIP, choose *Properties*, tick **Unblock**, click OK and extract afterwards.
- "Running scripts is disabled" (ExecutionPolicy): use `start-windows.bat`, which sets the policy for this one run only. Do not double-click the `.ps1` file. From a terminal: `powershell -ExecutionPolicy Bypass -File bin\start-windows.ps1`.
- The window closes at once: open a terminal in the `bin` folder and run `.\start-windows.bat` there to read the message.
- The launcher seems to wait and no folder window is visible: the window may be behind the launcher's window. Look for it with Alt+Tab.

### Linux: Permission denied

Run `chmod +x bin/*.sh dosbox/*.sh subtitles/*.sh`, then `./bin/start-linux.sh`. Some file managers open `.sh` files in an editor; start the launcher from a terminal.

### "Neither ScummVM nor DOSBox Staging found"

Install ScummVM (see the quickstart for your system) and start again. The message also names the install command. The launcher exits with code 4.

With `--dosbox` the message is "DOSBox Staging not found" and names only the DOSBox Staging command. On Linux it suggests the Flatpak: `flatpak install flathub io.github.dosbox-staging`. The launcher finds it by itself. A DOSBox Staging that runs as `dosbox-staging` or `dosbox` in a terminal (see [its Linux download page](https://www.dosbox-staging.org/download/linux/)) comes before the Flatpak. The classic DOSBox 0.74 cannot read this configuration; the launcher says "is not DOSBox Staging" and ignores it.

### "ScummVM ... found, 2026.3.0 or newer is needed"

Your ScummVM is too old for the settings of this project. The launcher still tries to start the game. The message names the command for the current version. On Linux, if the older ScummVM is a package of your distribution, remove it after installing the Flatpak, because the launcher takes the package first.

### "Game folder not found" or "Not a Zork Nemesis game folder"

The folder from `ZN_GAME_DIR`, `game-path.txt` or the dialog is wrong: it does not exist, or the game is not in it. Pick the folder that contains `ZORKDOS.EXE`, not its parent and not a subfolder. The dialog asks up to three times. If the message says "Fix or remove", correct or remove the setting it names.

"ScummVM could not confirm the game folder" means that `ZORKDOS.EXE` is there, but ScummVM did not recognise the game or did not answer within 20 seconds. Start ScummVM once on its own (macOS may ask whether to open it), quit it and try again.

### macOS: "some game files are only in iCloud"

macOS can move files in *Documents*, *Desktop* and iCloud Drive to iCloud and load them again when needed. That is too slow for the game: it stops at a video, or the launcher does not recognise the folder. In Finder, right-click the game folder, choose **Keep Downloaded** and wait until it is done. Or move the folder somewhere else, for example to `Games` in your home folder.

### The launcher does not find my Steam game

The launcher does not search Steam libraries on other drives. Choose the folder in the dialog once; the launcher remembers it.

### No subtitles

Fetch the subtitle patch (quickstart, step 5): double-click `subtitles/get-subtitles.command` on macOS or `subtitles\get-subtitles.bat` on Windows, run `subtitles/get-subtitles.sh` on Linux. After a "no" the launcher does not ask again; to be asked once more, delete the file `subtitles-declined` (macOS: in `~/Library/Application Support/Zork Nemesis`, Windows: in `%APPDATA%\Zork Nemesis`, Linux: in `~/.config/zork-nemesis` or `$XDG_CONFIG_HOME/zork-nemesis`). If a file of the patch is damaged or missing, run the script again: it checks every file and downloads the patch anew unless all are intact. The launcher itself only looks for `subpatch.zfs`. If the download fails three times, the script prints manual steps; see [`subtitles/README.md`](subtitles/README.md). The game starts without subtitles when the patch is missing, and always with DOSBox, which does not load the patch. With the patch installed, the launcher for ScummVM builds a folder of links to your game files plus the patch at every start (`--dry-run` shows it as "View folder") and never writes to your game folder.

On Windows the links to files are hard links, and hard links only work on one drive. If your game is on another drive than your user folder (for example a Steam library on `D:\`), the launcher says "could not link the subtitle patch" and starts without subtitles. To get subtitles, move the game folder to the drive of your user folder (usually `C:\`), then delete the remembered folder file (see [Choose another game folder](#choose-another-game-folder)) and start again. If the reason in the message is "Access denied" ("Access to the path ... is denied"), the game files are write-protected: clear *Read-only* in the *Properties* of the game folder, or move the game to another folder.

### The DOSBox fallback does not start the game (Linux)

DOSBox needs the file name `ZORKDOS.EXE` in capitals. Rename the file if your copy has lowercase letters. When DOSBox is the runtime, the launcher checks this name before it starts and says so.

### The mouse stutters

It was seen once, on the first start on a 5K iMac, and did not come back on the next start. Likely causes: first start (folder dialog, shader compilation, macOS fullscreen switch) or other load at that time. If it happens again, start with `--no-shader` (`-NoShader` on Windows), or press Alt+Enter (Mac: Option+Enter) to leave fullscreen. If that helps, please report it. To try one setting at a time, `ZN_INI_SET` overrides keys in the runtime copy only, for example `ZN_INI_SET="scummvm.vsync=false znemesis.widescreen=false" bin/start-macos.command` (`section.key=value`, separated by spaces).

### My ScummVM settings are gone after a restart

The launcher writes a fresh ScummVM configuration at every start, so changes you make in the ScummVM menu last only until you quit. Your save games stay. To change a setting for a start, use the switches or `ZN_INI_SET` (see [The mouse stutters](#the-mouse-stutters)).

### Something else

Run the launcher with `--dry-run` (`-DryRun` on Windows) and [open an issue](https://github.com/ur-grue/zork-nemesis-malyon/issues) with the output. The output contains your user name in the folder paths; replace it if you do not want to publish it.

If the launcher stops by itself, its exit code names the cause. On macOS the window shows it as "Error (code 3)".

| Code | Cause |
|---|---|
| 2 | Unknown or conflicting switch, or a wrong preset name. |
| 3 | No usable game folder. |
| 4 | No ScummVM or DOSBox Staging found. |
| 5 | A configuration file of this project is missing. Unpack the ZIP again. |

## Known limits

- Only the English version is supported. The ScummVM entry is fixed to English (`language=en` in `scummvm/scummvm.ini`); a German or French copy may not be recognised or may run with the wrong language.

## Known ScummVM bugs

These are bugs in ScummVM's *Zork Nemesis* engine, not in this project.

- [#16912](https://bugs.scummvm.org/ticket/16912): at a few places (for example the temple entrance) the view pans up and down instead of left and right. The original game in DOSBox does not do this. Use `--dosbox` if it bothers you.
- [#6808](https://bugs.scummvm.org/ticket/6808): the music in the end credits has a slight, periodic distortion.

## What is in the box

| Folder | Content |
|---|---|
| `bin/` | The launchers for macOS, Windows and Linux. |
| `scummvm/` | ScummVM configuration template. The launcher copies it at every start; the original stays unchanged and your own ScummVM settings are never touched. |
| `dosbox/` | DOSBox Staging configuration for the fallback. |
| `shader/` | Shader presets for ScummVM, see the [preset notes](shader/README.md) and the [licenses](shader/LICENSE-shaders.md). |
| `subtitles/` | Scripts that fetch the subtitle patch, with double-click starters for macOS and Windows. |
| `tests/` | Automated checks for the scripts. You do not need them to play. |

What is new in each version is in the [changelog](CHANGELOG.md).

## Credits

- [ScummVM](https://www.scummvm.org/) and its ZVision engine team, who made the game run on modern systems.
- [DOSBox Staging](https://www.dosbox-staging.org/) for the fallback.
- Shaders from [libretro/glsl-shaders](https://github.com/libretro/glsl-shaders): *Sharp Bilinear* by Themaister and rsn8887 and the CRT shader by Timothy Lottes (public domain), *Catmull-Rom* by Hyllian (MIT). Details in [`shader/LICENSE-shaders.md`](shader/LICENSE-shaders.md).
- [The Zork Library](https://www.thezorklibrary.com/) for the subtitle patch. The original is <https://www.thezorklibrary.com/installguides/znpatch.zip>. The script downloads it from the [Internet Archive copy](https://web.archive.org/web/20260212100732id_/https://www.thezorklibrary.com/installguides/znpatch.zip) and checks it against a fixed checksum. The patch is not stored in this repository.

## License

The files written for this project are under the [MIT License](LICENSE). The game, the subtitle patch and the shaders keep their own terms. *Zork* and related names belong to their owners. See the [disclaimer](DISCLAIMER.md).
