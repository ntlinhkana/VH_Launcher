const std = @import("std");

const lua_c_sources = [_][]const u8{
    // CORE_O
    "lapi.c",
    "lcode.c",
    "lctype.c",
    "ldebug.c",
    "ldo.c",
    "ldump.c",
    "lfunc.c",
    "lgc.c",
    "llex.c",
    "lmem.c",
    "lobject.c",
    "lopcodes.c",
    "lparser.c",
    "lstate.c",
    "lstring.c",
    "ltable.c",
    "ltm.c",
    "lundump.c",
    "lvm.c",
    "lzio.c",
    // LIB_O
    "lauxlib.c",
    "lbaselib.c",
    "lcorolib.c",
    "ldblib.c",
    "liolib.c",
    "lmathlib.c",
    "loadlib.c",
    "loslib.c",
    "lstrlib.c",
    "ltablib.c",
    "lutf8lib.c",
    "linit.c",
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = .{
            .cpu_arch = .x86_64,
            .os_tag = .windows,
            .abi = .gnu,
        },
    });
    const optimize = b.standardOptimizeOption(.{});

    const fpc_path = b.option(
        []const u8,
        "fpc",
        "Path to Free Pascal x86_64-win64 cross-compiler (ppcrossx64.exe)",
    ) orelse "C:\\FPC\\3.2.4\\bin\\i386-win32\\ppcrossx64.exe";

    const fpc_cfg_dir = b.option(
        []const u8,
        "fpc-cfg",
        "Directory containing fpc.cfg",
    ) orelse "C:\\FPC\\3.2.4\\bin\\i386-win32";

    // 1. Build Lua 5.5.1 as a static C library fetched via build.zig.zon.
    const lua_dep = b.dependency("lua", .{});
    const lua_src = lua_dep.path("src");

    const lua_mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    lua_mod.addIncludePath(lua_src);
    lua_mod.addCSourceFiles(.{
        .root = lua_src,
        .files = &lua_c_sources,
        .flags = &.{
            "-std=c99",
            "-O2",
            "-Wall",
            "-Wno-unused-parameter",
        },
    });

    const lua_lib = b.addLibrary(.{
        .name = "lua55",
        .linkage = .static,
        .root_module = lua_mod,
    });

    // 2. Build Free Pascal 3.2.4 x86_64-win64 core DLL (gekkahima_core.dll).
    const prep_fpc_dirs = b.addSystemCommand(&.{
        "cmd.exe",
        "/c",
        "if not exist .zig-cache\\fpc-core-units mkdir .zig-cache\\fpc-core-units & if not exist .zig-cache\\fpc-core-out mkdir .zig-cache\\fpc-core-out & if not exist .zig-cache\\fpc-test-units mkdir .zig-cache\\fpc-test-units & if not exist .zig-cache\\fpc-test-out mkdir .zig-cache\\fpc-test-out",
    });
    prep_fpc_dirs.setCwd(b.path("."));

    const fpc_core_cmd = b.addSystemCommand(&.{
        fpc_path,
        b.fmt("@{s}\\fpc.cfg", .{fpc_cfg_dir}),
        "-Twin64",
        "-Mobjfpc",
        "-Sh",
        "-Fcutf8",
        "-CX",
        "-XX",
        "-O2",
        "-Xs",
        "-FU.zig-cache/fpc-core-units",
        "-FE.zig-cache/fpc-core-out",
        "-Fucore",
        "-ogekkahima_core.dll",
        "core/gekkahima_core.lpr",
    });
    fpc_core_cmd.setCwd(b.path("."));
    fpc_core_cmd.has_side_effects = true;
    fpc_core_cmd.step.dependOn(&prep_fpc_dirs.step);

    const install_core_dll = b.addInstallBinFile(
        b.path(".zig-cache/fpc-core-out/gekkahima_core.dll"),
        "gekkahima_core.dll",
    );
    install_core_dll.step.dependOn(&fpc_core_cmd.step);

    // 3. Build native Windows GUI executable (Zig + Direct2D 1.1 + DirectComposition + DirectWrite + WIC + Lua 5.5.1).
    const app_mod = b.createModule(.{
        .root_source_file = b.path("ui/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    app_mod.linkLibrary(lua_lib);
    app_mod.addIncludePath(b.path("ui/gfx"));
    app_mod.addCSourceFile(.{
        .file = b.path("ui/gfx/d2d_backend.cpp"),
        .flags = &.{
            "-std=c++17",
            "-fno-exceptions",
            "-fno-rtti",
            "-O2",
            "-Wall",
            "-Wno-unused-parameter",
        },
    });
    app_mod.addWin32ResourceFile(.{
        .file = b.path("ui/app.rc"),
    });
    app_mod.addAnonymousImport("fluent_dark.lua", .{
        .root_source_file = b.path("themes/fluent_dark.lua"),
    });

    // Strictly built-in Windows OS system libraries (zero third-party DLLs!)
    const win_libs = [_][]const u8{
        "d3d11",
        "dxgi",
        "dcomp",
        "d2d1",
        "dwrite",
        "windowscodecs",
        "dwmapi",
        "ole32",
        "shell32",
        "user32",
        "gdi32",
        "advapi32",
    };
    for (win_libs) |lib_name| {
        app_mod.linkSystemLibrary(lib_name, .{});
    }

    const exe = b.addExecutable(.{
        .name = "gekkahima_launcher",
        .root_module = app_mod,
    });
    exe.subsystem = .windows;
    b.installArtifact(exe);
    b.getInstallStep().dependOn(&install_core_dll.step);

    // Copy themes/fluent_dark.lua alongside the built binaries for instant F5 live hot-reload.
    const install_theme = b.addInstallBinFile(
        b.path("themes/fluent_dark.lua"),
        "themes/fluent_dark.lua",
    );
    b.getInstallStep().dependOn(&install_theme.step);

    // 4. `zig build run` — launches the native GUI executable.
    const run_exe = b.addRunArtifact(exe);
    run_exe.step.dependOn(b.getInstallStep());
    const run_step = b.step("run", "Run the native GekkaHima Launcher executable");
    run_step.dependOn(&run_exe.step);

    const run_self_test = b.addRunArtifact(exe);
    run_self_test.addArg("--self-test");
    run_self_test.step.dependOn(b.getInstallStep());
    const self_test_step = b.step("self-test", "Run headless Direct2D/DirectComposition/Lua/FPC smoke test");
    self_test_step.dependOn(&run_self_test.step);

    // 5. `zig build test` — runs BOTH Zig tests (Spring + Lua 5.5.1 + DLL FFI) and FPC fcl-fpcunit tests.
    const test_mod = b.createModule(.{
        .root_source_file = b.path("ui/tests.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    test_mod.linkLibrary(lua_lib);
    test_mod.addAnonymousImport("fluent_dark.lua", .{
        .root_source_file = b.path("themes/fluent_dark.lua"),
    });

    const zig_tests = b.addTest(.{
        .root_module = test_mod,
    });
    const run_zig_tests = b.addRunArtifact(zig_tests);
    run_zig_tests.step.dependOn(&install_core_dll.step);

    const fpc_test_build = b.addSystemCommand(&.{
        fpc_path,
        b.fmt("@{s}\\fpc.cfg", .{fpc_cfg_dir}),
        "-Twin64",
        "-Mobjfpc",
        "-Sh",
        "-Fcutf8",
        "-O1",
        "-FU.zig-cache/fpc-test-units",
        "-FE.zig-cache/fpc-test-out",
        "-Fucore",
        "-ocore_tests.exe",
        "core/tests/core_tests.lpr",
    });
    fpc_test_build.setCwd(b.path("."));
    fpc_test_build.step.dependOn(&prep_fpc_dirs.step);

    const fpc_test_run = b.addSystemCommand(&.{
        ".zig-cache\\fpc-test-out\\core_tests.exe",
        "--all",
        "--format=plain",
    });
    fpc_test_run.setCwd(b.path("."));
    fpc_test_run.step.dependOn(&fpc_test_build.step);

    const test_step = b.step("test", "Run Zig (Spring + Lua + FFI) and Free Pascal (fpcunit) unit tests");
    test_step.dependOn(&run_zig_tests.step);
    test_step.dependOn(&fpc_test_run.step);

    // 6. `zig build package` — builds BOTH Inno Setup Installer (.exe) and Paired Portable (.zip + folder).
    const pkg_version = b.option(
        []const u8,
        "release-version",
        "Release version string for Inno Setup and Portable ZIP filenames (default: 0.1.6)",
    ) orelse "0.1.6";

    const pkg_cmd = b.addSystemCommand(&.{
        "powershell.exe",
        "-NoProfile",
        "-ExecutionPolicy",
        "Bypass",
        "-File",
        "installer\\package-release.ps1",
        "-Version",
        pkg_version,
    });
    pkg_cmd.setCwd(b.path("."));
    pkg_cmd.step.dependOn(b.getInstallStep());

    const package_step = b.step("package", "Build Inno Setup x64 installer (.exe) alongside paired portable (.zip)");
    package_step.dependOn(&pkg_cmd.step);
}
