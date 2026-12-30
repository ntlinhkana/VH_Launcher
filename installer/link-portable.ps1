<#
.SYNOPSIS
    Approach B single-file portable linker for GekkaHima Launcher (x86_64-win64).
    Takes Zig's static archive (UI + Direct2D/DComp + Lua 5.5.1 + SQLite 3.55.0 + CRT shim + compiler-rt),
    repacks it into GNU ar format, compiles the thin Free Pascal 3.2.4 GUI program (gekkahima_portable.lpr)
    with static SQLite & static core exports, merges .xdata/.pdata sections cleanly, embeds the app icon
    resource (ui/app.rc), and links into a single self-contained executable with ZERO companion DLLs.
#>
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

# 1. Repack LLVM/MSVC static archive (.lib) into GNU ar archive (.a) with unique short names
#    so FPC's x86_64-win64-ld.exe reads every COFF member cleanly without basename collisions.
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

# LLVM emits COFF weak externals in compiler_rt as ".weak.<sym>.default" + weak alias "<sym>"
# along with LLD-specific .drectve "-exclude-symbols:" directives. GNU ld 2.26 ignores those
# weak-external aliases and warns on .drectve. Normalize any compiler_rt object cleanly via
# objcopy (-R .drectve + promote .weak.<sym>.default -> <sym>) and pack into a separate static
# archive scanned AFTER libgekkahima_portable_ui.a so --gc-sections pulls only needed helpers.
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
                # Skip CRT/string functions already provided by ucrtbase.dll to avoid duplicate defs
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

# 2. Compile Win32 icon resource (ui/app.rc -> app_res.o) for native Windows Explorer/Taskbar icon
$AppRc   = Join-Path $NativeRoot "ui\app.rc"
$AppResO = Join-Path $WorkDir "app_res.o"
& $Windres -O coff --target=pe-x86-64 -I (Join-Path $NativeRoot "ui") $AppRc $AppResO
if ($LASTEXITCODE -ne 0) { throw "x86_64-win64-windres failed with exit code $LASTEXITCODE" }

# 3. Compile thin Free Pascal 3.2.4 GUI program (-dGH_STATIC_SQLITE -dGH_STATIC_CORE -s)
#    Clean previous link*.res files so we deterministically pick the fresh one.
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

# Assemble any pending .s files emitted by -s (program entry + any newly compiled units)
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

# 4. Patch FPC's linker script cleanly:
#    - Collapse .xdata.* and .pdata.* into single PE sections (keeps total PE sections <= 10)
#    - Place .rsrc BEFORE .idata (and include app_res.o in INPUT) so GNU ld 2.26 computes
#      SizeOfImage accurately across .rsrc instead of truncating SizeOfImage before .rsrc.
$resText = Get-Content $ResFile.FullName -Raw
$resFixed = $resText `
    -replace '\*\(\.pdata\)', 'KEEP(*(.pdata .pdata.*))' `
    -replace '(\.pdata\s+BLOCK\(__section_alignment__\)\s*:\s*\{)', ".xdata BLOCK(__section_alignment__) : { KEEP(*(.xdata .xdata.*)) }`r`n  `$1" `
    -replace '(?s)\.rsrc\s+BLOCK\(__section_alignment__\)\s*:\s*\{[^}]*\}', '' `
    -replace '(\.idata\s+BLOCK\(__section_alignment__\)\s*:\s*\{)', ".rsrc BLOCK(__section_alignment__) : { *(.rsrc) *(SORT(.rsrc`$*)) }`r`n  `$1"
$FixedResPath = Join-Path $WorkDir "link_portable.res"
Set-Content -Path $FixedResPath -Value $resFixed -Encoding ASCII

# 5. Final link with x86_64-win64-ld.exe:
#    - GUI subsystem (--subsystem windows) + FPC WinMain entry (_WinMainCRTStartup)
#    - --disable-auto-import guarantees ZERO broken __fu* IAT pseudo-relocations
#    - Uses C:\Windows\Sysnative (true 64-bit System32 from 32-bit WOW64 ld.exe) for pure Windows OS DLLs only
$OutExeFull = if ([IO.Path]::IsPathRooted($OutExe)) { $OutExe } else { Join-Path $NativeRoot $OutExe }
$OutDir = Split-Path -Parent $OutExeFull
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
if (Test-Path $OutExeFull) { Remove-Item $OutExeFull -Force }

# 32-bit WOW64 x86_64-win64-ld.exe (under i386-win32) sees real 64-bit OS DLLs via C:\Windows\Sysnative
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
