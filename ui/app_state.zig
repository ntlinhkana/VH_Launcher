const std = @import("std");
const d2d = @import("gfx/d2d.zig");
const cover_art = @import("gfx/cover_art.zig");
const spring = @import("spring.zig");
const lua_host = @import("lua_host.zig");
const core_ffi = @import("core_ffi.zig");

pub const APP_VERSION: [*:0]const u8 = "0.1.6";
pub const MAX_GAMES: usize = 32;
pub const MAX_VERSIONS: usize = 24;
pub const MAX_HISTORY: usize = 128;

pub const Screen = enum { home, detail, settings };
pub const PivotTab = enum { overview, versions, history };
pub const ReleaseState = enum { release, beta, coming_soon };
pub const HistoryStatus = enum { success, restored, failed };

pub const Palette = struct {
    accent: u32 = 0xFF1A6EE8,
    accent_hover: u32 = 0xFF2B7FFF,
    accent_light: u32 = 0xFF70CCFF,
    ambient_a: u32 = 0xFF1D6CE0,
    ambient_b: u32 = 0xFF7A2E68,
    ambient_c: u32 = 0xFF0A1426,
};

pub fn FixedStr(comptime cap: usize) type {
    return struct {
        buf: [cap]u8 = @splat(0),
        len: usize = 0,

        pub fn set(self: *@This(), s: []const u8) void {
            const n = @min(s.len, cap - 1);
            if (n > 0) @memcpy(self.buf[0..n], s[0..n]);
            self.buf[n] = 0;
            self.len = n;
        }

        pub fn clear(self: *@This()) void {
            self.buf[0] = 0;
            self.len = 0;
        }

        pub fn slice(self: *const @This()) []const u8 {
            return self.buf[0..self.len];
        }

        pub fn cstr(self: *const @This()) [*:0]const u8 {
            return @ptrCast(&self.buf);
        }
    };
}

pub const LiveVersion = struct {
    version: FixedStr(64) = .{},
    published_at: FixedStr(64) = .{},
    changelog: FixedStr(512) = .{},
};

pub const LiveHistoryItem = struct {
    id: i64 = 0,
    game_id: FixedStr(96) = .{},
    installed_version: FixedStr(64) = .{},
    installed_at: FixedStr(64) = .{},
    backup_dir: FixedStr(384) = .{},
    status: HistoryStatus = .success,
    message: FixedStr(384) = .{},
};

pub const LiveGame = struct {
    id: FixedStr(96) = .{},
    slug: FixedStr(96) = .{},
    title: FixedStr(192) = .{},
    description: FixedStr(640) = .{},
    note: FixedStr(384) = .{},
    vietnamese_version: FixedStr(64) = .{},
    credits: FixedStr(256) = .{},
    image_url: FixedStr(512) = .{},
    release_state: ReleaseState = .release,
    engine_profile: FixedStr(64) = .{},
    steam_id: FixedStr(32) = .{},
    patch_manifest_url: FixedStr(512) = .{},
    updated_at: FixedStr(64) = .{},
    latest_version: FixedStr(64) = .{},
    latest_changelog: FixedStr(512) = .{},
    latest_published_at: FixedStr(64) = .{},

    // Local DB state (from SQLite game_dirs & patch_history)
    saved_exe_path: FixedStr(512) = .{},
    installed_version: FixedStr(64) = .{},
    backup_dir: FixedStr(384) = .{},
    is_installed: bool = false,

    // Versions loaded on demand
    versions: [MAX_VERSIONS]LiveVersion = @splat(.{}),
    version_count: usize = 0,
    versions_loaded: bool = false,
    versions_loading: bool = false,

    // Visuals & GPU caches
    palette: Palette = .{},
    motif: cover_art.CoverMotif = .dreaminher,
    cover_bitmap: ?*d2d.GhBitmap = null,
    ambient_bitmap: ?*d2d.GhBitmap = null,
    has_real_cover: bool = false,
};

pub const HitKind = enum {
    none,
    title_settings,
    title_refresh,
    caption_min,
    caption_max,
    caption_close,
    chevron_left,
    chevron_right,
    card,
    home_primary_cta,
    home_detail_btn,
    home_retry_catalog,
    detail_back,
    detail_primary_cta,
    detail_steam_btn,
    detail_uninstall_btn,
    detail_exe_picker,
    detail_cancel_install,
    pivot_overview,
    pivot_versions,
    pivot_history,
    settings_back,
    settings_check_update,
    settings_install_update,
    settings_open_releases,
    settings_open_data_dir,
    settings_toggle_backdrop,
};

pub const HitTarget = struct {
    kind: HitKind = .none,
    index: usize = 0,
    rect: d2d.Rect = .{},
    hand_cursor: bool = true,
};

pub fn parseReleaseState(raw: []const u8) ReleaseState {
    if (std.ascii.eqlIgnoreCase(raw, "Beta")) return .beta;
    if (std.ascii.eqlIgnoreCase(raw, "Coming Soon") or std.ascii.eqlIgnoreCase(raw, "ComingSoon")) return .coming_soon;
    return .release;
}

pub fn parseHistoryStatus(raw: []const u8) HistoryStatus {
    if (std.ascii.eqlIgnoreCase(raw, "restored")) return .restored;
    if (std.ascii.eqlIgnoreCase(raw, "failed")) return .failed;
    return .success;
}

pub fn releaseLabel(s: ReleaseState) []const u8 {
    return switch (s) {
        .release => "Ổn định",
        .beta => "Thử nghiệm",
        .coming_soon => "Sắp ra mắt",
    };
}

pub fn historyStatusLabel(s: HistoryStatus) []const u8 {
    return switch (s) {
        .success => "Thành công",
        .restored => "Đã gỡ cài đặt",
        .failed => "Thất bại",
    };
}

pub fn stageLabel(stage: i32, is_uninstall: bool) []const u8 {
    return switch (stage) {
        core_ffi.GH_STAGE_PREPARE => if (is_uninstall) "Đang chuẩn bị khôi phục..." else "Đang tải thông tin gói bản dịch...",
        core_ffi.GH_STAGE_DOWNLOAD => "Đang tải xuống gói bản Việt hóa...",
        core_ffi.GH_STAGE_VERIFY => "Đang kiểm tra tính toàn vẹn tệp...",
        core_ffi.GH_STAGE_EXTRACT => "Đang giải nén tệp bản dịch...",
        core_ffi.GH_STAGE_BACKUP => "Đang sao lưu tệp gốc của game...",
        core_ffi.GH_STAGE_APPLY => "Đang áp dụng bản Việt hóa...",
        core_ffi.GH_STAGE_ROLLBACK => "Đang hoàn tác 100% tệp gốc...",
        core_ffi.GH_STAGE_RESTORE => "Đang khôi phục tệp gốc từ bản sao lưu...",
        core_ffi.GH_STAGE_COMPLETE => "Hoàn tất!",
        else => if (is_uninstall) "Đang gỡ bản Việt hóa..." else "Đang cài đặt bản Việt hóa...",
    };
}

pub fn defaultPaletteForIndex(idx: usize) Palette {
    const presets = [_]Palette{
        .{ .accent = 0xFF1A6EE8, .accent_hover = 0xFF2B7FFF, .accent_light = 0xFF70CCFF, .ambient_a = 0xFF1D6CE0, .ambient_b = 0xFF7A2E68, .ambient_c = 0xFF0A1426 },
        .{ .accent = 0xFFB5325D, .accent_hover = 0xFFCF3E6E, .accent_light = 0xFFFF8FB3, .ambient_a = 0xFFC92F64, .ambient_b = 0xFFE67E35, .ambient_c = 0xFF1F0D19 },
        .{ .accent = 0xFF0C7E88, .accent_hover = 0xFF1099A5, .accent_light = 0xFF5EEAD4, .ambient_a = 0xFF0B8C9C, .ambient_b = 0xFFD99A3A, .ambient_c = 0xFF071B24 },
        .{ .accent = 0xFFA96B10, .accent_hover = 0xFFC47E16, .accent_light = 0xFFF6C85F, .ambient_a = 0xFFC9881D, .ambient_b = 0xFF2F7A68, .ambient_c = 0xFF1B150B },
    };
    return presets[idx % presets.len];
}

pub fn fallbackMotifForSlug(slug: []const u8, idx: usize) cover_art.CoverMotif {
    if (std.mem.indexOf(u8, slug, "dream") != null) return .dreaminher;
    if (std.mem.indexOf(u8, slug, "kata") != null) return .katanegai;
    if (std.mem.indexOf(u8, slug, "cyano") != null) return .cyanotype;
    if (std.mem.indexOf(u8, slug, "holy") != null) return .holyundead;
    const all = [_]cover_art.CoverMotif{ .dreaminher, .katanegai, .cyanotype, .holyundead };
    return all[idx % all.len];
}

pub const AppState = struct {
    tokens: lua_host.ThemeTokens = .{},
    core_version: FixedStr(64) = .{},
    is_portable: bool = true,
    storage_uses_sqlite: bool = true,

    // Window / OS state
    dip_w: f32 = 1280.0,
    dip_h: f32 = 800.0,
    dpi_scale: f32 = 1.0,
    is_maximized: bool = false,
    os_build: u32 = 0,
    mica_requested: bool = true,
    mica_active: bool = false,

    // Live Catalog & SQLite History
    games: [MAX_GAMES]LiveGame = @splat(.{}),
    game_count: usize = 0,
    catalog_loading: bool = true,
    catalog_manual_refresh: bool = false,
    initial_catalog_loaded: bool = false,
    catalog_gen: u64 = 0,
    catalog_error: FixedStr(256) = .{},

    history: [MAX_HISTORY]LiveHistoryItem = @splat(.{}),
    history_count: usize = 0,

    // Navigation
    screen: Screen = .home,
    prev_screen: Screen = .home,
    pivot_tab: PivotTab = .overview,

    // Live Patching / Uninstall Operation State
    op_active: bool = false,
    op_is_uninstall: bool = false,
    op_game_id: FixedStr(96) = .{},
    op_stage: i32 = 0,
    op_percent: i32 = 0,
    op_bytes_done: i64 = 0,
    op_bytes_total: i64 = 0,
    op_files_done: i32 = 0,
    op_files_total: i32 = 0,
    op_current_file: FixedStr(256) = .{},
    op_error_game_id: FixedStr(96) = .{},
    op_error_msg: FixedStr(384) = .{},
    shimmer_phase: f32 = 0.0,

    // Live Portable Updater State
    update_checking: bool = false,
    update_installing: bool = false,
    update_available: bool = false,
    update_latest_ver: FixedStr(64) = .{},
    update_status_msg: FixedStr(256) = .{},

    // Continuous analytical physics springs & DSA filters (zero idle CPU when settled)
    track_spring: spring.Spring = spring.Spring.init(0.0),
    detail_spring: spring.Spring = spring.Spring.init(0.0),
    settings_spring: spring.Spring = spring.Spring.init(0.0),
    pivot_x_spring: spring.Spring = spring.Spring.init(0.0),
    pivot_w_spring: spring.Spring = spring.Spring.init(78.0),
    pivot_initialized: bool = false,
    chevron_l_hover: spring.Spring = spring.Spring.init(0.0),
    chevron_r_hover: spring.Spring = spring.Spring.init(0.0),
    tilt_x_spring: spring.Spring = spring.Spring.init(0.0),
    tilt_y_spring: spring.Spring = spring.Spring.init(0.0),
    detail_scroll: spring.Spring = spring.Spring.init(0.0),
    detail_max_scroll: f32 = 0.0,
    refresh_spinner: spring.RefreshSpinner = .{},
    refresh_settle: spring.Spring = spring.Spring.init(1.0),
    toast_spring: spring.Spring = spring.Spring.init(0.0),
    dt_smoother: spring.DtSmoother = .{},
    vel_tracker: spring.VelocityTracker = .{},

    // Pointer / Drag state
    mouse_x: f32 = -1000.0,
    mouse_y: f32 = -1000.0,
    mouse_inside: bool = false,
    hover_kind: HitKind = .none,
    hover_index: usize = 0,
    dragging_stage: bool = false,
    drag_moved: bool = false,
    drag_start_x: f32 = 0.0,
    drag_start_track: f32 = 0.0,
    drag_last_x: f32 = 0.0,
    drag_velocity_cards: f32 = 0.0,

    // Transient Fluent Toast
    toast_buf: [256]u8 = undefined,
    toast_len: usize = 0,
    toast_ttl: f32 = 0.0,

    // Live hit targets populated during each render pass
    hits: [64]HitTarget = undefined,
    hit_count: usize = 0,

    pub fn init(tokens: lua_host.ThemeTokens, core_ver: []const u8) AppState {
        var s = AppState{
            .tokens = tokens,
        };
        s.core_version.set(core_ver);
        return s;
    }

    pub fn coreVersion(self: *const AppState) []const u8 {
        return self.core_version.slice();
    }

    pub fn cardSignedDistance(self: *const AppState, idx: usize) f32 {
        if (self.game_count == 0) return 0.0;
        if (self.game_count <= 2) {
            return @as(f32, @floatFromInt(idx)) - self.track_spring.value;
        }
        return spring.wrapSignedDistance(idx, self.track_spring.value, self.game_count);
    }

    pub fn nearestIndex(self: *const AppState) usize {
        if (self.game_count == 0) return 0;
        if (self.game_count == 1) return 0;
        const rounded: i32 = @intFromFloat(@round(self.track_spring.value));
        if (self.game_count == 2) {
            return if (rounded <= 0) 0 else 1;
        }
        return spring.modIndex(rounded, self.game_count);
    }

    pub fn activeGame(self: *const AppState) ?*const LiveGame {
        if (self.game_count == 0) return null;
        return &self.games[self.nearestIndex()];
    }

    pub fn activeGameMut(self: *AppState) ?*LiveGame {
        if (self.game_count == 0) return null;
        return &self.games[self.nearestIndex()];
    }

    pub fn findGameIndexById(self: *const AppState, id: []const u8) ?usize {
        for (0..self.game_count) |i| {
            if (std.mem.eql(u8, self.games[i].id.slice(), id)) return i;
        }
        return null;
    }

    pub fn isOpRunningForGame(self: *const AppState, game_id: []const u8) bool {
        return self.op_active and std.mem.eql(u8, self.op_game_id.slice(), game_id);
    }

    pub fn hasErrorForGame(self: *const AppState, game_id: []const u8) bool {
        return self.op_error_msg.len > 0 and std.mem.eql(u8, self.op_error_game_id.slice(), game_id);
    }

    /// Recomputes `is_installed`, `installed_version`, and `backup_dir` for every game
    /// directly from SQLite `patch_history` (most recent row per game).
    pub fn recomputeInstallStatesFromHistory(self: *AppState) void {
        for (0..self.game_count) |gi| {
            self.games[gi].is_installed = false;
            self.games[gi].installed_version.clear();
            self.games[gi].backup_dir.clear();

            const gid = self.games[gi].id.slice();
            for (0..self.history_count) |hi| {
                const h = &self.history[hi];
                if (!std.mem.eql(u8, h.game_id.slice(), gid)) continue;
                // History is ordered DESC (newest first): first success/restored determines current state
                if (h.status == .success) {
                    self.games[gi].is_installed = true;
                    self.games[gi].installed_version.set(h.installed_version.slice());
                    self.games[gi].backup_dir.set(h.backup_dir.slice());
                    break;
                } else if (h.status == .restored) {
                    self.games[gi].is_installed = false;
                    self.games[gi].backup_dir.set(h.backup_dir.slice());
                    break;
                }
            }
        }
    }

    pub fn bakeAmbientForGame(self: *AppState, g: *d2d.Gfx, idx: usize) void {
        if (idx >= self.game_count) return;
        if (self.games[idx].ambient_bitmap) |old| {
            d2d.Gfx.destroyBitmap(old);
            self.games[idx].ambient_bitmap = null;
        }
        if (g.beginOffscreen(320, 200)) |abmp| {
            const p = self.games[idx].palette;
            const r = d2d.Rect{ .x = 0, .y = 0, .w = 320.0, .h = 200.0 };
            const stops_a = [_]d2d.GradientStop{
                .{ .pos = 0.0, .argb = spring.withAlpha(p.ambient_a, 0.36) },
                .{ .pos = 0.55, .argb = spring.withAlpha(p.ambient_a, 0.12) },
                .{ .pos = 1.0, .argb = 0x00000000 },
            };
            g.fillRadialGrad(r, 0, 320.0 * 0.54, 200.0 * 0.24, 320.0 * 0.62, 200.0 * 0.62, &stops_a);

            const stops_b = [_]d2d.GradientStop{
                .{ .pos = 0.0, .argb = spring.withAlpha(p.ambient_b, 0.26) },
                .{ .pos = 0.60, .argb = spring.withAlpha(p.ambient_b, 0.08) },
                .{ .pos = 1.0, .argb = 0x00000000 },
            };
            g.fillRadialGrad(r, 0, 320.0 * 0.20, 200.0 * 0.84, 320.0 * 0.52, 200.0 * 0.54, &stops_b);

            const stops_c = [_]d2d.GradientStop{
                .{ .pos = 0.0, .argb = spring.withAlpha(p.ambient_c, 0.52) },
                .{ .pos = 0.68, .argb = 0x00000000 },
            };
            g.fillLinearGrad(r, 0, 0, 0, 320.0 * 0.7, 200.0 * 0.8, &stops_c);

            if (g.endOffscreen()) {
                self.games[idx].ambient_bitmap = abmp;
            } else {
                d2d.Gfx.destroyBitmap(abmp);
            }
        }
    }

    pub fn bakeFallbackCoverForGame(self: *AppState, g: *d2d.Gfx, idx: usize) void {
        if (idx >= self.game_count) return;
        if (self.games[idx].cover_bitmap == null) {
            if (g.beginOffscreen(1280, 720)) |bmp| {
                cover_art.drawCoverArt(g, self.games[idx].motif, null, .{ .x = 0, .y = 0, .w = 1280.0, .h = 720.0 }, 1.0);
                if (g.endOffscreen()) {
                    self.games[idx].cover_bitmap = bmp;
                } else {
                    d2d.Gfx.destroyBitmap(bmp);
                }
            }
        }
        if (self.games[idx].ambient_bitmap == null) {
            self.bakeAmbientForGame(g, idx);
        }
    }

    pub fn applyRealCoverFile(self: *AppState, g: *d2d.Gfx, idx: usize, path_cstr: [*:0]const u8) bool {
        if (idx >= self.game_count) return false;
        var pal_arr: [6]u32 = .{ 0, 0, 0, 0, 0, 0 };
        const bmp = g.decodeBitmapFileWithPalette(path_cstr, &pal_arr) orelse return false;
        if (self.games[idx].cover_bitmap) |old| {
            d2d.Gfx.destroyBitmap(old);
        }
        self.games[idx].cover_bitmap = bmp;
        self.games[idx].has_real_cover = true;
        self.games[idx].palette = .{
            .accent = pal_arr[0],
            .accent_hover = pal_arr[1],
            .accent_light = pal_arr[2],
            .ambient_a = pal_arr[3],
            .ambient_b = pal_arr[4],
            .ambient_c = pal_arr[5],
        };
        self.bakeAmbientForGame(g, idx);
        return true;
    }

    pub fn releaseGpuCaches(self: *AppState) void {
        for (0..MAX_GAMES) |idx| {
            if (self.games[idx].cover_bitmap) |bmp| {
                d2d.Gfx.destroyBitmap(bmp);
                self.games[idx].cover_bitmap = null;
            }
            if (self.games[idx].ambient_bitmap) |abmp| {
                d2d.Gfx.destroyBitmap(abmp);
                self.games[idx].ambient_bitmap = null;
            }
            self.games[idx].has_real_cover = false;
        }
    }

    pub fn showToast(self: *AppState, msg: []const u8) void {
        const n = @min(msg.len, self.toast_buf.len);
        @memcpy(self.toast_buf[0..n], msg[0..n]);
        self.toast_len = n;
        self.toast_ttl = 3.2;
        self.toast_spring.target = 1.0;
    }

    pub fn toastText(self: *const AppState) []const u8 {
        if (self.toast_len == 0 or (self.toast_ttl <= 0.0 and self.toast_spring.value <= 0.01)) return "";
        return self.toast_buf[0..self.toast_len];
    }

    pub fn triggerRefreshSettle(self: *AppState) void {
        self.refresh_settle.value = 0.0;
        self.refresh_settle.velocity = 0.0;
        self.refresh_settle.target = 1.0;
    }

    pub fn stepCarousel(self: *AppState, delta: i32) void {
        if (self.game_count <= 1) return;
        const cur_target: i32 = @intFromFloat(@round(self.track_spring.target));
        if (self.game_count == 2) {
            // Smooth bounded toggle between 0 and 1 (zero wrap teleport!)
            const next = if (cur_target == 0) @as(i32, 1) else @as(i32, 0);
            self.track_spring.target = @floatFromInt(next);
            return;
        }
        self.track_spring.target = @floatFromInt(cur_target + delta);
    }

    pub fn focusGameIndex(self: *AppState, idx: usize) void {
        if (self.game_count == 0 or idx >= self.game_count) return;
        if (self.game_count <= 2) {
            self.track_spring.target = @floatFromInt(idx);
            return;
        }
        const d = spring.wrapSignedDistance(idx, self.track_spring.value, self.game_count);
        self.track_spring.target = @round(self.track_spring.value + d);
    }

    pub fn openDetail(self: *AppState, idx: usize) void {
        if (self.game_count == 0) return;
        self.focusGameIndex(idx);
        self.screen = .detail;
        self.detail_spring.target = 1.0;
        self.settings_spring.target = 0.0;
        self.detail_scroll.snap(0.0);
        self.pivot_initialized = false;
    }

    pub fn closeDetailToHome(self: *AppState) void {
        self.screen = .home;
        self.detail_spring.target = 0.0;
        self.settings_spring.target = 0.0;
        self.detail_scroll.target = 0.0;
    }

    pub fn openSettings(self: *AppState) void {
        if (self.screen == .settings) {
            self.closeSettings();
        } else {
            self.prev_screen = self.screen;
            self.screen = .settings;
            self.settings_spring.target = 1.0;
        }
    }

    pub fn closeSettings(self: *AppState) void {
        if (self.screen != .settings) return;
        self.screen = if (self.prev_screen == .detail) .detail else .home;
        self.settings_spring.target = 0.0;
    }

    pub fn clearHits(self: *AppState) void {
        self.hit_count = 0;
    }

    pub fn pushHit(self: *AppState, kind: HitKind, index: usize, rect: d2d.Rect, hand_cursor: bool) void {
        if (self.hit_count >= self.hits.len) return;
        self.hits[self.hit_count] = .{
            .kind = kind,
            .index = index,
            .rect = rect,
            .hand_cursor = hand_cursor,
        };
        self.hit_count += 1;
    }

    pub fn hitTest(self: *const AppState, px: f32, py: f32) HitTarget {
        var i = self.hit_count;
        while (i > 0) {
            i -= 1;
            const h = self.hits[i];
            if (h.rect.contains(px, py)) return h;
        }
        return .{};
    }

    pub fn blendedPalette(self: *const AppState) Palette {
        if (self.game_count == 0) return .{};
        if (self.game_count == 1) return self.games[0].palette;
        if (self.game_count == 2) {
            const frac = spring.clamp01(self.track_spring.value);
            const p0 = self.games[0].palette;
            const p1 = self.games[1].palette;
            return .{
                .accent = spring.lerpArgb(p0.accent, p1.accent, frac),
                .accent_hover = spring.lerpArgb(p0.accent_hover, p1.accent_hover, frac),
                .accent_light = spring.lerpArgb(p0.accent_light, p1.accent_light, frac),
                .ambient_a = spring.lerpArgb(p0.ambient_a, p1.ambient_a, frac),
                .ambient_b = spring.lerpArgb(p0.ambient_b, p1.ambient_b, frac),
                .ambient_c = spring.lerpArgb(p0.ambient_c, p1.ambient_c, frac),
            };
        }
        const n = self.game_count;
        const base = @floor(self.track_spring.value);
        const frac = self.track_spring.value - base;
        const idx0 = spring.modIndex(@intFromFloat(base), n);
        const idx1 = spring.modIndex(@as(i32, @intFromFloat(base)) + 1, n);
        const p0 = self.games[idx0].palette;
        const p1 = self.games[idx1].palette;
        return .{
            .accent = spring.lerpArgb(p0.accent, p1.accent, frac),
            .accent_hover = spring.lerpArgb(p0.accent_hover, p1.accent_hover, frac),
            .accent_light = spring.lerpArgb(p0.accent_light, p1.accent_light, frac),
            .ambient_a = spring.lerpArgb(p0.ambient_a, p1.ambient_a, frac),
            .ambient_b = spring.lerpArgb(p0.ambient_b, p1.ambient_b, frac),
            .ambient_c = spring.lerpArgb(p0.ambient_c, p1.ambient_c, frac),
        };
    }

    pub fn tick(self: *AppState, raw_dt: f32) bool {
        const dt = self.dt_smoother.push(raw_dt);
        var active = false;

        if (!self.dragging_stage) {
            const track_cfg = spring.SpringConfig{
                .stiffness = self.tokens.track_stiffness,
                .damping = self.tokens.track_damping,
                .epsilon = 0.0005,
            };
            if (self.track_spring.step(dt, track_cfg)) active = true;
        } else {
            active = true;
        }

        const detail_cfg = spring.SpringConfig{
            .stiffness = 225.0,
            .damping = 30.0,
            .epsilon = 0.0008,
        };
        if (self.detail_spring.step(dt, detail_cfg)) active = true;

        const settings_cfg = spring.SpringConfig{
            .stiffness = 235.0,
            .damping = 30.8,
            .epsilon = 0.0008,
        };
        if (self.settings_spring.step(dt, settings_cfg)) active = true;

        const pivot_cfg = spring.SpringConfig{
            .stiffness = self.tokens.pivot_stiffness,
            .damping = self.tokens.pivot_damping,
            .epsilon = 0.08,
        };
        if (self.pivot_x_spring.step(dt, pivot_cfg)) active = true;
        if (self.pivot_w_spring.step(dt, pivot_cfg)) active = true;

        const hover_cfg = spring.SpringConfig{
            .stiffness = 260.0,
            .damping = 28.0,
            .epsilon = 0.002,
        };
        self.chevron_l_hover.target = if (self.hover_kind == .chevron_left) 1.0 else 0.0;
        self.chevron_r_hover.target = if (self.hover_kind == .chevron_right) 1.0 else 0.0;
        if (self.chevron_l_hover.step(dt, hover_cfg)) active = true;
        if (self.chevron_r_hover.step(dt, hover_cfg)) active = true;

        const tilt_cfg = spring.SpringConfig{
            .stiffness = 140.0,
            .damping = 22.0,
            .epsilon = 0.02,
        };
        if (self.tilt_x_spring.step(dt, tilt_cfg)) active = true;
        if (self.tilt_y_spring.step(dt, tilt_cfg)) active = true;

        const scroll_cfg = spring.SpringConfig{
            .stiffness = 220.0,
            .damping = 28.0,
            .epsilon = 0.15,
        };
        self.detail_scroll.target = std.math.clamp(self.detail_scroll.target, 0.0, self.detail_max_scroll);
        if (self.detail_scroll.step(dt, scroll_cfg)) active = true;

        if (self.refresh_spinner.step(dt)) active = true;

        const settle_cfg = spring.SpringConfig{
            .stiffness = 210.0,
            .damping = 29.0,
            .epsilon = 0.001,
        };
        if (self.refresh_settle.step(dt, settle_cfg)) active = true;

        if (self.op_active or self.catalog_loading or self.update_checking or self.update_installing) {
            self.shimmer_phase = @mod(self.shimmer_phase + dt * 0.95, 1.0);
            active = true;
        }

        if (self.toast_ttl > 0.0) {
            self.toast_ttl -= dt;
            if (self.toast_ttl <= 0.0) {
                self.toast_ttl = 0.0;
                self.toast_spring.target = 0.0;
            }
            active = true;
        }
        const toast_cfg = spring.SpringConfig{
            .stiffness = 260.0,
            .damping = 28.0,
            .epsilon = 0.002,
        };
        if (self.toast_spring.step(dt, toast_cfg)) active = true;

        return active;
    }
};
