const std = @import("std");

const DistMode = enum {
    installed,
    portable,
};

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

// Strictly built-in Windows OS system libraries (zero external runtime DLLs)
const gfx_win_libs = [_][]const u8{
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

const shell_win_libs = [_][]const u8{
    "ole32",
    "user32",
    "gdi32",
};

const sqlite_dll_c_flags = [_][]const u8{
    "-std=c99",
    "-O2",
    "-DSQLITE_API=__declspec(dllexport)",
    "-DSQLITE_ENABLE_WAL",
    "-DSQLITE_THREADSAFE=1",
    "-DSQLITE_DQS=0",
    "-DSQLITE_DEFAULT_MEMSTATUS=0",
    "-DSQLITE_OMIT_DEPRECATED",
    "-DSQLITE_OMIT_LOAD_EXTENSION",
    "-DSQLITE_OMIT_PROGRESS_CALLBACK",
    "-DSQLITE_OMIT_SHARED_CACHE",
    "-DSQLITE_OMIT_TRACE",
    "-DSQLITE_OMIT_DECLTYPE",
    "-DSQLITE_OMIT_COMPLETE",
    "-DSQLITE_OMIT_EXPLAIN",
    "-DSQLITE_OMIT_AUTHORIZATION",
    "-DSQLITE_OMIT_JSON",
    "-Wno-unused-parameter",
    "-Wno-sign-compare",
    "-Wno-implicit-fallthrough",
};

const sqlite_static_c_flags = [_][]const u8{
    "-std=c99",
    "-O2",
    "-DSQLITE_ENABLE_WAL",
    "-DSQLITE_THREADSAFE=1",
    "-DSQLITE_DQS=0",
    "-DSQLITE_DEFAULT_MEMSTATUS=0",
    "-DSQLITE_OMIT_DEPRECATED",
    "-DSQLITE_OMIT_LOAD_EXTENSION",
    "-DSQLITE_OMIT_PROGRESS_CALLBACK",
    "-DSQLITE_OMIT_SHARED_CACHE",
    "-DSQLITE_OMIT_TRACE",
    "-DSQLITE_OMIT_DECLTYPE",
    "-DSQLITE_OMIT_COMPLETE",
    "-DSQLITE_OMIT_EXPLAIN",
    "-DSQLITE_OMIT_AUTHORIZATION",
    "-DSQLITE_OMIT_JSON",
    "-Wno-unused-parameter",
    "-Wno-sign-compare",
    "-Wno-implicit-fallthrough",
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

    const dist = b.option(
        DistMode,
        "dist",
        "Distribution layout: 'installed' (modular DLLs + assets -> zig-out/installed) or 'portable' (true single-file .exe -> zig-out/portable)",
    ) orelse .installed;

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

    const iscc_path = b.option(
        []const u8,
        "iscc",
        "Optional explicit path to Inno Setup 6 ISCC.exe",
    ) orelse "";

    const release_version = b.option(
        []const u8,
        "release-version",
        "Release version string for Inno Setup and Portable filenames (default: 0.1.6)",
    ) orelse "0.1.6";

    const include_config = b.option(
        []const u8,
        "config-file",
        "Optional path to a local launcher.config.json to embed & bundle at build time (never committed)",
    ) orelse "";

    const opt_api_base_url = b.option(
        []const u8,
        "api-base-url",
        "Optional compile-time default API base URL (falls back to GEKKAHIMA_API_BASE_URL env var)",
    );
    const opt_api_secret = b.option(
        []const u8,
        "api-secret",
        "Optional compile-time default API secret (falls back to GEKKAHIMA_API_SECRET env var)",
    );

    const resolved_api_base_url = std.mem.trim(u8, opt_api_base_url orelse (b.graph.environ_map.get("GEKKAHIMA_API_BASE_URL") orelse ""), " \t\r\n");
    const resolved_api_secret = std.mem.trim(u8, opt_api_secret orelse (b.graph.environ_map.get("GEKKAHIMA_API_SECRET") orelse ""), " \t\r\n");
    const api_base_url_buf = b.allocator.alloc(u8, resolved_api_base_url.len + 1) catch @panic("OOM");
    @memcpy(api_base_url_buf[0..resolved_api_base_url.len], resolved_api_base_url);
    api_base_url_buf[resolved_api_base_url.len] = 0;
    const api_base_url_z: [:0]const u8 = api_base_url_buf[0..resolved_api_base_url.len :0];

    const api_secret_buf = b.allocator.alloc(u8, resolved_api_secret.len + 1) catch @panic("OOM");
    @memcpy(api_secret_buf[0..resolved_api_secret.len], resolved_api_secret);
    api_secret_buf[resolved_api_secret.len] = 0;
    const api_secret_z: [:0]const u8 = api_secret_buf[0..resolved_api_secret.len :0];

    const cfg_wf = b.addWriteFiles();
    const embedded_cfg_path: std.Build.LazyPath = if (include_config.len > 0)
        cfg_wf.addCopyFile(.{ .cwd_relative = include_config }, "embedded_config.json")
    else
        cfg_wf.add("embedded_config.json", "");
    const empty_cfg_path = b.addWriteFiles().add("embedded_config.json", "");

    const installed_dir: std.Build.InstallDir = .{ .custom = "installed" };

    const app_build_options = b.addOptions();
    app_build_options.addOption(bool, "is_portable", dist == .portable);
    app_build_options.addOption(bool, "static_core", dist == .portable);
    app_build_options.addOption([]const u8, "dist_mode", if (dist == .portable) "portable" else "installed");
    app_build_options.addOption([:0]const u8, "api_base_url", api_base_url_z);
    app_build_options.addOption([:0]const u8, "api_secret", api_secret_z);
    app_build_options.addOption(bool, "has_embedded_config", include_config.len > 0 or resolved_api_base_url.len > 0);

    // Test options always use dynamic gekkahima_core.dll + sqlite3.dll and never embed production secrets
    const test_build_options = b.addOptions();
    test_build_options.addOption(bool, "is_portable", false);
    test_build_options.addOption(bool, "static_core", false);
    test_build_options.addOption([]const u8, "dist_mode", "installed");
    test_build_options.addOption([:0]const u8, "api_base_url", "");
    test_build_options.addOption([:0]const u8, "api_secret", "");
    test_build_options.addOption(bool, "has_embedded_config", false);

    const lua_dep = b.dependency("lua", .{});
    const lua_src = lua_dep.path("src");
    const sqlite_dep = b.dependency("sqlite3", .{});

    // ── Shared static Lua 5.5.1 (used by Zig unit tests) ──
    const lua_static_mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    lua_static_mod.addIncludePath(lua_src);
    lua_static_mod.addCSourceFiles(.{
        .root = lua_src,
        .files = &lua_c_sources,
        .flags = &.{
            "-std=c99",
            "-O2",
            "-Wall",
            "-Wno-unused-parameter",
        },
    });
    const lua_static_lib = b.addLibrary(.{
        .name = "lua55_static",
        .linkage = .static,
        .root_module = lua_static_mod,
    });

    // ── Shared sqlite3.dll (used by -Ddist=installed AND by unit tests) ──
    const sqlite_dll_mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    sqlite_dll_mod.addIncludePath(sqlite_dep.path("."));
    sqlite_dll_mod.addCSourceFile(.{
        .file = sqlite_dep.path("sqlite3.c"),
        .flags = &sqlite_dll_c_flags,
    });
    const sqlite_dll = b.addLibrary(.{
        .name = "sqlite3",
        .linkage = .dynamic,
        .root_module = sqlite_dll_mod,
    });
    const install_sqlite_dll = b.addInstallArtifact(sqlite_dll, .{
        .dest_dir = .{ .override = installed_dir },
        .implib_dir = .disabled,
        .pdb_dir = .disabled,
        .h_dir = .disabled,
    });

    // ── Shared Free Pascal 3.2.4 directory prep + gekkahima_core.dll (for installed & tests) ──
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

    const install_core_dll = b.addInstallFileWithDir(
        b.path(".zig-cache/fpc-core-out/gekkahima_core.dll"),
        installed_dir,
        "gekkahima_core.dll",
    );
    install_core_dll.step.dependOn(&fpc_core_cmd.step);

    // ── Distribution Build Branch: `installed` (modular) vs `portable` (Approach B single-file) ──
    var staged_exe_path: []const u8 = undefined;

    if (dist == .installed) {
        staged_exe_path = "zig-out\\installed\\GekkaHimaLauncher.exe";

        // 1. lua55.dll
        const lua_dll_mod = b.createModule(.{
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        lua_dll_mod.addIncludePath(lua_src);
        lua_dll_mod.addCSourceFiles(.{
            .root = lua_src,
            .files = &lua_c_sources,
            .flags = &.{
                "-std=c99",
                "-O2",
                "-DLUA_BUILD_AS_DLL",
                "-Wall",
                "-Wno-unused-parameter",
            },
        });
        const lua_dll = b.addLibrary(.{
            .name = "lua55",
            .linkage = .dynamic,
            .root_module = lua_dll_mod,
        });
        const install_lua_dll = b.addInstallArtifact(lua_dll, .{
            .dest_dir = .{ .override = installed_dir },
            .implib_dir = .disabled,
            .pdb_dir = .disabled,
            .h_dir = .disabled,
        });

        // 2. gekkahima_gfx.dll (C++17, -fno-exceptions -fno-rtti, zero libstdc++)
        const gfx_mod = b.createModule(.{
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .link_libcpp = false,
        });
        gfx_mod.addIncludePath(b.path("ui/gfx"));
        gfx_mod.addCSourceFile(.{
            .file = b.path("ui/gfx/d2d_backend.cpp"),
            .flags = &.{
                "-std=c++17",
                "-fno-exceptions",
                "-fno-rtti",
                "-DGH_GFX_BUILD_DLL",
                "-O2",
                "-Wall",
                "-Wno-unused-parameter",
            },
        });
        for (gfx_win_libs) |lib_name| {
            gfx_mod.linkSystemLibrary(lib_name, .{});
        }
        const gfx_dll = b.addLibrary(.{
            .name = "gekkahima_gfx",
            .linkage = .dynamic,
            .root_module = gfx_mod,
        });
        const install_gfx_dll = b.addInstallArtifact(gfx_dll, .{
            .dest_dir = .{ .override = installed_dir },
            .implib_dir = .disabled,
            .pdb_dir = .disabled,
            .h_dir = .disabled,
        });

        // 3. GekkaHimaLauncher.exe (Zig UI shell linking lua55.dll + gekkahima_gfx.dll)
        const app_mod = b.createModule(.{
            .root_source_file = b.path("ui/main.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .link_libcpp = false,
        });
        app_mod.addOptions("build_options", app_build_options);
        app_mod.addWin32ResourceFile(.{
            .file = b.path("ui/app.rc"),
        });
        app_mod.addAnonymousImport("fluent_dark.lua", .{
            .root_source_file = b.path("themes/fluent_dark.lua"),
        });
        app_mod.addAnonymousImport("embedded_config.json", .{
            .root_source_file = embedded_cfg_path,
        });
        app_mod.linkLibrary(lua_dll);
        app_mod.linkLibrary(gfx_dll);
        for (shell_win_libs) |lib_name| {
            app_mod.linkSystemLibrary(lib_name, .{});
        }

        const exe = b.addExecutable(.{
            .name = "GekkaHimaLauncher",
            .root_module = app_mod,
        });
        exe.subsystem = .windows;

        const install_exe = b.addInstallArtifact(exe, .{
            .dest_dir = .{ .override = installed_dir },
            .implib_dir = .disabled,
            .pdb_dir = .disabled,
        });

        // 4. Read-only distribution assets
        const install_theme = b.addInstallFileWithDir(
            b.path("themes/fluent_dark.lua"),
            installed_dir,
            "themes/fluent_dark.lua",
        );
        const install_default_cfg = b.addInstallFileWithDir(
            b.path("config/launcher.config.default.json"),
            installed_dir,
            "config/launcher.config.default.json",
        );
        const install_notices = b.addInstallFileWithDir(
            b.path("licenses/THIRD_PARTY_NOTICES.txt"),
            installed_dir,
            "licenses/THIRD_PARTY_NOTICES.txt",
        );

        b.getInstallStep().dependOn(&install_exe.step);
        b.getInstallStep().dependOn(&install_core_dll.step);
        b.getInstallStep().dependOn(&install_gfx_dll.step);
        b.getInstallStep().dependOn(&install_lua_dll.step);
        b.getInstallStep().dependOn(&install_sqlite_dll.step);
        b.getInstallStep().dependOn(&install_theme.step);
        b.getInstallStep().dependOn(&install_default_cfg.step);
        if (include_config.len > 0) {
            const install_prod_cfg = b.addInstallFileWithDir(
                embedded_cfg_path,
                installed_dir,
                "config/launcher.config.json",
            );
            b.getInstallStep().dependOn(&install_prod_cfg.step);
        }
        b.getInstallStep().dependOn(&install_notices.step);
    } else {
        // ── Approach B: True Single-File Portable Executable (zig-out/portable/GekkaHimaLauncher_x64-portable.exe) ──
        // Zig compiles UI + Lua 5.5.1 + Direct2D/DComp + SQLite 3.55.0 + UCRT shim + compiler-rt into one static archive;
        // Free Pascal 3.2.4 compiles the GUI program + all gh_*.pas units (with static SQLite & static core exports)
        // and links everything into a single native x64 PE executable with ZERO companion DLLs.
        staged_exe_path = "zig-out\\portable\\GekkaHimaLauncher_x64-portable.exe";

        const portable_ui_mod = b.createModule(.{
            .root_source_file = b.path("ui/portable_entry.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .link_libcpp = false,
        });
        portable_ui_mod.addOptions("build_options", app_build_options);
        portable_ui_mod.addAnonymousImport("fluent_dark.lua", .{
            .root_source_file = b.path("themes/fluent_dark.lua"),
        });
        portable_ui_mod.addAnonymousImport("embedded_config.json", .{
            .root_source_file = embedded_cfg_path,
        });

        // Lua 5.5.1 static C sources
        portable_ui_mod.addIncludePath(lua_src);
        portable_ui_mod.addCSourceFiles(.{
            .root = lua_src,
            .files = &lua_c_sources,
            .flags = &.{
                "-std=c99",
                "-O2",
                "-Wall",
                "-Wno-unused-parameter",
            },
        });

        // SQLite 3.55.0 static amalgamation (no __declspec(dllexport))
        portable_ui_mod.addIncludePath(sqlite_dep.path("."));
        portable_ui_mod.addCSourceFile(.{
            .file = sqlite_dep.path("sqlite3.c"),
            .flags = &sqlite_static_c_flags,
        });

        // Direct2D 1.1 / DirectComposition / DirectWrite / WIC backend (static, zero libstdc++)
        portable_ui_mod.addIncludePath(b.path("ui/gfx"));
        portable_ui_mod.addCSourceFile(.{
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

        // Minimal UCRT / ___chkstk_ms / kernel32->ntdll thunk shim for clean --disable-auto-import linking
        portable_ui_mod.addCSourceFile(.{
            .file = b.path("ui/portable_crt_shim.c"),
            .flags = &.{
                "-std=c99",
                "-O2",
                "-Wall",
                "-Wno-unused-parameter",
            },
        });

        const portable_ui_lib = b.addLibrary(.{
            .name = "gekkahima_portable_ui",
            .linkage = .static,
            .root_module = portable_ui_mod,
        });
        portable_ui_lib.bundle_compiler_rt = true;

        const link_portable_cmd = b.addSystemCommand(&.{
            "powershell.exe",
            "-NoProfile",
            "-ExecutionPolicy",
            "Bypass",
            "-File",
            "installer\\link-portable.ps1",
            "-StaticLib",
        });
        link_portable_cmd.addFileArg(portable_ui_lib.getEmittedBin());
        link_portable_cmd.addArgs(&.{
            "-OutExe",
            "zig-out\\portable\\GekkaHimaLauncher_x64-portable.exe",
            "-FpcPath",
            fpc_path,
            "-FpcCfgDir",
            fpc_cfg_dir,
        });
        link_portable_cmd.setCwd(b.path("."));
        link_portable_cmd.has_side_effects = true;

        b.getInstallStep().dependOn(&link_portable_cmd.step);
    }

    // ── `zig build run` & `zig build self-test` ──
    const run_staged = b.addSystemCommand(&.{staged_exe_path});
    run_staged.setCwd(b.path("."));
    run_staged.step.dependOn(b.getInstallStep());
    const run_step = b.step("run", "Run the staged launcher executable from zig-out/<dist>/");
    run_step.dependOn(&run_staged.step);

    const run_self_test = b.addSystemCommand(&.{ staged_exe_path, "--self-test" });
    run_self_test.setCwd(b.path("."));
    run_self_test.step.dependOn(b.getInstallStep());
    const self_test_step = b.step("self-test", "Run headless Direct2D/DirectComposition/Lua/FPC/SQLite smoke test");
    self_test_step.dependOn(&run_self_test.step);

    // ── `zig build test` — Zig unit tests + Free Pascal fcl-fpcunit tests ──
    const test_mod = b.createModule(.{
        .root_source_file = b.path("ui/tests.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    test_mod.addOptions("build_options", test_build_options);
    test_mod.linkLibrary(lua_static_lib);
    test_mod.addAnonymousImport("fluent_dark.lua", .{
        .root_source_file = b.path("themes/fluent_dark.lua"),
    });
    test_mod.addAnonymousImport("embedded_config.json", .{
        .root_source_file = empty_cfg_path,
    });

    const zig_tests = b.addTest(.{
        .root_module = test_mod,
    });
    const run_zig_tests = b.addRunArtifact(zig_tests);
    run_zig_tests.step.dependOn(&install_core_dll.step);
    run_zig_tests.step.dependOn(&install_sqlite_dll.step);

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

    const stage_sqlite_for_fpc_tests = b.addSystemCommand(&.{
        "cmd.exe",
        "/c",
        "copy",
        "/Y",
    });
    stage_sqlite_for_fpc_tests.addFileArg(sqlite_dll.getEmittedBin());
    stage_sqlite_for_fpc_tests.addArg(".zig-cache\\fpc-test-out\\sqlite3.dll");
    stage_sqlite_for_fpc_tests.setCwd(b.path("."));
    stage_sqlite_for_fpc_tests.step.dependOn(&prep_fpc_dirs.step);

    const fpc_test_run = b.addSystemCommand(&.{
        ".zig-cache\\fpc-test-out\\core_tests.exe",
        "--all",
        "--format=plain",
    });
    fpc_test_run.setCwd(b.path("."));
    fpc_test_run.step.dependOn(&fpc_test_build.step);
    fpc_test_run.step.dependOn(&stage_sqlite_for_fpc_tests.step);

    const test_step = b.step("test", "Run Zig (Spring + Lua + FFI) and Free Pascal (fpcunit) unit tests");
    test_step.dependOn(&run_zig_tests.step);
    test_step.dependOn(&fpc_test_run.step);

    // ── `zig build installer` — Build Inno Setup 6 x64 Installer from zig-out/installed/ ──
    const installer_step = b.step("installer", "Stage modular installed build and compile Inno Setup 6 x64 Setup.exe");
    const installer_cmd = b.addSystemCommand(&.{
        "powershell.exe",
        "-NoProfile",
        "-ExecutionPolicy",
        "Bypass",
        "-File",
        "installer\\package-release.ps1",
        "-Mode",
        "installer",
        "-Version",
        release_version,
        "-InstalledDir",
        "zig-out\\installed",
        "-IsccPath",
        iscc_path,
        "-IncludeConfig",
        include_config,
    });
    installer_cmd.setCwd(b.path("."));
    if (dist == .installed) {
        installer_cmd.step.dependOn(b.getInstallStep());
    }
    installer_step.dependOn(&installer_cmd.step);

    // ── `zig build package` — Build both Setup.exe (installed) and single-file Portable .exe ──
    const package_step = b.step("package", "Build both Inno Setup x64 installer (.exe) and single-file Portable (.exe) + SHA256SUMS.txt");
    const pkg_cmd = b.addSystemCommand(&.{
        "powershell.exe",
        "-NoProfile",
        "-ExecutionPolicy",
        "Bypass",
        "-File",
        "installer\\package-release.ps1",
        "-Mode",
        "all",
        "-Version",
        release_version,
        "-InstalledDir",
        "zig-out\\installed",
        "-PortableDir",
        "zig-out\\portable",
        "-IsccPath",
        iscc_path,
        "-IncludeConfig",
        include_config,
    });
    pkg_cmd.setCwd(b.path("."));
    pkg_cmd.step.dependOn(b.getInstallStep());
    package_step.dependOn(&pkg_cmd.step);
}
