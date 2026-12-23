# Subtitle patch

`get-subtitles.sh` (macOS, Linux) and `get-subtitles.ps1` (Windows)
download the subtitle patch (`znpatch.zip` from the Zork Library, archive copy
of 2026-02-12) and put `subpatch.zfs` and its companion files into an extras
folder. Neither the repository nor the game folder receives the file.

| Platform | Default extras folder |
|---|---|
| macOS | `~/Library/Application Support/Zork Nemesis/extras` |
| Linux | `$XDG_DATA_HOME/zork-nemesis/extras` (otherwise `~/.local/share/...`) |
| Windows | `%LOCALAPPDATA%\Zork Nemesis\extras` |

Without a terminal:

- The launcher offers the download when it starts ScummVM without the patch. A
  "no" is kept as the file `subtitles-declined`; delete it to be asked again.
  It is in `~/Library/Application Support/Zork Nemesis` (macOS),
  `%APPDATA%\Zork Nemesis` (Windows) or `~/.config/zork-nemesis` (Linux,
  or `$XDG_CONFIG_HOME/zork-nemesis`).
- macOS: double-click `get-subtitles.command`.
- Windows: double-click `get-subtitles.bat`.

In a terminal:

- macOS, Linux: `subtitles/get-subtitles.sh [extras-folder]`
- Windows: `powershell -ExecutionPolicy Bypass -File subtitles\get-subtitles.ps1 [-ExtrasDir <folder>]`

The launchers read only the default folder. Name another folder only if you
want to copy the files yourself.

Checksums (SHA-256, hard-coded in both scripts):
- `znpatch.zip`: `98a5fdd765ab1306900bbb967fdeae695b00e61d79f57bcee497d893c3b6937d`
- `subpatch.zfs`: `6bac79f91f86e61002eb4170e43731b07d9957b690ca77fa431df8d740af8e54`
- `tj4eh1sc.raw` to `tj4eh7sc.raw` (seven identical files): `5f1dfe981326553e33b3854dad08d337a02918b6268d8d02eb30544ad3ecf594`
- `TL1EQ2TC.RAW`: `3cc70fe8a0340613a06e2923862ddd1a4dd663e83f4928a7b3d8e27f37f602ad`

The scripts download from an https address, extract only the files in
`znpatch/Addon/` and check each of them against its checksum before anything
is copied. A missing, changed or extra file stops the copy. Both scripts refuse
a redirect to plain http.
`get-subtitles.sh` needs `curl`, `unzip` and `shasum` or `sha256sum` and says
so before it downloads anything.

If the download fails three times or the ZIP checksum does not match, the
script prints the manual steps and exits with code 1. Missing tools and a wrong
file in the ZIP also end with code 1. Without the patch the game still starts,
just without subtitles.

The scripts do nothing if every file of the patch is already in the extras
folder with its checksum. Run one again to replace a damaged or missing file.

## Manual steps (if the download fails)

1. Download the ZIP: <https://web.archive.org/web/20260212100732id_/https://www.thezorklibrary.com/installguides/znpatch.zip>
2. Compare its SHA-256 with the value above.
3. Copy all files from `znpatch/Addon/` into the extras folder.

## Loading in ScummVM

The launchers do this for you; `extrapath` does not work for this patch.
ScummVM calls ZVision's `initializePath` before it adds `extrapath` to the
search list, and ZVision registers `*.zfs` archives only from the game folder
and its `addon` subfolder. So the patch has to appear in one of those two.

To keep the game folder untouched, the launcher builds a **view folder** at
every start of ScummVM and gives ScummVM that folder as `path`:

| Platform | View folder |
|---|---|
| macOS | `~/Library/Application Support/Zork Nemesis/view` |
| Linux | `$XDG_DATA_HOME/zork-nemesis/view` (otherwise `~/.local/share/...`) |
| Windows | `%LOCALAPPDATA%\Zork Nemesis\view` |

The view folder holds a link to every entry of your game folder, plus an
`addon` folder with links to the game's own `addon` entries and to the files
in the extras folder (`subpatch.zfs` and its companions). It is deleted and
rebuilt on every start; deleting it by hand is harmless. Only links are
removed, never the files they point to. The game folder is never written to,
and the remembered game folder stays the real one.

It is built only when `subpatch.zfs` is in the extras folder. Without it,
ScummVM uses the game folder directly. `--dry-run` (`-DryRun` on Windows) shows
the view folder. DOSBox does not load the patch.

On macOS and Linux the links are symbolic links. On Windows they are folder
junctions and, for files, hard links (no administrator rights needed; hard
links need the game folder and the view folder on the same drive). If linking
fails, the launcher says so and starts the game without subtitles.
