# Starts Zork Nemesis on Windows: ScummVM, falling back to DOSBox Staging.
# Usage: start-windows.ps1 [-Picture] [-Window] [-Crt] [-NoShader] [-Shader NAME] [-Dosbox] [-DryRun] [-Help]   (or double-click start-windows.bat)
#   -Picture  choose the picture again: smooth, soft, pixels or crt (remembered)
#   -Window   play in a window instead of full screen
#   -Crt      CRT shader (ScummVM: shader/crt.glslp, DOSBox: crt-auto)
#   -NoShader no shader for ScummVM
#   -Shader NAME  ScummVM shader preset shader/NAME.glslp (names are listed on a wrong NAME)
#   -Dosbox   force the DOSBox Staging fallback
#   -DryRun   show what would start; create, remember and start nothing
#   -Help     this help
#
# Game folder, first match wins: environment variable ZN_GAME_DIR, file game-path.txt in the
# repo, the folder remembered from an earlier start, automatic search (GOG and Steam), folder dialog.
#
# ZN_CRT=1 in the environment acts like -Crt; -NoShader, -Shader and -Picture win over it.
# ZN_WINDOW=1 acts like -Window.
# Experiments: ZN_INI_SET="scummvm.vsync=false znemesis.widescreen=false" overrides
# keys in the runtime copy only (section.key=value, space separated).
[CmdletBinding(PositionalBinding = $false)]
param(
    [switch]$Picture,
    [switch]$Window,
    [switch]$Crt,
    [switch]$NoShader,
    [switch]$Dosbox,
    [switch]$DryRun,
    [switch]$Help,
    # -Shader is not declared: it arrives here with its name, so that a missing name is ours to report.
    # Anything else (an unknown switch or a stray word) ends with the usage and code 2, as in bash.
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$Unknown = @()
)

$ErrorActionPreference = 'Stop'

$ExitUsage = 2
$ExitGameDir = 3
$ExitNoRuntime = 4
$ExitTemplate = 5
$GameExe = 'ZORKDOS.EXE'
$GameId = 'znemesis'
$GamePathFile = 'game-path.txt'
$SubtitlesDeclinedFile = 'subtitles-declined'
$PictureFile = 'picture'
$DefaultPicture = 'smooth'
$DetectTimeoutMilliseconds = 20000
$VersionTimeoutMilliseconds = 5000
$MinScummvm = '2026.3.0'
$ChoiceAttempts = 3
# The shader line of dosbox/zork-nemesis.conf; -Crt replaces it.
$DosboxShader = 'sharp'
$DosboxCrtShader = 'crt-auto'
$Repo = Split-Path -Parent $PSScriptRoot
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Exit-WithError {
    param([int]$Code, [string[]]$Lines)
    foreach ($line in $Lines) { [Console]::Error.WriteLine($line) }
    exit $Code
}

# A typed or pasted path without surrounding double quotes ("Copy as path" adds them) and with a
# leading ~/ or ~\ replaced by the home folder.
function Get-CleanPath {
    param([string]$Path)
    $text = $Path.Trim()
    if ($text.Length -ge 2 -and $text.StartsWith('"') -and $text.EndsWith('"')) { $text = $text.Substring(1, $text.Length - 2) }
    if ($text -match '^~[\\/]') { $text = Join-Path $userHome $text.Substring(2) }
    return $text
}

function Get-FirstValue {
    param([string]$File)
    if (-not (Test-Path -LiteralPath $File -PathType Leaf)) { return '' }
    foreach ($line in [System.IO.File]::ReadAllLines($File)) {
        $text = $line.Trim()
        if ($text -ne '' -and -not $text.StartsWith('#')) { return Get-CleanPath $text }
    }
    return ''
}

function Get-ProgramCandidate {
    param([string]$Name, [string[]]$Subfolders)
    $list = @($Name)
    $roots = @()
    foreach ($variable in 'ProgramFiles', 'ProgramFiles(x86)') {
        $value = [Environment]::GetEnvironmentVariable($variable)
        if ($value) { $roots += $value }
    }
    if ($env:LOCALAPPDATA) { $roots += (Join-Path $env:LOCALAPPDATA 'Programs') }
    foreach ($root in $roots) {
        foreach ($sub in $Subfolders) { $list += (Join-Path (Join-Path $root $sub) "$Name.exe") }
    }
    return $list
}

function Find-Program {
    param([string[]]$Candidates)
    foreach ($candidate in $Candidates) {
        if ([System.IO.Path]::IsPathRooted($candidate)) {
            if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
        } else {
            $command = Get-Command $candidate -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($command) { return $command.Source }
        }
    }
    return $null
}

function Get-SearchRoot {
    $roots = @()
    $drive = if ($env:SystemDrive) { $env:SystemDrive } else { 'C:' }
    $roots += (Join-Path $drive 'GOG Games')
    foreach ($variable in 'ProgramFiles', 'ProgramFiles(x86)') {
        $value = [Environment]::GetEnvironmentVariable($variable)
        if ($value) {
            $roots += (Join-Path (Join-Path $value 'GOG Galaxy') 'Games')
            $roots += (Join-Path (Join-Path (Join-Path $value 'Steam') 'steamapps') 'common')
        }
    }
    return $roots
}

# Standard output of a program, or '' if it does not end within the time limit.
function Get-ProgramOutput {
    param([string]$Program, [string]$Arguments, [int]$TimeoutMilliseconds = $DetectTimeoutMilliseconds)
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = $Program
    $info.Arguments = $Arguments
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.UseShellExecute = $false
    $process = [System.Diagnostics.Process]::Start($info)
    $outputTask = $process.StandardOutput.ReadToEndAsync()
    if (-not $process.WaitForExit($TimeoutMilliseconds)) { $process.Kill(); return '' }
    return $outputTask.Result
}

# Names an outdated ScummVM. Only a note: the game may still run, and an unreadable version says nothing.
function Write-VersionHint {
    param([string]$ScummvmExe)
    $output = Get-ProgramOutput -Program $ScummvmExe -Arguments '--version' -TimeoutMilliseconds $VersionTimeoutMilliseconds
    if ($output -notmatch '(?m)^ScummVM (\d+\.\d+\.\d+)') { return }
    $version = $Matches[1]
    if ([version]$version -lt [version]$MinScummvm) {
        [Console]::Error.WriteLine("ScummVM $version found, $MinScummvm or newer is needed. Install it with:")
        [Console]::Error.WriteLine('  winget install ScummVM.ScummVM')
    }
}

# ZORKDOS.EXE has to be there (what DOSBox runs); when ScummVM will start the game, its --detect has to
# agree. The cheap test comes first because --detect scans a wrong folder for a long time.
function Test-GameDir {
    param([string]$Dir, [string]$ScummvmExe)
    if (-not (Test-Path -LiteralPath $Dir -PathType Container)) { return $false }
    $match = Get-ChildItem -LiteralPath $Dir -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -ieq $GameExe } | Select-Object -First 1
    if (-not $match) { return $false }
    if (-not $ScummvmExe) { return $true }
    [Console]::Error.WriteLine('Checking the folder, this can take a few seconds ...')
    # Backslashes before the closing quote are doubled, or 'C:\Zork\' would escape the quote.
    $quoted = $Dir -replace '(\\+)$', '$1$1'
    return (Get-ProgramOutput $ScummvmExe "--detect `"--path=$quoted`"").Contains("zvision:$GameId")
}

# First DOSBox candidate whose --version names Staging; the classic DOSBox (0.74) rejects this
# configuration. Returns $null if there is none.
function Find-DosboxStaging {
    param([string[]]$Candidates)
    foreach ($candidate in $Candidates) {
        $program = Find-Program @($candidate)
        if (-not $program) { continue }
        if ((Get-ProgramOutput $program '--version') -match 'staging') { return $program }
        [Console]::Error.WriteLine("Note: $program is not DOSBox Staging (classic DOSBox cannot read this configuration), skipped.")
    }
    return $null
}

# True if a path holds a control character or a double quote: it would break out of its line in the
# DOSBox mounts conf or the ScummVM ini.
function Test-UnsafePath {
    param([string]$Path)
    return $Path -match '[\x00-\x1f\x7f"]'
}

function Assert-SafePath {
    param([string]$Path)
    if (Test-UnsafePath $Path) {
        $shown = [regex]::Replace($Path, '[\x00-\x1f\x7f]', { param($m) '\x{0:x2}' -f [int][char]$m.Value })
        Exit-WithError $ExitGameDir @('A path with a control character or a double quote is not supported:', $shown, 'Rename the folder and start again.')
    }
}

function Search-GameDir {
    param([string]$ScummvmExe)
    foreach ($root in Get-SearchRoot) {
        if (-not (Test-Path -LiteralPath $root -PathType Container)) { continue }
        $dirs = Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -like '*zork*nemesis*' -and -not (Test-UnsafePath $_.FullName) }
        foreach ($dir in $dirs) {
            if (Test-GameDir $dir.FullName $ScummvmExe) { return $dir.FullName }
        }
    }
    return ''
}

function Read-FolderChoice {
    $prompt = 'Select your Zork Nemesis game folder'
    if ($IsWindows -or $PSVersionTable.PSEdition -eq 'Desktop') {
        Add-Type -AssemblyName System.Windows.Forms
        $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
        $dialog.Description = $prompt
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { return $dialog.SelectedPath }
        return ''
    }
    [Console]::Error.Write("$prompt (full path): ")
    $answer = [Console]::In.ReadLine()
    if ($null -eq $answer) { return '' }
    return Get-CleanPath $answer
}

# Says why a folder was refused and which one to choose. If ScummVM will run and the executable is there,
# the folder is fine and ScummVM is the cause (blocked on its first run, too slow, another edition).
function Write-WrongFolder {
    param([string]$Dir, [string]$ScummvmExe)
    if ($ScummvmExe -and (Test-Path -LiteralPath (Join-Path $Dir $GameExe) -PathType Leaf)) {
        [Console]::Error.WriteLine("ScummVM could not confirm the game folder: $Dir")
        [Console]::Error.WriteLine('It did not recognise the game or did not answer in time. Start ScummVM once on its own, then try again.')
        return
    }
    [Console]::Error.WriteLine("Not a Zork Nemesis game folder: $Dir")
    [Console]::Error.WriteLine("Choose the folder that contains $GameExe (not its parent, not a subfolder).")
}

# Asks for the game folder, again after a wrong choice; a cancelled dialog ends the launcher.
function Select-GameDir {
    param([string]$ScummvmExe)
    for ($attempt = 1; $attempt -le $ChoiceAttempts; $attempt++) {
        $chosen = Read-FolderChoice
        if (-not $chosen) { Exit-WithError $ExitGameDir @('No game folder selected.') }
        Assert-SafePath $chosen
        if (Test-GameDir $chosen $ScummvmExe) { return Get-AbsoluteDir $chosen }
        Write-WrongFolder $chosen $ScummvmExe
    }
    exit $ExitGameDir
}

# Explicit override as @(folder, source), or @('', ''). Order: ZN_GAME_DIR, game-path.txt in the repo;
# the former names ZN_SPIELPFAD and spielpfad.txt are still read after them. ZN_PATH_FILE_DIR (tests
# only) replaces the repo folder that holds the files.
function Get-GameOverride {
    $folder = if ($env:ZN_PATH_FILE_DIR) { $env:ZN_PATH_FILE_DIR } else { $Repo }
    if ($env:ZN_GAME_DIR) { return @((Get-CleanPath $env:ZN_GAME_DIR), 'ZN_GAME_DIR') }
    if ($env:ZN_SPIELPFAD) { return @((Get-CleanPath $env:ZN_SPIELPFAD), 'ZN_SPIELPFAD') }
    $value = Get-FirstValue (Join-Path $folder $GamePathFile)
    if ($value) { return @($value, "$GamePathFile in the repo") }
    $value = Get-FirstValue (Join-Path $folder 'spielpfad.txt')
    if ($value) { return @($value, 'spielpfad.txt in the repo') }
    return @('', '')
}

# Absolute form of an existing folder: a typed relative path would break the view links.
function Get-AbsoluteDir {
    param([string]$Dir)
    return (Get-Item -LiteralPath $Dir -Force).FullName
}

function Get-GameDir {
    param([string]$ConfigDir, [string]$ScummvmExe)
    $game, $source = Get-GameOverride
    if ($game) {
        $hint = "Fix or remove $source."
        if (-not (Test-Path -LiteralPath $game -PathType Container)) {
            Exit-WithError $ExitGameDir @("Game folder not found: $game", $hint)
        }
        Assert-SafePath $game
        # Absolute before the check: ScummVM inherits the process folder, not the PowerShell location.
        $game = Get-AbsoluteDir $game
        if (-not (Test-GameDir $game $ScummvmExe)) {
            Write-WrongFolder $game $ScummvmExe
            Exit-WithError $ExitGameDir @($hint)
        }
        return @($game, $source)
    }
    $remembered = Get-FirstValue (Join-Path $ConfigDir $GamePathFile)
    # Without a ScummVM path, Test-GameDir only looks for the executable (no --detect at every start).
    if ($remembered -and (Test-GameDir $remembered '')) { return @((Get-AbsoluteDir $remembered), 'remembered') }
    if ($remembered) {
        [Console]::Error.WriteLine('The remembered folder is not used.')
        Write-WrongFolder $remembered ''
    }
    $found = Search-GameDir $ScummvmExe
    if ($found) {
        # Saved by the caller, after the write-target check.
        $script:RememberedIsStale = [bool]$remembered
        return @($found, 'found automatically')
    }
    if ($DryRun) { return @('', 'not found, a folder dialog would open') }
    $chosen = Select-GameDir $ScummvmExe
    Save-GameDir $ConfigDir $chosen
    return @($chosen, 'selected')
}

function Save-GameDir {
    param([string]$ConfigDir, [string]$Game)
    New-Item -ItemType Directory -Force -Path $ConfigDir | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $ConfigDir $GamePathFile), "$Game`n", $Utf8NoBom)
    [Console]::Error.WriteLine("Remembered the game folder in $(Join-Path $ConfigDir $GamePathFile)")
}

# Absolute path with every junction or symbolic link in it resolved; the part that does not exist
# yet stays as typed. The write-target check compares these, not the typed text.
function Resolve-PhysicalPath {
    param([string]$Path)
    $current = [System.IO.Path]::GetFullPath($Path)
    for ($round = 0; $round -lt 40; $round++) {
        $root = [System.IO.Path]::GetPathRoot($current)
        $parts = @($current.Substring($root.Length) -split '[\\/]' | Where-Object { $_ })
        $built = $root
        $redirected = $false
        for ($index = 0; $index -lt $parts.Count; $index++) {
            $next = Join-Path $built $parts[$index]
            $item = Get-Item -LiteralPath $next -Force -ErrorAction SilentlyContinue
            $target = if ($item -and (Test-LinkItem $item) -and $item.PSIsContainer) { @($item.Target)[0] } else { $null }
            if ($target) {
                $resolved = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($built, $target))
                $tail = @($parts | Select-Object -Skip ($index + 1))
                $current = (@($resolved) + $tail) -join [System.IO.Path]::DirectorySeparatorChar
                $redirected = $true
                break
            }
            $built = $next
        }
        if (-not $redirected) { return $current }
    }
    return $current
}

# True if the physical path <Inner> is <Outer> or lies below it (letter case ignored).
function Test-PathInside {
    param([string]$Inner, [string]$Outer)
    $innerPath = (Resolve-PhysicalPath $Inner).TrimEnd('\', '/')
    $outerPath = (Resolve-PhysicalPath $Outer).TrimEnd('\', '/')
    return $innerPath.Equals($outerPath, [System.StringComparison]::OrdinalIgnoreCase) -or
        $innerPath.StartsWith("$outerPath\", [System.StringComparison]::OrdinalIgnoreCase) -or
        $innerPath.StartsWith("$outerPath/", [System.StringComparison]::OrdinalIgnoreCase)
}

# Refuses a start that could write to the game folder: a write target inside the game folder, or the
# game folder inside a folder the launcher deletes or rewrites (<Containers>: view, runtime copy, extras).
function Test-WriteTarget {
    param([string]$Game, [string[]]$Targets, [string[]]$Containers = @())
    if (-not $Game) { return }
    foreach ($target in $Targets) {
        if (Test-PathInside $target $Game) {
            Exit-WithError $ExitGameDir @("A write target lies inside the game folder, which is never written to: $target")
        }
    }
    foreach ($container in $Containers) {
        if (Test-PathInside $Game $container) {
            Exit-WithError $ExitGameDir @("The game folder lies inside $container, which the launcher deletes or rewrites.",
                'Move the game folder somewhere else.')
        }
    }
}

function Expand-Placeholder {
    param([string]$Line, [hashtable]$Paths)
    if ($Line.StartsWith('#')) { return $Line }
    foreach ($mark in $Paths.Keys) { $Line = $Line.Replace($mark, $Paths[$mark]) }
    return $Line
}

# Settings of the runtime copy that follow from the picture and from -Window; ZN_INI_SET wins over them.
function Get-LauncherSetting {
    $settings = @()
    if (Test-FilteringNeeded) { $settings += 'filtering=true' }
    if ($script:WindowOn) { $settings += 'fullscreen=false' }
    return @($settings | Where-Object { " $env:ZN_INI_SET" -notmatch "\sscummvm\.$($_.Split('=')[0])=" })
}

function Get-IniOverride {
    param([string]$Section)
    $result = @()
    if ($Section -eq 'scummvm') { $result += Get-LauncherSetting }
    foreach ($item in ($env:ZN_INI_SET -split '\s+')) {
        if ($item.StartsWith("$Section.") -and $item.Contains('=')) { $result += $item.Substring($Section.Length + 1) }
    }
    return $result
}

function Write-ScummvmIni {
    param([string]$Target, [hashtable]$Paths)
    $template = Join-Path (Join-Path $Repo 'scummvm') 'scummvm.ini'
    if (-not (Test-Path -LiteralPath $template)) { Exit-WithError $ExitTemplate @("Template missing: $template") }
    $section = ''
    $overridden = @()
    $lines = foreach ($line in [System.IO.File]::ReadAllLines($template)) {
        if ($line -match '^\[(.+)\]$') {
            $section = $Matches[1]
            $overrides = @(Get-IniOverride $section)
            $overridden = @($overrides | ForEach-Object { $_.Split('=')[0] })
            Expand-Placeholder $line $Paths
            $overrides
        } elseif ($line -match '^([A-Za-z][^=]*)=' -and $overridden -contains $Matches[1]) {
            continue
        } else {
            Expand-Placeholder $line $Paths
        }
    }
    [System.IO.File]::WriteAllText($Target, (($lines -join "`n") + "`n"), $Utf8NoBom)
}

function Write-DosboxConf {
    param([string]$Dir, [string]$Game, [string]$Saves, [bool]$WithCrt)
    $template = Join-Path (Join-Path $Repo 'dosbox') 'zork-nemesis.conf'
    if (-not (Test-Path -LiteralPath $template)) { Exit-WithError $ExitTemplate @("Template missing: $template") }
    if (-not (Test-GameExe $Game)) { Exit-WithError $ExitGameDir @("$GameExe is missing in: $Game") }
    $lines = foreach ($line in [System.IO.File]::ReadAllLines($template)) {
        if ($WithCrt -and $line -eq "shader = $DosboxShader") { "shader = $DosboxCrtShader" }
        elseif ($script:WindowOn -and $line -eq 'fullscreen = on') { 'fullscreen = off' } else { $line }
    }
    $conf = Join-Path $Dir 'zork-nemesis.conf'
    [System.IO.File]::WriteAllText($conf, (($lines -join "`n") + "`n"), $Utf8NoBom)
    $mounts = Join-Path $Dir 'mounts.conf'
    $text = "[autoexec]`nmount c `"$Game`" -ro`nmount c `"$Saves`" -t overlay`n"
    [System.IO.File]::WriteAllText($mounts, $text, $Utf8NoBom)
    return @($mounts, $conf)
}

function Test-GameExe {
    param([string]$Game)
    return [bool](Test-Path -LiteralPath (Join-Path $Game $GameExe))
}

# Preset file for ScummVM from the switches, else from the picture; empty = none.
function Get-ShaderPreset {
    if ($ShaderName) { return "$ShaderName.glslp" }
    if ($script:CrtOn -or $script:PictureName -eq 'crt') { return 'crt.glslp' }
    if ($script:PictureName -eq 'smooth') { return 'catmull-rom.glslp' }
    return ''
}

# True if ScummVM has to filter the game picture. ScummVM ignores filter_linear0 of a preset and takes
# its own setting for the first pass; without it Catmull-Rom shows blocks. "Soft" is that filter alone.
function Test-FilteringNeeded {
    if ($script:PictureName -eq 'soft') { return $true }
    $preset = Get-ShaderPreset
    if (-not $preset) { return $false }
    $text = [System.IO.File]::ReadAllText((Join-Path (Join-Path $Repo 'shader') $preset))
    return $text -match '(?m)^filter_linear0 *= *"?true'
}

# Sets PictureName: empty if a switch or ZN_CRT decides, else the remembered picture, else the default.
function Read-Picture {
    param([string]$ConfigDir)
    $script:PictureName = ''
    $script:PictureIsChosen = $true
    if ($ShaderName -or $script:CrtOn -or $NoShader) { return }
    $value = Get-FirstValue (Join-Path $ConfigDir $PictureFile)
    if (@('smooth', 'soft', 'pixels', 'crt') -ccontains $value) { $script:PictureName = $value; return }
    $script:PictureName = $DefaultPicture
    $script:PictureIsChosen = $false
}

# Asks which picture to use and remembers the answer. Asks only on a terminal, once or on -Picture.
function Invoke-PictureOffer {
    param([string]$ConfigDir)
    if (-not $script:PictureName -or ($script:PictureIsChosen -and -not $Picture)) { return }
    if ([Console]::IsInputRedirected -or [Console]::IsErrorRedirected) {
        if ($Picture) { [Console]::Error.WriteLine("Note: -Picture can only ask in a terminal. Picture: $($script:PictureName)") }
        return
    }
    while ([Console]::KeyAvailable) { [Console]::ReadKey($true) | Out-Null }
    foreach ($line in 'The game was drawn at 512x320. How should it look on your screen?',
        '  1  Smooth: rounded edges, keeps detail (recommended)',
        '  2  Soft: a little blurry, hides the pixels best',
        '  3  Pixels: every original pixel crisp and square',
        '  4  CRT: like an old monitor, with scanlines') { [Console]::Error.WriteLine($line) }
    [Console]::Error.Write('Your choice [1-4, Enter = 1] ')
    $answer = [Console]::In.ReadLine()
    if ($null -eq $answer) { return }
    $choice = switch -Regex ($answer.Trim()) {
        '^(1|smooth)?$' { 'smooth' }
        '^(2|soft)$' { 'soft' }
        '^(3|pixels)$' { 'pixels' }
        '^(4|crt)$' { 'crt' }
    }
    if (-not $choice) {
        [Console]::Error.WriteLine("That was not 1, 2, 3 or 4. This start uses: $($script:PictureName)")
        return
    }
    $script:PictureName = $choice
    New-Item -ItemType Directory -Force -Path $ConfigDir | Out-Null
    $file = Join-Path $ConfigDir $PictureFile
    [System.IO.File]::WriteAllText($file, "$choice`n", $Utf8NoBom)
    [Console]::Error.WriteLine("Remembered. To choose again, start with -Picture or delete $file")
}

function Get-ShaderList {
    $names = Get-ChildItem -LiteralPath (Join-Path $Repo 'shader') -Filter '*.glslp' | Sort-Object Name | ForEach-Object { $_.BaseName }
    return "Available shader presets: $($names -join ' ')"
}

# Links one entry into the view folder. Windows: junction for folders, hardlink for files (no
# symlink rights needed; hardlinks need the same drive). Elsewhere (tests on macOS/Linux): symlink.
function Invoke-ViewLink {
    param([string]$Path, [string]$Target)
    $onWindows = $IsWindows -or $PSVersionTable.PSEdition -eq 'Desktop'
    $isFolder = Test-Path -LiteralPath $Target -PathType Container
    $type = if (-not $onWindows) { 'SymbolicLink' } elseif ($isFolder) { 'Junction' } else { 'HardLink' }
    New-Item -ItemType $type -Path $Path -Value $Target -ErrorAction Stop | Out-Null
}

function Add-ViewEntry {
    param([string]$Source, [string]$Folder, [switch]$SkipAddon)
    foreach ($entry in Get-ChildItem -LiteralPath $Source -Force) {
        if ($SkipAddon -and $entry.Name -ieq 'addon') { continue }
        Invoke-ViewLink (Join-Path $Folder $entry.Name) $entry.FullName
    }
}

# Deletes the view folder without ever following a link: Remove-Item -Recurse in Windows PowerShell 5.1
# can reach through a junction into the game folder, so links are removed one by one (.NET deletes
# the link itself, not its target).
function Test-LinkItem {
    param($Item)
    return [bool]($Item.Attributes -band [System.IO.FileAttributes]::ReparsePoint)
}

# Removes one link (junction, symbolic link or hard link) without touching what it points to.
function Invoke-LinkRemoval {
    param($Item)
    if ($Item.PSIsContainer) { [System.IO.Directory]::Delete($Item.FullName, $false) } else { [System.IO.File]::Delete($Item.FullName) }
}

function Invoke-ViewCleanup {
    param([string]$Folder)
    $root = Get-Item -LiteralPath $Folder -Force -ErrorAction SilentlyContinue
    if (-not $root) { return }
    # The folder itself may be a link (to the game folder): remove only the link, never its content.
    if (Test-LinkItem $root) { Invoke-LinkRemoval $root; return }
    foreach ($item in Get-ChildItem -LiteralPath $Folder -Force) {
        if ($item.PSIsContainer -and -not (Test-LinkItem $item)) {
            Invoke-ViewCleanup $item.FullName
        } else {
            Invoke-LinkRemoval $item
        }
    }
    [System.IO.Directory]::Delete($Folder, $false)
}

# Builds the view folder afresh: links to each entry of the game folder plus addon\ with the game's own
# addon entries and the extras files. ScummVM reads *.zfs only from the game folder and addon\ (ZVision
# registers them before it adds extrapath). Only the view folder is written, never the game folder.
function Invoke-ViewBuild {
    param([string]$Folder, [string]$Game, [string]$ExtrasDir)
    if ((Split-Path -Leaf $Folder) -ne 'view') { throw 'Unexpected view folder name.' }
    Invoke-ViewCleanup $Folder
    $addon = Join-Path $Folder 'addon'
    New-Item -ItemType Directory -Force -Path $addon | Out-Null
    Add-ViewEntry $Game $Folder -SkipAddon
    $gameAddon = Get-ChildItem -LiteralPath $Game -Directory -Force | Where-Object { $_.Name -ieq 'addon' } | Select-Object -First 1
    if ($gameAddon) { Add-ViewEntry $gameAddon.FullName $addon }
    foreach ($file in Get-ChildItem -LiteralPath $ExtrasDir -File) {
        $link = Join-Path $addon $file.Name
        $existing = Get-Item -LiteralPath $link -Force -ErrorAction SilentlyContinue
        if ($existing) { Invoke-LinkRemoval $existing }
        Invoke-ViewLink $link $file.FullName
    }
}

# Offers to download the subtitle patch. Asks only on a terminal, and never again after a no (kept in the
# config folder). A failed download does not stop the game; the next start asks again.
function Invoke-SubtitleOffer {
    param([string]$ExtrasDir, [string]$ConfigDir)
    $declined = Join-Path $ConfigDir $SubtitlesDeclinedFile
    if ((Test-Path -LiteralPath (Join-Path $ExtrasDir 'subpatch.zfs')) -or (Test-Path -LiteralPath $declined)) { return }
    if ([Console]::IsInputRedirected -or [Console]::IsErrorRedirected) { return }
    # Drop keys pressed before the question, such as an impatient Enter during the folder check.
    while ([Console]::KeyAvailable) { [Console]::ReadKey($true) | Out-Null }
    [Console]::Error.WriteLine('The game has no subtitles without a small patch from The Zork Library.')
    [Console]::Error.Write('Download the subtitle patch now? [Y/n] ')
    $answer = [Console]::In.ReadLine()
    if ($null -eq $answer) { return }
    if ($answer.Trim() -match '^(y|yes)?$') {
        $fetch = Join-Path (Join-Path $Repo 'subtitles') 'get-subtitles.ps1'
        try { & $fetch -ExtrasDir $ExtrasDir } catch { [Console]::Error.WriteLine("The download failed: $($_.Exception.Message)") }
    } elseif ($answer.Trim() -match '^(n|no)$') {
        New-Item -ItemType Directory -Force -Path $ConfigDir | Out-Null
        [System.IO.File]::WriteAllText($declined, "# The launcher does not offer the subtitle patch while this file exists.`n", $Utf8NoBom)
        [Console]::Error.WriteLine('All right, you will not be asked again. For subtitles later, double-click subtitles\get-subtitles.bat.')
    }
}

function Invoke-Runtime {
    param([string]$Program, [string[]]$Arguments)
    & $Program @Arguments
    exit $LASTEXITCODE
}

# The comment block at the top of this file, without the first line and the comment marks.
function Get-HelpText {
    $lines = @()
    foreach ($line in [System.IO.File]::ReadAllLines($PSCommandPath)) {
        if (-not $line.StartsWith('#')) { break }
        $lines += ($line -replace '^# ?', '')
    }
    return @($lines | Select-Object -Skip 1)
}

if ($Help) {
    Get-HelpText | ForEach-Object { Write-Output $_ }
    exit 0
}

# -Shader, shortened or with a colon, takes the word after it as the preset name. powershell -File
# passes -Shader:NAME as two words and drops -Shader: without a name, which only the command line shows.
$shaderSwitch = '^-s(h(a(d(e(r)?)?)?)?)?:?'
$Shader = $false
$ShaderName = ''
$rest = @()
for ($index = 0; $index -lt $Unknown.Count; $index++) {
    if (-not $Shader -and $Unknown[$index] -match "$shaderSwitch$") {
        $Shader = $true
        # A literal "" (quoting inside PowerShell) is an empty name too.
        if ($index + 1 -lt $Unknown.Count) { $index++; $ShaderName = $Unknown[$index].Trim('"') }
    } else {
        $rest += $Unknown[$index]
    }
}
$Unknown = $rest
if (-not $Shader) { $Shader = [bool](@([Environment]::GetCommandLineArgs()) -match "$shaderSwitch(?<=:)(`"`")?$") }
if ($Unknown.Count -gt 0) { Exit-WithError $ExitUsage (@(Get-HelpText) + "Unknown option: $($Unknown[0])") }
if ($Crt -and $NoShader) { Exit-WithError $ExitUsage @('-Crt and -NoShader exclude each other.') }
if ($Shader) {
    if (-not $ShaderName) { Exit-WithError $ExitUsage @('-Shader needs a preset name.', (Get-ShaderList)) }
    if ($Crt -or $NoShader) { Exit-WithError $ExitUsage @('-Shader cannot be combined with -Crt or -NoShader.') }
    if ($ShaderName -notmatch '^[A-Za-z0-9_-][A-Za-z0-9._-]*$' -or -not (Test-Path -LiteralPath (Join-Path (Join-Path $Repo 'shader') "$ShaderName.glslp") -PathType Leaf)) {
        Exit-WithError $ExitUsage @("Unknown shader preset: $ShaderName", (Get-ShaderList))
    }
}
if ($Picture -and ($Crt -or $NoShader -or $Shader)) {
    Exit-WithError $ExitUsage @('-Picture cannot be combined with -Crt, -NoShader or -Shader.')
}
$script:WindowOn = $Window -or $env:ZN_WINDOW -eq '1'
# ZN_CRT=1 from the environment acts like -Crt, but a typed -NoShader, -Shader or -Picture wins.
$script:CrtOn = $Crt -or ($env:ZN_CRT -eq '1' -and -not $Picture -and -not $NoShader -and -not $Shader)

$userHome = if ($env:USERPROFILE) { $env:USERPROFILE } else { $HOME }
$local = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { Join-Path $userHome 'AppData/Local' }
$roaming = if ($env:APPDATA) { $env:APPDATA } else { Join-Path $userHome 'AppData/Roaming' }
$appData = Join-Path $local 'Zork Nemesis'
$configDir = Join-Path $roaming 'Zork Nemesis'
$saves = Join-Path (Join-Path $userHome 'Saved Games') 'Zork Nemesis'
$extras = Join-Path $appData 'extras'
$runtimeDir = Join-Path $appData 'runtime'
$viewDir = Join-Path $appData 'view'

$scummvm = $null
if (-not $Dosbox) { $scummvm = Find-Program (Get-ProgramCandidate 'scummvm' @('ScummVM')) }
# Before the folder: without a runtime nobody has to pick one first.
$dosboxExe = $null
if (-not $scummvm) { $dosboxExe = Find-DosboxStaging (Get-ProgramCandidate 'dosbox' @('DOSBox Staging', 'DOSBox-Staging', 'dosbox-staging')) }
if ($Dosbox -and -not $dosboxExe) {
    Exit-WithError $ExitNoRuntime @('DOSBox Staging not found (-Dosbox). Install it:', '  winget install DOSBoxStaging.DOSBoxStaging')
}
if (-not $scummvm -and -not $dosboxExe) {
    Exit-WithError $ExitNoRuntime @(
        'Neither ScummVM nor DOSBox Staging found. Install one of them:',
        '  winget install ScummVM.ScummVM',
        '  Fallback: winget install DOSBoxStaging.DOSBoxStaging')
}
Read-Picture $configDir
$script:RememberedIsStale = $false
$game, $source = Get-GameDir $configDir $scummvm
foreach ($path in @($game, $saves, $viewDir, $runtimeDir)) { Assert-SafePath $path }
Test-WriteTarget -Game $game -Targets @($saves, $extras, $runtimeDir, $configDir, $viewDir) -Containers @($viewDir, $runtimeDir, $extras)
if ($scummvm) { Write-VersionHint $scummvm }

if ($DryRun) {
    Write-Output "Game folder: $(if ($game) { "$game " })($source)"
    Write-Output "Runtime: $(if ($scummvm) { 'scummvm' } else { 'dosbox' })"
    Write-Output "Save games: $saves"
    Write-Output "Extras: $extras"
    $viewPlan = if ($scummvm -and (Test-Path -LiteralPath (Join-Path $extras 'subpatch.zfs'))) { $viewDir } else { 'not used' }
    Write-Output "View folder: $viewPlan"
    Write-Output "Runtime copy: $runtimeDir"
    Write-Output "CRT: $([int][bool]$script:CrtOn)"
    $planShader = if ($scummvm) { Get-ShaderPreset } elseif ($script:CrtOn) { $DosboxCrtShader } else { $DosboxShader }
    Write-Output "Shader: $planShader"
    if ($scummvm -and $script:PictureName) { Write-Output "Picture: $($script:PictureName)" }
    Write-Output "Window: $([int][bool]$script:WindowOn)"
    exit 0
}

if ($script:RememberedIsStale) { Save-GameDir $configDir $game }
foreach ($dir in @($saves, $extras, $runtimeDir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }

if ($scummvm) {
    Invoke-SubtitleOffer -ExtrasDir $extras -ConfigDir $configDir
    Invoke-PictureOffer $configDir
    $ini = Join-Path $runtimeDir 'scummvm.ini'
    $scummvmPath = $game
    if (Test-Path -LiteralPath (Join-Path $extras 'subpatch.zfs')) {
        try {
            Invoke-ViewBuild -Folder $viewDir -Game $game -ExtrasDir $extras
            $scummvmPath = $viewDir
        } catch {
            $reason = $_.Exception.Message
            try { Invoke-ViewCleanup $viewDir } catch { $reason = "$reason (cleanup failed: $($_.Exception.Message))" }
            [Console]::Error.WriteLine("Note: could not link the subtitle patch into $viewDir, the game starts without subtitles.")
            [Console]::Error.WriteLine("Reason: $reason")
        }
    }
    Write-ScummvmIni $ini @{ '@GAME_PATH@' = $scummvmPath; '@SAVE_PATH@' = $saves }
    if (-not (Test-Path -LiteralPath (Join-Path $extras 'subpatch.zfs'))) {
        [Console]::Error.WriteLine('Note: subpatch.zfs is missing, the game starts without the subtitle patch.')
        # The .bat, not the .ps1: the default ExecutionPolicy of Windows blocks the script itself.
        [Console]::Error.WriteLine("Fetch it with: `"$(Join-Path (Join-Path $Repo 'subtitles') 'get-subtitles.bat')`"")
    }
    $arguments = @("--config=$ini")
    $preset = Get-ShaderPreset
    if ($preset) { $arguments += "--shader=$(Join-Path (Join-Path $Repo 'shader') $preset)" }
    $arguments += $GameId
    Invoke-Runtime $scummvm $arguments
}

$confs = Write-DosboxConf -Dir $runtimeDir -Game $game -Saves $saves -WithCrt ([bool]$script:CrtOn)
Invoke-Runtime $dosboxExe @('--conf', $confs[0], '--conf', $confs[1], '--noprimaryconf', '--nolocalconf')
