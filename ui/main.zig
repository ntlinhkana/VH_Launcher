const std = @import("std");
const lua_host = @import("lua_host.zig");
const core_ffi = @import("core_ffi.zig");

pub fn main() !void {
    var lua = try lua_host.LuaHost.init();
    defer lua.deinit();

    const theme_src = @embedFile("fluent_dark.lua");
    const tokens = try lua.evalThemeSource(theme_src, "@fluent_dark.lua");

    var core = try core_ffi.CoreApi.loadDefault();
    defer core.deinit();

    var path_buf: [128]u8 = undefined;
    const rc = core.validateSubpath("game/data", &path_buf);
    if (rc != core_ffi.GH_OK) return error.CoreValidationFailed;

    std.debug.print(
        "GekkaHima Native Bridge OK | Lua={d:.0} Theme='{s}' Accent=0x{X:0>8} | Core='{s}' ABI={d} Ping={d}\n",
        .{
            lua.versionNumber(),
            tokens.name(),
            tokens.accent,
            core.versionString(),
            core.abiVersion(),
            core.ping(20, 22),
        },
    );
}

test {
    _ = lua_host;
    _ = core_ffi;
}
