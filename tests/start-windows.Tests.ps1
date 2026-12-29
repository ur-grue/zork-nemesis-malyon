# Pester tests for bin/start-windows.ps1. Runtimes are fakes (shell scripts on the PATH),
# so the tests run with pwsh on macOS and Linux. The Windows folder dialog
# (FolderBrowserDialog) needs a real Windows desktop and is not covered here.

BeforeAll {
    $script:Repo = Split-Path -Parent $PSScriptRoot
    $script:Script = Join-Path (Join-Path $script:Repo 'bin') 'start-windows.ps1'
    $script:Pwsh = (Get-Process -Id $PID).Path
    $script:PathBefore = $env:PATH
    $script:Saved = @{}
    $names = 'ZN_GAME_DIR', 'ZN_SPIELPFAD', 'ZN_PATH_FILE_DIR', 'ZN_CRT', 'ZN_INI_SET', 'USERPROFILE', 'LOCALAPPDATA', 'APPDATA', 'SystemDrive',
        'ProgramFiles', 'ProgramFiles(x86)'
    foreach ($name in $names) { $script:Saved[$name] = [Environment]::GetEnvironmentVariable($name) }

    function New-Fake {
        param([string]$Name, [int]$Code = 0)
        $file = Join-Path $script:Fakes $Name
        $content = @"
#!/bin/bash
if [ "`$1" = --version ]; then
  printf '%s\n' "`${FAKE_VERSION:-dosbox-staging, version 0.83.1}"
  exit 0
fi
for a in "`$@"; do
  case "`$a" in
    --detect) detect=1 ;;
    --path=*) dir="`${a#--path=}" ;;
  esac
done
if [ "`$detect" = 1 ]; then
  echo "`$dir" >> "$script:Tmp/detect.log"
  [ -e "`$dir/ZORKDOS.EXE" ] && echo "zvision:znemesis  Zork Nemesis"
  exit 0
fi
{
  printf '$Name'
  for a in "`$@"; do printf ' [%s]' "`$a"; done
  printf '\n'
} >> "$script:Log"
for a in "`$@"; do
  case "`$a" in
    --config=*) cp "`${a#--config=}" "$script:Tmp/seen-$Name.ini" ;;
  esac
done
prev=""
n=0
for a in "`$@"; do
  if [ "`$prev" = "--conf" ]; then
    n=`$((n + 1))
    cp "`$a" "$script:Tmp/seen-$Name-`$n.conf"
  fi
  prev="`$a"
done
exit $Code
"@
        [System.IO.File]::WriteAllText($file, $content.Replace("`r`n", "`n"))
        chmod +x $file
    }

    # The launcher is one script that runs on load, so its view helpers are lifted out of the syntax
    # tree and defined here to be tested on their own (no spawn, no game start).
    $tree = [System.Management.Automation.Language.Parser]::ParseFile($script:Script, [ref]$null, [ref]$null)
    $helperNames = 'Test-LinkItem', 'Invoke-LinkRemoval', 'Invoke-ViewCleanup', 'Invoke-ViewLink', 'Add-ViewEntry',
        'Invoke-ViewBuild', 'Resolve-PhysicalPath'
    $definitions = $tree.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $helperNames -contains $node.Name }, $true)
    foreach ($definition in $definitions) { . ([scriptblock]::Create($definition.Extent.Text)) }

    function New-Game {
        param([string]$Dir)
        New-Item -ItemType Directory -Force -Path $Dir | Out-Null
        New-Item -ItemType File -Force -Path (Join-Path $Dir 'ZORKDOS.EXE') | Out-Null
    }

    function Invoke-Start {
        param([string[]]$Arguments = @(), [string]$Typed = '')
        $script:Output = ($Typed | & $script:Pwsh -NoProfile -File $script:Script @Arguments 2>&1 | Out-String)
        $script:Code = $LASTEXITCODE
    }

    function Get-FolderState {
        param([string]$Folder)
        (Get-ChildItem -LiteralPath $Folder -Recurse -Force | ForEach-Object {
            "$($_.FullName) $($_.Length) $($_.LastWriteTimeUtc.Ticks)"
        } | Sort-Object) -join "`n"
    }
}

AfterAll {
    foreach ($name in $script:Saved.Keys) {
        [Environment]::SetEnvironmentVariable($name, $script:Saved[$name])
    }
    $env:PATH = $script:PathBefore
}

Describe 'start-windows.ps1' {
    BeforeEach {
        $script:Tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("zn-pester-" + [guid]::NewGuid().ToString('N'))
        $script:Fakes = Join-Path $script:Tmp 'fakes'
        $script:Game = Join-Path $script:Tmp 'game'
        $script:Log = Join-Path $script:Tmp 'fake.log'
        $script:Profile = Join-Path $script:Tmp 'profile'
        $script:Local = Join-Path $script:Tmp 'local'
        $script:Roaming = Join-Path $script:Tmp 'roaming'
        $script:ProgramFilesDir = Join-Path $script:Tmp 'pf'
        $script:Drive = Join-Path $script:Tmp 'drive'
        foreach ($dir in $script:Fakes, $script:Profile, $script:Local, $script:Roaming, $script:ProgramFilesDir, $script:Drive) {
            New-Item -ItemType Directory -Force -Path $dir | Out-Null
        }
        New-Game $script:Game
        $env:PATH = "$($script:Fakes):/usr/bin:/bin"
        $env:ZN_GAME_DIR = $script:Game
        $env:ZN_SPIELPFAD = $null
        $env:ZN_CRT = $null
        $env:ZN_INI_SET = $null
        # The repo's own game-path.txt or spielpfad.txt must not leak into a test.
        $script:PathFiles = Join-Path $script:Tmp 'path-files'
        New-Item -ItemType Directory -Force -Path $script:PathFiles | Out-Null
        $env:ZN_PATH_FILE_DIR = $script:PathFiles
        $env:USERPROFILE = $script:Profile
        $env:LOCALAPPDATA = $script:Local
        $env:APPDATA = $script:Roaming
        $env:SystemDrive = $script:Drive
        $env:ProgramFiles = $script:ProgramFilesDir
        [Environment]::SetEnvironmentVariable('ProgramFiles(x86)', $null)
        $script:AppData = Join-Path $script:Local 'Zork Nemesis'
        $script:Saves = Join-Path (Join-Path $script:Profile 'Saved Games') 'Zork Nemesis'
        $script:Runtime = Join-Path $script:AppData 'runtime'
        $script:Extras = Join-Path $script:AppData 'extras'
        $script:View = Join-Path $script:AppData 'view'
        $script:Remembered = Join-Path (Join-Path $script:Roaming 'Zork Nemesis') 'game-path.txt'
    }

    AfterEach {
        Remove-Item -LiteralPath $script:Tmp -Recurse -Force -ErrorAction SilentlyContinue
    }

    Context 'Experiments and help' {
        It 'ZN_INI_SET overrides a key in the runtime copy only' {
            New-Fake 'scummvm'
            $env:ZN_INI_SET = 'znemesis.widescreen=false scummvm.vsync=false'
            try { Invoke-Start } finally { $env:ZN_INI_SET = $null }
            $ini = Get-Content -LiteralPath (Join-Path $script:Tmp 'seen-scummvm.ini')
            $ini | Should -Contain 'widescreen=false'
            $ini | Should -Contain 'vsync=false'
            $ini | Should -Not -Contain 'widescreen=true'
            $ini | Should -Contain 'highquality=true'
        }

        It '-Help prints no code line' {
            Invoke-Start @('-Help')
            $script:Code | Should -Be 0
            $script:Output | Should -Not -Match 'param\('
            $script:Output | Should -Match '-NoShader'
            $script:Output | Should -Match '-Shader NAME'
        }

        It '-Help names ZN_INI_SET and the game folder order like the bash help' {
            Invoke-Start @('-Help')
            $script:Output | Should -Match 'ZN_INI_SET'
            $script:Output | Should -Match 'ZN_GAME_DIR'
            $script:Output | Should -Match 'ZN_CRT=1'
        }

        It 'an unknown switch ends with code 2 and shows the usage, like bash' {
            New-Fake 'scummvm'
            Invoke-Start @('-Nonsense')
            $script:Code | Should -Be 2
            $script:Output | Should -BeLike '*Unknown option: -Nonsense*'
            $script:Output | Should -BeLike '*-NoShader*'
            Invoke-Start @('stray')
            $script:Code | Should -Be 2
            $script:Log | Should -Not -Exist
        }
    }

    Context 'Game folder' {
        It 'prefers ZN_GAME_DIR over game-path.txt' {
            New-Fake 'scummvm'
            Set-Content -LiteralPath (Join-Path $script:PathFiles 'game-path.txt') -Value (Join-Path $script:Tmp 'from-file')
            Invoke-Start @('-DryRun')
            $script:Code | Should -Be 0
            $script:Output | Should -BeLike "*Game folder: $($script:Game) (ZN_GAME_DIR)*"
        }

        It 'reads the first non-comment line of game-path.txt' {
            New-Fake 'scummvm'
            Set-Content -LiteralPath (Join-Path $script:PathFiles 'game-path.txt') -Value @('# comment', '', $script:Game)
            $env:ZN_GAME_DIR = ''
            Invoke-Start @('-DryRun')
            $script:Code | Should -Be 0
            $script:Output | Should -BeLike "*Game folder: $($script:Game) (game-path.txt in the repo)*"
        }

        It 'still reads the former names ZN_SPIELPFAD and spielpfad.txt, after the new names' {
            New-Fake 'scummvm'
            $other = Join-Path $script:Tmp 'other'
            New-Game $other
            Set-Content -LiteralPath (Join-Path $script:PathFiles 'spielpfad.txt') -Value $other
            $env:ZN_GAME_DIR = ''
            Invoke-Start @('-DryRun')
            $script:Output | Should -BeLike "*Game folder: $other (spielpfad.txt in the repo)*"
            $env:ZN_SPIELPFAD = $script:Game
            Invoke-Start @('-DryRun')
            $script:Output | Should -BeLike "*Game folder: $($script:Game) (ZN_SPIELPFAD)*"
            $env:ZN_SPIELPFAD = ''
            Set-Content -LiteralPath (Join-Path $script:PathFiles 'game-path.txt') -Value $script:Game
            Invoke-Start @('-DryRun')
            $script:Output | Should -BeLike "*Game folder: $($script:Game) (game-path.txt in the repo)*"
            $env:ZN_GAME_DIR = $other
            $env:ZN_SPIELPFAD = $script:Game
            Invoke-Start @('-DryRun')
            $script:Output | Should -BeLike "*Game folder: $other (ZN_GAME_DIR)*"
        }

        It 'ends with code 3 when an override is not a folder' {
            New-Fake 'scummvm'
            $env:ZN_GAME_DIR = Join-Path $script:Tmp 'missing'
            Invoke-Start
            $script:Code | Should -Be 3
            $script:Output | Should -BeLike '*Game folder not found*'
            $script:Output | Should -BeLike '*Fix or remove ZN_GAME_DIR*'
            $script:Log | Should -Not -Exist
        }

        It 'checks an override folder for the game and ends with code 3 without it' {
            New-Fake 'scummvm'
            $empty = Join-Path $script:Tmp 'empty'
            New-Item -ItemType Directory -Force -Path $empty | Out-Null
            $env:ZN_GAME_DIR = $empty
            Invoke-Start @('-DryRun')
            $script:Code | Should -Be 3
            $script:Output | Should -BeLike "*Not a Zork Nemesis game folder: $empty*"
            $script:Output | Should -BeLike '*Fix or remove ZN_GAME_DIR*'
            $script:Log | Should -Not -Exist
        }

        It 'refuses a folder without ZORKDOS.EXE at once, without asking ScummVM' {
            New-Fake 'scummvm'
            $empty = Join-Path $script:Tmp 'empty'
            New-Item -ItemType Directory -Force -Path $empty | Out-Null
            $env:ZN_GAME_DIR = $empty
            Invoke-Start @('-DryRun')
            $script:Code | Should -Be 3
            (Join-Path $script:Tmp 'detect.log') | Should -Not -Exist
            $script:Output | Should -Not -BeLike '*Checking the folder*'
        }

        It 'announces the check with ScummVM, because it can take a few seconds' {
            New-Fake 'scummvm'
            Invoke-Start @('-DryRun')
            $script:Code | Should -Be 0
            $script:Output | Should -BeLike '*Checking the folder, this can take a few seconds ...*'
        }

        It 'makes a relative game folder absolute' {
            New-Fake 'scummvm'
            $env:ZN_GAME_DIR = 'game'
            Push-Location $script:Tmp
            try { Invoke-Start } finally { Pop-Location }
            $script:Code | Should -Be 0
            # The child process sees the physical temp folder (/private/var on macOS), so compare by content.
            $path = @(Get-Content -LiteralPath (Join-Path $script:Tmp 'seen-scummvm.ini') | Where-Object { $_ -like 'path=*' })[0].Substring(5)
            [System.IO.Path]::IsPathRooted($path) | Should -BeTrue
            (Join-Path $path 'ZORKDOS.EXE') | Should -Exist
        }

        It 'checks a relative game folder against the shell location, not the process folder' {
            New-Fake 'scummvm'
            $env:ZN_GAME_DIR = 'game'
            # Set-Location moves the PowerShell location but not the process folder that ScummVM inherits.
            $command = "Set-Location -LiteralPath '$($script:Tmp)'; & '$($script:Script)'; exit `$LASTEXITCODE"
            Push-Location $script:Fakes
            try { $script:Output = (& $script:Pwsh -NoProfile -Command $command 2>&1 | Out-String); $script:Code = $LASTEXITCODE }
            finally { Pop-Location }
            $script:Output | Should -Not -BeLike '*Not a Zork Nemesis game folder*'
            $script:Code | Should -Be 0
        }

        It 'accepts a game folder path that ends in a backslash' {
            New-Fake 'scummvm'
            # Like 'C:\Games\Zork Nemesis\'. PowerShell reads the backslash as a separator on every system,
            # and the argument string for ScummVM is split by the Windows rules on every system too.
            $env:ZN_GAME_DIR = $script:Game + '\'
            Invoke-Start
            $script:Output | Should -Not -BeLike '*Not a Zork Nemesis game folder*'
            $script:Code | Should -Be 0
        }

        It 'uses the remembered folder' {
            New-Fake 'scummvm'
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $script:Remembered) | Out-Null
            Set-Content -LiteralPath $script:Remembered -Value $script:Game
            $env:ZN_GAME_DIR = ''
            Invoke-Start @('-DryRun')
            $script:Output | Should -BeLike "*Game folder: $($script:Game) (remembered)*"
        }

        It 'finds a GOG folder, confirmed by scummvm --detect, and remembers nothing' {
            New-Fake 'scummvm'
            $gog = Join-Path (Join-Path $script:Drive 'GOG Games') 'Zork Nemesis'
            New-Game $gog
            $env:ZN_GAME_DIR = ''
            Invoke-Start
            $script:Code | Should -Be 0
            (Get-Content -LiteralPath (Join-Path $script:Tmp 'seen-scummvm.ini')) | Should -Contain "path=$gog"
            (Get-Content -LiteralPath (Join-Path $script:Tmp 'detect.log')) | Should -Contain $gog
            $script:Remembered | Should -Not -Exist
        }

        It 'finds a Steam folder under Program Files' {
            New-Fake 'scummvm'
            $steam = Join-Path (Join-Path (Join-Path (Join-Path $script:ProgramFilesDir 'Steam') 'steamapps') 'common') 'Zork Nemesis'
            New-Game $steam
            $env:ZN_GAME_DIR = ''
            Invoke-Start @('-DryRun')
            $script:Output | Should -BeLike "*Game folder: $steam (found automatically)*"
        }

        It 'does not accept a folder with the right name but no game data' {
            New-Fake 'scummvm'
            New-Item -ItemType Directory -Force -Path (Join-Path (Join-Path $script:Drive 'GOG Games') 'Zork Nemesis') | Out-Null
            $env:ZN_GAME_DIR = ''
            Invoke-Start @('-DryRun')
            $script:Output | Should -BeLike '*not found, a folder dialog would open*'
        }

        It 'asks on the terminal outside Windows, remembers a valid answer and starts' {
            New-Fake 'scummvm'
            $env:ZN_GAME_DIR = ''
            Invoke-Start -Typed $script:Game
            $script:Code | Should -Be 0
            (Get-Content -LiteralPath $script:Remembered) | Should -Be $script:Game
            (Get-Content -LiteralPath (Join-Path $script:Tmp 'seen-scummvm.ini')) | Should -Contain "path=$($script:Game)"
        }

        It 'rejects a typed folder without game data and remembers nothing' {
            New-Fake 'scummvm'
            $empty = Join-Path $script:Tmp 'empty'
            New-Item -ItemType Directory -Force -Path $empty | Out-Null
            $env:ZN_GAME_DIR = ''
            Invoke-Start -Typed $empty
            $script:Code | Should -Be 3
            $script:Output | Should -BeLike '*Not a Zork Nemesis game folder*'
            $script:Remembered | Should -Not -Exist
            $script:Log | Should -Not -Exist
        }

        It 'says which folder to choose, and names only the source of a wrong override' {
            New-Fake 'scummvm'
            $empty = Join-Path $script:Tmp 'empty'
            New-Item -ItemType Directory -Force -Path $empty | Out-Null
            $env:ZN_GAME_DIR = $empty
            Invoke-Start
            $script:Output | Should -BeLike '*Choose the folder that contains ZORKDOS.EXE (not its parent, not a subfolder).*'
            $script:Output | Should -BeLike '*Fix or remove ZN_GAME_DIR.*'
            $script:Output | Should -Not -BeLike '*game-path.txt*'
        }

        It 'names ScummVM, not the folder, when ZORKDOS.EXE is there but ScummVM does not confirm it' {
            New-Fake 'scummvm'
            [System.IO.File]::WriteAllText((Join-Path $script:Fakes 'scummvm'), "#!/bin/bash`nexit 1`n")
            Invoke-Start
            $script:Code | Should -Be 3
            $script:Output | Should -BeLike "*ScummVM could not confirm the game folder: $($script:Game)*"
            $script:Output | Should -BeLike '*Start ScummVM once on its own*'
            $script:Output | Should -Not -BeLike '*Choose the folder*'
        }

        It 'is not held up by a ScummVM that does not answer in time' {
            # The launcher runs from a copy with a limit of 3 seconds; the fake would confirm the folder after 8.
            # 1 second was too short on a loaded Mac: a new script can take longer than that to start.
            $bin = Join-Path (Join-Path $script:Tmp 'repo') 'bin'
            New-Item -ItemType Directory -Path $bin | Out-Null
            $limit = '$DetectTimeoutMilliseconds = 20000'
            $code = [System.IO.File]::ReadAllText($script:Script)
            $code.Contains($limit) | Should -BeTrue
            $copy = Join-Path $bin 'start-windows.ps1'
            [System.IO.File]::WriteAllText($copy, $code.Replace($limit, '$DetectTimeoutMilliseconds = 3000'))
            New-Fake 'scummvm'
            $asked = Join-Path $script:Tmp 'asked'
            [System.IO.File]::WriteAllText((Join-Path $script:Fakes 'scummvm'), (@(
                        '#!/bin/bash'
                        '[ "$1" = --detect ] || exit 0'
                        ": > '$asked'"
                        'exec perl -e ''sleep 8; print "zvision:znemesis  Zork Nemesis\n"'''
                        '') -join "`n"))
            $output = ('' | & $script:Pwsh -NoProfile -File $copy -DryRun 2>&1 | Out-String)
            $LASTEXITCODE | Should -Be 3
            $asked | Should -Exist
            $output | Should -BeLike "*ScummVM could not confirm the game folder: $($script:Game)*"
        }

        It '-DryRun without a game folder shows no empty path' {
            New-Fake 'scummvm'
            $env:ZN_GAME_DIR = ''
            Invoke-Start @('-DryRun')
            $script:Output | Should -BeLike '*Game folder: (not found, a folder dialog would open)*'
        }

        It 'understands quotes around a path and a leading ~ in game-path.txt, ZN_GAME_DIR and at the prompt' {
            New-Fake 'scummvm'
            $pathFile = Join-Path $script:PathFiles 'game-path.txt'
            $homeGame = Join-Path (Join-Path $script:Profile 'My Games') 'Zork'
            New-Game $homeGame
            $env:ZN_GAME_DIR = ''
            Set-Content -LiteralPath $pathFile -Value "`"$($script:Game)`""
            Invoke-Start @('-DryRun')
            $script:Output | Should -BeLike "*Game folder: $($script:Game) (game-path.txt in the repo)*"
            foreach ($typed in '~/My Games/Zork', '~\My Games\Zork') {
                Set-Content -LiteralPath $pathFile -Value $typed
                Invoke-Start @('-DryRun')
                $script:Output | Should -BeLike "*Game folder: $homeGame (game-path.txt in the repo)*"
            }
            Remove-Item -LiteralPath $pathFile
            $env:ZN_GAME_DIR = "`"$($script:Game)`""
            Invoke-Start @('-DryRun')
            $script:Output | Should -BeLike "*Game folder: $($script:Game) (ZN_GAME_DIR)*"
            $env:ZN_GAME_DIR = ''
            Invoke-Start -Typed "`"$($script:Game)`""
            $script:Code | Should -Be 0
            (Get-Content -LiteralPath $script:Remembered) | Should -Be $script:Game
        }

        It 'asks again after a wrong choice, up to three times' {
            New-Fake 'scummvm'
            $empty = Join-Path $script:Tmp 'empty'
            New-Item -ItemType Directory -Force -Path $empty | Out-Null
            $env:ZN_GAME_DIR = ''
            Invoke-Start -Typed "$empty`n$empty`n$empty`n$($script:Game)"
            $script:Code | Should -Be 3
            $script:Remembered | Should -Not -Exist
            Invoke-Start -Typed "$empty`n$empty`n$($script:Game)"
            $script:Code | Should -Be 0
            (Get-Content -LiteralPath $script:Remembered) | Should -Be $script:Game
        }

        It 'treats a remembered folder without the game as not remembered' {
            New-Fake 'scummvm'
            $emptied = Join-Path $script:Tmp 'emptied'
            New-Item -ItemType Directory -Force -Path $emptied, (Split-Path -Parent $script:Remembered) | Out-Null
            Set-Content -LiteralPath $script:Remembered -Value $emptied
            $env:ZN_GAME_DIR = ''
            Invoke-Start @('-DryRun')
            $script:Output | Should -BeLike '*not found, a folder dialog would open*'
            $script:Output | Should -BeLike "*The remembered folder is not used.*Not a Zork Nemesis game folder: $emptied*"
            Invoke-Start -Typed $script:Game
            $script:Code | Should -Be 0
            Get-Content -LiteralPath $script:Remembered | Should -Be $script:Game
        }

        It 'replaces a dropped remembered folder with the folder the search finds' {
            New-Fake 'scummvm'
            $gog = Join-Path (Join-Path $script:Drive 'GOG Games') 'Zork Nemesis'
            New-Game $gog
            $gone = Join-Path $script:Tmp 'gone'
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $script:Remembered) | Out-Null
            Set-Content -LiteralPath $script:Remembered -Value $gone
            $env:ZN_GAME_DIR = ''
            Invoke-Start @('-DryRun')
            Get-Content -LiteralPath $script:Remembered | Should -Be $gone
            Invoke-Start
            $script:Code | Should -Be 0
            Get-Content -LiteralPath $script:Remembered | Should -Be $gog
            Invoke-Start
            $script:Output | Should -Not -BeLike '*The remembered folder is not used.*'
        }

        It 'does not rewrite a dropped remembered folder inside the game folder' {
            New-Fake 'scummvm'
            $gog = Join-Path (Join-Path $script:Drive 'GOG Games') 'Zork Nemesis'
            New-Game $gog
            $env:APPDATA = Join-Path $gog 'roaming'
            $inside = Join-Path (Join-Path $env:APPDATA 'Zork Nemesis') 'game-path.txt'
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $inside) | Out-Null
            $gone = Join-Path $script:Tmp 'gone'
            Set-Content -LiteralPath $inside -Value $gone
            $env:ZN_GAME_DIR = ''
            Invoke-Start
            $script:Code | Should -Be 3
            Get-Content -LiteralPath $inside | Should -Be $gone
        }

        It 'says at once that no runtime is installed, without asking for the folder' {
            $env:ZN_GAME_DIR = ''
            foreach ($arguments in @(), @('-Dosbox')) {
                Invoke-Start $arguments -Typed $script:Game
                $script:Code | Should -Be 4
                $script:Output | Should -Not -BeLike '*Select your Zork Nemesis game folder*'
            }
            $script:Remembered | Should -Not -Exist
        }

        It 'ends with code 3 when nothing is selected' {
            New-Fake 'scummvm'
            $env:ZN_GAME_DIR = ''
            Invoke-Start
            $script:Code | Should -Be 3
            $script:Output | Should -BeLike '*No game folder selected.*'
        }

        It 'refuses a game folder path with a double quote or a line break' {
            New-Fake 'scummvm'
            foreach ($name in 'say "hi"', "Zork Nemesis`nmount d x") {
                $bad = Join-Path $script:Tmp $name
                New-Game $bad
                $env:ZN_GAME_DIR = $bad
                Invoke-Start @('-DryRun')
                $script:Code | Should -Be 3
                $script:Output | Should -BeLike '*control character or a double quote*'
            }
            $script:Log | Should -Not -Exist
        }

        It 'skips a found folder whose name holds a line break' {
            New-Fake 'scummvm'
            New-Game (Join-Path (Join-Path $script:Drive 'GOG Games') "Zork Nemesis`nmount d x")
            $env:ZN_GAME_DIR = ''
            Invoke-Start @('-DryRun')
            $script:Code | Should -Be 0
            $script:Output | Should -BeLike '*not found, a folder dialog would open*'
        }

        It 'refuses a game folder inside the view, runtime or extras folder and leaves it untouched' {
            New-Fake 'scummvm'
            New-Item -ItemType Directory -Force -Path $script:Extras | Out-Null
            Set-Content -LiteralPath (Join-Path $script:Extras 'subpatch.zfs') -Value 'patch'
            foreach ($folder in $script:View, $script:Runtime, $script:Extras) {
                $inside = Join-Path $folder 'Zork Nemesis'
                New-Game $inside
                $before = Get-FolderState $inside
                $env:ZN_GAME_DIR = $inside
                Invoke-Start
                $script:Code | Should -Be 3
                $script:Output | Should -BeLike "*The game folder lies inside $folder*"
                Get-FolderState $inside | Should -Be $before
            }
            $script:Log | Should -Not -Exist
        }

        It 'refuses a write target inside the game folder' {
            New-Fake 'scummvm'
            New-Game $script:Local
            $env:ZN_GAME_DIR = $script:Local
            Invoke-Start
            $script:Code | Should -Be 3
            $script:Log | Should -Not -Exist
            $script:AppData | Should -Not -Exist
        }

        It 'leaves the game folder unchanged' {
            New-Fake 'scummvm'
            $before = Get-FolderState $script:Game
            Invoke-Start
            $script:Code | Should -Be 0
            Get-FolderState $script:Game | Should -Be $before
        }
    }

    Context 'Runtime' {
        It 'starts ScummVM with the runtime copy and the game id' {
            New-Fake 'scummvm'
            New-Fake 'dosbox'
            Invoke-Start
            $script:Code | Should -Be 0
            $ini = Join-Path $script:Runtime 'scummvm.ini'
            $preset = Join-Path (Join-Path $script:Repo 'shader') 'catmull-rom.glslp'
            (Get-Content -LiteralPath $script:Log) | Should -Be "scummvm [--config=$ini] [--shader=$preset] [znemesis]"
        }

        It 'falls back to DOSBox with a read-only mount' {
            New-Fake 'dosbox'
            Invoke-Start
            $script:Code | Should -Be 0
            $mounts = Join-Path $script:Runtime 'mounts.conf'
            $conf = Join-Path $script:Runtime 'zork-nemesis.conf'
            (Get-Content -LiteralPath $script:Log) | Should -Be "dosbox [--conf] [$mounts] [--conf] [$conf] [--noprimaryconf] [--nolocalconf]"
            $text = Get-Content -LiteralPath (Join-Path $script:Tmp 'seen-dosbox-1.conf')
            $text | Should -Contain "mount c `"$($script:Game)`" -ro"
            $text | Should -Contain "mount c `"$($script:Saves)`" -t overlay"
        }

        It '-Dosbox forces the fallback' {
            New-Fake 'scummvm'
            New-Fake 'dosbox'
            Invoke-Start @('-Dosbox')
            $script:Code | Should -Be 0
            (Get-Content -LiteralPath $script:Log) | Should -BeLike 'dosbox *'
        }

        It '-Dosbox without DOSBox ends with code 4 instead of starting ScummVM' {
            New-Fake 'scummvm'
            Invoke-Start @('-Dosbox')
            $script:Code | Should -Be 4
            $script:Log | Should -Not -Exist
        }

        It '-Dosbox without DOSBox names only DOSBox Staging and its install command' {
            New-Fake 'scummvm'
            Invoke-Start @('-Dosbox')
            $script:Output | Should -BeLike '*DOSBox Staging not found*'
            $script:Output | Should -BeLike '*winget install DOSBoxStaging.DOSBoxStaging*'
            $script:Output | Should -Not -BeLike '*Neither*'
            $script:Output | Should -Not -BeLike '*ScummVM.ScummVM*'
        }

        It 'does not take a classic DOSBox for DOSBox Staging' {
            New-Fake 'dosbox'
            $env:FAKE_VERSION = 'DOSBox version 0.74-3, copyright 2002-2019 DOSBox Team.'
            try { Invoke-Start } finally { $env:FAKE_VERSION = $null }
            $script:Code | Should -Be 4
            $script:Output | Should -BeLike '*is not DOSBox Staging*'
            $script:Log | Should -Not -Exist
        }

        It 'names an older ScummVM and the version that is needed, and still starts the game' {
            New-Fake 'scummvm'
            $env:FAKE_VERSION = 'ScummVM 2.9.1 (Mar  1 2025 10:00:00)'
            try { Invoke-Start } finally { $env:FAKE_VERSION = $null }
            $script:Code | Should -Be 0
            $script:Output | Should -BeLike '*ScummVM 2.9.1 found, 2026.3.0 or newer is needed.*'
            $script:Output | Should -BeLike '*winget install ScummVM.ScummVM*'
            (Get-Content -LiteralPath $script:Log) | Should -BeLike 'scummvm *'
        }

        It 'gives no version note for a current or newer ScummVM or an unreadable version' {
            New-Fake 'scummvm'
            foreach ($version in 'ScummVM 2026.3.0 (Jun  1 2026 10:00:00)', 'ScummVM 2026.10.0', 'something else') {
                $env:FAKE_VERSION = $version
                try { Invoke-Start @('-DryRun') } finally { $env:FAKE_VERSION = $null }
                $script:Code | Should -Be 0
                $script:Output | Should -Not -BeLike '*or newer is needed*'
            }
        }

        It 'names the winget commands when no runtime exists' {
            Invoke-Start
            $script:Code | Should -Be 4
            $script:Output | Should -BeLike '*winget install ScummVM.ScummVM*'
            $script:Output | Should -BeLike '*winget install DOSBoxStaging.DOSBoxStaging*'
        }

        It 'finds ScummVM under Program Files without a PATH entry' {
            $folder = Join-Path $script:ProgramFilesDir 'ScummVM'
            New-Item -ItemType Directory -Force -Path $folder | Out-Null
            $keep = $script:Fakes
            $script:Fakes = $folder
            New-Fake 'scummvm.exe'
            $script:Fakes = $keep
            Invoke-Start
            $script:Code | Should -Be 0
            (Get-Content -LiteralPath $script:Log) | Should -BeLike 'scummvm.exe *'
        }

        It 'passes the exit code of the runtime through' {
            New-Fake 'scummvm' 7
            Invoke-Start
            $script:Code | Should -Be 7
        }
    }

    Context 'Switches and profile' {
        It 'uses the Catmull-Rom preset by default, CRT with -Crt, none with -NoShader' {
            New-Fake 'scummvm'
            $shaderDir = Join-Path $script:Repo 'shader'
            Invoke-Start
            @(Get-Content -LiteralPath $script:Log)[-1] | Should -BeLike "*[[]--shader=$(Join-Path $shaderDir 'catmull-rom.glslp')]*"
            Invoke-Start @('-Crt')
            $line = @(Get-Content -LiteralPath $script:Log)[-1]
            $line | Should -BeLike "*[[]--shader=$(Join-Path $shaderDir 'crt.glslp')]*"
            $line | Should -Not -BeLike '*catmull-rom*'
            Invoke-Start @('-NoShader')
            @(Get-Content -LiteralPath $script:Log)[-1] | Should -Not -BeLike '*--shader*'
            (Join-Path $shaderDir 'catmull-rom.glslp') | Should -Exist
            (Join-Path $shaderDir 'crt.glslp') | Should -Exist
        }

        It '-Shader NAME passes shader/NAME.glslp' {
            New-Fake 'scummvm'
            Invoke-Start @('-Shader', 'sharp-bilinear')
            $script:Code | Should -Be 0
            @(Get-Content -LiteralPath $script:Log)[-1] | Should -BeLike "*[[]--shader=$(Join-Path (Join-Path $script:Repo 'shader') 'sharp-bilinear.glslp')]*"
        }

        It '-Shader with an unknown name lists the presets and starts nothing' {
            New-Fake 'scummvm'
            Invoke-Start @('-Shader', 'nope')
            $script:Code | Should -Be 2
            $script:Output | Should -Match 'Unknown shader preset: nope'
            $script:Output | Should -Match 'Available shader presets:.*catmull-rom.*crt.*sharp-bilinear.*sharp-simple'
            $script:Log | Should -Not -Exist
        }

        It '-Shader refuses a path and a combination with -Crt' {
            New-Fake 'scummvm'
            Invoke-Start @('-Shader', '../shader/crt')
            $script:Code | Should -Be 2
            Invoke-Start @('-Shader', 'sharp-simple', '-Crt')
            $script:Code | Should -Be 2
            Invoke-Start @('-Shader', '')
            $script:Code | Should -Be 2
            $script:Log | Should -Not -Exist
        }

        It '<Case> ends with code 2 and lists the presets' -ForEach @(
            @{ Case = '-Shader without a name'; Arguments = @('-Shader') },
            @{ Case = '-Shader with an empty name'; Arguments = @('-Shader', '') },
            @{ Case = '-Shader followed by -DryRun'; Arguments = @('-Shader', '-DryRun') }) {
            New-Fake 'scummvm'
            Invoke-Start $Arguments
            $script:Code | Should -Be 2
            $script:Output | Should -BeLike '*-Shader needs a preset name.*'
            $script:Output | Should -BeLike '*Available shader presets:*catmull-rom*'
            $script:Log | Should -Not -Exist
        }

        It 'takes the name after -Shader also with other switches around, and refuses a stray word' {
            New-Fake 'scummvm'
            Invoke-Start @('-Shader', 'sharp-simple', '-DryRun')
            $script:Code | Should -Be 0
            $script:Output | Should -BeLike '*Shader: sharp-simple.glslp*'
            Invoke-Start @('-DryRun', '-Shader', 'sharp-simple', 'stray')
            $script:Code | Should -Be 2
            $script:Output | Should -BeLike '*Unknown option: stray*'
        }

        It 'takes -Shader:NAME like -Shader NAME' {
            New-Fake 'scummvm'
            Invoke-Start @('-Shader:sharp-simple', '-DryRun')
            $script:Code | Should -Be 0
            $script:Output | Should -BeLike '*Shader: sharp-simple.glslp*'
        }

        It '<Argument> ends with code 2 and lists the presets' -ForEach @(
            @{ Argument = '-Shader:' }, @{ Argument = '-Shader:""' }) {
            New-Fake 'scummvm'
            Invoke-Start @($Argument)
            $script:Code | Should -Be 2
            $script:Output | Should -BeLike '*-Shader needs a preset name.*Available shader presets:*catmull-rom*'
            $script:Log | Should -Not -Exist
        }

        It 'takes -Shader <Form> also when called from a PowerShell prompt' -ForEach @(
            @{ Form = 'sharp-simple' }, @{ Form = ':sharp-simple' }) {
            New-Fake 'scummvm'
            $separator = if ($Form.StartsWith(':')) { '' } else { ' ' }
            $output = & $script:Pwsh -NoProfile -Command "& '$($script:Script)' -Shader$separator$Form -DryRun" 2>&1 | Out-String
            $LASTEXITCODE | Should -Be 0
            $output | Should -BeLike '*Shader: sharp-simple.glslp*'
        }

        It 'does not take a word before -Shader for the preset name' {
            New-Fake 'scummvm'
            Invoke-Start @('sharp-simple', '-Shader')
            $script:Code | Should -Be 2
            $script:Log | Should -Not -Exist
        }

        It 'rejects -Crt together with -NoShader' {
            New-Fake 'scummvm'
            Invoke-Start @('-Crt', '-NoShader')
            $script:Code | Should -Be 2
            $script:Log | Should -Not -Exist
        }

        It 'ZN_CRT=1 acts like -Crt; -NoShader and -Shader win over it' {
            New-Fake 'scummvm'
            $shaderDir = Join-Path $script:Repo 'shader'
            $env:ZN_CRT = '1'
            try {
                Invoke-Start
                @(Get-Content -LiteralPath $script:Log)[-1] | Should -BeLike "*[[]--shader=$(Join-Path $shaderDir 'crt.glslp')]*"
                Invoke-Start @('-DryRun')
                $script:Output | Should -BeLike '*CRT: 1*'
                Invoke-Start @('-NoShader')
                $script:Code | Should -Be 0
                @(Get-Content -LiteralPath $script:Log)[-1] | Should -Not -BeLike '*--shader*'
                Invoke-Start @('-Shader', 'sharp-simple')
                @(Get-Content -LiteralPath $script:Log)[-1] | Should -BeLike "*[[]--shader=$(Join-Path $shaderDir 'sharp-simple.glslp')]*"
            } finally { $env:ZN_CRT = $null }
        }

        It 'keeps sharp for DOSBox and uses crt-auto with -Crt' {
            New-Fake 'dosbox'
            Invoke-Start
            (Get-Content -LiteralPath (Join-Path $script:Tmp 'seen-dosbox-2.conf')) | Should -Contain 'shader = sharp'
            Invoke-Start @('-Crt')
            $conf = Get-Content -LiteralPath (Join-Path $script:Tmp 'seen-dosbox-2.conf')
            $conf | Should -Contain 'shader = crt-auto'
            $conf | Should -Not -Contain 'shader = sharp'
        }

        It 'builds the runtime copy afresh, fills all paths and leaves the template alone' {
            New-Fake 'scummvm'
            $template = Join-Path (Join-Path $script:Repo 'scummvm') 'scummvm.ini'
            $hash = (Get-FileHash -LiteralPath $template).Hash
            Invoke-Start
            Add-Content -LiteralPath (Join-Path $script:Runtime 'scummvm.ini') -Value @('savepath=/old/path', 'foreign=1')
            $other = Join-Path $script:Tmp 'other-game'
            New-Game $other
            $env:ZN_GAME_DIR = $other
            Invoke-Start
            $script:Code | Should -Be 0
            $ini = Get-Content -LiteralPath (Join-Path $script:Tmp 'seen-scummvm.ini')
            $ini | Should -Contain "path=$other"
            $ini | Should -Contain "savepath=$($script:Saves)"
            $ini | Should -Not -Contain "extrapath=$($script:Extras)"
            $ini | Should -Not -Contain 'foreign=1'
            $ini | Should -Not -Contain 'savepath=/old/path'
            ($ini | Where-Object { $_ -notlike '#*' -and $_ -match '@[A-Z_]+@' }) | Should -BeNullOrEmpty
            (Get-FileHash -LiteralPath $template).Hash | Should -Be $hash
        }

        It 'creates the save and extras folders' {
            New-Fake 'scummvm'
            Invoke-Start
            $script:Saves | Should -Exist
            $script:Extras | Should -Exist
        }

        It 'hints at the manual steps without subpatch.zfs and still starts' {
            New-Fake 'scummvm'
            Invoke-Start
            $script:Code | Should -Be 0
            $script:Output | Should -BeLike '*subpatch.zfs*'
            # Quoted, so that a path with spaces can be pasted as it is.
            $bat = Join-Path (Join-Path $script:Repo 'subtitles') 'get-subtitles.bat'
            $script:Output | Should -BeLike "*Fetch it with: `"$bat`"*"
            $script:Output | Should -Not -BeLike '*get-subtitles.ps1*'
            New-Item -ItemType File -Path (Join-Path $script:Extras 'subpatch.zfs') | Out-Null
            Invoke-Start
            $script:Output | Should -Not -BeLike '*subpatch.zfs*'
        }

        It 'with the patch, ScummVM path is a fresh view folder of links; the game folder stays untouched' {
            New-Fake 'scummvm'
            New-Item -ItemType Directory -Force -Path (Join-Path $script:Game 'addon'), (Join-Path $script:Game 'Data') | Out-Null
            New-Item -ItemType File -Force -Path (Join-Path $script:Game 'znemesis.zfs'), (Join-Path (Join-Path $script:Game 'addon') 'own.zfs') | Out-Null
            New-Item -ItemType Directory -Force -Path $script:Extras | Out-Null
            Set-Content -LiteralPath (Join-Path $script:Extras 'subpatch.zfs') -Value 'patch'
            $before = Get-FolderState $script:Game
            Invoke-Start
            $script:Code | Should -Be 0
            (Get-Content -LiteralPath (Join-Path $script:Tmp 'seen-scummvm.ini')) | Should -Contain "path=$($script:View)"
            foreach ($name in 'ZORKDOS.EXE', 'znemesis.zfs', 'Data') { (Join-Path $script:View $name) | Should -Exist }
            (Join-Path (Join-Path $script:View 'addon') 'subpatch.zfs') | Should -Exist
            (Join-Path (Join-Path $script:View 'addon') 'own.zfs') | Should -Exist
            Get-Content -LiteralPath (Join-Path (Join-Path $script:View 'addon') 'subpatch.zfs') | Should -Be 'patch'
            New-Item -ItemType File -Path (Join-Path $script:View 'stale') | Out-Null
            Invoke-Start
            (Join-Path $script:View 'stale') | Should -Not -Exist
            Get-FolderState $script:Game | Should -Be $before
            (Join-Path $script:Extras 'subpatch.zfs') | Should -Exist
        }

        It 'without the patch, path stays the game folder and no view folder is made' {
            New-Fake 'scummvm'
            Invoke-Start
            (Get-Content -LiteralPath (Join-Path $script:Tmp 'seen-scummvm.ini')) | Should -Contain "path=$($script:Game)"
            $script:View | Should -Not -Exist
        }

        It '-DryRun names the view folder with the patch and creates nothing' {
            New-Fake 'scummvm'
            New-Item -ItemType Directory -Force -Path $script:Extras | Out-Null
            New-Item -ItemType File -Path (Join-Path $script:Extras 'subpatch.zfs') | Out-Null
            Invoke-Start @('-DryRun')
            $script:Output | Should -BeLike "*View folder: $($script:View)*"
            $script:View | Should -Not -Exist
            $script:Log | Should -Not -Exist
        }

        It '-DryRun without the patch says the view folder is not used' {
            New-Fake 'scummvm'
            Invoke-Start @('-DryRun')
            $script:Output | Should -BeLike '*View folder: not used*'
        }

        It '-DryRun names the DOSBox shader when DOSBox is the runtime' {
            New-Fake 'dosbox'
            Invoke-Start @('-DryRun', '-Dosbox')
            $script:Output | Should -BeLike '*Shader: sharp*'
            $script:Output | Should -Not -BeLike '*glslp*'
            Invoke-Start @('-DryRun', '-Dosbox', '-Crt')
            $script:Output | Should -BeLike '*Shader: crt-auto*'
        }

        It '-DryRun starts nothing and creates nothing' {
            New-Fake 'scummvm'
            Invoke-Start @('-DryRun')
            $script:Code | Should -Be 0
            $script:Log | Should -Not -Exist
            $script:AppData | Should -Not -Exist
        }
    }

    Context 'Picture and window' {
        BeforeEach {
            New-Fake 'scummvm'
            $script:Seen = Join-Path $script:Tmp 'seen-scummvm.ini'
            $script:Remembered = Join-Path (Join-Path $script:Roaming 'Zork Nemesis') 'picture'
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $script:Remembered) | Out-Null
        }
        AfterEach { $env:ZN_WINDOW = $env:ZN_INI_SET = $null }

        It 'filters the default picture and starts full screen' {
            Invoke-Start
            $script:Code | Should -Be 0
            Get-Content -LiteralPath $script:Seen | Should -Contain 'filtering=true'
            Get-Content -LiteralPath $script:Seen | Should -Contain 'fullscreen=true'
        }

        It 'uses the remembered picture <Name>' -TestCases @(
            @{ Name = 'soft'; Filter = 'true' }, @{ Name = 'pixels'; Filter = 'false' }, @{ Name = 'crt'; Filter = 'false' }) {
            param($Name, $Filter)
            Set-Content -LiteralPath $script:Remembered -Value $Name
            Invoke-Start
            @(Get-Content -LiteralPath $script:Seen | Where-Object { $_ -like 'filtering=*' }) | Should -Be "filtering=$Filter"
            (Get-Content -Raw -LiteralPath $script:Log).Contains('crt.glslp') | Should -Be ($Name -eq 'crt')
        }

        It 'starts in a window with -Window and with ZN_WINDOW=1, and ZN_INI_SET wins' {
            Invoke-Start @('-Window')
            Get-Content -LiteralPath $script:Seen | Should -Contain 'fullscreen=false'
            $env:ZN_WINDOW = '1'
            Invoke-Start
            Get-Content -LiteralPath $script:Seen | Should -Contain 'fullscreen=false'
            $env:ZN_INI_SET = 'scummvm.fullscreen=true'
            Invoke-Start
            @(Get-Content -LiteralPath $script:Seen | Where-Object { $_ -like 'fullscreen=*' }) | Should -Be 'fullscreen=true'
        }

        It 'refuses -Picture together with -Crt' {
            Invoke-Start @('-Picture', '-Crt')
            $script:Code | Should -Be 2
        }
    }

    # The launcher runs from a copy of the repo whose download script is a fake (no network), on a
    # terminal made by script.
    Context 'Subtitle offer' {
        BeforeEach {
            New-Fake 'scummvm'
            $script:Copy = Join-Path $script:Tmp 'repo'
            New-Item -ItemType Directory -Path $script:Copy, (Join-Path $script:Copy 'subtitles') | Out-Null
            foreach ($folder in 'bin', 'scummvm', 'shader', 'dosbox') {
                Copy-Item -LiteralPath (Join-Path $script:Repo $folder) -Destination $script:Copy -Recurse
            }
            $script:FetchLog = Join-Path $script:Tmp 'fetch.log'
            Set-Content -LiteralPath (Join-Path (Join-Path $script:Copy 'subtitles') 'get-subtitles.ps1') -Value @(
                'param([string]$ExtrasDir)',
                "Add-Content -LiteralPath '$($script:FetchLog)' -Value `$ExtrasDir",
                "if (`$env:FETCH_FAILS -eq '1') { exit 1 }",
                "if (`$env:FETCH_FAILS -eq '2') { throw 'broken archive' }",
                "Set-Content -LiteralPath (Join-Path `$ExtrasDir 'subpatch.zfs') -Value 'patch'",
                'exit 0')
            $script:Declined = Join-Path (Join-Path $script:Roaming 'Zork Nemesis') 'subtitles-declined'
            $script:Question = 'Download the subtitle patch now?'
            # The picture is chosen already, so that only the question about the subtitles comes.
            $script:Picture = Join-Path (Join-Path $script:Roaming 'Zork Nemesis') 'picture'
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $script:Picture) | Out-Null
            Set-Content -LiteralPath $script:Picture -Value 'smooth'

            # Types <Answer> at the question; on-terminal.bash also stops a launcher that waits for ever (code 124).
            function Invoke-OnTerminal {
                param([string]$Answer, [string[]]$Arguments = @())
                $env:TYPE_ANSWER = $Answer
                $terminal = Join-Path $PSScriptRoot 'on-terminal.bash'
                $launcher = Join-Path (Join-Path $script:Copy 'bin') 'start-windows.ps1'
                $script:Output = (bash $terminal $script:Pwsh -NoProfile -File $launcher @Arguments 2>&1 | Out-String)
                $script:Code = $LASTEXITCODE
            }
        }

        AfterEach { $env:FETCH_FAILS = $env:TYPE_ANSWER = $env:TYPE_SECOND = $env:TYPE_EARLY = $env:STDERR_FILE = $null }

        It 'Enter downloads the patch into the extras folder, and this start already uses it' {
            $before = Get-FolderState $script:Game
            Invoke-OnTerminal ''
            $script:Code | Should -Be 0
            $script:Output | Should -BeLike "*$($script:Question)*"
            Get-Content -LiteralPath $script:FetchLog | Should -Be $script:Extras
            (Get-Content -LiteralPath (Join-Path $script:Tmp 'seen-scummvm.ini')) | Should -Contain "path=$($script:View)"
            $script:Declined | Should -Not -Exist
            Get-FolderState $script:Game | Should -Be $before
        }

        It 'remembers a no in the config folder and does not ask again' {
            Invoke-OnTerminal 'n'
            $script:Code | Should -Be 0
            $script:Output | Should -BeLike "*$($script:Question)*"
            $script:Output | Should -BeLike '*double-click subtitles\get-subtitles.bat*'
            $script:Declined | Should -Exist
            $script:Log | Should -Exist
            Invoke-OnTerminal ''
            $script:Output | Should -Not -BeLike "*$($script:Question)*"
            $script:FetchLog | Should -Not -Exist
        }

        It 'does not ask in a dry run' {
            Invoke-OnTerminal '' @('-DryRun')
            $script:Code | Should -Be 0
            $script:Output | Should -BeLike '*Runtime: scummvm*'
            $script:Output | Should -Not -BeLike "*$($script:Question)*"
        }

        It 'does not ask without a terminal' {
            $script:Output = ('' | & $script:Pwsh -NoProfile -File (Join-Path (Join-Path $script:Copy 'bin') 'start-windows.ps1') 2>&1 | Out-String)
            $LASTEXITCODE | Should -Be 0
            $script:Output | Should -Not -BeLike "*$($script:Question)*"
            $script:FetchLog | Should -Not -Exist
            $script:Declined | Should -Not -Exist
        }

        It 'does not ask or download when its messages go to a file, although keys work' {
            $env:STDERR_FILE = Join-Path $script:Tmp 'messages'
            Invoke-OnTerminal ''
            $script:Code | Should -Be 0
            $messages = Get-Content -Raw -LiteralPath $env:STDERR_FILE
            $messages | Should -BeLike '*the game starts without the subtitle patch*'
            $messages | Should -Not -BeLike "*$($script:Question)*"
            $script:Output | Should -Not -BeLike "*$($script:Question)*"
            $script:FetchLog | Should -Not -Exist
            $script:Declined | Should -Not -Exist
        }

        It 'asks for the picture after the subtitles, remembers it and does not ask again' {
            Remove-Item -LiteralPath $script:Picture
            $env:TYPE_SECOND = '2'
            Invoke-OnTerminal 'n'
            $script:Code | Should -Be 0
            $script:Output | Should -BeLike '*How should it look on your screen*'
            Get-Content -LiteralPath $script:Picture | Should -Be 'soft'
            Get-Content -LiteralPath (Join-Path $script:Tmp 'seen-scummvm.ini') | Should -Contain 'filtering=true'
            Get-Content -Raw -LiteralPath $script:Log | Should -Not -BeLike '*--shader*'
            Invoke-OnTerminal ''
            $script:Output | Should -Not -BeLike '*How should it look*'
        }

        It '-Picture asks again and wins over ZN_CRT' {
            Set-Content -LiteralPath $script:Declined -Value ''
            $env:ZN_CRT = '1'
            Invoke-OnTerminal '3' @('-Picture')
            $env:ZN_CRT = $null
            Get-Content -LiteralPath $script:Picture | Should -Be 'pixels'
            Get-Content -LiteralPath (Join-Path $script:Tmp 'seen-scummvm.ini') | Should -Contain 'filtering=false'
            Get-Content -Raw -LiteralPath $script:Log | Should -Not -BeLike '*--shader*'
        }

        It 'does not remember an unclear answer about the picture' {
            Set-Content -LiteralPath $script:Declined -Value ''
            Remove-Item -LiteralPath $script:Picture
            Invoke-OnTerminal '7'
            $script:Code | Should -Be 0
            $script:Picture | Should -Not -Exist
            Get-Content -Raw -LiteralPath $script:Log | Should -BeLike '*catmull-rom.glslp*'
        }

        It 'does not take an Enter pressed before the question for an answer' {
            $env:TYPE_EARLY = '1'
            Invoke-OnTerminal 'n'
            $script:Code | Should -Be 0
            $script:Output | Should -BeLike "*$($script:Question)*"
            $script:FetchLog | Should -Not -Exist
            $script:Declined | Should -Exist
        }

        It 'starts the game after a failed download (<Kind>) and remembers nothing' -ForEach @(
            @{ Kind = 'exit code'; Mode = '1' }, @{ Kind = 'exception'; Mode = '2' }) {
            $env:FETCH_FAILS = $Mode
            Invoke-OnTerminal 'y'
            $script:Code | Should -Be 0
            $script:FetchLog | Should -Exist
            (Get-Content -LiteralPath (Join-Path $script:Tmp 'seen-scummvm.ini')) | Should -Contain "path=$($script:Game)"
            $script:Declined | Should -Not -Exist
        }

        It 'an unclear answer downloads nothing and is not remembered' {
            Invoke-OnTerminal 'maybe'
            $script:Code | Should -Be 0
            $script:FetchLog | Should -Not -Exist
            $script:Declined | Should -Not -Exist
        }
    }

    Context 'View folder safety' {
        BeforeEach {
            # A game folder with content and a data folder next to it, as the launcher sees them.
            $script:Precious = Join-Path $script:Game 'Data'
            New-Item -ItemType Directory -Force -Path $script:Precious | Out-Null
            Set-Content -LiteralPath (Join-Path $script:Precious 'a.txt') -Value 'keep'
            Set-Content -LiteralPath (Join-Path $script:Game 'znemesis.zfs') -Value 'keep'
            $script:DataDir = Join-Path $script:Tmp 'data'
            New-Item -ItemType Directory -Force -Path $script:DataDir | Out-Null
            $script:ViewPath = Join-Path $script:DataDir 'view'
            $script:ExtrasPath = Join-Path $script:DataDir 'extras'
            New-Item -ItemType Directory -Force -Path $script:ExtrasPath | Out-Null
            Set-Content -LiteralPath (Join-Path $script:ExtrasPath 'subpatch.zfs') -Value 'patch'
            $script:GameBefore = Get-FolderState $script:Game
        }

        It 'cleanup removes only the link when the view folder itself is a link to the game folder' {
            New-Item -ItemType SymbolicLink -Path $script:ViewPath -Value $script:Game | Out-Null
            Invoke-ViewCleanup $script:ViewPath
            $script:ViewPath | Should -Not -Exist
            Get-FolderState $script:Game | Should -Be $script:GameBefore
        }

        It 'cleanup does not follow a link inside the view folder into the game folder' {
            New-Item -ItemType Directory -Path $script:ViewPath | Out-Null
            New-Item -ItemType SymbolicLink -Path (Join-Path $script:ViewPath 'Data') -Value $script:Precious | Out-Null
            New-Item -ItemType SymbolicLink -Path (Join-Path $script:ViewPath 'znemesis.zfs') -Value (Join-Path $script:Game 'znemesis.zfs') | Out-Null
            Invoke-ViewCleanup $script:ViewPath
            $script:ViewPath | Should -Not -Exist
            Get-FolderState $script:Game | Should -Be $script:GameBefore
        }

        It 'a view folder not named view is neither cleaned nor built' {
            $other = Join-Path $script:DataDir 'notview'
            New-Item -ItemType Directory -Path $other | Out-Null
            Set-Content -LiteralPath (Join-Path $other 'precious') -Value 'keep'
            { Invoke-ViewBuild -Folder $other -Game $script:Game -ExtrasDir $script:ExtrasPath } | Should -Throw '*Unexpected view folder name*'
            (Join-Path $other 'precious') | Should -Exist
            Get-FolderState $script:Game | Should -Be $script:GameBefore
        }

        It 'an extras file named like a folder in the game addon is linked in the view, not in the game folder' {
            $gameAddon = Join-Path $script:Game 'addon'
            New-Item -ItemType Directory -Path (Join-Path $gameAddon 'subpatch.zfs') | Out-Null
            Set-Content -LiteralPath (Join-Path (Join-Path $gameAddon 'subpatch.zfs') 'inner') -Value 'keep'
            $before = Get-FolderState $script:Game
            Invoke-ViewBuild -Folder $script:ViewPath -Game $script:Game -ExtrasDir $script:ExtrasPath
            Get-FolderState $script:Game | Should -Be $before
            Get-Content -LiteralPath (Join-Path (Join-Path $script:ViewPath 'addon') 'subpatch.zfs') | Should -Be 'patch'
        }

        It 'a game entry ADDON is not linked next to or inside the view addon folder' {
            New-Item -ItemType Directory -Path (Join-Path $script:Game 'ADDON') | Out-Null
            Invoke-ViewBuild -Folder $script:ViewPath -Game $script:Game -ExtrasDir $script:ExtrasPath
            @(Get-ChildItem -LiteralPath $script:ViewPath -Recurse -Force | Where-Object { $_.Name -ceq 'ADDON' }) | Should -BeNullOrEmpty
        }

        It 'resolves a link in the data folder, so a data folder inside the game folder is refused' {
            $linked = Join-Path $script:Tmp 'linked'
            New-Item -ItemType SymbolicLink -Path $linked -Value $script:Game | Out-Null
            Resolve-PhysicalPath (Join-Path (Join-Path $linked 'sub') 'view') | Should -Be (Join-Path (Join-Path (Resolve-PhysicalPath $script:Game) 'sub') 'view')
            $env:ZN_GAME_DIR = $script:Game
            $env:LOCALAPPDATA = $linked
            New-Fake 'scummvm'
            Invoke-Start @('-DryRun')
            $script:Code | Should -Be 3
            $script:Output | Should -BeLike '*inside the game folder*'
            Get-FolderState $script:Game | Should -Be $script:GameBefore
        }
    }

    Context 'Launcher files' {
        It 'start-windows.bat calls the PowerShell script with all arguments' {
            $bat = Get-Content -LiteralPath (Join-Path (Join-Path $script:Repo 'bin') 'start-windows.bat') -Raw
            $bat | Should -Match 'start-windows\.ps1'
            $bat | Should -Match '%\*'
            $bat | Should -Match '-ExecutionPolicy Bypass'
        }

        It 'start-windows.bat keeps the exit code before pause, also a negative one' {
            $bat = Get-Content -LiteralPath (Join-Path (Join-Path $script:Repo 'bin') 'start-windows.bat') -Raw
            $bat | Should -Match '-File "%~dp0start-windows\.ps1" %\*\r?\nset code=%errorlevel%\r?\nif not "%code%"=="0" pause\r?\nexit /b %code%'
        }

        It 'get-subtitles.bat calls the PowerShell script and keeps the window open' {
            $bat = Get-Content -LiteralPath (Join-Path (Join-Path $script:Repo 'subtitles') 'get-subtitles.bat') -Raw
            $bat | Should -Match '-ExecutionPolicy Bypass -File "%~dp0get-subtitles\.ps1" %\*'
            $bat | Should -Match '(?m)^pause\r?$'
            $bat | Should -Match 'exit /b %code%'
        }

        It 'contains no owner-specific path or user name' {
            $name = 'sn' + 'u'
            $hits = Get-ChildItem -LiteralPath (Join-Path $script:Repo 'bin'), $PSScriptRoot -Recurse -File |
                Select-String -Pattern $name -SimpleMatch
            $hits | Should -BeNullOrEmpty
        }
    }
}
