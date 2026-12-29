const std = @import("std");

const HMODULE = *opaque {};
const FARPROC = *const anyopaque;

extern "kernel32" fn LoadLibraryW(lpLibFileName: [*:0]const u16) callconv(.winapi) ?HMODULE;
extern "kernel32" fn FreeLibrary(hLibModule: HMODULE) callconv(.winapi) i32;
extern "kernel32" fn GetProcAddress(hModule: HMODULE, lpProcName: [*:0]const u8) callconv(.winapi) ?FARPROC;
extern "kernel32" fn GetModuleFileNameW(hModule: ?HMODULE, lpFilename: [*]u16, nSize: u32) callconv(.winapi) u32;

pub const GH_ABI_VERSION: u32 = 2;
pub const GH_OK: i32 = 0;
pub const GH_ERR_INVALID_ARG: i32 = -1;
pub const GH_ERR_BUFFER_TOO_SMALL: i32 = -2;
pub const GH_ERR_UNSAFE_PATH: i32 = -3;

pub const GH_STAGE_PREPARE: i32 = 1;
pub const GH_STAGE_DOWNLOAD: i32 = 2;
pub const GH_STAGE_VERIFY: i32 = 3;
pub const GH_STAGE_EXTRACT: i32 = 4;
pub const GH_STAGE_BACKUP: i32 = 5;
pub const GH_STAGE_APPLY: i32 = 6;
pub const GH_STAGE_ROLLBACK: i32 = 7;
pub const GH_STAGE_RESTORE: i32 = 8;
pub const GH_STAGE_COMPLETE: i32 = 9;

pub const ProgressCallback = ?*const fn (
    stage: i32,
    percent: i32,
    bytes_done: i64,
    bytes_total: i64,
    files_done: i32,
    files_total: i32,
    current_file: [*:0]const u8,
    user_data: ?*anyopaque,
) callconv(.c) void;

const FnAbiVersion = *const fn () callconv(.c) u32;
const FnVersionString = *const fn () callconv(.c) [*:0]const u8;
const FnPing = *const fn (i32, i32) callconv(.c) i32;
const FnFreeString = *const fn (?[*:0]u8) callconv(.c) void;
const FnInit = *const fn (?[*:0]const u8, ?[*:0]const u8, i32, *?[*:0]u8) callconv(.c) i32;
const FnShutdown = *const fn () callconv(.c) void;
const FnInt0 = *const fn () callconv(.c) i32;
const FnValidateSubpath = *const fn ([*:0]const u8, [*]u8, usize) callconv(.c) i32;
const FnGetJson0 = *const fn (*?[*:0]u8, *?[*:0]u8) callconv(.c) i32;
const FnGetJson1 = *const fn (?[*:0]const u8, *?[*:0]u8, *?[*:0]u8) callconv(.c) i32;
const FnSetStr2 = *const fn ([*:0]const u8, [*:0]const u8, *?[*:0]u8) callconv(.c) i32;
const FnRun1 = *const fn ([*:0]const u8, *?[*:0]u8) callconv(.c) i32;
const FnPreview = *const fn ([*:0]const u8, [*:0]const u8, *?[*:0]u8, *?[*:0]u8) callconv(.c) i32;
const FnPatchOp = *const fn ([*:0]const u8, [*:0]const u8, ?*i32, ProgressCallback, ?*anyopaque, *?[*:0]u8, *?[*:0]u8) callconv(.c) i32;
const FnPortableUpdate = *const fn ([*:0]const u8, ?*i32, *?[*:0]u8, *?[*:0]u8) callconv(.c) i32;

pub const OwnedCoreString = struct {
    ptr: [*:0]u8,
    free_fn: FnFreeString,

    pub fn slice(self: OwnedCoreString) []const u8 {
        return std.mem.span(self.ptr);
    }

    pub fn deinit(self: OwnedCoreString) void {
        self.free_fn(self.ptr);
    }
};

pub const CallResult = union(enum) {
    ok: ?OwnedCoreString,
    err: OwnedCoreString,

    pub fn deinit(self: CallResult) void {
        switch (self) {
            .ok => |opt| if (opt) |s| s.deinit(),
            .err => |e| e.deinit(),
        }
    }
};

pub const CoreApi = struct {
    module: HMODULE,
    abi_version_fn: FnAbiVersion,
    version_string_fn: FnVersionString,
    ping_fn: FnPing,
    free_string_fn: FnFreeString,
    init_fn: FnInit,
    shutdown_fn: FnShutdown,
    is_portable_fn: FnInt0,
    storage_uses_sqlite_fn: FnInt0,
    validate_subpath_fn: FnValidateSubpath,
    get_games_json_fn: FnGetJson0,
    get_game_versions_json_fn: FnGetJson1,
    get_patch_history_json_fn: FnGetJson1,
    set_game_dir_fn: FnSetStr2,
    get_game_dir_fn: FnGetJson1,
    set_ui_state_fn: FnSetStr2,
    get_ui_state_fn: FnGetJson1,
    preview_patch_targets_json_fn: FnPreview,
    install_patch_json_fn: FnPatchOp,
    uninstall_patch_json_fn: FnPatchOp,
    run_game_fn: FnRun1,
    run_steam_fn: FnRun1,
    get_portable_update_info_json_fn: FnGetJson1,
    install_portable_update_json_fn: FnPortableUpdate,
    fetch_cover_file_fn: FnGetJson1,

    pub fn loadDefault() !CoreApi {
        var exe_buf: [1024]u16 = undefined;
        const exe_len = GetModuleFileNameW(null, &exe_buf, exe_buf.len);
        if (exe_len > 0 and exe_len < exe_buf.len) {
            var last_sep: usize = 0;
            for (exe_buf[0..exe_len], 0..) |ch, idx| {
                if (ch == '\\' or ch == '/') last_sep = idx + 1;
            }
            const dll_name = std.unicode.utf8ToUtf16LeStringLiteral("gekkahima_core.dll");
            if (last_sep + dll_name.len + 1 <= exe_buf.len) {
                @memcpy(exe_buf[last_sep .. last_sep + dll_name.len], dll_name);
                exe_buf[last_sep + dll_name.len] = 0;
                if (loadFromUtf16(exe_buf[0 .. last_sep + dll_name.len :0])) |api| {
                    return api;
                } else |_| {}
            }
        }

        const fallback = std.unicode.utf8ToUtf16LeStringLiteral("zig-out\\bin\\gekkahima_core.dll");
        return loadFromUtf16(fallback);
    }

    pub fn loadFromUtf16(path_w: [*:0]const u16) !CoreApi {
        const mod = LoadLibraryW(path_w) orelse return error.CoreDllLoadFailed;
        errdefer _ = FreeLibrary(mod);

        const api = CoreApi{
            .module = mod,
            .abi_version_fn = try lookup(FnAbiVersion, mod, "gh_core_abi_version"),
            .version_string_fn = try lookup(FnVersionString, mod, "gh_core_version_string"),
            .ping_fn = try lookup(FnPing, mod, "gh_core_ping"),
            .free_string_fn = try lookup(FnFreeString, mod, "gh_core_free_string"),
            .init_fn = try lookup(FnInit, mod, "gh_core_init"),
            .shutdown_fn = try lookup(FnShutdown, mod, "gh_core_shutdown"),
            .is_portable_fn = try lookup(FnInt0, mod, "gh_core_is_portable"),
            .storage_uses_sqlite_fn = try lookup(FnInt0, mod, "gh_core_storage_uses_sqlite"),
            .validate_subpath_fn = try lookup(FnValidateSubpath, mod, "gh_core_validate_subpath"),
            .get_games_json_fn = try lookup(FnGetJson0, mod, "gh_core_get_games_json"),
            .get_game_versions_json_fn = try lookup(FnGetJson1, mod, "gh_core_get_game_versions_json"),
            .get_patch_history_json_fn = try lookup(FnGetJson1, mod, "gh_core_get_patch_history_json"),
            .set_game_dir_fn = try lookup(FnSetStr2, mod, "gh_core_set_game_dir"),
            .get_game_dir_fn = try lookup(FnGetJson1, mod, "gh_core_get_game_dir"),
            .set_ui_state_fn = try lookup(FnSetStr2, mod, "gh_core_set_ui_state"),
            .get_ui_state_fn = try lookup(FnGetJson1, mod, "gh_core_get_ui_state"),
            .preview_patch_targets_json_fn = try lookup(FnPreview, mod, "gh_core_preview_patch_targets_json"),
            .install_patch_json_fn = try lookup(FnPatchOp, mod, "gh_core_install_patch_json"),
            .uninstall_patch_json_fn = try lookup(FnPatchOp, mod, "gh_core_uninstall_patch_json"),
            .run_game_fn = try lookup(FnRun1, mod, "gh_core_run_game"),
            .run_steam_fn = try lookup(FnRun1, mod, "gh_core_run_steam"),
            .get_portable_update_info_json_fn = try lookup(FnGetJson1, mod, "gh_core_get_portable_update_info_json"),
            .install_portable_update_json_fn = try lookup(FnPortableUpdate, mod, "gh_core_install_portable_update_json"),
            .fetch_cover_file_fn = try lookup(FnGetJson1, mod, "gh_core_fetch_cover_file"),
        };

        if (api.abi_version_fn() != GH_ABI_VERSION) {
            return error.CoreAbiVersionMismatch;
        }
        return api;
    }

    pub fn deinit(self: *CoreApi) void {
        self.shutdown_fn();
        _ = FreeLibrary(self.module);
    }

    pub fn abiVersion(self: *const CoreApi) u32 {
        return self.abi_version_fn();
    }

    pub fn versionString(self: *const CoreApi) []const u8 {
        return std.mem.span(self.version_string_fn());
    }

    pub fn ping(self: *const CoreApi, a: i32, b: i32) i32 {
        return self.ping_fn(a, b);
    }

    fn copyErr(self: *const CoreApi, err_ptr: ?[*:0]u8, out_err_buf: ?[]u8) []const u8 {
        if (err_ptr) |p| {
            defer self.free_string_fn(p);
            const s = std.mem.span(p);
            if (out_err_buf) |buf| {
                const n = @min(s.len, buf.len);
                @memcpy(buf[0..n], s[0..n]);
                return buf[0..n];
            }
        }
        return "";
    }

    pub fn initCore(self: *const CoreApi, app_data_override: ?[*:0]const u8, bundled_cfg: ?[*:0]const u8, force_json: bool) !void {
        var err_ptr: ?[*:0]u8 = null;
        const rc = self.init_fn(app_data_override, bundled_cfg, if (force_json) 1 else 0, &err_ptr);
        if (err_ptr) |p| self.free_string_fn(p);
        if (rc != GH_OK) return error.CoreInitFailed;
    }

    pub fn initCoreWithMsg(self: *const CoreApi, app_data_override: ?[*:0]const u8, bundled_cfg: ?[*:0]const u8, force_json: bool, err_buf: []u8) ?[]const u8 {
        var err_ptr: ?[*:0]u8 = null;
        const rc = self.init_fn(app_data_override, bundled_cfg, if (force_json) 1 else 0, &err_ptr);
        if (rc == GH_OK) {
            if (err_ptr) |p| self.free_string_fn(p);
            return null;
        }
        const msg = self.copyErr(err_ptr, err_buf);
        return if (msg.len > 0) msg else "Không thể khởi tạo lõi GekkaHimaCore.";
    }

    pub fn isPortable(self: *const CoreApi) bool {
        return self.is_portable_fn() != 0;
    }

    pub fn storageUsesSqlite(self: *const CoreApi) bool {
        return self.storage_uses_sqlite_fn() != 0;
    }

    pub fn validateSubpath(self: *const CoreApi, input: [*:0]const u8, out_buf: []u8) i32 {
        return self.validate_subpath_fn(input, out_buf.ptr, out_buf.len);
    }

    pub fn getGamesJson(self: *const CoreApi, err_buf: []u8) !OwnedCoreString {
        var out_ptr: ?[*:0]u8 = null;
        var err_ptr: ?[*:0]u8 = null;
        const rc = self.get_games_json_fn(&out_ptr, &err_ptr);
        if (rc != GH_OK or out_ptr == null) {
            if (out_ptr) |p| self.free_string_fn(p);
            _ = self.copyErr(err_ptr, err_buf);
            return error.CoreOperationFailed;
        }
        if (err_ptr) |p| self.free_string_fn(p);
        return .{ .ptr = out_ptr.?, .free_fn = self.free_string_fn };
    }

    pub fn getGameVersionsJson(self: *const CoreApi, slug: [*:0]const u8, err_buf: []u8) !OwnedCoreString {
        var out_ptr: ?[*:0]u8 = null;
        var err_ptr: ?[*:0]u8 = null;
        const rc = self.get_game_versions_json_fn(slug, &out_ptr, &err_ptr);
        if (rc != GH_OK or out_ptr == null) {
            if (out_ptr) |p| self.free_string_fn(p);
            _ = self.copyErr(err_ptr, err_buf);
            return error.CoreOperationFailed;
        }
        if (err_ptr) |p| self.free_string_fn(p);
        return .{ .ptr = out_ptr.?, .free_fn = self.free_string_fn };
    }

    pub fn setUiState(self: *const CoreApi, key: [*:0]const u8, val: [*:0]const u8) !void {
        var err_ptr: ?[*:0]u8 = null;
        const rc = self.set_ui_state_fn(key, val, &err_ptr);
        if (err_ptr) |p| self.free_string_fn(p);
        if (rc != GH_OK) return error.CoreOperationFailed;
    }

    pub fn getUiState(self: *const CoreApi, key: [*:0]const u8) !?OwnedCoreString {
        var out_ptr: ?[*:0]u8 = null;
        var err_ptr: ?[*:0]u8 = null;
        const rc = self.get_ui_state_fn(key, &out_ptr, &err_ptr);
        if (err_ptr) |p| self.free_string_fn(p);
        if (rc != GH_OK) return error.CoreOperationFailed;
        if (out_ptr) |p| return .{ .ptr = p, .free_fn = self.free_string_fn };
        return null;
    }

    pub fn getPatchHistoryJson(self: *const CoreApi, game_id: ?[*:0]const u8) !OwnedCoreString {
        var out_ptr: ?[*:0]u8 = null;
        var err_ptr: ?[*:0]u8 = null;
        const rc = self.get_patch_history_json_fn(game_id, &out_ptr, &err_ptr);
        if (err_ptr) |p| self.free_string_fn(p);
        if (rc != GH_OK or out_ptr == null) return error.CoreOperationFailed;
        return .{ .ptr = out_ptr.?, .free_fn = self.free_string_fn };
    }

    pub fn setGameDir(self: *const CoreApi, game_id: [*:0]const u8, dir: [*:0]const u8) !void {
        var err_ptr: ?[*:0]u8 = null;
        const rc = self.set_game_dir_fn(game_id, dir, &err_ptr);
        if (err_ptr) |p| self.free_string_fn(p);
        if (rc != GH_OK) return error.CoreOperationFailed;
    }

    pub fn getGameDir(self: *const CoreApi, game_id: [*:0]const u8) !?OwnedCoreString {
        var out_ptr: ?[*:0]u8 = null;
        var err_ptr: ?[*:0]u8 = null;
        const rc = self.get_game_dir_fn(game_id, &out_ptr, &err_ptr);
        if (err_ptr) |p| self.free_string_fn(p);
        if (rc != GH_OK) return error.CoreOperationFailed;
        if (out_ptr) |p| return .{ .ptr = p, .free_fn = self.free_string_fn };
        return null;
    }

    pub fn installPatchJson(
        self: *const CoreApi,
        game_id: [*:0]const u8,
        game_exe: [*:0]const u8,
        cancel_flag: ?*i32,
        progress_cb: ProgressCallback,
        user_data: ?*anyopaque,
        err_buf: []u8,
    ) !OwnedCoreString {
        var out_ptr: ?[*:0]u8 = null;
        var err_ptr: ?[*:0]u8 = null;
        const rc = self.install_patch_json_fn(game_id, game_exe, cancel_flag, progress_cb, user_data, &out_ptr, &err_ptr);
        if (rc != GH_OK or out_ptr == null) {
            if (out_ptr) |p| self.free_string_fn(p);
            _ = self.copyErr(err_ptr, err_buf);
            return error.CoreOperationFailed;
        }
        if (err_ptr) |p| self.free_string_fn(p);
        return .{ .ptr = out_ptr.?, .free_fn = self.free_string_fn };
    }

    pub fn uninstallPatchJson(
        self: *const CoreApi,
        game_id: [*:0]const u8,
        game_exe: [*:0]const u8,
        cancel_flag: ?*i32,
        progress_cb: ProgressCallback,
        user_data: ?*anyopaque,
        err_buf: []u8,
    ) !OwnedCoreString {
        var out_ptr: ?[*:0]u8 = null;
        var err_ptr: ?[*:0]u8 = null;
        const rc = self.uninstall_patch_json_fn(game_id, game_exe, cancel_flag, progress_cb, user_data, &out_ptr, &err_ptr);
        if (rc != GH_OK or out_ptr == null) {
            if (out_ptr) |p| self.free_string_fn(p);
            _ = self.copyErr(err_ptr, err_buf);
            return error.CoreOperationFailed;
        }
        if (err_ptr) |p| self.free_string_fn(p);
        return .{ .ptr = out_ptr.?, .free_fn = self.free_string_fn };
    }

    pub fn runGame(self: *const CoreApi, game_id: [*:0]const u8, err_buf: []u8) !void {
        var err_ptr: ?[*:0]u8 = null;
        const rc = self.run_game_fn(game_id, &err_ptr);
        if (rc != GH_OK) {
            _ = self.copyErr(err_ptr, err_buf);
            return error.CoreOperationFailed;
        }
        if (err_ptr) |p| self.free_string_fn(p);
    }

    pub fn runSteam(self: *const CoreApi, steam_id: [*:0]const u8, err_buf: []u8) !void {
        var err_ptr: ?[*:0]u8 = null;
        const rc = self.run_steam_fn(steam_id, &err_ptr);
        if (rc != GH_OK) {
            _ = self.copyErr(err_ptr, err_buf);
            return error.CoreOperationFailed;
        }
        if (err_ptr) |p| self.free_string_fn(p);
    }

    pub fn getPortableUpdateInfoJson(self: *const CoreApi, cur_ver: [*:0]const u8, err_buf: []u8) !OwnedCoreString {
        var out_ptr: ?[*:0]u8 = null;
        var err_ptr: ?[*:0]u8 = null;
        const rc = self.get_portable_update_info_json_fn(cur_ver, &out_ptr, &err_ptr);
        if (rc != GH_OK or out_ptr == null) {
            if (out_ptr) |p| self.free_string_fn(p);
            _ = self.copyErr(err_ptr, err_buf);
            return error.CoreOperationFailed;
        }
        if (err_ptr) |p| self.free_string_fn(p);
        return .{ .ptr = out_ptr.?, .free_fn = self.free_string_fn };
    }

    pub fn installPortableUpdateJson(self: *const CoreApi, cur_ver: [*:0]const u8, cancel_flag: ?*i32, err_buf: []u8) !OwnedCoreString {
        var out_ptr: ?[*:0]u8 = null;
        var err_ptr: ?[*:0]u8 = null;
        const rc = self.install_portable_update_json_fn(cur_ver, cancel_flag, &out_ptr, &err_ptr);
        if (rc != GH_OK or out_ptr == null) {
            if (out_ptr) |p| self.free_string_fn(p);
            _ = self.copyErr(err_ptr, err_buf);
            return error.CoreOperationFailed;
        }
        if (err_ptr) |p| self.free_string_fn(p);
        return .{ .ptr = out_ptr.?, .free_fn = self.free_string_fn };
    }

    pub fn fetchCoverFile(self: *const CoreApi, url: [*:0]const u8, err_buf: []u8) !OwnedCoreString {
        var out_ptr: ?[*:0]u8 = null;
        var err_ptr: ?[*:0]u8 = null;
        const rc = self.fetch_cover_file_fn(url, &out_ptr, &err_ptr);
        if (rc != GH_OK or out_ptr == null) {
            if (out_ptr) |p| self.free_string_fn(p);
            _ = self.copyErr(err_ptr, err_buf);
            return error.CoreOperationFailed;
        }
        if (err_ptr) |p| self.free_string_fn(p);
        return .{ .ptr = out_ptr.?, .free_fn = self.free_string_fn };
    }
};

fn lookup(comptime T: type, mod: HMODULE, name: [*:0]const u8) !T {
    const raw = GetProcAddress(mod, name) orelse return error.CoreSymbolMissing;
    return @ptrCast(@alignCast(raw));
}

test "CoreApi loads FPC 3.2.4 gekkahima_core.dll ABI v2 and verifies storage roundtrip" {
    var core = try CoreApi.loadDefault();
    defer core.deinit();

    try std.testing.expectEqual(@as(u32, 2), core.abiVersion());
    try std.testing.expectEqualStrings("GekkaHimaCore/0.2.0-fpc3.2.4", core.versionString());
    try std.testing.expectEqual(@as(i32, 42), core.ping(19, 23));

    var buf: [128]u8 = undefined;
    try std.testing.expectEqual(GH_OK, core.validateSubpath("game/tl/vietnamese", &buf));
    try std.testing.expectEqualStrings("game/tl/vietnamese", std.mem.sliceTo(&buf, 0));
    try std.testing.expectEqual(GH_OK, core.validateSubpath("bak/", &buf));
    try std.testing.expectEqualStrings("bak", std.mem.sliceTo(&buf, 0));
    try std.testing.expectEqual(GH_ERR_UNSAFE_PATH, core.validateSubpath("../escape", &buf));
    try std.testing.expectEqual(GH_ERR_UNSAFE_PATH, core.validateSubpath("C:drive", &buf));

    const tmp_appdata = ".zig-cache\\zig-ffi-test-appdata";
    try core.initCore(tmp_appdata, null, false);
    try std.testing.expect(core.storageUsesSqlite());

    try core.setUiState("last-view-mode", "game");
    const got_view = (try core.getUiState("last-view-mode")).?;
    defer got_view.deinit();
    try std.testing.expectEqualStrings("game", got_view.slice());

    try core.setGameDir("dreaminher", "D:\\Visual Novels\\夢を見る\\DreaminHer - Bản gốc");
    const got_dir = (try core.getGameDir("dreaminher")).?;
    defer got_dir.deinit();
    try std.testing.expectEqualStrings("D:\\Visual Novels\\夢を見る\\DreaminHer - Bản gốc", got_dir.slice());

    const hist = try core.getPatchHistoryJson(null);
    defer hist.deinit();
    try std.testing.expect(hist.slice().len >= 2);
}
