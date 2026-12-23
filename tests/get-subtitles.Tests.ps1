# Pester tests for subtitles/get-subtitles.ps1 without network: the archive and checksum helpers are
# lifted out of the syntax tree and tested on their own with a small archive built here.

BeforeAll {
    $script:Repo = Split-Path -Parent $PSScriptRoot
    $script:Script = Join-Path (Join-Path $script:Repo 'subtitles') 'get-subtitles.ps1'
    $tree = [System.Management.Automation.Language.Parser]::ParseFile($script:Script, [ref]$null, [ref]$null)
    $helperNames = 'Get-Sha256', 'Expand-AddonEntry', 'Test-AddonFile', 'Save-PatchArchive', 'Save-HttpsFile', 'Get-HttpResponse', 'New-DownloadClient'
    $definitions = $tree.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $helperNames -contains $node.Name }, $true)
    foreach ($definition in $definitions) { . ([scriptblock]::Create($definition.Extent.Text)) }
    $assignment = $tree.FindAll({ param($node) $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and $node.Left.Extent.Text -eq '$AddonSha256' }, $true) | Select-Object -First 1
    $script:ScriptTable = & ([scriptblock]::Create($assignment.Right.Extent.Text))
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    Add-Type -AssemblyName System.Net.Http
    $script:MaxRedirects = 5
    $script:DownloadTimeoutSeconds = 30

    # An answer of the fake server. Usage: New-Answer <status> [-Location <address>] [-Body <text>]
    function New-Answer {
        param([int]$Status, [string]$Location, [string]$Body = '')
        $answer = New-Object System.Net.Http.HttpResponseMessage([System.Net.HttpStatusCode]$Status)
        if ($Location) { $answer.Headers.Location = New-Object System.Uri($Location, [System.UriKind]::RelativeOrAbsolute) }
        $answer.Content = New-Object System.Net.Http.StringContent($Body)
        return $answer
    }

    # Builds a ZIP with the given entries (name => text). Usage: New-TestZip <path> <hashtable>
    function New-TestZip {
        param([string]$Path, [System.Collections.IDictionary]$Entries)
        $stream = [System.IO.File]::Create($Path)
        $archive = New-Object System.IO.Compression.ZipArchive($stream, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            foreach ($name in $Entries.Keys) {
                $writer = New-Object System.IO.StreamWriter($archive.CreateEntry($name).Open())
                $writer.Write($Entries[$name])
                $writer.Dispose()
            }
        } finally { $archive.Dispose(); $stream.Dispose() }
    }
}

Describe 'get-subtitles.ps1' {
    BeforeEach {
        $script:Tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("zn-subs-" + [guid]::NewGuid().ToString('N'))
        $script:Out = Join-Path $script:Tmp 'out'
        New-Item -ItemType Directory -Force -Path $script:Out | Out-Null
        $script:Zip = Join-Path $script:Tmp 'test.zip'
    }

    AfterEach {
        Remove-Item -LiteralPath $script:Tmp -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'has a checksum for each of the nine patch files' {
        $script:ScriptTable.Count | Should -Be 9
        $script:ScriptTable['subpatch.zfs'] | Should -Be '6bac79f91f86e61002eb4170e43731b07d9957b690ca77fa431df8d740af8e54'
        $script:ScriptTable['TL1EQ2TC.RAW'] | Should -Be '3cc70fe8a0340613a06e2923862ddd1a4dd663e83f4928a7b3d8e27f37f602ad'
    }

    It 'names the reason of a failed download, waits between the attempts and suggests a check' {
        Mock Save-HttpsFile { throw 'No such host is known.' }
        Mock Start-Sleep { }
        $lines = @(Save-PatchArchive -Uri 'https://example.invalid/znpatch.zip' -File $script:Zip -Retries 3 6>&1)
        $lines[-1] | Should -BeFalse
        $text = $lines -join "`n"
        $text | Should -BeLike '*Download attempt 1 of 3 failed: No such host is known.*'
        $text | Should -BeLike '*Download attempt 3 of 3 failed: No such host is known.*'
        $text | Should -BeLike '*Check your internet connection*'
        Should -Invoke Start-Sleep -Times 2 -Exactly
    }

    It 'stops trying after a download that works' {
        Mock Save-HttpsFile { }
        Mock Start-Sleep { }
        Save-PatchArchive -Uri 'https://example.invalid/znpatch.zip' -File $script:Zip -Retries 3 | Should -BeTrue
        Should -Invoke Save-HttpsFile -Times 1 -Exactly
        Should -Invoke Start-Sleep -Times 0 -Exactly
    }

    It '<Option> shows the usage and downloads nothing' -ForEach @(
        @{ Option = '-Help'; Code = 0 }, @{ Option = '--help'; Code = 0 }, @{ Option = '-ExtrasDir:--nonsense'; Code = 2 }) {
        # Without a network route a download attempt would show up as a failure message.
        $proxy = $env:HTTPS_PROXY
        $env:HTTPS_PROXY = 'http://127.0.0.1:9'
        Push-Location $script:Tmp
        try {
            $text = (& (Get-Process -Id $PID).Path -NoProfile -File $script:Script $Option 2>&1 | Out-String)
            $LASTEXITCODE | Should -Be $Code
        } finally { Pop-Location; $env:HTTPS_PROXY = $proxy }
        $text | Should -BeLike '*Usage: get-subtitles.ps1*'
        $text | Should -Not -BeLike '*Download attempt*'
    }

    It 'extracts only the files directly in znpatch/Addon/' {
        New-TestZip $script:Zip ([ordered]@{
                'znpatch/Addon/a.raw'      = 'one'
                'znpatch/Install/SETUP.EXE' = 'setup'
                'znpatch/znemesis.exe'     = 'exe'
            })
        $paths = @(Expand-AddonEntry -Zip $script:Zip -Destination $script:Out)
        $paths.Count | Should -Be 1
        @(Get-ChildItem -LiteralPath $script:Out -Recurse -Force).Name | Should -Be @('a.raw')
        Get-Content -LiteralPath (Join-Path $script:Out 'a.raw') | Should -Be 'one'
    }

    It 'refuses an entry that climbs out of the folder or has a subfolder, and writes nothing outside' {
        foreach ($bad in 'znpatch/Addon/../evil.txt', 'znpatch/Addon/sub/b.raw', 'znpatch/Addon/..\evil.txt') {
            New-TestZip $script:Zip ([ordered]@{ $bad = 'bad' })
            { Expand-AddonEntry -Zip $script:Zip -Destination $script:Out } | Should -Throw '*Unexpected entry*'
            Remove-Item -LiteralPath $script:Zip
        }
        (Join-Path $script:Tmp 'evil.txt') | Should -Not -Exist
        @(Get-ChildItem -LiteralPath $script:Out -Recurse -Force) | Should -BeNullOrEmpty
    }

    It 'checks every file: right checksums pass; a wrong, missing or unknown file fails' {
        Set-Content -LiteralPath (Join-Path $script:Out 'a.raw') -Value 'one' -NoNewline
        Set-Content -LiteralPath (Join-Path $script:Out 'b.raw') -Value 'two' -NoNewline
        $expected = [ordered]@{ 'a.raw' = (Get-Sha256 (Join-Path $script:Out 'a.raw')); 'b.raw' = (Get-Sha256 (Join-Path $script:Out 'b.raw')) }
        Test-AddonFile -Folder $script:Out -Expected $expected | Should -BeTrue
        $wrong = [ordered]@{ 'a.raw' = $expected['a.raw']; 'b.raw' = $expected['a.raw'] }
        Test-AddonFile -Folder $script:Out -Expected $wrong | Should -BeFalse
        New-Item -ItemType File -Path (Join-Path $script:Out 'extra.exe') | Out-Null
        Test-AddonFile -Folder $script:Out -Expected $expected | Should -BeFalse
        Remove-Item -LiteralPath (Join-Path $script:Out 'extra.exe'), (Join-Path $script:Out 'b.raw')
        Test-AddonFile -Folder $script:Out -Expected $expected | Should -BeFalse
    }

    It 'follows a redirect to https, also a relative one, and saves the file' {
        $script:Asked = @()
        Mock Get-HttpResponse {
            $script:Asked += $Uri.AbsoluteUri
            if ($script:Asked.Count -eq 1) { return New-Answer 302 -Location 'https://two.invalid/a/b' }
            if ($script:Asked.Count -eq 2) { return New-Answer 301 -Location 'c.zip' }
            return New-Answer 200 -Body 'patch'
        }
        Save-HttpsFile -Uri 'https://one.invalid/znpatch.zip' -File $script:Zip
        $script:Asked | Should -Be @('https://one.invalid/znpatch.zip', 'https://two.invalid/a/b', 'https://two.invalid/a/c.zip')
        Get-Content -Raw -LiteralPath $script:Zip | Should -Be 'patch'
    }

    It 'never asks a plain http address, neither at the start nor after a redirect' {
        $script:Asked = @()
        Mock Get-HttpResponse { $script:Asked += $Uri.AbsoluteUri; return New-Answer 302 -Location 'http://plain.invalid/znpatch.zip' }
        { Save-HttpsFile -Uri 'https://one.invalid/znpatch.zip' -File $script:Zip } | Should -Throw '*plain http*'
        $script:Asked | Should -Be @('https://one.invalid/znpatch.zip')
        { Save-HttpsFile -Uri 'http://plain.invalid/znpatch.zip' -File $script:Zip } | Should -Throw '*plain http*'
        $script:Asked.Count | Should -Be 1
        $script:Zip | Should -Not -Exist
    }

    It 'gives up on an error status and on endless redirects, without a file' {
        Mock Get-HttpResponse { return New-Answer 404 }
        { Save-HttpsFile -Uri 'https://one.invalid/znpatch.zip' -File $script:Zip } | Should -Throw '*HTTP 404*'
        Mock Get-HttpResponse { return New-Answer 302 -Location 'https://one.invalid/again' }
        { Save-HttpsFile -Uri 'https://one.invalid/znpatch.zip' -File $script:Zip } | Should -Throw '*Too many redirects*'
        $script:Zip | Should -Not -Exist
    }

    It 'gets a redirect back as an answer instead of following it' {
        $port = Get-Random -Minimum 20000 -Maximum 60000
        $listener = New-Object System.Net.HttpListener
        $listener.Prefixes.Add("http://localhost:$port/")
        $listener.Start()
        $server = Start-ThreadJob {
            $context = ($using:listener).GetContext()
            $context.Response.StatusCode = 302
            $context.Response.RedirectLocation = 'http://localhost:9/elsewhere'
            $context.Response.Close()
        }
        $client = $null
        try {
            $client = New-DownloadClient
            $answer = Get-HttpResponse $client "http://localhost:$port/"
            [int]$answer.StatusCode | Should -Be 302
        } finally {
            if ($client) { $client.Dispose() }
            # Closing the listener first ends a job that still waits for a request.
            $listener.Close()
            Remove-Job $server -Force
        }
    }

    # The script runs from a copy whose checksums are those of small test files.
    It 'says "already in" only while every patch file is intact (<Damage>)' -ForEach @(
        @{ Damage = 'none' }, @{ Damage = 'companion missing' }, @{ Damage = 'companion changed' }) {
        $code = [System.IO.File]::ReadAllText($script:Script)
        $extrasDir = Join-Path $script:Tmp 'extras'
        New-Item -ItemType Directory -Path $extrasDir | Out-Null
        foreach ($name in $script:ScriptTable.Keys) {
            $file = Join-Path $extrasDir $name
            Set-Content -LiteralPath $file -Value $name -NoNewline
            $hash = Get-Sha256 $file
            if ($name -eq 'subpatch.zfs') { $code = $code.Replace($script:ScriptTable[$name], $hash) }
            else { $code = $code -replace "('$([regex]::Escape($name))'\s*=\s*')[0-9a-f]{64}", "`${1}$hash" }
        }
        $copy = Join-Path $script:Tmp 'get-subtitles.ps1'
        [System.IO.File]::WriteAllText($copy, $code)
        $companion = Join-Path $extrasDir 'tj4eh3sc.raw'
        if ($Damage -eq 'companion missing') { Remove-Item -LiteralPath $companion }
        if ($Damage -eq 'companion changed') { Set-Content -LiteralPath $companion -Value 'other' }
        $proxy = $env:HTTPS_PROXY
        $env:HTTPS_PROXY = 'http://127.0.0.1:9'
        try { $text = (& (Get-Process -Id $PID).Path -NoProfile -File $copy -ExtrasDir $extrasDir 2>&1 | Out-String) }
        finally { $env:HTTPS_PROXY = $proxy }
        if ($Damage -eq 'none') { $text | Should -BeLike '*already in*' }
        else { $text | Should -BeLike '*Downloading the subtitle patch*' }
    }
}
