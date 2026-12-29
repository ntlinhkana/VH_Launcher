<#
.SYNOPSIS
    Builds BOTH the Inno Setup Windows x64 Installer (.exe) and the Paired Portable Package (.zip + folder)
    for GekkaHima Launcher native client.

.PARAMETER Version
    Semver release version string (default: 0.1.6).

.PARAMETER BinDir
    Directory containing compiled gekkahima_launcher.exe, gekkahima_core.dll, and themes\fluent_dark.lua.

.PARAMETER OutDir
    Output directory for release artifacts (default: native\dist).

.PARAMETER IncludeConfig
    Optional path to a local launcher.config.json to bundle into local release packages (never committed to Git).

.PARAMETER IsccPath
    Optional explicit path to Inno Setup 6 ISCC.exe.
#>
param(
    [string]$Version = "0.1.6",
    [string]$BinDir = "",
    [string]$OutDir = "",
    [string]$IncludeConfig = "",
    [string]$IsccPath = ""
)

$ErrorActionPreference = "Stop"

$NativeRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($BinDir)) {
    $BinDir = Join-Path $NativeRoot "zig-out\bin"
}
if ([string]::IsNullOrWhiteSpace($OutDir)) {
    $OutDir = Join-Path $NativeRoot "dist"
}

$ExeSrc   = Join-Path $BinDir "gekkahima_launcher.exe"
$DllSrc   = Join-Path $BinDir "gekkahima_core.dll"
$ThemeSrc = Join-Path $BinDir "themes\fluent_dark.lua"

foreach ($req in @($ExeSrc, $DllSrc, $ThemeSrc)) {
    if (-not (Test-Path $req)) {
        throw "Required build artifact missing: $req. Run 'zig build -Doptimize=ReleaseSafe' first."
    }
}

# Resolve optional config file if explicitly provided
$ResolvedConfig = ""
if (-not [string]::IsNullOrWhiteSpace($IncludeConfig)) {
    if (-not (Test-Path $IncludeConfig)) {
        throw "Specified IncludeConfig path not found: $IncludeConfig"
    }
    $ResolvedConfig = (Resolve-Path $IncludeConfig).Path
}

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

# ── 1. Build Paired Portable Folder + ZIP (matches PORTABLE_ZIP_SUFFIX = '_x64-portable.zip') ──
$PortableStage = Join-Path $OutDir "portable"
if (Test-Path $PortableStage) {
    Remove-Item -Recurse -Force $PortableStage
}
New-Item -ItemType Directory -Force -Path (Join-Path $PortableStage "themes") | Out-Null

Copy-Item $ExeSrc   (Join-Path $PortableStage "gekkahima_launcher.exe") -Force
Copy-Item $DllSrc   (Join-Path $PortableStage "gekkahima_core.dll") -Force
Copy-Item $ThemeSrc (Join-Path $PortableStage "themes\fluent_dark.lua") -Force
Set-Content -Path (Join-Path $PortableStage "portable.marker") -Value "portable=true" -Encoding ASCII

if ($ResolvedConfig -ne "") {
    New-Item -ItemType Directory -Force -Path (Join-Path $PortableStage "config") | Out-Null
    Copy-Item $ResolvedConfig (Join-Path $PortableStage "config\launcher.config.json") -Force
}

$PortableZipName = "GekkaHimaLauncher_${Version}_x64-portable.zip"
$PortableZipPath = Join-Path $OutDir $PortableZipName
if (Test-Path $PortableZipPath) {
    Remove-Item -Force $PortableZipPath
}

Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::CreateFromDirectory(
    $PortableStage,
    $PortableZipPath,
    [System.IO.Compression.CompressionLevel]::Optimal,
    $false
)
Write-Host "[Portable] Created $PortableZipPath"

# ── 2. Compile Inno Setup 6 Installer (.exe) ──────────────────────────────────
function Find-Iscc([string]$Explicit) {
    if (-not [string]::IsNullOrWhiteSpace($Explicit) -and (Test-Path $Explicit)) {
        return (Resolve-Path $Explicit).Path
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

$Iscc = Find-Iscc $IsccPath
$SetupExeName = "GekkaHimaLauncher_${Version}_x64-setup.exe"
$SetupExePath = Join-Path $OutDir $SetupExeName

if (-not $Iscc) {
    throw "Inno Setup 6 (ISCC.exe) not found. Install via: winget install --id JRSoftware.InnoSetup --exact --source winget"
}

$IssFile = Join-Path $PSScriptRoot "gekkahima_launcher.iss"
$IsccArgs = @(
    "/Q",
    "/DAppVersion=$Version",
    "/DBinDir=$BinDir",
    "/DOutputDirPath=$OutDir"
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

# ── 3. Generate SHA256SUMS.txt ────────────────────────────────────────────────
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

$SumLines = @(
    ("{0}  {1}" -f (Get-Sha256Hex $SetupExePath), $SetupExeName),
    ("{0}  {1}" -f (Get-Sha256Hex $PortableZipPath), $PortableZipName)
)
$SumPath = Join-Path $OutDir "SHA256SUMS.txt"
Set-Content -Path $SumPath -Value $SumLines -Encoding UTF8

Write-Host "`n=== Release Artifacts Ready in $OutDir ==="
Get-Item $SetupExePath, $PortableZipPath, $SumPath |
    Select-Object Name, Length, @{N='KB';E={[math]::Round($_.Length/1KB,1)}} |
    Format-Table -AutoSize
Get-Content $SumPath
