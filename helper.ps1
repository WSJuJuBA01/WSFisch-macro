# WSFisch V3.2 launcher helper (called by start.cmd).
# Starts the AHK v1.1 script directly, bypassing the official AutoHotkeyUX launcher
# (whose cached installed-files.csv can point to a missing v1.1.37.02 exe and
# cause "Error: (2) Cannot find the specified file" at RunWithHandles).

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$scriptPath = Join-Path $root 'WSFisch-Macro-v3.2.ahk'

if (-not (Test-Path -LiteralPath $scriptPath -PathType Leaf)) {
    Write-Host "WSFisch-Macro-v3.2.ahk was not found next to this launcher." -ForegroundColor Red
    exit 1
}

function Test-AhkExe([string]$path) {
    if (-not $path -or -not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
    try {
        $vi = (Get-Item -LiteralPath $path).VersionInfo
        $ver = [string]$vi.FileVersion
        $desc = [string]$vi.FileDescription
        if ($ver -match '^1\.1\.' -and $desc -match '^AutoHotkey') {
            $clean = $ver -replace '[^0-9.].*$', ''
            $v = $null
            try { $v = [version]$clean } catch { $v = [version]'1.1.0.0' }
            return [pscustomobject]@{ Path = $path; Version = $v; Description = $desc }
        }
    } catch { }
    return $null
}

$paths = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
function Add-CandidatePath([string]$p) {
    if ($p) { [void]$paths.Add($p) }
}

$dirs = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
function Add-CandidateDir([string]$d) {
    if ($d) { [void]$dirs.Add($d) }
}

# Directories from the registry (AutoHotkey install entries and uninstall entries).
foreach ($rk in @('HKLM:\SOFTWARE\AutoHotkey', 'HKLM:\SOFTWARE\WOW6432Node\AutoHotkey', 'HKCU:\Software\AutoHotkey')) {
    try {
        $item = Get-ItemProperty -LiteralPath $rk -ErrorAction Stop
        if ($item.InstallDir) { Add-CandidateDir ([string]$item.InstallDir) }
    } catch { }
}
foreach ($uk in @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
)) {
    try {
        Get-ItemProperty $uk -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -match 'AutoHotkey' -and $_.InstallLocation } |
            ForEach-Object { Add-CandidateDir ([string]$_.InstallLocation) }
    } catch { }
}

# Common install folders.
if ($env:ProgramFiles) { Add-CandidateDir (Join-Path $env:ProgramFiles 'AutoHotkey') }
if (${env:ProgramFiles(x86)}) { Add-CandidateDir (Join-Path ${env:ProgramFiles(x86)} 'AutoHotkey') }
if ($env:LOCALAPPDATA) { Add-CandidateDir (Join-Path $env:LOCALAPPDATA 'Programs\AutoHotkey') }
if ($env:USERPROFILE) { Add-CandidateDir (Join-Path $env:USERPROFILE 'AutoHotkey') }
Add-CandidateDir $root
Add-CandidateDir (Join-Path $root 'AutoHotkey-v1.1.37.02')

# Paths listed in AutoHotkeyUX's installed-files.csv, but only if the files still exist.
$csvRoots = @()
if ($env:ProgramFiles) { $csvRoots += (Join-Path $env:ProgramFiles 'AutoHotkey') }
if (${env:ProgramFiles(x86)}) { $csvRoots += (Join-Path ${env:ProgramFiles(x86)} 'AutoHotkey') }
if ($env:LOCALAPPDATA) { $csvRoots += (Join-Path $env:LOCALAPPDATA 'Programs\AutoHotkey') }
foreach ($cr in $csvRoots) {
    if (-not $cr) { continue }
    $csv = Join-Path $cr 'UX\installed-files.csv'
    if (Test-Path -LiteralPath $csv -PathType Leaf) {
        try {
            Import-Csv -LiteralPath $csv | Where-Object {
                $_.Path -match 'AutoHotkey.*\.exe$' -and $_.Version -match '^1\.1\.'
            } | ForEach-Object {
                $full = if ([System.IO.Path]::IsPathRooted($_.Path)) { $_.Path } else { Join-Path $cr $_.Path }
                Add-CandidatePath $full
            }
        } catch { }
    }
}

# Scan the known AutoHotkey folders.
foreach ($d in $dirs) {
    if (-not (Test-Path -LiteralPath $d -PathType Container)) { continue }
    try {
        Get-ChildItem -LiteralPath $d -Filter 'AutoHotkey*.exe' -Recurse -File -ErrorAction SilentlyContinue |
            ForEach-Object { Add-CandidatePath $_.FullName }
    } catch { }
}

# Executables available in PATH.
foreach ($n in @('AutoHotkeyU64.exe', 'AutoHotkeyU32.exe', 'AutoHotkey.exe', 'AutoHotkeyA32.exe')) {
    try {
        $cmd = Get-Command $n -ErrorAction Stop
        Add-CandidatePath $cmd.Source
    } catch { }
}

$found = @()
foreach ($p in $paths) {
    $e = Test-AhkExe $p
    if ($e) { $found += $e }
}

$ahk = $found | Sort-Object `
    @{ Expression = {
        if ($_.Path -match '\\AutoHotkeyU64\.exe$' -and [Environment]::Is64BitOperatingSystem) { 0 }
        elseif ($_.Path -match '\\AutoHotkey(U32|A32)?\.exe$') { 1 }
        elseif ($_.Path -match '\\AutoHotkeyU64\.exe$') { 3 }
        else { 2 }
    } }, `
    @{ Expression = { $_.Version }; Descending = $true } | Select-Object -First 1

if (-not $ahk) {
    Write-Host "A working AutoHotkey v1.1 was not found on this PC." -ForegroundColor Yellow
    Write-Host "The AutoHotkeyUX launcher error usually means its cached list points to a removed v1.1.37.02 exe,"
    Write-Host "or AutoHotkey v1.1 is not installed."
    Write-Host ""
    $answer = Read-Host "Download portable AutoHotkey v1.1.37.02 into this folder now? [Y/n]"
    $noPattern = '^\s*(?:n|no|' + [char]0x43D + '|' + [char]0x43D + [char]0x435 + [char]0x442 + ')\s*$'
    if ($answer -match $noPattern) {
        Write-Host ""
        Write-Host "Install AutoHotkey v1.1 from https://www.autohotkey.com/download/ and run this launcher again."
        exit 1
    }
    try {
        $zip = Join-Path $env:TEMP 'AutoHotkey_1.1.37.02.zip'
        $dest = Join-Path $root 'AutoHotkey-v1.1.37.02'
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Write-Host "Downloading AutoHotkey v1.1.37.02..."
        Invoke-WebRequest -UseBasicParsing -Uri 'https://www.autohotkey.com/download/1.1/AutoHotkey_1.1.37.02.zip' -OutFile $zip
        if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
        Expand-Archive -LiteralPath $zip -DestinationPath $dest -Force
        Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
        Get-ChildItem -LiteralPath $dest -Filter 'AutoHotkey*.exe' -Recurse -File -ErrorAction SilentlyContinue |
            ForEach-Object { try { Unblock-File -LiteralPath $_.FullName } catch { } }
        Get-ChildItem -LiteralPath $dest -Filter 'AutoHotkey*.exe' -Recurse -File -ErrorAction SilentlyContinue |
            ForEach-Object {
                if (-not $ahk) {
                    $e = Test-AhkExe $_.FullName
                    if ($e) { $ahk = $e }
                }
            }
    } catch {
        Write-Host ("Could not download AutoHotkey v1.1.37.02: " + $_.Exception.Message) -ForegroundColor Red
        Write-Host "Install it manually from https://www.autohotkey.com/download/ and run this launcher again."
        exit 1
    }
    if (-not $ahk) {
        Write-Host "The downloaded archive did not contain a usable AutoHotkey v1.1 executable." -ForegroundColor Red
        exit 1
    }
}

Write-Host ("Starting WSFisch V3.2 with " + $ahk.Path)
Start-Process -FilePath $ahk.Path -ArgumentList ('"' + $scriptPath + '"') -WorkingDirectory $root
exit 0
