const std = @import("std");

// Explicit Lua 5.5.1 C ABI bindings.
pub const lua_State = opaque {};
pub const lua_Number = f64;
pub const lua_Integer = i64;
pub const lua_KContext = isize;
pub const lua_KFunction = ?*const fn (?*lua_State, c_int, lua_KContext) callconv(.c) c_int;

pub const LUA_OK: c_int = 0;
pub const LUA_TNIL: c_int = 0;
pub const LUA_TNUMBER: c_int = 3;
pub const LUA_TSTRING: c_int = 4;
pub const LUA_TTABLE: c_int = 5;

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
    schema_version: u32 = 2,

    // Surfaces (0xAARRGGBB)
    paper: u32 = 0xFF17181D,
    paper_mica: u32 = 0xD417181D,
    paper_solid: u32 = 0xFF1B1C20,
    paper_2: u32 = 0xFF23252D,
    paper_3: u32 = 0xFF2D303A,
    titlebar_bg: u32 = 0x99101116,
    glass_btn: u32 = 0xC7161820,
    glass_btn_hover: u32 = 0xE0262934,
    disabled_btn: u32 = 0x16FFFFFF,
    disabled_border: u32 = 0x26FFFFFF,
    disabled_text: u32 = 0x9EFFFFFF,

    // Inks
    ink: u32 = 0xFFFFFFFF,
    ink_2: u32 = 0xCCFFFFFF,
    ink_3: u32 = 0x8CFFFFFF,
    ink_4: u32 = 0x6EFFFFFF,

    // Borders
    rule: u32 = 0x14FFFFFF,
    rule_light: u32 = 0x38FFFFFF,
    window_border: u32 = 0x20FFFFFF,
    window_border_win10: u32 = 0xFF34363D,

    // Default Accent & Status
    accent: u32 = 0xFF1A6EE8,
    accent_hover: u32 = 0xFF2B7FFF,
    accent_light: u32 = 0xFF70CCFF,
    status_bg: u32 = 0xC70A0C10,
    status_border: u32 = 0x29FFFFFF,
    status_release: u32 = 0xFF4ADE80,
    status_beta: u32 = 0xFFE879F9,
    status_soon: u32 = 0xFFFBBF24,
    danger: u32 = 0xFFC42B1C,
    danger_bg: u32 = 0x38C42B1C,
    danger_border: u32 = 0x6EFF7266,

    // Layout
    window_width: i32 = 1280,
    window_height: i32 = 800,
    window_min_width: i32 = 1100,
    window_min_height: i32 = 700,
    titlebar_height: i32 = 40,
    caption_btn_width: i32 = 46,
    poster_width: f32 = 640.0,
    poster_height: f32 = 360.0,
    poster_radius: f32 = 14.0,
    detail_hero_height: f32 = 420.0,

    // Springs
    track_stiffness: f32 = 185.0,
    track_damping: f32 = 25.0,
    detail_stiffness: f32 = 205.0,
    detail_damping: f32 = 28.0,
    pivot_stiffness: f32 = 260.0,
    pivot_damping: f32 = 30.0,

    pub fn name(self: *const ThemeTokens) []const u8 {
        return self.name_buf[0..self.name_len];
    }
};

pub const LuaHost = struct {
    L: *lua_State,

    pub fn init() !LuaHost {
        const L = luaL_newstate() orelse return error.LuaOutOfMemory;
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
            if (readU32Field(self.L, -1, "paper_mica")) |v| tokens.paper_mica = v;
            if (readU32Field(self.L, -1, "paper_solid")) |v| tokens.paper_solid = v;
            if (readU32Field(self.L, -1, "paper_2")) |v| tokens.paper_2 = v;
            if (readU32Field(self.L, -1, "paper_3")) |v| tokens.paper_3 = v;
            if (readU32Field(self.L, -1, "titlebar_bg")) |v| tokens.titlebar_bg = v;
            if (readU32Field(self.L, -1, "glass_btn")) |v| tokens.glass_btn = v;
            if (readU32Field(self.L, -1, "glass_btn_hover")) |v| tokens.glass_btn_hover = v;
            if (readU32Field(self.L, -1, "disabled_btn")) |v| tokens.disabled_btn = v;
            if (readU32Field(self.L, -1, "disabled_border")) |v| tokens.disabled_border = v;
            if (readU32Field(self.L, -1, "disabled_text")) |v| tokens.disabled_text = v;
            if (readU32Field(self.L, -1, "ink")) |v| tokens.ink = v;
            if (readU32Field(self.L, -1, "ink_2")) |v| tokens.ink_2 = v;
            if (readU32Field(self.L, -1, "ink_3")) |v| tokens.ink_3 = v;
            if (readU32Field(self.L, -1, "ink_4")) |v| tokens.ink_4 = v;
            if (readU32Field(self.L, -1, "rule")) |v| tokens.rule = v;
            if (readU32Field(self.L, -1, "rule_light")) |v| tokens.rule_light = v;
            if (readU32Field(self.L, -1, "window_border")) |v| tokens.window_border = v;
            if (readU32Field(self.L, -1, "window_border_win10")) |v| tokens.window_border_win10 = v;
            if (readU32Field(self.L, -1, "accent")) |v| tokens.accent = v;
            if (readU32Field(self.L, -1, "accent_hover")) |v| tokens.accent_hover = v;
            if (readU32Field(self.L, -1, "accent_light")) |v| tokens.accent_light = v;
            if (readU32Field(self.L, -1, "status_bg")) |v| tokens.status_bg = v;
            if (readU32Field(self.L, -1, "status_border")) |v| tokens.status_border = v;
            if (readU32Field(self.L, -1, "status_release")) |v| tokens.status_release = v;
            if (readU32Field(self.L, -1, "status_beta")) |v| tokens.status_beta = v;
            if (readU32Field(self.L, -1, "status_soon")) |v| tokens.status_soon = v;
            if (readU32Field(self.L, -1, "danger")) |v| tokens.danger = v;
            if (readU32Field(self.L, -1, "danger_bg")) |v| tokens.danger_bg = v;
            if (readU32Field(self.L, -1, "danger_border")) |v| tokens.danger_border = v;
        }
        luaPop(self.L, 1);

        if (lua_getfield(self.L, -1, "layout") == LUA_TTABLE) {
            if (readIntField(self.L, -1, "window_width")) |v| tokens.window_width = @intCast(v);
            if (readIntField(self.L, -1, "window_height")) |v| tokens.window_height = @intCast(v);
            if (readIntField(self.L, -1, "window_min_width")) |v| tokens.window_min_width = @intCast(v);
            if (readIntField(self.L, -1, "window_min_height")) |v| tokens.window_min_height = @intCast(v);
            if (readIntField(self.L, -1, "titlebar_height")) |v| tokens.titlebar_height = @intCast(v);
            if (readIntField(self.L, -1, "caption_btn_width")) |v| tokens.caption_btn_width = @intCast(v);
            if (readF32Field(self.L, -1, "poster_width")) |v| tokens.poster_width = v;
            if (readF32Field(self.L, -1, "poster_height")) |v| tokens.poster_height = v;
            if (readF32Field(self.L, -1, "poster_radius")) |v| tokens.poster_radius = v;
            if (readF32Field(self.L, -1, "detail_hero_height")) |v| tokens.detail_hero_height = v;
        }
        luaPop(self.L, 1);

        if (lua_getfield(self.L, -1, "motion") == LUA_TTABLE) {
            if (readF32Field(self.L, -1, "track_stiffness")) |v| tokens.track_stiffness = v;
            if (readF32Field(self.L, -1, "track_damping")) |v| tokens.track_damping = v;
            if (readF32Field(self.L, -1, "detail_stiffness")) |v| tokens.detail_stiffness = v;
            if (readF32Field(self.L, -1, "detail_damping")) |v| tokens.detail_damping = v;
            if (readF32Field(self.L, -1, "pivot_stiffness")) |v| tokens.pivot_stiffness = v;
            if (readF32Field(self.L, -1, "pivot_damping")) |v| tokens.pivot_damping = v;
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

test "Lua 5.5.1 parses Expressive Fluent 2 theme schema v2 and sandboxes os/io" {
    var host = try LuaHost.init();
    defer host.deinit();

    try std.testing.expectEqual(@as(f64, 505.0), host.versionNumber());
    try std.testing.expect(host.isGlobalNil("os"));
    try std.testing.expect(host.isGlobalNil("io"));
    try std.testing.expect(host.isGlobalNil("debug"));

    const theme_src = @embedFile("fluent_dark.lua");
    const tokens = try host.evalThemeSource(theme_src, "@fluent_dark.lua");
    try std.testing.expectEqual(@as(u32, 2), tokens.schema_version);
    try std.testing.expectEqual(@as(u32, 0xFF17181D), tokens.paper);
    try std.testing.expectEqual(@as(f32, 640.0), tokens.poster_width);
    try std.testing.expectEqual(@as(f32, 185.0), tokens.track_stiffness);
}
