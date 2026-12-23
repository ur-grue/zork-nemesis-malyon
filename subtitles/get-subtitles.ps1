# Downloads the Zork Nemesis subtitle patch (subpatch.zfs and companion files)
# into an extras folder outside the repository and outside the game folder.
# Usage: get-subtitles.ps1 [-ExtrasDir <folder>] [-Help]
# The launcher links the files into a per-start view folder for ScummVM.
[CmdletBinding()]
param(
    [string]$ExtrasDir = "$env:LOCALAPPDATA\Zork Nemesis\extras",
    [switch]$Help
)

$ErrorActionPreference = 'Stop'

# A folder name that starts with a dash is a mistyped option, never a place for the files.
if ($Help -or $ExtrasDir.StartsWith('-')) {
    $isHelp = $Help -or $ExtrasDir -eq '--help'
    if (-not $isHelp) { Write-Host "Unknown option: $ExtrasDir" }
    Write-Host 'Download the subtitle patch for Zork Nemesis.'
    Write-Host 'Usage: get-subtitles.ps1 [-ExtrasDir <folder>]'
    Write-Host "Default extras folder: $env:LOCALAPPDATA\Zork Nemesis\extras"
    if ($isHelp) { exit 0 }
    exit 2
}

$ZipUrl = 'https://web.archive.org/web/20260212100732id_/https://www.thezorklibrary.com/installguides/znpatch.zip'
$ZipSha256 = '98a5fdd765ab1306900bbb967fdeae695b00e61d79f57bcee497d893c3b6937d'
$ZfsSha256 = '6bac79f91f86e61002eb4170e43731b07d9957b690ca77fa431df8d740af8e54'
$DownloadRetries = 3
$DownloadTimeoutSeconds = 120
$MaxRedirects = 5
$RetryPauseSeconds = 2
# Every file of znpatch/Addon/ with its SHA-256. Only these files are extracted and copied.
$AddonSha256 = [ordered]@{
    'subpatch.zfs' = '6bac79f91f86e61002eb4170e43731b07d9957b690ca77fa431df8d740af8e54'
    'tj4eh1sc.raw' = '5f1dfe981326553e33b3854dad08d337a02918b6268d8d02eb30544ad3ecf594'
    'tj4eh2sc.raw' = '5f1dfe981326553e33b3854dad08d337a02918b6268d8d02eb30544ad3ecf594'
    'tj4eh3sc.raw' = '5f1dfe981326553e33b3854dad08d337a02918b6268d8d02eb30544ad3ecf594'
    'tj4eh4sc.raw' = '5f1dfe981326553e33b3854dad08d337a02918b6268d8d02eb30544ad3ecf594'
    'tj4eh5sc.raw' = '5f1dfe981326553e33b3854dad08d337a02918b6268d8d02eb30544ad3ecf594'
    'tj4eh6sc.raw' = '5f1dfe981326553e33b3854dad08d337a02918b6268d8d02eb30544ad3ecf594'
    'tj4eh7sc.raw' = '5f1dfe981326553e33b3854dad08d337a02918b6268d8d02eb30544ad3ecf594'
    'TL1EQ2TC.RAW' = '3cc70fe8a0340613a06e2923862ddd1a4dd663e83f4928a7b3d8e27f37f602ad'
}

function Get-Sha256([string]$Path) {
    (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant()
}

# Extracts only the files directly in znpatch/Addon/ and returns their paths. An entry there with a
# folder part, '..' or an unusual name stops the extraction (Expand-Archive in Windows PowerShell 5.1
# would follow '..\'); everything else in the archive is never written.
function Expand-AddonEntry {
    param([string]$Zip, [string]$Destination)
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $prefix = 'znpatch/Addon/'
    $archive = [System.IO.Compression.ZipFile]::OpenRead($Zip)
    try {
        $paths = @()
        foreach ($entry in $archive.Entries) {
            $name = $entry.FullName.Replace('\', '/')
            if (-not $name.StartsWith($prefix, [System.StringComparison]::Ordinal)) { continue }
            $leaf = $name.Substring($prefix.Length)
            if ($leaf -eq '') { continue }
            if ($leaf -notmatch '^[A-Za-z0-9_-][A-Za-z0-9._-]*$') { throw "Unexpected entry in the patch archive: $($entry.FullName)" }
            $target = Join-Path $Destination $leaf
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $target, $true)
            $paths += $target
        }
        return $paths
    }
    finally {
        $archive.Dispose()
    }
}

# True if the folder holds exactly the expected files with their checksums; names each problem.
function Test-AddonFile {
    param([string]$Folder, [System.Collections.IDictionary]$Expected)
    $ok = $true
    foreach ($item in Get-ChildItem -LiteralPath $Folder -Force) {
        if ($item.PSIsContainer -or -not $Expected.Contains($item.Name)) {
            Write-Host "$($item.Name): not part of the patch"
            $ok = $false
        }
    }
    foreach ($name in $Expected.Keys) {
        $file = Join-Path $Folder $name
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
            Write-Host "$($name): missing"
            $ok = $false
        } elseif ((Get-Sha256 $file) -ne $Expected[$name]) {
            Write-Host "$($name): checksum does not match"
            $ok = $false
        }
    }
    return $ok
}

# True if every patch file is in the folder with its checksum; other files there do not matter.
function Test-PatchInstalled {
    param([string]$Folder, [System.Collections.IDictionary]$Expected)
    foreach ($name in $Expected.Keys) {
        $file = Join-Path $Folder $name
        if (-not (Test-Path -LiteralPath $file -PathType Leaf) -or (Get-Sha256 $file) -ne $Expected[$name]) { return $false }
    }
    return $true
}

# A client that does not follow redirects itself; Save-HttpsFile checks every address first.
function New-DownloadClient {
    Add-Type -AssemblyName System.Net.Http
    $handler = New-Object System.Net.Http.HttpClientHandler
    $handler.AllowAutoRedirect = $false
    return New-Object System.Net.Http.HttpClient($handler)
}

# One request.
function Get-HttpResponse {
    param([System.Net.Http.HttpClient]$Client, [uri]$Uri)
    return $Client.GetAsync($Uri).GetAwaiter().GetResult()
}

# Saves <Uri> to <File>, https only, also after a redirect (Invoke-WebRequest in Windows PowerShell 5.1
# follows one to plain http). The checksum is the real guard, this keeps plain http out.
function Save-HttpsFile {
    param([uri]$Uri, [string]$File)
    $client = New-DownloadClient
    $client.Timeout = [TimeSpan]::FromSeconds($DownloadTimeoutSeconds)
    try {
        $current = $Uri
        for ($redirect = 0; $redirect -le $MaxRedirects; $redirect++) {
            if ($current.Scheme -ne 'https') { throw "Refused a plain http address: $current" }
            $response = Get-HttpResponse $client $current
            $status = [int]$response.StatusCode
            if ($status -ge 300 -and $status -lt 400 -and $response.Headers.Location) {
                $current = New-Object System.Uri($current, $response.Headers.Location)
                continue
            }
            if (-not $response.IsSuccessStatusCode) { throw "The server answered with HTTP $status." }
            [System.IO.File]::WriteAllBytes($File, $response.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult())
            return
        }
        throw 'Too many redirects.'
    }
    finally {
        $client.Dispose()
    }
}

# Downloads <Uri> to <File>, with a pause between the attempts. Returns $true, or $false after the last one.
function Save-PatchArchive {
    param([string]$Uri, [string]$File, [int]$Retries)
    for ($attempt = 1; $attempt -le $Retries; $attempt++) {
        if ($attempt -gt 1) { Start-Sleep -Seconds $RetryPauseSeconds }
        try {
            Save-HttpsFile -Uri $Uri -File $File
            return $true
        }
        catch {
            Write-Host "Download attempt $attempt of $Retries failed: $($_.Exception.GetBaseException().Message)"
        }
    }
    Write-Host 'Check your internet connection, then try again.'
    return $false
}

function Write-ManualStep {
    Write-Host @"
Automatic download failed. Manual steps:
  1. Download the ZIP: $ZipUrl
     (original: https://www.thezorklibrary.com/installguides/znpatch.zip)
  2. SHA-256 of the ZIP must be: $ZipSha256
  3. Copy every file from znpatch/Addon/ into the extras folder:
     $ExtrasDir
  4. subpatch.zfs must have SHA-256 $ZfsSha256
"@
}

if (Test-PatchInstalled -Folder $ExtrasDir -Expected $AddonSha256) {
    Write-Host "Subtitle patch is already in: $ExtrasDir"
    exit 0
}

$work = Join-Path ([System.IO.Path]::GetTempPath()) ([System.Guid]::NewGuid().ToString())
New-Item -ItemType Directory -Path $work | Out-Null

try {
    $zip = Join-Path $work 'znpatch.zip'
    Write-Host 'Downloading the subtitle patch ...'
    if (-not (Save-PatchArchive -Uri $ZipUrl -File $zip -Retries $DownloadRetries)) {
        Write-ManualStep
        exit 1
    }

    if ((Get-Sha256 $zip) -ne $ZipSha256) {
        Write-Host 'ZIP checksum does not match, aborting.'
        Write-ManualStep
        exit 1
    }

    $addon = Join-Path $work 'addon'
    New-Item -ItemType Directory -Path $addon | Out-Null
    Expand-AddonEntry -Zip $zip -Destination $addon | Out-Null
    if (-not (Test-AddonFile -Folder $addon -Expected $AddonSha256)) {
        Write-Host 'The patch files do not match the expected checksums, aborting.'
        exit 1
    }

    New-Item -ItemType Directory -Path $ExtrasDir -Force | Out-Null
    Copy-Item -Path (Join-Path $addon '*') -Destination $ExtrasDir -Force
    Write-Host "Subtitle patch installed in: $ExtrasDir"
}
finally {
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}
