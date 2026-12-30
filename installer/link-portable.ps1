param(
    [Parameter(Mandatory = $true)][string]$StaticLib,
    [Parameter(Mandatory = $true)][string]$OutExe,
    [Parameter(Mandatory = $true)][string]$FpcPath,
    [Parameter(Mandatory = $true)][string]$FpcCfgDir
)

$ErrorActionPreference = "Stop"

$NativeRoot = Split-Path -Parent $PSScriptRoot
$FpcBinDir  = Split-Path -Parent $FpcPath
$ArPath     = Join-Path $FpcBinDir "x86_64-win64-ar.exe"
$AsPath     = Join-Path $FpcBinDir "x86_64-win64-as.exe"
$LdPath     = Join-Path $FpcBinDir "x86_64-win64-ld.exe"
$NmPath     = Join-Path $FpcBinDir "x86_64-win64-nm.exe"
$Objcopy    = Join-Path $FpcBinDir "x86_64-win64-objcopy.exe"
$Windres    = Join-Path $FpcBinDir "x86_64-win64-windres.exe"

foreach ($tool in @($FpcPath, $ArPath, $AsPath, $LdPath, $NmPath, $Objcopy, $Windres)) {
    if (-not (Test-Path $tool)) {
        throw "Required FPC 3.2.4 x86_64-win64 tool not found: $tool"
    }
}
if (-not (Test-Path $StaticLib)) {
    throw "Zig static portable archive not found: $StaticLib"
}

$WorkDir  = Join-Path $NativeRoot ".zig-cache\fpc-portable-out"
$UnitsDir = Join-Path $NativeRoot ".zig-cache\fpc-portable-units"
$ObjDir   = Join-Path $WorkDir "ui-objs"

foreach ($d in @($WorkDir, $UnitsDir)) {
    New-Item -ItemType Directory -Force -Path $d | Out-Null
}
if (Test-Path $ObjDir) {
    Remove-Item -Recurse -Force $ObjDir
}
New-Item -ItemType Directory -Force -Path $ObjDir | Out-Null

if (-not ("GhArRepacker" -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.IO;
using System.Text;
public static class GhArRepacker {
    public static int UnpackUnique(string libPath, string outDir) {
        byte[] data = File.ReadAllBytes(libPath);
        if (data.Length < 8 || Encoding.ASCII.GetString(data, 0, 8) != "!<arch>\n")
            throw new Exception("Not a valid ar archive: " + libPath);
        int pos = 8;
        int idx = 0;
        while (pos + 60 <= data.Length) {
            if ((pos & 1) != 0) pos++;
            if (pos + 60 > data.Length) break;
            string nameRaw = Encoding.ASCII.GetString(data, pos, 16).TrimEnd(' ');
            int size = int.Parse(Encoding.ASCII.GetString(data, pos + 48, 10).Trim());
            int dataStart = pos + 60;
            if (nameRaw != "/" && nameRaw != "/SYM64/" && nameRaw != "//" && size > 0) {
                idx++;
                string outFile = Path.Combine(outDir, string.Format("m{0:D4}.o", idx));
                using (var fs = File.Create(outFile)) fs.Write(data, dataStart, size);
            }
            pos = dataStart + size;
        }
        return idx;
    }
}
"@
}

$objCount = [GhArRepacker]::UnpackUnique((Resolve-Path $StaticLib).Path, $ObjDir)
if ($objCount -le 0) {
    throw "No object members extracted from $StaticLib"
}

$GnuUiArchive = Join-Path $WorkDir "libgekkahima_portable_ui.a"
if (Test-Path $GnuUiArchive) { Remove-Item $GnuUiArchive -Force }

$CompilerRtArchive = $null
$ArchiveObjs = @()
$RtObjs = @()
Push-Location $ObjDir
try {
    foreach ($f in (Get-ChildItem -Filter "*.o" | Sort-Object Name)) {
        $nmLines = & $NmPath --defined-only $f.Name 2>$null
        $redefs = @()
        $seen = @{}
        foreach ($line in $nmLines) {
            if ($line -match '\sT\s+(\.weak\.([^.\s]+)\.default)$') {
                $weakFull = $matches[1]
                $targetSym = $matches[2]
                if ($targetSym -notin @("memcpy","memmove","memset","memcmp","strlen","bcmp")) {
                    if (-not $seen.ContainsKey($weakFull)) {
                        $seen[$weakFull] = $true
                        $redefs += ("{0} {1}" -f $weakFull, $targetSym)
                    }
                }
            }
        }
        if ($redefs.Count -gt 0) {
            $redefFile = Join-Path $ObjDir ($f.BaseName + ".redef")
            Set-Content -Path $redefFile -Value $redefs -Encoding ASCII
            $cleanObj = $f.BaseName + "_rt.o"
            & $Objcopy -R .drectve ("--redefine-syms=" + $redefFile) $f.Name $cleanObj
            if ($LASTEXITCODE -ne 0) { throw "x86_64-win64-objcopy failed on $($f.Name)" }
            $RtObjs += $cleanObj
        } else {
            $ArchiveObjs += $f.Name
        }
    }
    & $ArPath rcs $GnuUiArchive $ArchiveObjs
    if ($LASTEXITCODE -ne 0) { throw "x86_64-win64-ar failed with exit code $LASTEXITCODE" }
    if ($RtObjs.Count -gt 0) {
        $CompilerRtArchive = Join-Path $WorkDir "libgekkahima_compiler_rt.a"
        if (Test-Path $CompilerRtArchive) { Remove-Item $CompilerRtArchive -Force }
        & $ArPath rcs $CompilerRtArchive $RtObjs
        if ($LASTEXITCODE -ne 0) { throw "x86_64-win64-ar (compiler_rt) failed with exit code $LASTEXITCODE" }
    }
} finally {
    Pop-Location
}

$AppRc   = Join-Path $NativeRoot "ui\app.rc"
$AppResO = Join-Path $WorkDir "app_res.o"
& $Windres -O coff --target=pe-x86-64 -I (Join-Path $NativeRoot "ui") $AppRc $AppResO
if ($LASTEXITCODE -ne 0) { throw "x86_64-win64-windres failed with exit code $LASTEXITCODE" }

Get-ChildItem $WorkDir -Filter "link*.res" -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue

Push-Location $WorkDir
try {
    & $FpcPath ("@{0}\fpc.cfg" -f $FpcCfgDir) `
        -Twin64 -Mobjfpc -Sh -Fcutf8 -O2 -s `
        -dGH_STATIC_SQLITE -dGH_STATIC_CORE `
        ("-FU{0}" -f $UnitsDir) `
        ("-FE{0}" -f $WorkDir) `
        ("-Fl{0}" -f $WorkDir) `
        ("-Fu{0}" -f (Join-Path $NativeRoot "core")) `
        "-oGekkaHimaLauncher_x64-portable.exe" `
        (Join-Path $NativeRoot "core\gekkahima_portable.lpr")
    if ($LASTEXITCODE -ne 0) { throw "ppcrossx64 failed with exit code $LASTEXITCODE" }
} finally {
    Pop-Location
}

Get-ChildItem $UnitsDir -Filter "*.s" -ErrorAction SilentlyContinue | ForEach-Object {
    $oPath = [IO.Path]::ChangeExtension($_.FullName, ".o")
    & $AsPath --64 -o $oPath $_.FullName
    if ($LASTEXITCODE -ne 0) { throw "x86_64-win64-as failed on $($_.Name) with exit code $LASTEXITCODE" }
    Remove-Item $_.FullName -Force -ErrorAction SilentlyContinue
}

$ResFile = Get-ChildItem $WorkDir -Filter "link*.res" | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $ResFile) {
    throw "FPC did not emit link*.res in $WorkDir"
}

$resText = Get-Content $ResFile.FullName -Raw
$resFixed = $resText `
    -replace '\*\(\.pdata\)', 'KEEP(*(.pdata .pdata.*))' `
    -replace '(\.pdata\s+BLOCK\(__section_alignment__\)\s*:\s*\{)', ".xdata BLOCK(__section_alignment__) : { KEEP(*(.xdata .xdata.*)) }`r`n  `$1" `
    -replace '(?s)\.rsrc\s+BLOCK\(__section_alignment__\)\s*:\s*\{[^}]*\}', '' `
    -replace '(\.idata\s+BLOCK\(__section_alignment__\)\s*:\s*\{)', ".rsrc BLOCK(__section_alignment__) : { *(.rsrc) *(SORT(.rsrc`$*)) }`r`n  `$1"
$FixedResPath = Join-Path $WorkDir "link_portable.res"
Set-Content -Path $FixedResPath -Value $resFixed -Encoding ASCII

$OutExeFull = if ([IO.Path]::IsPathRooted($OutExe)) { $OutExe } else { Join-Path $NativeRoot $OutExe }
$OutDir = Split-Path -Parent $OutExeFull
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
if (Test-Path $OutExeFull) { Remove-Item $OutExeFull -Force }

$Sys64Dir = if ([Environment]::Is64BitOperatingSystem -and ($LdPath -like "*i386-win32*")) {
    "C:\Windows\Sysnative"
} else {
    "C:\Windows\System32"
}

$RtGroupArgs = @()
if ($CompilerRtArchive) { $RtGroupArgs += $CompilerRtArchive }

$ldArgs = @(
    "-b", "pei-x86-64",
    "--subsystem", "windows",
    "--stack", "0x1000000",
    "--gc-sections",
    "--disable-auto-import",
    "-s",
    "--entry=_WinMainCRTStartup",
    "-o", $OutExeFull,
    "-T", $FixedResPath,
    $AppResO,
    "-L", $WorkDir,
    "-L", $Sys64Dir,
    "--start-group"
) + $RtGroupArgs + @(
    "-lucrtbase",
    "-ld3d11", "-ldxgi", "-ldcomp", "-ld2d1", "-ldwrite", "-lwindowscodecs",
    "-ldwmapi", "-lole32", "-lshell32", "-luser32", "-lgdi32", "-ladvapi32", "-lkernel32", "-lntdll",
    "--end-group"
)

& $LdPath @ldArgs
if ($LASTEXITCODE -ne 0) {
    throw "x86_64-win64-ld failed with exit code $LASTEXITCODE"
}
if (-not (Test-Path $OutExeFull)) {
    throw "Expected output executable missing: $OutExeFull"
}
