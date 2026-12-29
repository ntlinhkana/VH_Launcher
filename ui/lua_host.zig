const std = @import("std");

// Explicit Lua 5.5.1 C ABI bindings (avoids @cImport macro translation overhead).
pub const lua_State = opaque {};
pub const lua_Number = f64;
pub const lua_Integer = i64;
pub const lua_KContext = isize;
pub const lua_KFunction = ?*const fn (?*lua_State, c_int, lua_KContext) callconv(.c) c_int;

pub const LUA_OK: c_int = 0;
pub const LUA_TNIL: c_int = 0;
pub const LUA_TBOOLEAN: c_int = 1;
pub const LUA_TNUMBER: c_int = 3;
pub const LUA_TSTRING: c_int = 4;
pub const LUA_TTABLE: c_int = 5;

// Lua 5.5 lualib.h library bitmasks for luaL_openselectedlibs
pub const LUA_GLIBK: c_int = 1;
pub const LUA_MATHLIBK: c_int = LUA_GLIBK << 5;
pub const LUA_STRLIBK: c_int = LUA_GLIBK << 7;
pub const LUA_TABLIBK: c_int = LUA_GLIBK << 8;
pub const LUA_UTF8LIBK: c_int = LUA_GLIBK << 9;

extern "c" fn luaL_newstate() ?*lua_State;
extern "c" fn lua_close(L: *lua_State) void;
extern "c" fn lua_version(L: ?*lua_State) lua_Number;
extern "c" fn luaL_openselectedlibs(L: *lua_State, load: c_int, preload: c_int) void;
extern "c" fn luaL_loadbufferx(L: *lua_State, buff: [*]const u8, sz: usize, name: [*:0]const u8, mode: ?[*:0]const u8) c_int;
extern "c" fn lua_pcallk(L: *lua_State, nargs: c_int, nresults: c_int, errfunc: c_int, ctx: lua_KContext, k: lua_KFunction) c_int;
extern "c" fn lua_gettop(L: *lua_State) c_int;
extern "c" fn lua_settop(L: *lua_State, idx: c_int) void;
extern "c" fn lua_type(L: *lua_State, idx: c_int) c_int;
extern "c" fn lua_getfield(L: *lua_State, idx: c_int, k: [*:0]const u8) c_int;
extern "c" fn lua_getglobal(L: *lua_State, name: [*:0]const u8) c_int;
extern "c" fn lua_tonumberx(L: *lua_State, idx: c_int, isnum: ?*c_int) lua_Number;
extern "c" fn lua_tointegerx(L: *lua_State, idx: c_int, isnum: ?*c_int) lua_Integer;
extern "c" fn lua_tolstring(L: *lua_State, idx: c_int, len: ?*usize) ?[*]const u8;

fn luaPop(L: *lua_State, n: c_int) void {
    lua_settop(L, -n - 1);
}

pub const ThemeTokens = struct {
    name_buf: [64]u8 = undefined,
    name_len: usize = 0,
    schema_version: u32 = 1,

    // Core colors (0xAARRGGBB)
    paper: u32 = 0xFF202020,
    paper_2: u32 = 0xFF2B2B2B,
    paper_3: u32 = 0xFF323232,
    ink: u32 = 0xFFFFFFFF,
    ink_2: u32 = 0xC7FFFFFF,
    ink_3: u32 = 0x8AFFFFFF,
    accent: u32 = 0xFF0067C0,
    accent_hover: u32 = 0xFF1875D1,
    accent_active: u32 = 0xFF005FB8,
    accent_light: u32 = 0xFF60CDFF,
    danger: u32 = 0xFFC42B1C,

    // Layout metrics
    window_width: i32 = 1280,
    window_height: i32 = 820,
    titlebar_height: i32 = 40,
    nav_width: i32 = 240,

    // Motion
    dur_fast_ms: f32 = 120.0,
    dur_normal_ms: f32 = 200.0,

    pub fn name(self: *const ThemeTokens) []const u8 {
        return self.name_buf[0..self.name_len];
    }
};

pub const LuaHost = struct {
    L: *lua_State,

    pub fn init() !LuaHost {
        const L = luaL_newstate() orelse return error.LuaOutOfMemory;
        // Sandbox: expose only safe libraries (base, math, string, table, utf8).
        // Excludes os, io, package, debug.
        luaL_openselectedlibs(
            L,
            LUA_GLIBK | LUA_MATHLIBK | LUA_STRLIBK | LUA_TABLIBK | LUA_UTF8LIBK,
            0,
        );
        return .{ .L = L };
    }

    pub fn deinit(self: *LuaHost) void {
        lua_close(self.L);
    }

    pub fn versionNumber(self: *const LuaHost) f64 {
        return lua_version(self.L);
    }

    pub fn isGlobalNil(self: *const LuaHost, global_name: [*:0]const u8) bool {
        const t = lua_getglobal(self.L, global_name);
        luaPop(self.L, 1);
        return t == LUA_TNIL;
    }

    pub fn evalThemeSource(self: *LuaHost, source: []const u8, chunk_name: [*:0]const u8) !ThemeTokens {
        const top_before = lua_gettop(self.L);
        defer lua_settop(self.L, top_before);

        if (luaL_loadbufferx(self.L, source.ptr, source.len, chunk_name, "t") != LUA_OK) {
            return error.LuaSyntaxError;
        }
        if (lua_pcallk(self.L, 0, 1, 0, 0, null) != LUA_OK) {
            return error.LuaRuntimeError;
        }
        if (lua_type(self.L, -1) != LUA_TTABLE) {
            return error.LuaThemeNotTable;
        }

        var tokens = ThemeTokens{};

        if (readStringField(self.L, -1, "name")) |s| {
            const copy_len = @min(s.len, tokens.name_buf.len);
            @memcpy(tokens.name_buf[0..copy_len], s[0..copy_len]);
            tokens.name_len = copy_len;
        }
        if (readIntField(self.L, -1, "schema_version")) |v| {
            tokens.schema_version = @intCast(v);
        }

        if (lua_getfield(self.L, -1, "colors") == LUA_TTABLE) {
            if (readU32Field(self.L, -1, "paper")) |v| tokens.paper = v;
            if (readU32Field(self.L, -1, "paper_2")) |v| tokens.paper_2 = v;
            if (readU32Field(self.L, -1, "paper_3")) |v| tokens.paper_3 = v;
            if (readU32Field(self.L, -1, "ink")) |v| tokens.ink = v;
            if (readU32Field(self.L, -1, "ink_2")) |v| tokens.ink_2 = v;
            if (readU32Field(self.L, -1, "ink_3")) |v| tokens.ink_3 = v;
            if (readU32Field(self.L, -1, "accent")) |v| tokens.accent = v;
            if (readU32Field(self.L, -1, "accent_hover")) |v| tokens.accent_hover = v;
            if (readU32Field(self.L, -1, "accent_active")) |v| tokens.accent_active = v;
            if (readU32Field(self.L, -1, "accent_light")) |v| tokens.accent_light = v;
            if (readU32Field(self.L, -1, "danger")) |v| tokens.danger = v;
        }
        luaPop(self.L, 1);

        if (lua_getfield(self.L, -1, "layout") == LUA_TTABLE) {
            if (readIntField(self.L, -1, "window_width")) |v| tokens.window_width = @intCast(v);
            if (readIntField(self.L, -1, "window_height")) |v| tokens.window_height = @intCast(v);
            if (readIntField(self.L, -1, "titlebar_height")) |v| tokens.titlebar_height = @intCast(v);
            if (readIntField(self.L, -1, "nav_width")) |v| tokens.nav_width = @intCast(v);
        }
        luaPop(self.L, 1);

        if (lua_getfield(self.L, -1, "motion") == LUA_TTABLE) {
            if (readF32Field(self.L, -1, "dur_fast_ms")) |v| tokens.dur_fast_ms = v;
            if (readF32Field(self.L, -1, "dur_normal_ms")) |v| tokens.dur_normal_ms = v;
        }
        luaPop(self.L, 1);

        return tokens;
    }
};

fn readStringField(L: *lua_State, table_idx: c_int, key: [*:0]const u8) ?[]const u8 {
    const t = lua_getfield(L, table_idx, key);
    defer luaPop(L, 1);
    if (t != LUA_TSTRING) return null;
    var len: usize = 0;
    const ptr = lua_tolstring(L, -1, &len) orelse return null;
    return ptr[0..len];
}

fn readIntField(L: *lua_State, table_idx: c_int, key: [*:0]const u8) ?i64 {
    const t = lua_getfield(L, table_idx, key);
    defer luaPop(L, 1);
    if (t != LUA_TNUMBER) return null;
    var isnum: c_int = 0;
    const val = lua_tointegerx(L, -1, &isnum);
    return if (isnum != 0) val else null;
}

fn readU32Field(L: *lua_State, table_idx: c_int, key: [*:0]const u8) ?u32 {
    const v = readIntField(L, table_idx, key) orelse return null;
    if (v < 0 or v > 0xFFFFFFFF) return null;
    return @intCast(v);
}

fn readF32Field(L: *lua_State, table_idx: c_int, key: [*:0]const u8) ?f32 {
    const t = lua_getfield(L, table_idx, key);
    defer luaPop(L, 1);
    if (t != LUA_TNUMBER) return null;
    var isnum: c_int = 0;
    const val = lua_tonumberx(L, -1, &isnum);
    return if (isnum != 0) @floatCast(val) else null;
}

test "Lua 5.5.1 initializes, sandboxes os/io, and parses fluent_dark.lua" {
    var host = try LuaHost.init();
    defer host.deinit();

    try std.testing.expectEqual(@as(f64, 505.0), host.versionNumber());
    try std.testing.expect(host.isGlobalNil("os"));
    try std.testing.expect(host.isGlobalNil("io"));
    try std.testing.expect(host.isGlobalNil("debug"));
    try std.testing.expect(!host.isGlobalNil("math"));
    try std.testing.expect(!host.isGlobalNil("utf8"));

    const theme_src = @embedFile("fluent_dark.lua");
    const tokens = try host.evalThemeSource(theme_src, "@fluent_dark.lua");
    try std.testing.expectEqualStrings("WinUI 3 Fluent Dark", tokens.name());
    try std.testing.expectEqual(@as(u32, 0xFF202020), tokens.paper);
    try std.testing.expectEqual(@as(u32, 0xFF0067C0), tokens.accent);
    try std.testing.expectEqual(@as(u32, 0xFF60CDFF), tokens.accent_light);
    try std.testing.expectEqual(@as(i32, 1280), tokens.window_width);
    try std.testing.expectEqual(@as(i32, 240), tokens.nav_width);
}
