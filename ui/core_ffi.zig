const std = @import("std");

const HMODULE = *opaque {};
const FARPROC = *const anyopaque;

extern "kernel32" fn LoadLibraryW(lpLibFileName: [*:0]const u16) callconv(.winapi) ?HMODULE;
extern "kernel32" fn FreeLibrary(hLibModule: HMODULE) callconv(.winapi) i32;
extern "kernel32" fn GetProcAddress(hModule: HMODULE, lpProcName: [*:0]const u8) callconv(.winapi) ?FARPROC;
extern "kernel32" fn GetModuleFileNameW(hModule: ?HMODULE, lpFilename: [*]u16, nSize: u32) callconv(.winapi) u32;

pub const GH_OK: i32 = 0;
pub const GH_ERR_INVALID_ARG: i32 = -1;
pub const GH_ERR_BUFFER_TOO_SMALL: i32 = -2;
pub const GH_ERR_UNSAFE_PATH: i32 = -3;

const FnAbiVersion = *const fn () callconv(.c) u32;
const FnVersionString = *const fn () callconv(.c) [*:0]const u8;
const FnPing = *const fn (i32, i32) callconv(.c) i32;
const FnValidateSubpath = *const fn ([*:0]const u8, [*]u8, usize) callconv(.c) i32;
const FnFreeString = *const fn (?[*:0]u8) callconv(.c) void;

pub const CoreApi = struct {
    module: HMODULE,
    abi_version_fn: FnAbiVersion,
    version_string_fn: FnVersionString,
    ping_fn: FnPing,
    validate_subpath_fn: FnValidateSubpath,
    free_string_fn: FnFreeString,

    pub fn loadDefault() !CoreApi {
        // Resolve gekkahima_core.dll beside the running executable using UTF-16 Win32 APIs.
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

        // Fallback: relative zig-out/bin/gekkahima_core.dll (useful during `zig build test`).
        const fallback = std.unicode.utf8ToUtf16LeStringLiteral("zig-out\\bin\\gekkahima_core.dll");
        return loadFromUtf16(fallback);
    }

    pub fn loadFromUtf16(path_w: [*:0]const u16) !CoreApi {
        const mod = LoadLibraryW(path_w) orelse return error.CoreDllLoadFailed;
        errdefer _ = FreeLibrary(mod);

        return .{
            .module = mod,
            .abi_version_fn = try lookup(FnAbiVersion, mod, "gh_core_abi_version"),
            .version_string_fn = try lookup(FnVersionString, mod, "gh_core_version_string"),
            .ping_fn = try lookup(FnPing, mod, "gh_core_ping"),
            .validate_subpath_fn = try lookup(FnValidateSubpath, mod, "gh_core_validate_subpath"),
            .free_string_fn = try lookup(FnFreeString, mod, "gh_core_free_string"),
        };
    }

    pub fn deinit(self: *CoreApi) void {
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

    pub fn validateSubpath(self: *const CoreApi, input: [*:0]const u8, out_buf: []u8) i32 {
        return self.validate_subpath_fn(input, out_buf.ptr, out_buf.len);
    }
};

fn lookup(comptime T: type, mod: HMODULE, name: [*:0]const u8) !T {
    const raw = GetProcAddress(mod, name) orelse return error.CoreSymbolMissing;
    return @ptrCast(@alignCast(raw));
}

test "CoreApi loads FPC 3.2.4 gekkahima_core.dll and verifies C ABI roundtrip" {
    var core = try CoreApi.loadDefault();
    defer core.deinit();

    try std.testing.expectEqual(@as(u32, 1), core.abiVersion());
    try std.testing.expectEqualStrings("GekkaHimaCore/0.1.0-fpc3.2.4", core.versionString());
    try std.testing.expectEqual(@as(i32, 42), core.ping(19, 23));

    var buf: [128]u8 = undefined;
    try std.testing.expectEqual(GH_OK, core.validateSubpath("game/tl/vietnamese", &buf));
    try std.testing.expectEqualStrings("game/tl/vietnamese", std.mem.sliceTo(&buf, 0));

    try std.testing.expectEqual(GH_ERR_UNSAFE_PATH, core.validateSubpath("../escape", &buf));
    try std.testing.expectEqual(GH_ERR_UNSAFE_PATH, core.validateSubpath("C:drive", &buf));
}
