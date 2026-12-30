<#
.SYNOPSIS
    Packages GekkaHima Launcher native Windows x64 distributions:
      - Mode "installer": compiles Inno Setup 6 Setup.exe from zig-out\installed\
      - Mode "portable":  copies single-file zig-out\portable\GekkaHimaLauncher_x64-portable.exe to dist\
      - Mode "all":       produces both Setup.exe and single-file Portable .exe plus SHA256SUMS.txt
#>
param(
    [ValidateSet("installer", "portable", "all")]
    [string]$Mode = "all",
    [string]$Version = "0.1.6",
    [string]$InstalledDir = "",
    [string]$PortableDir = "",
    [string]$OutDir = "",
    [string]$IncludeConfig = "",
    [string]$IsccPath = ""
)

$ErrorActionPreference = "Stop"

$NativeRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($InstalledDir)) {
    $InstalledDir = Join-Path $NativeRoot "zig-out\installed"
}
if ([string]::IsNullOrWhiteSpace($PortableDir)) {
    $PortableDir = Join-Path $NativeRoot "zig-out\portable"
}
if ([string]::IsNullOrWhiteSpace($OutDir)) {
    $OutDir = Join-Path $NativeRoot "dist"
}

$ResolvedConfig = ""
if (-not [string]::IsNullOrWhiteSpace($IncludeConfig)) {
    if (-not (Test-Path $IncludeConfig)) {
        throw "Specified IncludeConfig path not found: $IncludeConfig"
    }
    $ResolvedConfig = (Resolve-Path $IncludeConfig).Path
} elseif ([string]::IsNullOrWhiteSpace($env:GEKKAHIMA_API_BASE_URL)) {
    Write-Warning "Neither -IncludeConfig nor GEKKAHIMA_API_BASE_URL was supplied. Packaged binaries will use placeholder https://api.gekkahima.com unless configured at runtime."
}

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

function Find-Iscc([string]$Explicit) {
    if (-not [string]::IsNullOrWhiteSpace($Explicit)) {
        if (Test-Path $Explicit) { return (Resolve-Path $Explicit).Path }
        throw "Explicit ISCC path not found: $Explicit"
    }
    $candidates = @(
        "C:\Program Files (x86)\Inno Setup 6\ISCC.exe",
        "C:\Program Files\Inno Setup 6\ISCC.exe",
        (Join-Path $env:LOCALAPPDATA "Programs\Inno Setup 6\ISCC.exe")
    )
    foreach ($c in $candidates) {
        if (Test-Path $c) { return $c }
    }
    $cmd = Get-Command iscc -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

function Get-Sha256Hex([string]$Path) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $fs = [System.IO.File]::OpenRead($Path)
        try {
            $hash = $sha.ComputeHash($fs)
            return ([System.BitConverter]::ToString($hash) -replace '-', '').ToLowerInvariant()
        } finally {
            $fs.Dispose()
        }
    } finally {
        $sha.Dispose()
    }
}

$Produced = @()

# ── 1. Inno Setup 6 x64 Installer (from modular zig-out\installed\) ───────────
if ($Mode -eq "installer" -or $Mode -eq "all") {
    $RequiredInstalled = @(
        "GekkaHimaLauncher.exe",
        "gekkahima_core.dll",
        "gekkahima_gfx.dll",
        "lua55.dll",
        "sqlite3.dll",
        "themes\fluent_dark.lua",
        "config\launcher.config.default.json",
        "licenses\THIRD_PARTY_NOTICES.txt"
    )
    foreach ($rel in $RequiredInstalled) {
        $full = Join-Path $InstalledDir $rel
        if (-not (Test-Path $full)) {
            throw "Required installed staging file missing: $full. Run 'zig build -Ddist=installed -Doptimize=ReleaseFast' first."
        }
    }

    $Iscc = Find-Iscc $IsccPath
    if (-not $Iscc) {
        throw "Inno Setup 6 (ISCC.exe) not found. Install Inno Setup 6 or pass -Discc=<path>."
    }

    $SetupExeName = "GekkaHimaLauncher_${Version}_x64-setup.exe"
    $SetupExePath = Join-Path $OutDir $SetupExeName
    $IssFile = Join-Path $PSScriptRoot "gekkahima_launcher.iss"

    $ResolvedInstalled = (Resolve-Path $InstalledDir).Path
    $ResolvedOutDir = (Resolve-Path $OutDir).Path

    $IsccArgs = @(
        "/Q",
        "/DAppVersion=$Version",
        "/DBinDir=$ResolvedInstalled",
        "/DOutputDirPath=$ResolvedOutDir"
    )
    if ($ResolvedConfig -ne "") {
        $IsccArgs += "/DConfigFile=$ResolvedConfig"
    }
    $IsccArgs += $IssFile

    Write-Host "[InnoSetup] Compiling $SetupExeName via $Iscc ..."
    & $Iscc @IsccArgs
    if ($LASTEXITCODE -ne 0) {
        throw "ISCC.exe failed with exit code $LASTEXITCODE"
    }
    Write-Host "[InnoSetup] Created $SetupExePath"
    $Produced += $SetupExePath
}

# ── 2. True Single-File Portable Executable (zero companion DLLs) ─────────────
if ($Mode -eq "portable" -or $Mode -eq "all") {
    $PortableSrc = Join-Path $PortableDir "GekkaHimaLauncher_x64-portable.exe"
    if (-not (Test-Path $PortableSrc)) {
        throw "Required single-file portable executable missing: $PortableSrc. Run 'zig build -Ddist=portable -Doptimize=ReleaseFast' first."
    }

    $PortableOutName = "GekkaHimaLauncher_${Version}_x64-portable.exe"
    $PortableOutPath = Join-Path $OutDir $PortableOutName
    Copy-Item $PortableSrc $PortableOutPath -Force
    Write-Host "[Portable] Created $PortableOutPath (single-file executable, zero companion DLLs)"
    $Produced += $PortableOutPath
}

# ── 3. Generate SHA256SUMS.txt ────────────────────────────────────────────────
if ($Produced.Count -gt 0) {
    $SumLines = @()
    foreach ($f in $Produced) {
        $SumLines += ("{0}  {1}" -f (Get-Sha256Hex $f), (Split-Path -Leaf $f))
    }
    $SumPath = Join-Path $OutDir "SHA256SUMS.txt"
    Set-Content -Path $SumPath -Value $SumLines -Encoding UTF8
    Write-Host "`n=== Release Artifacts Ready in $OutDir ==="
    Get-Item $Produced | Select-Object Name, Length | Format-Table -AutoSize
    Get-Content $SumPath
}
