const std = @import("std");
const d2d = @import("gfx/d2d.zig");
const cover_art = @import("gfx/cover_art.zig");
const spring = @import("spring.zig");
const lua_host = @import("lua_host.zig");

pub const Screen = enum { home, detail, settings };
pub const PivotTab = enum { overview, versions, history };
pub const ReleaseState = enum { release, beta, coming_soon };
pub const DetailScenario = enum { idle, installing, installed, rollback_error };
pub const HistoryStatus = enum { success, restored, failed };

pub const Palette = struct {
    accent: u32,
    accent_hover: u32,
    accent_light: u32,
    ambient_a: u32,
    ambient_b: u32,
    ambient_c: u32,
};

pub const GameVersion = struct {
    version: []const u8,
    published_at: []const u8,
    changelog: []const u8,
};

pub const HistoryItem = struct {
    game_index: usize,
    installed_version: []const u8,
    installed_at: []const u8,
    backup_dir: []const u8,
    status: HistoryStatus,
    message: []const u8,
};

pub const GameEntry = struct {
    id: []const u8,
    slug: []const u8,
    chapter: []const u8,
    title: []const u8,
    short_title: []const u8,
    jp_subtitle: []const u8,
    description: []const u8,
    note: []const u8,
    vietnamese_version: []const u8,
    credits: []const u8,
    release_state: ReleaseState,
    engine_profile: []const u8,
    steam_id: ?[]const u8,
    installed_default: bool,
    default_exe_path: []const u8,
    default_backup_dir: []const u8,
    palette: Palette,
    motif: cover_art.CoverMotif,
    versions: []const GameVersion,
};

pub const HitKind = enum {
    none,
    title_settings,
    caption_min,
    caption_max,
    caption_close,
    chevron_left,
    chevron_right,
    card,
    home_primary_cta,
    home_detail_btn,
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
    settings_open_releases,
    settings_toggle_backdrop,
    settings_reload_theme,
};

pub const HitTarget = struct {
    kind: HitKind = .none,
    index: usize = 0,
    rect: d2d.Rect = .{},
    hand_cursor: bool = true,
};

pub const sample_games = [_]GameEntry{
    .{
        .id = "dreaminher",
        .slug = "dreaminher",
        .chapter = "01",
        .title = "Dreamin' Her -Boku wa, Kanojo no Yume o Miru.",
        .short_title = "Dreamin' Her",
        .jp_subtitle = "僕は、彼女の夢を見る。",
        .description = "Tuyệt vọng vì bị thanh mai trúc mã rời bỏ, chàng trai chìm vào giấc mơ hư ảo bên cạnh phiên bản hoàn hảo không bao giờ phản bội của em.",
        .note = "Tương thích bản Steam & bản gốc. Tự động sao lưu tệp gốc sang thư mục AppData.",
        .vietnamese_version = "1.0.2",
        .credits = "Kanarina (Dịch thuật) · Hian (Kỹ thuật) · HighDel4y (UI)",
        .release_state = .release,
        .engine_profile = "Ren'Py",
        .steam_id = "1853460",
        .installed_default = true,
        .default_exe_path = "D:\\Visual Novels\\夢を見る\\DreaminHer\\DreaminHer.exe",
        .default_backup_dir = "%APPDATA%\\com.gekkahima.launcher\\backups\\dreaminher\\20260320_221004",
        .palette = .{
            .accent = 0xFF1A6EE8,
            .accent_hover = 0xFF2B7FFF,
            .accent_light = 0xFF70CCFF,
            .ambient_a = 0xFF1D6CE0,
            .ambient_b = 0xFF7A2E68,
            .ambient_c = 0xFF0A1426,
        },
        .motif = .dreaminher,
        .versions = &[_]GameVersion{
            .{
                .version = "1.0.2",
                .published_at = "18/03/2026 · 21:15",
                .changelog = "Sửa hiển thị dấu tiếng Việt trên màn hình HiDPI 150%, hiệu đính toàn bộ chương 4 và tối ưu gói tài nguyên giao diện.",
            },
            .{
                .version = "1.0.1",
                .published_at = "12/03/2026 · 16:40",
                .changelog = "Sửa lỗi xuống dòng ở phần hồi tưởng cuối chương 2 và cân chỉnh lại khoảng cách hộp thoại.",
            },
            .{
                .version = "1.0.0",
                .published_at = "08/03/2026 · 19:00",
                .changelog = "Phát hành chính thức bản Việt hóa hoàn chỉnh 100% các tuyến truyện và ngoại truyện.",
            },
        },
    },
    .{
        .id = "cyanotype-daydream",
        .slug = "cyanotype-daydream",
        .chapter = "02",
        .title = "白昼夢の青写真 — Cyanotype Daydream",
        .short_title = "Cyanotype Daydream",
        .jp_subtitle = "The Girl Who Dreamed the World",
        .description = "Tỉnh dậy không còn ký ức, Kaito bước qua ba giấc mơ đan xen giữa nắng hè, nhà hát cổ điển và phòng thí nghiệm ánh sáng để tìm lại Yonagi.",
        .note = "Hỗ trợ đầy đủ đường dẫn Unicode tiếng Việt & tiếng Nhật, xác minh SHA-256 trước khi ghi.",
        .vietnamese_version = "1.1.0",
        .credits = "GekkaHima Team · QC & Font Engineering",
        .release_state = .release,
        .engine_profile = "Native",
        .steam_id = "1607200",
        .installed_default = false,
        .default_exe_path = "D:\\Visual Novels\\白昼夢の青写真\\CyanotypeDaydream.exe",
        .default_backup_dir = "D:\\Visual Novels\\白昼夢の青写真\\bak\\cyanotype-daydream",
        .palette = .{
            .accent = 0xFF0C7E88,
            .accent_hover = 0xFF1099A5,
            .accent_light = 0xFF5EEAD4,
            .ambient_a = 0xFF0B8C9C,
            .ambient_b = 0xFFD99A3A,
            .ambient_c = 0xFF071B24,
        },
        .motif = .cyanotype,
        .versions = &[_]GameVersion{
            .{
                .version = "1.1.0",
                .published_at = "22/03/2026 · 14:30",
                .changelog = "Bổ sung bản dịch ngoại truyện Case 0, căn chỉnh lại kerning font Việt hóa và cập nhật CG phụ đề.",
            },
            .{
                .version = "1.0.0",
                .published_at = "02/02/2026 · 20:00",
                .changelog = "Bản phát hành hoàn chỉnh cho cả ba chương Case 1, Case 2 và Case 3.",
            },
        },
    },
    .{
        .id = "katanegai",
        .slug = "katanegai",
        .chapter = "03",
        .title = "Katanegai — 片恋の記憶",
        .short_title = "Katanegai",
        .jp_subtitle = "Hoàng hôn sơn trà & lời hẹn ước",
        .description = "Giữa buổi chiều hoàng hôn đỏ thẫm trên con dốc đền cổ, những mảnh ký ức bị lãng quên dần hé lộ lời hứa dang dở từ mùa thu năm ấy.",
        .note = "Bản Beta đang mở thử nghiệm cộng đồng. Nên giữ bản sao lưu gốc trước khi cập nhật.",
        .vietnamese_version = "0.4.0-beta",
        .credits = "Kanarina · Hian · HighDel4y",
        .release_state = .beta,
        .engine_profile = "Native",
        .steam_id = null,
        .installed_default = false,
        .default_exe_path = "D:\\Visual Novels\\Katanegai - 片恋の記憶\\Katanegai.exe",
        .default_backup_dir = "D:\\Visual Novels\\Katanegai - 片恋の記憶\\bak\\katanegai",
        .palette = .{
            .accent = 0xFFB5325D,
            .accent_hover = 0xFFCF3E6E,
            .accent_light = 0xFFFF8FB3,
            .ambient_a = 0xFFC92F64,
            .ambient_b = 0xFFE67E35,
            .ambient_c = 0xFF1F0D19,
        },
        .motif = .katanegai,
        .versions = &[_]GameVersion{
            .{
                .version = "0.4.0-beta",
                .published_at = "07/03/2026 · 10:00",
                .changelog = "Hoàn thiện dịch thuật phần mở đầu và chương 1, kiểm thử font trên Windows 10 & 11.",
            },
        },
    },
    .{
        .id = "holy-undead",
        .slug = "holy-undead",
        .chapter = "04",
        .title = "Holy Undead ~Seijo ni Tensei Shite Otomodachi o Fuyashimasu~",
        .short_title = "Holy Undead",
        .jp_subtitle = "聖女に転生してお友達を増やします",
        .description = "Tử linh pháp sư cô độc bất ngờ chuyển sinh thành thánh nữ tại vương đô lộng lẫy — mở ra hành trình dở khóc dở cười để kết bạn giữa ánh hào quang.",
        .note = "Dự án đang biên dịch & QA — bản vá công khai sẽ mở khóa ngay khi hoàn thiện.",
        .vietnamese_version = "0.0.0",
        .credits = "Project Lead: GekkaHima Team",
        .release_state = .coming_soon,
        .engine_profile = "Ren'Py",
        .steam_id = null,
        .installed_default = false,
        .default_exe_path = "",
        .default_backup_dir = "",
        .palette = .{
            .accent = 0xFFA96B10,
            .accent_hover = 0xFFC47E16,
            .accent_light = 0xFFF6C85F,
            .ambient_a = 0xFFC9881D,
            .ambient_b = 0xFF2F7A68,
            .ambient_c = 0xFF1B150B,
        },
        .motif = .holyundead,
        .versions = &[_]GameVersion{},
    },
};

pub const sample_history = [_]HistoryItem{
    .{
        .game_index = 0,
        .installed_version = "1.0.2",
        .installed_at = "20/03/2026 · 22:10",
        .backup_dir = "%APPDATA%\\com.gekkahima.launcher\\backups\\dreaminher\\20260320_221004",
        .status = .success,
        .message = "Cài đặt thành công 14 tệp bản dịch (giữ nguyên bản sao lưu gốc).",
    },
    .{
        .game_index = 0,
        .installed_version = "1.0.1",
        .installed_at = "13/03/2026 · 11:04",
        .backup_dir = "%APPDATA%\\com.gekkahima.launcher\\backups\\dreaminher\\20260309_194511",
        .status = .success,
        .message = "Cập nhật nhanh 3 tệp kịch bản chương 2.",
    },
    .{
        .game_index = 0,
        .installed_version = "1.0.0",
        .installed_at = "09/03/2026 · 19:45",
        .backup_dir = "%APPDATA%\\com.gekkahima.launcher\\backups\\dreaminher\\20260309_194511",
        .status = .restored,
        .message = "Đã gỡ bản Việt hóa và khôi phục 14 tệp gốc từ bản sao lưu.",
    },
    .{
        .game_index = 1,
        .installed_version = "1.1.0",
        .installed_at = "23/03/2026 · 09:20",
        .backup_dir = "D:\\Visual Novels\\白昼夢の青写真\\bak\\cyanotype-daydream\\20260323_092012",
        .status = .success,
        .message = "Cài đặt thành công 22 tệp bản dịch và phụ đề CG.",
    },
};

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

pub const AppState = struct {
    tokens: lua_host.ThemeTokens = .{},
    core_version_buf: [64]u8 = undefined,
    core_version_len: usize = 0,

    // Window / OS state
    dip_w: f32 = 1280.0,
    dip_h: f32 = 800.0,
    dpi_scale: f32 = 1.0,
    is_maximized: bool = false,
    os_build: u32 = 0,
    mica_requested: bool = true,
    mica_active: bool = false,

    // Navigation
    screen: Screen = .home,
    prev_screen: Screen = .home,
    pivot_tab: PivotTab = .overview,
    scenarios: [sample_games.len]DetailScenario = .{ .installed, .idle, .idle, .idle },
    exe_overrides: [sample_games.len][512]u8 = undefined,
    exe_override_lens: [sample_games.len]usize = .{ 0, 0, 0, 0 },
    cover_bitmaps: [sample_games.len]?*d2d.GhBitmap = .{ null, null, null, null },
    ambient_bitmaps: [sample_games.len]?*d2d.GhBitmap = .{ null, null, null, null },

    // Continuous physics springs (zero idle CPU when settled)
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

    // Simulated live progress shimmer (M4 UI preview; wired to live FPC core in M6)
    install_progress: f32 = 0.0,
    shimmer_phase: f32 = 0.0,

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
    hits: [48]HitTarget = undefined,
    hit_count: usize = 0,

    pub fn init(tokens: lua_host.ThemeTokens, core_ver: []const u8) AppState {
        var s = AppState{
            .tokens = tokens,
        };
        const n = @min(core_ver.len, s.core_version_buf.len);
        @memcpy(s.core_version_buf[0..n], core_ver[0..n]);
        s.core_version_len = n;
        for (0..sample_games.len) |i| {
            s.scenarios[i] = if (sample_games[i].installed_default) .installed else .idle;
        }
        return s;
    }

    pub fn coreVersion(self: *const AppState) []const u8 {
        return self.core_version_buf[0..self.core_version_len];
    }

    /// Pre-bakes procedural 16:9 cover artworks (1280x720) and soft ambient glows (320x200)
    /// ONCE into GPU VRAM textures so per-frame rendering runs in <0.5ms at 120-240 FPS.
    pub fn bakeGpuCaches(self: *AppState, g: *d2d.Gfx) void {
        for (0..sample_games.len) |idx| {
            const game = &sample_games[idx];
            if (self.cover_bitmaps[idx] == null) {
                if (g.beginOffscreen(1280, 720)) |bmp| {
                    cover_art.drawCoverArt(g, game.motif, null, .{ .x = 0, .y = 0, .w = 1280.0, .h = 720.0 }, 1.0);
                    if (g.endOffscreen()) {
                        self.cover_bitmaps[idx] = bmp;
                    } else {
                        d2d.Gfx.destroyBitmap(bmp);
                    }
                }
            }
            if (self.ambient_bitmaps[idx] == null) {
                if (g.beginOffscreen(320, 200)) |abmp| {
                    const p = game.palette;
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
                        self.ambient_bitmaps[idx] = abmp;
                    } else {
                        d2d.Gfx.destroyBitmap(abmp);
                    }
                }
            }
        }
    }

    pub fn releaseGpuCaches(self: *AppState) void {
        for (0..sample_games.len) |idx| {
            if (self.cover_bitmaps[idx]) |bmp| {
                d2d.Gfx.destroyBitmap(bmp);
                self.cover_bitmaps[idx] = null;
            }
            if (self.ambient_bitmaps[idx]) |abmp| {
                d2d.Gfx.destroyBitmap(abmp);
                self.ambient_bitmaps[idx] = null;
            }
        }
    }

    pub fn nearestIndex(self: *const AppState) usize {
        const rounded: i32 = @intFromFloat(@round(self.track_spring.value));
        return spring.modIndex(rounded, sample_games.len);
    }

    pub fn activeGame(self: *const AppState) *const GameEntry {
        return &sample_games[self.nearestIndex()];
    }

    pub fn activeScenario(self: *const AppState) DetailScenario {
        return self.scenarios[self.nearestIndex()];
    }

    pub fn activeExePath(self: *const AppState, idx: usize) []const u8 {
        if (self.exe_override_lens[idx] > 0) {
            return self.exe_overrides[idx][0..self.exe_override_lens[idx]];
        }
        return sample_games[idx].default_exe_path;
    }

    pub fn setExeOverride(self: *AppState, idx: usize, path: []const u8) void {
        const n = @min(path.len, self.exe_overrides[idx].len);
        @memcpy(self.exe_overrides[idx][0..n], path[0..n]);
        self.exe_override_lens[idx] = n;
    }

    pub fn showToast(self: *AppState, msg: []const u8) void {
        const n = @min(msg.len, self.toast_buf.len);
        @memcpy(self.toast_buf[0..n], msg[0..n]);
        self.toast_len = n;
        self.toast_ttl = 3.2;
    }

    pub fn toastText(self: *const AppState) []const u8 {
        if (self.toast_ttl <= 0.0) return "";
        return self.toast_buf[0..self.toast_len];
    }

    pub fn stepCarousel(self: *AppState, delta: i32) void {
        const cur_target: i32 = @intFromFloat(@round(self.track_spring.target));
        self.track_spring.target = @floatFromInt(cur_target + delta);
    }

    pub fn focusGameIndex(self: *AppState, idx: usize) void {
        const d = spring.wrapSignedDistance(idx, self.track_spring.value, sample_games.len);
        self.track_spring.target = @round(self.track_spring.value + d);
    }

    pub fn openDetail(self: *AppState, idx: usize) void {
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

    /// Topmost hit test (last painted wins)
    pub fn hitTest(self: *const AppState, px: f32, py: f32) HitTarget {
        var i = self.hit_count;
        while (i > 0) {
            i -= 1;
            const h = self.hits[i];
            if (h.rect.contains(px, py)) return h;
        }
        return .{};
    }

    /// Computes continuously blended adaptive accent palette across nearest neighbors
    pub fn blendedPalette(self: *const AppState) Palette {
        const n = sample_games.len;
        const base = @floor(self.track_spring.value);
        const frac = self.track_spring.value - base;
        const idx0 = spring.modIndex(@intFromFloat(base), n);
        const idx1 = spring.modIndex(@as(i32, @intFromFloat(base)) + 1, n);
        const p0 = sample_games[idx0].palette;
        const p1 = sample_games[idx1].palette;
        return .{
            .accent = spring.lerpArgb(p0.accent, p1.accent, frac),
            .accent_hover = spring.lerpArgb(p0.accent_hover, p1.accent_hover, frac),
            .accent_light = spring.lerpArgb(p0.accent_light, p1.accent_light, frac),
            .ambient_a = spring.lerpArgb(p0.ambient_a, p1.ambient_a, frac),
            .ambient_b = spring.lerpArgb(p0.ambient_b, p1.ambient_b, frac),
            .ambient_c = spring.lerpArgb(p0.ambient_c, p1.ambient_c, frac),
        };
    }

    /// Steps all active physics springs & animations.
    /// Returns true if another frame is needed; false means 100% at rest (0% idle CPU/GPU!).
    pub fn tick(self: *AppState, raw_dt: f32) bool {
        const dt = std.math.clamp(raw_dt, 0.001, 0.05);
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

        // Critically damped detail & settings springs (zeta = 1.0 -> crisp, liquid, zero overshoot)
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

        // Animated shimmer & simulated install progression when active
        const idx = self.nearestIndex();
        if (self.scenarios[idx] == .installing) {
            self.shimmer_phase = @mod(self.shimmer_phase + dt * 0.95, 1.0);
            self.install_progress += dt * 0.14;
            if (self.install_progress >= 1.0) {
                self.install_progress = 0.0;
                self.scenarios[idx] = .installed;
                self.showToast("Cài đặt bản Việt hóa thành công (đã tạo bản sao lưu gốc).");
            }
            active = true;
        }

        if (self.toast_ttl > 0.0) {
            self.toast_ttl -= dt;
            if (self.toast_ttl < 0.0) self.toast_ttl = 0.0;
            active = true;
        }

        return active;
    }
};
