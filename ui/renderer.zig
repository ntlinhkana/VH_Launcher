const std = @import("std");
const d2d = @import("gfx/d2d.zig");
const icons = @import("gfx/fluent_icons.zig");
const cover_art = @import("gfx/cover_art.zig");
const spring = @import("spring.zig");
const state = @import("app_state.zig");

const SYSTEMTIME = extern struct {
    wYear: u16,
    wMonth: u16,
    wDayOfWeek: u16,
    wDay: u16,
    wHour: u16,
    wMinute: u16,
    wSecond: u16,
    wMilliseconds: u16,
};

const FILETIME = extern struct {
    dwLowDateTime: u32,
    dwHighDateTime: u32,
};

extern "kernel32" fn SystemTimeToFileTime(lpSystemTime: *const SYSTEMTIME, lpFileTime: *FILETIME) callconv(.winapi) i32;
extern "kernel32" fn FileTimeToSystemTime(lpFileTime: *const FILETIME, lpSystemTime: *SYSTEMTIME) callconv(.winapi) i32;
extern "kernel32" fn SystemTimeToTzSpecificLocalTime(lpTimeZoneInformation: ?*const anyopaque, lpUniversalTime: *const SYSTEMTIME, lpLocalTime: *SYSTEMTIME) callconv(.winapi) i32;

fn parseDigitsU16(s: []const u8) ?u16 {
    if (s.len == 0) return null;
    var val: u32 = 0;
    for (s) |ch| {
        if (ch < '0' or ch > '9') return null;
        val = val * 10 + (ch - '0');
    }
    if (val > 65535) return null;
    return @intCast(val);
}

fn formatTimestampLocal(raw: []const u8, empty_fallback: []const u8, out_buf: []u8) []const u8 {
    const s = std.mem.trim(u8, raw, " \t\r\n");
    if (s.len == 0) return empty_fallback;
    if (s.len < 10 or s[4] != '-' or s[7] != '-') return s;

    const year = parseDigitsU16(s[0..4]) orelse return s;
    const month = parseDigitsU16(s[5..7]) orelse return s;
    const day = parseDigitsU16(s[8..10]) orelse return s;
    if (year < 1601 or month < 1 or month > 12 or day < 1 or day > 31) return s;

    if (s.len == 10) {
        return std.fmt.bufPrint(out_buf, "{d:0>2}/{d:0>2}/{d:0>4}", .{ day, month, year }) catch s;
    }

    if (s.len < 16 or (s[10] != 'T' and s[10] != 't' and s[10] != ' ') or s[13] != ':') {
        return std.fmt.bufPrint(out_buf, "{d:0>2}/{d:0>2}/{d:0>4}", .{ day, month, year }) catch s;
    }

    const hour = parseDigitsU16(s[11..13]) orelse return s;
    const minute = parseDigitsU16(s[14..16]) orelse return s;
    if (hour > 23 or minute > 59) return s;

    var second: u16 = 0;
    var pos: usize = 16;
    if (s.len >= 19 and s[16] == ':') {
        second = parseDigitsU16(s[17..19]) orelse 0;
        if (second > 59) second = 0;
        pos = 19;
    }
    if (pos < s.len and s[pos] == '.') {
        pos += 1;
        while (pos < s.len and s[pos] >= '0' and s[pos] <= '9') : (pos += 1) {}
    }

    var has_tz = false;
    var offset_min: i64 = 0;
    if (pos < s.len) {
        if (s[pos] == 'Z' or s[pos] == 'z') {
            has_tz = true;
            offset_min = 0;
        } else if ((s[pos] == '+' or s[pos] == '-') and pos + 3 <= s.len) {
            const sign: i64 = if (s[pos] == '+') 1 else -1;
            if (parseDigitsU16(s[pos + 1 .. pos + 3])) |tz_h| {
                var tz_m: u16 = 0;
                const m_pos = if (pos + 3 < s.len and s[pos + 3] == ':') pos + 4 else pos + 3;
                if (m_pos + 2 <= s.len) {
                    tz_m = parseDigitsU16(s[m_pos .. m_pos + 2]) orelse 0;
                }
                if (tz_h <= 23 and tz_m <= 59) {
                    has_tz = true;
                    offset_min = sign * (@as(i64, tz_h) * 60 + @as(i64, tz_m));
                }
            }
        }
    }

    var disp = SYSTEMTIME{
        .wYear = year,
        .wMonth = month,
        .wDayOfWeek = 0,
        .wDay = day,
        .wHour = hour,
        .wMinute = minute,
        .wSecond = second,
        .wMilliseconds = 0,
    };

    if (has_tz) {
        var utc = disp;
        if (offset_min != 0) {
            var ft: FILETIME = undefined;
            if (SystemTimeToFileTime(&utc, &ft) != 0) {
                const ticks: i64 = @intCast((@as(u64, ft.dwHighDateTime) << 32) | @as(u64, ft.dwLowDateTime));
                const shifted: i64 = ticks - offset_min * 60 * 10_000_000;
                if (shifted >= 0) {
                    const u_ticks: u64 = @intCast(shifted);
                    var utc_ft = FILETIME{
                        .dwLowDateTime = @truncate(u_ticks),
                        .dwHighDateTime = @truncate(u_ticks >> 32),
                    };
                    var norm_utc: SYSTEMTIME = undefined;
                    if (FileTimeToSystemTime(&utc_ft, &norm_utc) != 0) {
                        utc = norm_utc;
                    }
                }
            }
        }
        var local: SYSTEMTIME = undefined;
        if (SystemTimeToTzSpecificLocalTime(null, &utc, &local) != 0) {
            disp = local;
        }
    }

    return std.fmt.bufPrint(out_buf, "{d:0>2}:{d:0>2} · {d:0>2}/{d:0>2}/{d:0>4}", .{
        disp.wHour,
        disp.wMinute,
        disp.wDay,
        disp.wMonth,
        disp.wYear,
    }) catch s;
}

pub fn render(g: *d2d.Gfx, app: *state.AppState) void {
    app.clearHits();

    const w = app.dip_w;
    const h = app.dip_h;
    const tokens = &app.tokens;
    const pal = app.blendedPalette();

    const base_clear = if (app.mica_active) tokens.paper_mica else tokens.paper_solid;
    if (!g.beginFrame(base_clear)) return;

    drawAmbientBleed(g, app, w, h);

    g.drawNoiseGrain(.{ .x = 0, .y = 0, .w = w, .h = h }, 0.028);

    const detail_t = spring.clamp01(app.detail_spring.value);
    const settings_t = spring.clamp01(app.settings_spring.value);
    const modal_t = spring.clamp01(app.modal_spring.value);
    const allow_bg_hits = !app.confirm_uninstall_open and modal_t < 0.08;
    const show_under = settings_t < 0.995;
    const allow_under_hits = settings_t < 0.12 and allow_bg_hits;

    if (show_under) {
        const under_alpha = 1.0 - spring.smoothstep(0.0, 0.42, settings_t);
        const under_scale = 1.0 - 0.032 * settings_t;
        if (under_alpha > 0.008) {
            const need_xform = settings_t > 0.002;
            if (need_xform) {
                g.pushOpacity(under_alpha);
                const dx = (w * (1.0 - under_scale)) * 0.5;
                const dy = (h * (1.0 - under_scale)) * 0.5;
                g.setTransform(under_scale, 0, 0, under_scale, dx, dy);
            }

            if (app.game_count == 0) {
                drawEmptyOrLoadingHome(g, app, pal, w, h, allow_under_hits);
            } else {
                if (detail_t < 0.995) {
                    drawHomeStage(g, app, pal, w, h, detail_t, allow_under_hits);
                }
                if (detail_t > 0.001) {
                    drawActiveHero(g, app, w, h, detail_t);
                }
                if (app.screen == .detail or detail_t > 0.05) {
                    drawDetailView(g, app, pal, w, h, detail_t, allow_under_hits);
                }
            }

            if (need_xform) {
                g.resetTransform();
                g.popOpacity();
            }
        }
    }

    if (settings_t > 0.004) {
        drawSettingsView(g, app, pal, w, h, settings_t, allow_bg_hits);
    }

    if (app.offline_mode and app.game_count > 0 and settings_t < 0.25) {
        drawOfflineBanner(g, app, pal, w, detail_t, allow_under_hits);
    }

    drawTitlebar(g, app, pal, w, detail_t, settings_t, allow_bg_hits, modal_t <= 0.005);

    if (modal_t > 0.005) {
        drawConfirmUninstallModal(g, app, w, h, modal_t);
    }

    if (app.kb_focus_visible and (!app.confirm_uninstall_open or modal_t > 0.90)) {
        drawFocusRing(g, app, pal, w, h);
    }

    if (!app.confirm_uninstall_open) {
        drawTooltip(g, app, w, h);
    }

    if (app.toast_spring.value > 0.01) {
        drawToast(g, app, pal, w, h);
    }

    if (!app.is_maximized) {
        const border_col = if (app.mica_active) tokens.window_border else tokens.window_border_win10;
        g.drawRoundedRect(.{ .x = 0, .y = 0, .w = w, .h = h }, if (app.mica_active) 8.0 else 0.0, border_col, 1.0);
    }

    _ = g.endFrame();
}

fn drawAmbientBleed(g: *d2d.Gfx, app: *const state.AppState, w: f32, h: f32) void {
    const full = d2d.Rect{ .x = 0, .y = 0, .w = w, .h = h };
    if (app.game_count == 0) {
        const stops = [_]d2d.GradientStop{
            .{ .pos = 0.0, .argb = 0x441D6CE0 },
            .{ .pos = 0.65, .argb = 0x00000000 },
        };
        g.fillRadialGrad(full, 0, w * 0.52, h * 0.25, w * 0.58, h * 0.58, &stops);
        return;
    }

    for (0..app.game_count) |idx| {
        const abs_d = @abs(app.cardSignedDistance(idx));
        const raw_w = spring.clamp01(1.0 - abs_d);
        const weight = std.math.pow(f32, raw_w, 1.35);
        if (weight <= 0.005) continue;

        if (app.games[idx].ambient_bitmap) |abmp| {
            g.drawBitmapStretch(abmp, full, weight);
            continue;
        }

        const p = app.games[idx].palette;
        const stops_a = [_]d2d.GradientStop{
            .{ .pos = 0.0, .argb = spring.withAlpha(p.ambient_a, 0.34 * weight) },
            .{ .pos = 0.55, .argb = spring.withAlpha(p.ambient_a, 0.11 * weight) },
            .{ .pos = 1.0, .argb = 0x00000000 },
        };
        g.fillRadialGrad(full, 0, w * 0.54, h * 0.24, w * 0.62, h * 0.62, &stops_a);
    }
}

fn drawEmptyOrLoadingHome(g: *d2d.Gfx, app: *state.AppState, pal: state.Palette, w: f32, h: f32, allow_hits: bool) void {
    const cx = w * 0.5;
    const cy = h * 0.46;
    const text_w = @max(240.0, @min(620.0, w - 64.0));
    icons.drawBrandCrescent(g, cx, cy - 54.0, 44.0, pal.accent_light);

    if (app.catalog_loading) {
        const title_txt = "Đang kết nối máy chủ GekkaHima...";
        const title_m = g.measureText(title_txt, .display_semibold, 20.0, text_w, 80.0, false);
        const title_h = @max(28.0, @ceil(title_m.height) + 4.0);
        g.drawText(
            title_txt,
            .display_semibold,
            20.0,
            .{ .x = cx - text_w * 0.5, .y = cy - 8.0, .w = text_w, .h = title_h },
            app.tokens.ink,
            .center,
            .top,
            false,
        );
        const sub_txt = "Đang tải danh sách bản Việt hóa...";
        const sub_y = cy - 4.0 + title_h;
        const sub_m = g.measureText(sub_txt, .body_regular, 13.0, text_w, 80.0, false);
        const sub_h = @max(20.0, @ceil(sub_m.height) + 4.0);
        g.drawText(
            sub_txt,
            .body_regular,
            13.0,
            .{ .x = cx - text_w * 0.5, .y = sub_y, .w = text_w, .h = sub_h },
            app.tokens.ink_3,
            .center,
            .top,
            false,
        );

        const track_w = @min(280.0, text_w);
        const track_r = d2d.Rect{ .x = cx - track_w * 0.5, .y = sub_y + sub_h + 18.0, .w = track_w, .h = 4.0 };
        g.fillRoundedRect(track_r, 2.0, 0x22FFFFFF);
        const seg_w: f32 = 96.0;
        const sx = track_r.x + (track_r.w + seg_w) * app.shimmer_phase - seg_w;
        g.pushRectClip(track_r);
        const shim = [_]d2d.GradientStop{
            .{ .pos = 0.0, .argb = 0x00000000 },
            .{ .pos = 0.5, .argb = pal.accent_light },
            .{ .pos = 1.0, .argb = 0x00000000 },
        };
        g.fillLinearGrad(.{ .x = sx, .y = track_r.y, .w = seg_w, .h = track_r.h }, 2.0, sx, track_r.y, sx + seg_w, track_r.y, &shim);
        g.popRectClip();
    } else {
        const title_txt = "Không thể kết nối máy chủ danh mục";
        const title_m = g.measureText(title_txt, .display_semibold, 20.0, text_w, 80.0, false);
        const title_h = @max(28.0, @ceil(title_m.height) + 4.0);
        g.drawText(
            title_txt,
            .display_semibold,
            20.0,
            .{ .x = cx - text_w * 0.5, .y = cy - 8.0, .w = text_w, .h = title_h },
            app.tokens.ink,
            .center,
            .top,
            false,
        );
        const err_txt = if (app.catalog_error.len > 0)
            app.catalog_error.slice()
        else
            "Hãy kiểm tra kết nối mạng hoặc cấu hình API rồi thử lại.";
        const err_y = cy - 2.0 + title_h;
        const err_m = g.measureText(err_txt, .body_regular, 13.0, text_w, 220.0, false);
        const err_h = @max(24.0, @ceil(err_m.height) + 6.0);
        g.drawText(
            err_txt,
            .body_regular,
            13.0,
            .{ .x = cx - text_w * 0.5, .y = err_y, .w = text_w, .h = err_h },
            app.tokens.ink_2,
            .center,
            .top,
            false,
        );

        const retry_r = d2d.Rect{ .x = cx - 72.0, .y = err_y + err_h + 18.0, .w = 144.0, .h = 38.0 };
        drawButtonAccent(g, app, pal, retry_r, "Thử lại", false, app.hover_kind == .home_retry_catalog, app.isPressed(.home_retry_catalog, 0));
        if (allow_hits) app.pushHit(.home_retry_catalog, 0, retry_r, true);
    }
}

fn drawCaptionButtons(g: *d2d.Gfx, app: *state.AppState, w: f32) void {
    const tb_h: f32 = @floatFromInt(app.tokens.titlebar_height);
    const cap_w: f32 = @floatFromInt(app.tokens.caption_btn_width);
    const close_r = d2d.Rect{ .x = w - cap_w, .y = 0, .w = cap_w, .h = tb_h };
    const max_r = d2d.Rect{ .x = w - cap_w * 2.0, .y = 0, .w = cap_w, .h = tb_h };
    const min_r = d2d.Rect{ .x = w - cap_w * 3.0, .y = 0, .w = cap_w, .h = tb_h };

    if (app.hover_kind == .caption_min) g.fillRect(min_r, 0x18FFFFFF);
    icons.drawCaptionMinimize(g, min_r.x + min_r.w * 0.5, min_r.y + min_r.h * 0.5, 0xE6FFFFFF);
    app.pushHit(.caption_min, 0, min_r, false);

    if (app.hover_kind == .caption_max) g.fillRect(max_r, 0x18FFFFFF);
    if (app.is_maximized) {
        icons.drawCaptionRestore(g, max_r.x + max_r.w * 0.5, max_r.y + max_r.h * 0.5, 0xE6FFFFFF);
    } else {
        icons.drawCaptionMaximize(g, max_r.x + max_r.w * 0.5, max_r.y + max_r.h * 0.5, 0xE6FFFFFF);
    }
    app.pushHit(.caption_max, 0, max_r, false);

    if (app.hover_kind == .caption_close) g.fillRect(close_r, app.tokens.danger);
    icons.drawCaptionClose(g, close_r.x + close_r.w * 0.5, close_r.y + close_r.h * 0.5, 0xF5FFFFFF);
    app.pushHit(.caption_close, 0, close_r, false);
}

fn drawTitlebar(g: *d2d.Gfx, app: *state.AppState, pal: state.Palette, w: f32, detail_t: f32, settings_t: f32, allow_action_hits: bool, draw_captions: bool) void {
    const tb_h: f32 = @floatFromInt(app.tokens.titlebar_height);
    const over_hero = (detail_t > 0.55) and (settings_t < 0.5);

    if (over_hero) {
        const stops = [_]d2d.GradientStop{
            .{ .pos = 0.0, .argb = 0x88080A0F },
            .{ .pos = 1.0, .argb = 0x00080A0F },
        };
        g.fillLinearGrad(.{ .x = 0, .y = 0, .w = w, .h = tb_h + 16.0 }, 0, 0, 0, 0, tb_h + 16.0, &stops);
    } else {
        g.fillRect(.{ .x = 0, .y = 0, .w = w, .h = tb_h }, 0x260C0E13);
    }

    icons.drawBrandCrescent(g, 24.0, tb_h * 0.5, 17.0, pal.accent_light);
    g.drawText(
        "GekkaHima Launcher",
        .body_semibold,
        12.5,
        .{ .x = 40.0, .y = 0, .w = 220.0, .h = tb_h },
        0xE8FFFFFF,
        .left,
        .center,
        true,
    );

    const cap_w: f32 = @floatFromInt(app.tokens.caption_btn_width);
    const min_x = w - cap_w * 3.0;
    const gear_r = d2d.Rect{ .x = min_x - 40.0, .y = 4.0, .w = 34.0, .h = tb_h - 8.0 };
    const ref_r = d2d.Rect{ .x = gear_r.x - 38.0, .y = 4.0, .w = 34.0, .h = tb_h - 8.0 };

    const ref_hover = app.hover_kind == .title_refresh;
    const ref_pressed = app.isPressed(.title_refresh, 0);
    const ref_spinning = app.refresh_spinner.isActive() or app.catalog_loading;
    if (ref_pressed) {
        g.fillRoundedRect(ref_r, 6.0, 0x2AFFFFFF);
    } else if (ref_spinning) {
        g.fillRoundedRect(ref_r, 6.0, spring.withAlpha(pal.accent, 0.22));
    } else if (ref_hover) {
        g.fillRoundedRect(ref_r, 6.0, 0x1AFFFFFF);
    }
    icons.drawRefresh(
        g,
        ref_r.x + ref_r.w * 0.5,
        ref_r.y + ref_r.h * 0.5,
        14.0,
        if (ref_spinning) pal.accent_light else if (ref_hover) 0xFFFFFFFF else 0xB8FFFFFF,
        app.refresh_spinner.angle,
    );
    if (allow_action_hits) app.pushHit(.title_refresh, 0, ref_r, !app.catalog_loading and !app.op_active);

    const gear_hover = app.hover_kind == .title_settings;
    const gear_pressed = app.isPressed(.title_settings, 0);
    if (gear_pressed) {
        g.fillRoundedRect(gear_r, 6.0, 0x2AFFFFFF);
    } else if (settings_t > 0.02) {
        g.fillRoundedRect(gear_r, 6.0, spring.withAlpha(pal.accent, 0.30 * settings_t));
        g.drawRoundedRect(gear_r, 6.0, spring.withAlpha(pal.accent_light, 0.48 * settings_t), 1.0);
    } else if (gear_hover) {
        g.fillRoundedRect(gear_r, 6.0, 0x1AFFFFFF);
    }
    const base_gear_col: u32 = if (gear_hover) 0xFFFFFFFF else 0xC8FFFFFF;
    const gear_col = spring.lerpArgb(base_gear_col, pal.accent_light, settings_t);
    icons.drawSettingsGear(
        g,
        gear_r.x + gear_r.w * 0.5,
        gear_r.y + gear_r.h * 0.5,
        15.0,
        gear_col,
        settings_t * (std.math.pi / 3.0),
    );
    if (allow_action_hits) app.pushHit(.title_settings, 0, gear_r, true);

    if (draw_captions) {
        drawCaptionButtons(g, app, w);
    }
}

const HomeMetrics = struct {
    pw: f32,
    ph: f32,
    cx: f32,
    top_y: f32,
    info_w: f32,
    desc_w: f32,
    title_sz: f32,
    title_h: f32,
    desc_h: f32,
};

fn homePosterMetrics(g: *d2d.Gfx, app: *const state.AppState, w: f32, h: f32) HomeMetrics {
    const info_w = @max(260.0, @min(720.0, w - 96.0));
    const desc_w = @max(240.0, info_w - 40.0);
    const title_sz: f32 = if (w < 860.0) 22.0 else 26.0;
    var title_h: f32 = 34.0;
    var desc_h: f32 = 42.0;
    if (app.game_count > 0) {
        const active = &app.games[app.nearestIndex()];
        const tm = g.measureText(active.title.slice(), .display_bold, title_sz, info_w, 120.0, false);
        title_h = @max(30.0, @ceil(tm.height) + 4.0);
        const dm = g.measureText(active.description.slice(), .body_regular, 13.5, desc_w, 120.0, false);
        desc_h = @max(22.0, @min(96.0, @ceil(dm.height) + 4.0));
    }
    const info_gap: f32 = if (h < 640.0) 18.0 else 24.0;
    const info_block_h = info_gap + title_h + 6.0 + desc_h + 16.0 + 40.0 + 28.0;
    const avail_w = @max(260.0, w - 160.0);
    const top_pad: f32 = if (app.offline_mode) 90.0 else 56.0;
    const avail_h = @max(140.0, h - top_pad - info_block_h);
    const scale_fit = @min(1.0, @min(avail_w / app.tokens.poster_width, avail_h / app.tokens.poster_height));
    const pw = app.tokens.poster_width * @max(0.38, scale_fit);
    const ph = pw * (9.0 / 16.0);
    const cx = w * 0.5;
    const total_h = ph + info_block_h;
    const min_top: f32 = if (app.offline_mode) 86.0 else 52.0;
    const top_y = @max(min_top, 40.0 + (h - 40.0 - total_h) * 0.46);
    return .{
        .pw = pw,
        .ph = ph,
        .cx = cx,
        .top_y = top_y,
        .info_w = info_w,
        .desc_w = desc_w,
        .title_sz = title_sz,
        .title_h = title_h,
        .desc_h = desc_h,
    };
}

fn drawHomeStage(
    g: *d2d.Gfx,
    app: *state.AppState,
    pal: state.Palette,
    w: f32,
    h: f32,
    detail_t: f32,
    allow_hits: bool,
) void {
    const n = app.game_count;
    if (n == 0) return;
    const nearest = app.nearestIndex();
    const m = homePosterMetrics(g, app, w, h);
    const home_fade = 1.0 - spring.smoothstep(0.0, 0.52, detail_t);

    var order: [state.MAX_GAMES]usize = undefined;
    var dists: [state.MAX_GAMES]f32 = undefined;
    for (0..n) |i| {
        order[i] = i;
        dists[i] = app.cardSignedDistance(i);
    }
    for (1..n) |i| {
        const key_idx = order[i];
        const key_abs = @abs(dists[key_idx]);
        var j: usize = i;
        while (j > 0 and @abs(dists[order[j - 1]]) < key_abs) {
            order[j] = order[j - 1];
            j -= 1;
        }
        order[j] = key_idx;
    }

    const spread_x = m.pw * 0.64;
    for (order[0..n]) |idx| {
        const game = &app.games[idx];
        const d = dists[idx];
        const abs_d = @abs(d);
        const sign: f32 = if (d < 0.0) -1.0 else 1.0;
        const is_center = idx == nearest;

        const base_x = sign * (spread_x * @min(abs_d, 1.0) + (spread_x * 0.30) * @max(abs_d - 1.0, 0.0));
        const detail_outward = if (is_center) 0.0 else sign * 115.0 * detail_t;
        const card_scale =
            1.0 -
            0.18 * spring.clamp01(abs_d) -
            0.12 * spring.clamp01(abs_d - 1.0) -
            (if (is_center) 0.0 else 0.06 * detail_t);

        const base_opacity = 1.0 - spring.smoothstep(1.14, 1.66, abs_d);
        const opacity = if (is_center)
            (if (detail_t > 0.001) 0.0 else base_opacity)
        else
            base_opacity * (1.0 - spring.smoothstep(0.0, 0.55, detail_t));

        if (opacity <= 0.02) continue;

        const cw = m.pw * card_scale;
        const ch = m.ph * card_scale;
        const cx = m.cx + base_x + detail_outward;
        const cy = m.top_y + m.ph * 0.5;
        const card_rect = d2d.Rect{ .x = cx - cw * 0.5, .y = cy - ch * 0.5, .w = cw, .h = ch };
        const radius = app.tokens.poster_radius * card_scale;

        const shadow_base: f32 = if (is_center) 0.72 else 0.38;
        const shadow_alpha = opacity * shadow_base;
        if (shadow_alpha > 0.05) {
            g.drawSoftShadow(card_rect, radius, if (is_center) 24.0 else 13.0, if (is_center) 15.0 else 8.0, shadow_alpha);
        }

        const inner_x = std.math.clamp(-d * 24.0, -28.0, 28.0) + (if (is_center and !app.dragging_stage) app.tilt_x_spring.value else 0.0);
        const inner_y = if (is_center and !app.dragging_stage) app.tilt_y_spring.value else 0.0;
        if (game.cover_bitmap) |bmp| {
            g.fillRoundedBitmapCover(bmp, card_rect, radius, 1.14, inner_x, inner_y, opacity);
        } else {
            g.pushRoundedClip(card_rect, radius, opacity);
            cover_art.drawCoverArt(g, game.motif, null, card_rect, 1.0);
            g.popRoundedClip();
        }

        const scrim = [_]d2d.GradientStop{
            .{ .pos = 0.0, .argb = spring.withAlpha(0xFF090B10, 0.09 * opacity) },
            .{ .pos = 0.52, .argb = spring.withAlpha(0xFF090B10, 0.04 * opacity) },
            .{ .pos = 1.0, .argb = spring.withAlpha(0xFF090B10, 0.78 * opacity) },
        };
        g.fillLinearGrad(card_rect, radius, card_rect.x, card_rect.y, card_rect.x, card_rect.y + ch, &scrim);

        const dim_alpha = spring.smoothstep(0.05, 1.0, abs_d) * 0.62 * opacity;
        if (dim_alpha > 0.01) {
            g.fillRoundedRect(card_rect, radius, spring.withAlpha(0xFF0A0C12, dim_alpha));
        }

        const chrome_alpha = (1.0 - spring.smoothstep(0.04, 0.42, abs_d)) * opacity;
        if (chrome_alpha > 0.02) {
            drawStatusPill(g, app, game.release_state, card_rect.x + cw - 16.0, card_rect.y + 15.0, true, chrome_alpha);

            if (game.is_installed) {
                const inst_r = d2d.Rect{ .x = card_rect.x + 16.0, .y = card_rect.y + ch - 38.0, .w = 132.0, .h = 24.0 };
                g.fillRoundedRect(inst_r, 12.0, spring.withAlpha(0xFF0A0C10, 0.78 * chrome_alpha));
                g.drawRoundedRect(inst_r, 12.0, spring.withAlpha(app.tokens.status_release, 0.45 * chrome_alpha), 1.0);
                g.drawText("Đã cài Việt hóa", .body_semibold, 11.0, inst_r, spring.withAlpha(app.tokens.status_release, 0.96 * chrome_alpha), .center, .center, true);
            }
        }

        if (is_center and app.hover_kind == .card and app.hover_index == idx and !app.dragging_stage) {
            const rev = [_]d2d.GradientStop{
                .{ .pos = 0.0, .argb = spring.withAlpha(0xFFFFFFFF, 0.13 * opacity) },
                .{ .pos = 0.65, .argb = spring.withAlpha(0xFFFFFFFF, 0.03 * opacity) },
                .{ .pos = 1.0, .argb = 0x00FFFFFF },
            };
            g.fillRadialGrad(card_rect, radius, app.mouse_x, app.mouse_y, 210.0, 210.0, &rev);
        }

        const top_edge = if (is_center) spring.withAlpha(0xFFFFFFFF, 0.34 * opacity) else spring.withAlpha(0xFFFFFFFF, 0.16 * opacity);
        const bot_edge = spring.withAlpha(0xFFFFFFFF, 0.08 * opacity);
        g.drawSpecularBorder(card_rect, radius, top_edge, bot_edge, 1.0);

        if (allow_hits and detail_t < 0.20 and opacity > 0.14) {
            app.pushHit(.card, idx, card_rect, true);
        }
    }

    if (n > 1 and home_fade > 0.04) {
        const chev_size: f32 = 44.0;
        const chev_y = m.top_y + m.ph * 0.5 - chev_size * 0.5;
        const gap = 22.0;
        const left_nudge = -2.5 * app.chevron_l_hover.value;
        const right_nudge = 2.5 * app.chevron_r_hover.value;
        const left_r = d2d.Rect{
            .x = @max(20.0, m.cx - m.pw * 0.5 - gap - chev_size) + left_nudge,
            .y = chev_y,
            .w = chev_size,
            .h = chev_size,
        };
        const right_r = d2d.Rect{
            .x = @min(w - 20.0 - chev_size, m.cx + m.pw * 0.5 + gap) + right_nudge,
            .y = chev_y,
            .w = chev_size,
            .h = chev_size,
        };

        const show_left = (n > 2) or (nearest > 0);
        const show_right = (n > 2) or (nearest + 1 < n);
        if (show_left) {
            drawChevronButton(g, app, left_r, true, app.chevron_l_hover.value, home_fade, app.isPressed(.chevron_left, 0));
            if (allow_hits and detail_t < 0.20) app.pushHit(.chevron_left, 0, left_r, true);
        }
        if (show_right) {
            drawChevronButton(g, app, right_r, false, app.chevron_r_hover.value, home_fade, app.isPressed(.chevron_right, 0));
            if (allow_hits and detail_t < 0.20) app.pushHit(.chevron_right, 0, right_r, true);
        }
    }

    const active = &app.games[nearest];
    const frac_dist = @abs(app.cardSignedDistance(nearest));
    const settle_fade = 1.0 - spring.smoothstep(0.08, 0.48, frac_dist);
    const ref_t = spring.clamp01(app.refresh_settle.value);
    const info_alpha = home_fade * settle_fade * spring.lerp(0.84, 1.0, ref_t);
    if (info_alpha > 0.02) {
        const shift_y = (1.0 - settle_fade) * 8.0 + (1.0 - ref_t) * 6.0 + detail_t * 22.0;
        const info_gap: f32 = if (h < 640.0) 18.0 else 24.0;
        const info_y = m.top_y + m.ph + info_gap + shift_y;
        const info_x = (w - m.info_w) * 0.5;

        g.pushOpacity(info_alpha);

        g.drawText(
            active.title.slice(),
            .display_bold,
            m.title_sz,
            .{ .x = info_x, .y = info_y, .w = m.info_w, .h = m.title_h },
            app.tokens.ink,
            .center,
            .top,
            false,
        );

        const desc_y = info_y + m.title_h + 6.0;
        g.drawText(
            active.description.slice(),
            .body_regular,
            13.5,
            .{ .x = (w - m.desc_w) * 0.5, .y = desc_y, .w = m.desc_w, .h = m.desc_h },
            app.tokens.ink_2,
            .center,
            .top,
            false,
        );

        const btn_y = desc_y + m.desc_h + 16.0;
        const btn_h: f32 = 40.0;
        const is_soon = active.release_state == .coming_soon;
        const is_installed = active.is_installed;
        const is_busy = app.isOpRunningForGame(active.id.slice());

        const cta_label: []const u8 = if (is_soon)
            "Sắp ra mắt"
        else if (is_busy)
            "Đang xử lý..."
        else if (is_installed)
            "Chơi ngay"
        else
            "Cài Việt hóa";

        const cta_w: f32 = if (is_soon) 136.0 else if (is_installed) 146.0 else 156.0;
        const sec_w: f32 = 108.0;
        const total_w = cta_w + 12.0 + sec_w;
        const start_x = (w - total_w) * 0.5;

        const cta_r = d2d.Rect{ .x = start_x, .y = btn_y, .w = cta_w, .h = btn_h };
        const sec_r = d2d.Rect{ .x = start_x + cta_w + 12.0, .y = btn_y, .w = sec_w, .h = btn_h };

        if (is_soon or is_busy) {
            drawButtonDisabled(g, app, cta_r, cta_label);
        } else {
            drawButtonAccent(g, app, pal, cta_r, cta_label, is_installed, app.hover_kind == .home_primary_cta, app.isPressed(.home_primary_cta, nearest));
            if (allow_hits and detail_t < 0.20) app.pushHit(.home_primary_cta, nearest, cta_r, true);
        }

        drawButtonGlass(g, app, sec_r, "Chi tiết", app.hover_kind == .home_detail_btn, app.isPressed(.home_detail_btn, nearest));
        if (allow_hits and detail_t < 0.20) app.pushHit(.home_detail_btn, nearest, sec_r, true);

        g.popOpacity();
    }
}

fn drawChevronButton(g: *d2d.Gfx, app: *const state.AppState, r: d2d.Rect, is_left: bool, hover_t: f32, alpha: f32, pressed: bool) void {
    const bg = if (pressed) 0xF0111319 else spring.lerpArgb(app.tokens.glass_btn, app.tokens.glass_btn_hover, hover_t);
    const radius = r.w * 0.5;
    g.drawSoftShadow(r, radius, 10.0, 4.0, 0.35 * alpha);
    g.fillRoundedRect(r, radius, spring.withAlpha(bg, (@as(f32, @floatFromInt((bg >> 24) & 0xFF)) / 255.0) * alpha));

    if (hover_t > 0.05) {
        const rev = [_]d2d.GradientStop{
            .{ .pos = 0.0, .argb = spring.withAlpha(0xFFFFFFFF, 0.22 * hover_t * alpha) },
            .{ .pos = 1.0, .argb = 0x00FFFFFF },
        };
        g.fillRadialGrad(r, radius, app.mouse_x, app.mouse_y, 38.0, 38.0, &rev);
    }

    g.drawSpecularBorder(
        r,
        radius,
        spring.withAlpha(0xFFFFFFFF, (0.28 + 0.16 * hover_t) * alpha),
        spring.withAlpha(0xFFFFFFFF, 0.10 * alpha),
        1.0,
    );

    const icon_col = spring.withAlpha(0xFFFFFFFF, (0.82 + 0.18 * hover_t) * alpha);
    if (is_left) {
        icons.drawChevronLeft(g, r.x + r.w * 0.5 - 1.0, r.y + r.h * 0.5, 17.0, icon_col);
    } else {
        icons.drawChevronRight(g, r.x + r.w * 0.5 + 1.0, r.y + r.h * 0.5, 17.0, icon_col);
    }
}

fn drawActiveHero(g: *d2d.Gfx, app: *const state.AppState, w: f32, h: f32, detail_t: f32) void {
    if (app.game_count == 0) return;
    const m = homePosterMetrics(g, app, w, h);
    const nearest = app.nearestIndex();
    const game = &app.games[nearest];
    const scroll_y = app.detail_scroll.value;

    const sx = m.cx - m.pw * 0.5;
    const sy = m.top_y;
    const fallback_hero_h: f32 = if (h < 640.0) 268.0 else 324.0;
    const hero_h = if (app.detail_hero_h > 0.0) app.detail_hero_h else fallback_hero_h;

    const r = d2d.Rect{
        .x = spring.lerp(sx, 0.0, detail_t),
        .y = spring.lerp(sy, -scroll_y, detail_t),
        .w = spring.lerp(m.pw, w, detail_t),
        .h = spring.lerp(m.ph, hero_h, detail_t),
    };
    const rad = @max(0.0, spring.lerp(app.tokens.poster_radius, 0.0, detail_t));

    const shadow_fade = 1.0 - spring.smoothstep(0.0, 0.35, detail_t);
    if (shadow_fade > 0.01) {
        g.drawSoftShadow(r, rad, 24.0 * shadow_fade, 15.0 * shadow_fade, 0.72 * shadow_fade);
    }

    const bottom_alpha = 1.0 - spring.smoothstep(0.22, 0.90, detail_t);
    const use_fade_mask = bottom_alpha < 0.995;

    g.pushRectClip(.{ .x = 0, .y = 0, .w = w, .h = h });
    if (use_fade_mask) {
        g.pushVerticalFadeMask(r, 0.34, bottom_alpha);
    }

    const home_rem = 1.0 - detail_t;
    const tilt_x = app.tilt_x_spring.value * home_rem;
    const tilt_y = app.tilt_y_spring.value * home_rem;
    const zoom = 1.0 + 0.14 * home_rem;
    if (game.cover_bitmap) |bmp| {
        g.fillRoundedBitmapCover(bmp, r, rad, zoom, tilt_x, tilt_y, 1.0);
    } else {
        g.pushRoundedClip(r, rad, 1.0);
        cover_art.drawCoverArt(g, game.motif, null, r, 1.0);
        g.popRoundedClip();
    }

    const card_scrim_a = 1.0 - spring.smoothstep(0.0, 0.55, detail_t);
    if (card_scrim_a > 0.01) {
        const card_scrim = [_]d2d.GradientStop{
            .{ .pos = 0.0, .argb = spring.withAlpha(0xFF090B10, 0.09 * card_scrim_a) },
            .{ .pos = 0.52, .argb = spring.withAlpha(0xFF090B10, 0.04 * card_scrim_a) },
            .{ .pos = 1.0, .argb = spring.withAlpha(0xFF090B10, 0.78 * card_scrim_a) },
        };
        g.fillLinearGrad(r, rad, r.x, r.y, r.x, r.y + r.h, &card_scrim);
    }

    const left_scrim_a = spring.smoothstep(0.10, 0.85, detail_t);
    if (left_scrim_a > 0.01) {
        const narrow = w <= 920.0;
        const left_scrim = [_]d2d.GradientStop{
            .{ .pos = 0.0, .argb = spring.withAlpha(0xFF0A0C12, (if (narrow) @as(f32, 0.90) else @as(f32, 0.82)) * left_scrim_a) },
            .{ .pos = if (narrow) 0.62 else 0.56, .argb = spring.withAlpha(0xFF0A0C12, (if (narrow) @as(f32, 0.66) else @as(f32, 0.42)) * left_scrim_a) },
            .{ .pos = 1.0, .argb = spring.withAlpha(0xFF0A0C12, (if (narrow) @as(f32, 0.30) else @as(f32, 0.08)) * left_scrim_a) },
        };
        const scrim_end_x = r.x + r.w * (if (narrow) @as(f32, 1.0) else @as(f32, 0.84));
        g.fillLinearGrad(r, rad, r.x, r.y, scrim_end_x, r.y, &left_scrim);
    }

    const chrome_a = 1.0 - spring.smoothstep(0.0, 0.26, detail_t);
    if (chrome_a > 0.01) {
        drawStatusPill(g, app, game.release_state, r.x + r.w - 16.0, r.y + 15.0, true, chrome_a);
    }

    if (use_fade_mask) {
        g.popFadeMask();
    }
    g.popRectClip();

    const border_a = 1.0 - spring.smoothstep(0.0, 0.42, detail_t);
    if (border_a > 0.01) {
        g.drawSpecularBorder(r, rad, spring.withAlpha(0xFFFFFFFF, 0.34 * border_a), spring.withAlpha(0xFFFFFFFF, 0.08 * border_a), 1.0);
    }
}

fn drawDetailView(
    g: *d2d.Gfx,
    app: *state.AppState,
    pal: state.Palette,
    w: f32,
    h: f32,
    detail_t: f32,
    allow_hits: bool,
) void {
    if (app.game_count == 0) return;
    const ui_alpha = spring.smoothstep(0.28, 0.94, detail_t);
    if (ui_alpha <= 0.01) return;

    const idx = app.nearestIndex();
    const game = &app.games[idx];
    const gid = game.id.slice();
    const is_busy = app.isOpRunningForGame(gid);
    const has_err = app.hasErrorForGame(gid);
    const scroll_y = app.detail_scroll.value;
    const shift_y = (1.0 - ui_alpha) * 14.0;
    const pad_x = @max(28.0, (w - 1120.0) * 0.5);
    const content_w = @max(260.0, w - pad_x * 2.0);
    const can_hit = allow_hits and app.screen == .detail and detail_t > 0.7;

    g.pushOpacity(ui_alpha);

    const hero_y = -scroll_y;
    const base_hero_h: f32 = if (h < 640.0) 268.0 else 324.0;
    const btn_h: f32 = 38.0;

    const ver_disp = if (game.vietnamese_version.len > 0) game.vietnamese_version.slice() else "0.0.0";
    const engine_disp = state.friendlyEngineName(game.engine_profile.slice());
    var meta_buf: [160]u8 = undefined;
    const meta_txt = std.fmt.bufPrint(&meta_buf, "{s}  ·  {s}", .{
        ver_disp,
        engine_disp,
    }) catch ver_disp;
    const meta_m = g.measureText(meta_txt, .body_semibold, 13.0, @max(120.0, content_w - 130.0), 24.0, true);
    const meta_w = @min(meta_m.width + 10.0, content_w);
    const meta_inline = meta_w + 110.0 <= content_w;
    const meta_h: f32 = if (meta_inline) 30.0 else 58.0;

    const title_sz: f32 = if (w < 860.0) 24.0 else 30.0;
    const title_m = g.measureText(game.title.slice(), .display_bold, title_sz, content_w, 240.0, false);
    const title_h = @max(34.0, @ceil(title_m.height) + 4.0);

    const est_block_h = meta_h + title_h + 16.0 + btn_h + 20.0;
    const anchored_y = hero_y + base_hero_h - est_block_h + shift_y;
    var flow_y = @max(hero_y + 102.0 + shift_y, anchored_y);

    g.drawText(meta_txt, .body_semibold, 13.0, .{ .x = pad_x, .y = flow_y, .w = meta_w, .h = 24.0 }, pal.accent_light, .left, .center, true);
    if (meta_inline) {
        drawStatusPill(g, app, game.release_state, pad_x + meta_w + 8.0, flow_y, false, 1.0);
        flow_y += 30.0;
    } else {
        drawStatusPill(g, app, game.release_state, pad_x, flow_y + 28.0, false, 1.0);
        flow_y += 58.0;
    }

    g.drawText(game.title.slice(), .display_bold, title_sz, .{ .x = pad_x, .y = flow_y, .w = content_w, .h = title_h }, app.tokens.ink, .left, .top, false);
    flow_y += title_h + 16.0;

    var bar_y = flow_y;
    var cur_x = pad_x;
    const max_x = pad_x + content_w;
    const is_soon = game.release_state == .coming_soon;

    if (is_soon) {
        const soon_r = d2d.Rect{ .x = cur_x, .y = bar_y, .w = 136.0, .h = btn_h };
        drawButtonDisabled(g, app, soon_r, "Sắp ra mắt");
        cur_x += soon_r.w + 10.0;
    } else if (is_busy) {
        const busy_r = d2d.Rect{ .x = cur_x, .y = bar_y, .w = 178.0, .h = btn_h };
        drawButtonDisabled(g, app, busy_r, if (app.op_is_uninstall) "Đang gỡ cài đặt..." else "Đang cài đặt...");
        cur_x += busy_r.w + 12.0;
    } else if (game.is_installed) {
        const play_r = d2d.Rect{ .x = cur_x, .y = bar_y, .w = 136.0, .h = btn_h };
        drawButtonAccent(g, app, pal, play_r, "Chơi ngay", true, app.hover_kind == .detail_primary_cta, app.isPressed(.detail_primary_cta, idx));
        if (can_hit) app.pushHit(.detail_primary_cta, idx, play_r, true);
        cur_x += play_r.w + 10.0;

        if (game.steam_id.len > 0) {
            if (cur_x + 152.0 > max_x and cur_x > pad_x) {
                cur_x = pad_x;
                bar_y += btn_h + 10.0;
            }
            const st_r = d2d.Rect{ .x = cur_x, .y = bar_y, .w = 152.0, .h = btn_h };
            drawButtonGlassWithSteam(g, app, st_r, "Mở qua Steam", app.hover_kind == .detail_steam_btn, app.isPressed(.detail_steam_btn, idx));
            if (can_hit) app.pushHit(.detail_steam_btn, idx, st_r, true);
            cur_x += st_r.w + 10.0;
        }

        if (cur_x + 112.0 > max_x and cur_x > pad_x) {
            cur_x = pad_x;
            bar_y += btn_h + 10.0;
        }
        const un_r = d2d.Rect{ .x = cur_x, .y = bar_y, .w = 112.0, .h = btn_h };
        drawButtonSubtle(g, app, un_r, "Gỡ cài đặt", app.hover_kind == .detail_uninstall_btn, app.isPressed(.detail_uninstall_btn, idx));
        if (can_hit) app.pushHit(.detail_uninstall_btn, idx, un_r, true);
        cur_x += un_r.w + 12.0;
    } else {
        var cta_buf: [96]u8 = undefined;
        const label = std.fmt.bufPrint(&cta_buf, "Cài bản Việt hóa {s}", .{ver_disp}) catch "Cài bản Việt hóa";
        const cta_m = g.measureText(label, .body_semibold, 13.5, content_w, btn_h, true);
        const cta_w = @min(content_w, @max(196.0, @ceil(cta_m.width) + 38.0));
        const cta_r = d2d.Rect{ .x = cur_x, .y = bar_y, .w = cta_w, .h = btn_h };
        drawButtonAccent(g, app, pal, cta_r, label, false, app.hover_kind == .detail_primary_cta, app.isPressed(.detail_primary_cta, idx));
        if (can_hit) app.pushHit(.detail_primary_cta, idx, cta_r, true);
        cur_x += cta_r.w + 10.0;

        if (game.steam_id.len > 0) {
            if (cur_x + 148.0 > max_x and cur_x > pad_x) {
                cur_x = pad_x;
                bar_y += btn_h + 10.0;
            }
            const st_r = d2d.Rect{ .x = cur_x, .y = bar_y, .w = 148.0, .h = btn_h };
            drawButtonGlassWithSteam(g, app, st_r, "Mở qua Steam", app.hover_kind == .detail_steam_btn, app.isPressed(.detail_steam_btn, idx));
            if (can_hit) app.pushHit(.detail_steam_btn, idx, st_r, true);
            cur_x += st_r.w + 10.0;
        }
    }

    if (!is_soon) {
        const rem_w = max_x - cur_x;
        const wrap_path = rem_w < 250.0 and cur_x > pad_x;
        if (wrap_path) {
            cur_x = pad_x;
            bar_y += btn_h + 10.0;
        }
        const path_w = if (wrap_path) @min(560.0, content_w) else @min(520.0, @max(180.0, max_x - cur_x));
        const path_r = d2d.Rect{ .x = cur_x, .y = bar_y, .w = path_w, .h = btn_h };
        const path_hover = app.hover_kind == .detail_exe_picker;
        const path_pressed = app.isPressed(.detail_exe_picker, idx);
        const pr = if (path_pressed) d2d.Rect{ .x = path_r.x, .y = path_r.y + 1.0, .w = path_r.w, .h = path_r.h } else path_r;
        g.fillRoundedRect(pr, 8.0, if (path_pressed) 0xE60E1016 else if (path_hover) 0xD821242E else 0xB014171F);
        if (path_hover and !path_pressed) {
            const rev = [_]d2d.GradientStop{
                .{ .pos = 0.0, .argb = 0x1EFFFFFF },
                .{ .pos = 1.0, .argb = 0x00FFFFFF },
            };
            g.fillRadialGrad(pr, 8.0, app.mouse_x, app.mouse_y, 90.0, 90.0, &rev);
        }
        g.drawSpecularBorder(pr, 8.0, if (path_pressed) 0x1CFFFFFF else if (path_hover) 0x42FFFFFF else 0x24FFFFFF, 0x14FFFFFF, 1.0);
        icons.drawFolderOpen(g, pr.x + 18.0, pr.y + pr.h * 0.5, 14.0, pal.accent_light);
        const exe_txt = game.saved_exe_path.slice();
        const display_exe = if (exe_txt.len > 0) exe_txt else "Chọn tệp thực thi (.exe) của game...";
        g.drawText(
            display_exe,
            .mono,
            11.5,
            .{ .x = pr.x + 34.0, .y = pr.y, .w = @max(60.0, pr.w - 82.0), .h = pr.h },
            if (exe_txt.len > 0) app.tokens.ink_2 else app.tokens.ink_3,
            .left,
            .center,
            true,
        );
        g.drawText(
            if (exe_txt.len > 0) "Đổi" else "Chọn",
            .body_semibold,
            12.0,
            .{ .x = pr.x + pr.w - 46.0, .y = pr.y, .w = 36.0, .h = pr.h },
            pal.accent_light,
            .right,
            .center,
            true,
        );
        if (can_hit and !is_busy) app.pushHit(.detail_exe_picker, idx, path_r, true);
    }

    var after_bar_y = bar_y + btn_h + 18.0;

    if (is_busy) {
        const prog_y = bar_y + btn_h + 16.0;
        const prog_w = @min(760.0, content_w);
        const pct_clamped = std.math.clamp(app.op_percent, 0, 100);
        var head_buf: [160]u8 = undefined;
        const base_stage = state.stageLabel(app.op_stage, app.op_is_uninstall);
        const head_txt = if (app.op_files_total > 0)
            (std.fmt.bufPrint(&head_buf, "{s} ({d} / {d} tệp)", .{ base_stage, app.op_files_done, app.op_files_total }) catch base_stage)
        else
            base_stage;
        g.drawText(head_txt, .body_medium, 12.5, .{ .x = pad_x, .y = prog_y, .w = @max(120.0, prog_w - 130.0), .h = 22.0 }, app.tokens.ink, .left, .center, true);

        var pct_buf: [16]u8 = undefined;
        const pct_txt = std.fmt.bufPrint(&pct_buf, "{d}%", .{pct_clamped}) catch "0%";
        g.drawText(pct_txt, .mono, 12.5, .{ .x = pad_x + prog_w - 120.0, .y = prog_y, .w = 52.0, .h = 22.0 }, pal.accent_light, .right, .center, true);

        const cancel_r = d2d.Rect{ .x = pad_x + prog_w - 58.0, .y = prog_y - 2.0, .w = 58.0, .h = 24.0 };
        const cancel_hover = app.hover_kind == .detail_cancel_install;
        const cancel_pressed = app.isPressed(.detail_cancel_install, idx);
        const cr = if (cancel_pressed) d2d.Rect{ .x = cancel_r.x, .y = cancel_r.y + 1.0, .w = cancel_r.w, .h = cancel_r.h } else cancel_r;
        g.fillRoundedRect(cr, 6.0, if (cancel_pressed) 0x52C42B1C else if (cancel_hover) app.tokens.danger_bg else 0x22C42B1C);
        g.drawRoundedRect(cr, 6.0, app.tokens.danger_border, 1.0);
        g.drawText("Hủy", .body_semibold, 11.5, cr, 0xFFFFB4AC, .center, .center, true);
        if (can_hit) app.pushHit(.detail_cancel_install, idx, cancel_r, true);

        const track_r = d2d.Rect{ .x = pad_x, .y = prog_y + 28.0, .w = prog_w, .h = 6.0 };
        g.fillRoundedRect(track_r, 3.0, 0x22FFFFFF);
        const frac = @as(f32, @floatFromInt(pct_clamped)) / 100.0;
        const fill_w = @max(12.0, prog_w * frac);
        const fill_r = d2d.Rect{ .x = track_r.x, .y = track_r.y, .w = fill_w, .h = track_r.h };
        const bar_stops = [_]d2d.GradientStop{
            .{ .pos = 0.0, .argb = pal.accent },
            .{ .pos = 1.0, .argb = pal.accent_light },
        };
        g.fillLinearGrad(fill_r, 3.0, fill_r.x, fill_r.y, fill_r.x + fill_r.w, fill_r.y, &bar_stops);

        g.pushRectClip(fill_r);
        const sx = fill_r.x + (fill_r.w + 160.0) * app.shimmer_phase - 80.0;
        const shim = [_]d2d.GradientStop{
            .{ .pos = 0.0, .argb = 0x00FFFFFF },
            .{ .pos = 0.5, .argb = 0x88FFFFFF },
            .{ .pos = 1.0, .argb = 0x00FFFFFF },
        };
        g.fillLinearGrad(.{ .x = sx - 55.0, .y = fill_r.y, .w = 110.0, .h = fill_r.h }, 0, sx - 55.0, fill_r.y, sx + 55.0, fill_r.y, &shim);
        g.popRectClip();

        var sub_buf: [320]u8 = undefined;
        const sub_txt: []const u8 = if (app.op_bytes_total > 0) blk: {
            const mb_done = @as(f64, @floatFromInt(app.op_bytes_done)) / (1024.0 * 1024.0);
            const mb_tot = @as(f64, @floatFromInt(app.op_bytes_total)) / (1024.0 * 1024.0);
            break :blk std.fmt.bufPrint(&sub_buf, "{s}  ·  {d:.1} MB / {d:.1} MB", .{
                if (app.op_current_file.len > 0) app.op_current_file.slice() else "Gói bản dịch",
                mb_done,
                mb_tot,
            }) catch app.op_current_file.slice();
        } else if (app.op_current_file.len > 0)
            app.op_current_file.slice()
        else
            "Đang kiểm tra tính toàn vẹn và xử lý an toàn...";
        const sub_m2 = g.measureText(sub_txt, .mono, 11.0, prog_w, 120.0, false);
        const sub_h2 = @max(18.0, @ceil(sub_m2.height) + 4.0);
        g.drawText(sub_txt, .mono, 11.0, .{ .x = pad_x, .y = prog_y + 39.0, .w = prog_w, .h = sub_h2 }, app.tokens.ink_3, .left, .top, false);
        after_bar_y = prog_y + 46.0 + sub_h2;
    } else if (has_err) {
        const alert_y = bar_y + btn_h + 16.0;
        const alert_w = @min(760.0, content_w);
        const err_m = g.measureText(app.op_error_msg.slice(), .body_medium, 12.5, @max(120.0, alert_w - 56.0), 400.0, false);
        const alert_h = @max(50.0, @ceil(err_m.height) + 22.0);
        const alert_r = d2d.Rect{ .x = pad_x, .y = alert_y, .w = alert_w, .h = alert_h };
        g.fillRoundedRect(alert_r, 8.0, app.tokens.danger_bg);
        g.drawRoundedRect(alert_r, 8.0, app.tokens.danger_border, 1.0);
        icons.drawShieldAlert(g, alert_r.x + 22.0, alert_r.y + alert_h * 0.5, 17.0, 0xFFFF8F85);
        g.drawText(
            app.op_error_msg.slice(),
            .body_medium,
            12.5,
            .{ .x = alert_r.x + 42.0, .y = alert_r.y + 10.0, .w = @max(120.0, alert_r.w - 56.0), .h = alert_h - 18.0 },
            0xFFFFDFDC,
            .left,
            .top,
            false,
        );
        after_bar_y = alert_y + alert_h + 16.0;
    }

    const dyn_hero_h = @max(base_hero_h, (after_bar_y - hero_y) + 12.0);
    app.detail_hero_h = dyn_hero_h;
    const pivot_y = @max(hero_y + dyn_hero_h + 6.0 + shift_y * 1.2, after_bar_y + 4.0);
    g.drawLine(pad_x, pivot_y + 38.0, pad_x + content_w, pivot_y + 38.0, app.tokens.rule, 1.0);

    var hist_count: usize = 0;
    for (0..app.history_count) |hi| {
        if (std.mem.eql(u8, app.history[hi].game_id.slice(), gid)) hist_count += 1;
    }

    var ver_tab_buf: [48]u8 = undefined;
    var hist_tab_buf: [48]u8 = undefined;
    const t0_lbl = "Tổng quan";
    const t1_lbl = std.fmt.bufPrint(&ver_tab_buf, "Phiên bản  {d}", .{game.version_count}) catch "Phiên bản";
    const t2_lbl = std.fmt.bufPrint(&hist_tab_buf, "Lịch sử  {d}", .{hist_count}) catch "Lịch sử";

    const tabs = [_]struct { tab: state.PivotTab, hit: state.HitKind, label: []const u8 }{
        .{ .tab = .overview, .hit = .pivot_overview, .label = t0_lbl },
        .{ .tab = .versions, .hit = .pivot_versions, .label = t1_lbl },
        .{ .tab = .history, .hit = .pivot_history, .label = t2_lbl },
    };

    const tab_pad_x: f32 = 10.0;
    var rel_tx: f32 = -tab_pad_x;
    for (tabs) |tb| {
        const tm = g.measureText(tb.label, .body_semibold, 13.5, 240.0, 34.0, true);
        const tab_w = @ceil(tm.width) + tab_pad_x * 2.0;
        const tr = d2d.Rect{ .x = pad_x + rel_tx, .y = pivot_y, .w = tab_w, .h = 38.0 };
        const is_sel = app.pivot_tab == tb.tab;
        const is_hov = app.hover_kind == tb.hit;
        if (is_sel) {
            if (!app.pivot_initialized) {
                app.pivot_x_spring.snap(rel_tx);
                app.pivot_w_spring.snap(tab_w);
                app.pivot_initialized = true;
            } else {
                app.pivot_x_spring.target = rel_tx;
                app.pivot_w_spring.target = tab_w;
            }
        }
        g.drawText(
            tb.label,
            if (is_sel) .body_semibold else .body_medium,
            13.5,
            tr,
            if (is_sel) app.tokens.ink else if (is_hov) app.tokens.ink_2 else app.tokens.ink_3,
            .center,
            .center,
            true,
        );
        if (can_hit) app.pushHit(tb.hit, 0, tr, true);
        rel_tx += tab_w + 10.0;
    }

    g.fillRoundedRect(
        .{ .x = pad_x + app.pivot_x_spring.value + tab_pad_x, .y = pivot_y + 36.0, .w = @max(16.0, app.pivot_w_spring.value - tab_pad_x * 2.0), .h = 2.5 },
        1.25,
        pal.accent_light,
    );

    const content_y = pivot_y + 56.0;
    var bottom_y = content_y;

    switch (app.pivot_tab) {
        .overview => {
            const two_col = content_w >= 820.0;
            const col_gap: f32 = 40.0;
            const left_w = if (two_col) content_w * 0.48 else content_w;
            const tech_x = if (two_col) pad_x + left_w + col_gap else pad_x;
            const tech_w = if (two_col) content_w - left_w - col_gap else content_w;

            g.drawText("Giới thiệu & ghi chú bản dịch", .body_semibold, 12.5, .{ .x = pad_x, .y = content_y, .w = left_w, .h = 20.0 }, app.tokens.ink_3, .left, .center, true);
            const ov_desc_y = content_y + 28.0;
            const ov_desc_m = g.measureText(game.description.slice(), .body_regular, 13.5, left_w, 1600.0, false);
            const ov_desc_h = @max(24.0, @ceil(ov_desc_m.height) + 6.0);
            g.drawText(game.description.slice(), .body_regular, 13.5, .{ .x = pad_x, .y = ov_desc_y, .w = left_w, .h = ov_desc_h }, app.tokens.ink_2, .left, .top, false);

            const note_txt = if (game.note.len > 0)
                game.note.slice()
            else
                "Tự động kiểm tra tính toàn vẹn và sao lưu tệp gốc để khôi phục an toàn.";
            const note_y = ov_desc_y + ov_desc_h + 18.0;
            const note_m = g.measureText(note_txt, .body_regular, 13.0, left_w, 1600.0, false);
            const note_h = @max(26.0, @ceil(note_m.height) + 6.0);
            g.drawText(note_txt, .body_regular, 13.0, .{ .x = pad_x, .y = note_y, .w = left_w, .h = note_h }, app.tokens.ink_3, .left, .top, false);
            const left_end_y = note_y + note_h + 24.0;

            const tech_top_y = if (two_col) content_y else left_end_y + 8.0;
            g.drawText("Thông tin kỹ thuật", .body_semibold, 12.5, .{ .x = tech_x, .y = tech_top_y, .w = tech_w, .h = 20.0 }, app.tokens.ink_3, .left, .center, true);
            const kv_rows = [_]struct { k: []const u8, v: []const u8, mono: bool }{
                .{ .k = "Phiên bản Việt hóa", .v = ver_disp, .mono = false },
                .{ .k = "Thực hiện", .v = if (game.credits.len > 0) game.credits.slice() else "GekkaHima Team", .mono = false },
                .{ .k = "Engine", .v = engine_disp, .mono = false },
                .{ .k = "Steam AppID", .v = if (game.steam_id.len > 0) game.steam_id.slice() else "Không áp dụng", .mono = game.steam_id.len > 0 },
                .{ .k = "Bản sao lưu gốc", .v = if (game.backup_dir.len > 0) game.backup_dir.slice() else "Chưa tạo bản sao lưu", .mono = game.backup_dir.len > 0 },
            };
            const key_w = @min(140.0, tech_w * 0.36);
            const val_x = tech_x + key_w + 16.0;
            const val_w = @max(120.0, tech_w - key_w - 16.0);
            var ry = tech_top_y + 24.0;
            for (kv_rows) |kv| {
                const val_font: d2d.FontKind = if (kv.mono) .mono else .body_medium;
                const val_sz: f32 = if (kv.mono) 11.5 else 12.5;
                const key_m = g.measureText(kv.k, .body_regular, 12.5, key_w, 120.0, false);
                const val_m = g.measureText(kv.v, val_font, val_sz, val_w, 1200.0, false);
                const content_h = @max(@ceil(key_m.height), @ceil(val_m.height));
                const row_h = @max(36.0, content_h + 18.0);
                const multi_val = val_m.height > 24.0;
                const row_pad_y: f32 = if (multi_val) 9.0 else @max(8.0, (row_h - @ceil(val_m.height)) * 0.5);
                const key_pad_y: f32 = if (multi_val) 9.0 else @max(8.0, (row_h - @ceil(key_m.height)) * 0.5);

                g.drawText(
                    kv.k,
                    .body_regular,
                    12.5,
                    .{ .x = tech_x, .y = ry + key_pad_y, .w = key_w, .h = row_h - key_pad_y },
                    app.tokens.ink_3,
                    .left,
                    .top,
                    false,
                );
                g.drawText(
                    kv.v,
                    val_font,
                    val_sz,
                    .{ .x = val_x, .y = ry + row_pad_y, .w = val_w, .h = row_h - row_pad_y },
                    app.tokens.ink,
                    if (multi_val) .left else .right,
                    .top,
                    false,
                );
                g.drawLine(tech_x, ry + row_h, tech_x + tech_w, ry + row_h, app.tokens.rule, 1.0);
                ry += row_h + 1.0;
            }
            bottom_y = @max(left_end_y, ry + 32.0);
        },
        .versions => {
            if (game.version_count == 0) {
                g.drawText(
                    if (game.versions_loading) "Đang tải danh sách phiên bản..." else "Chưa có phiên bản phát hành công khai cho tựa game này.",
                    .body_regular,
                    13.5,
                    .{ .x = pad_x, .y = content_y + 8.0, .w = content_w, .h = 56.0 },
                    app.tokens.ink_3,
                    .left,
                    .top,
                    false,
                );
                bottom_y = content_y + 80.0;
            } else {
                var ry = content_y;
                for (0..game.version_count) |vi| {
                    const ver = &game.versions[vi];
                    var vt_buf: [96]u8 = undefined;
                    const vt = std.fmt.bufPrint(&vt_buf, "Phiên bản {s}", .{ver.version.slice()}) catch ver.version.slice();
                    var date_buf: [64]u8 = undefined;
                    const pub_txt = formatTimestampLocal(ver.published_at.slice(), "Chưa có ngày", &date_buf);
                    const date_m = g.measureText(pub_txt, .body_medium, 12.0, 240.0, 24.0, true);
                    const date_w = @min(220.0, @ceil(date_m.width) + 12.0);
                    const side_by_side = content_w >= date_w + 180.0;
                    const vt_w = if (side_by_side) content_w - date_w - 12.0 else content_w;
                    const vt_m = g.measureText(vt, .body_semibold, 14.0, vt_w, 120.0, false);
                    const vt_h = @max(22.0, @ceil(vt_m.height) + 2.0);
                    const header_end_y = if (side_by_side) ry + vt_h else ry + vt_h + 22.0;
                    const clog = if (ver.changelog.len > 0) ver.changelog.slice() else "Cập nhật gói tài nguyên Việt hóa.";
                    const clog_y = header_end_y + 6.0;
                    const clog_m = g.measureText(clog, .body_regular, 13.0, content_w, 2000.0, false);
                    const clog_h = @max(22.0, @ceil(clog_m.height) + 6.0);
                    const line_y = clog_y + clog_h + 12.0;
                    if (line_y >= -120.0 and ry <= h + 120.0) {
                        if (side_by_side) {
                            g.drawText(vt, .body_semibold, 14.0, .{ .x = pad_x, .y = ry, .w = vt_w, .h = vt_h }, app.tokens.ink, .left, .top, false);
                            g.drawText(pub_txt, .body_medium, 12.0, .{ .x = pad_x + content_w - date_w, .y = ry + 1.0, .w = date_w, .h = 22.0 }, app.tokens.ink_3, .right, .top, true);
                        } else {
                            g.drawText(vt, .body_semibold, 14.0, .{ .x = pad_x, .y = ry, .w = content_w, .h = vt_h }, app.tokens.ink, .left, .top, false);
                            g.drawText(pub_txt, .body_medium, 12.0, .{ .x = pad_x, .y = ry + vt_h + 2.0, .w = content_w, .h = 20.0 }, app.tokens.ink_3, .left, .top, false);
                        }
                        g.drawText(clog, .body_regular, 13.0, .{ .x = pad_x, .y = clog_y, .w = content_w, .h = clog_h }, app.tokens.ink_2, .left, .top, false);
                        g.drawLine(pad_x, line_y, pad_x + content_w, line_y, app.tokens.rule, 1.0);
                    }
                    ry = line_y + 14.0;
                }
                bottom_y = ry + 28.0;
            }
        },
        .history => {
            if (hist_count == 0) {
                g.drawText(
                    "Chưa có lịch sử cài đặt hoặc khôi phục nào.",
                    .body_regular,
                    13.5,
                    .{ .x = pad_x, .y = content_y + 8.0, .w = content_w, .h = 56.0 },
                    app.tokens.ink_3,
                    .left,
                    .top,
                    false,
                );
                bottom_y = content_y + 80.0;
            } else {
                var ry = content_y;
                for (0..app.history_count) |hi| {
                    const item = &app.history[hi];
                    if (!std.mem.eql(u8, item.game_id.slice(), gid)) continue;
                    var hb_buf: [96]u8 = undefined;
                    const ht = std.fmt.bufPrint(&hb_buf, "Bản {s}", .{item.installed_version.slice()}) catch item.installed_version.slice();
                    const status_lbl = state.historyStatusLabel(item.status);
                    const status_m = g.measureText(status_lbl, .body_semibold, 12.0, 180.0, 22.0, true);
                    const status_w = @ceil(status_m.width) + 22.0;
                    const ht_w = @max(120.0, content_w - status_w - 12.0);
                    const ht_m = g.measureText(ht, .body_semibold, 14.0, ht_w, 80.0, false);
                    const ht_h = @max(22.0, @ceil(ht_m.height) + 2.0);
                    var hist_date_buf: [64]u8 = undefined;
                    const hist_time_txt = formatTimestampLocal(item.installed_at.slice(), "", &hist_date_buf);
                    const time_y = ry + ht_h + 2.0;
                    const msg_y = if (hist_time_txt.len > 0) time_y + 22.0 else time_y;
                    var msg_buf: [512]u8 = undefined;
                    const disp_msg = state.formatHistoryMessage(item.message.slice(), &msg_buf);
                    var msg_h: f32 = 0.0;
                    if (disp_msg.len > 0) {
                        const msg_m = g.measureText(disp_msg, .body_regular, 13.0, content_w, 600.0, false);
                        msg_h = @max(20.0, @ceil(msg_m.height) + 4.0);
                    }
                    const bkp_y = if (msg_h > 0.0) msg_y + msg_h + 4.0 else msg_y;
                    var bkp_h: f32 = 0.0;
                    if (item.backup_dir.len > 0) {
                        const bkp_m = g.measureText(item.backup_dir.slice(), .mono, 11.0, content_w, 600.0, false);
                        bkp_h = @max(18.0, @ceil(bkp_m.height) + 4.0);
                    }
                    const y_end = if (bkp_h > 0.0) bkp_y + bkp_h + 4.0 else bkp_y;
                    const line_y = y_end + 8.0;
                    if (line_y >= -120.0 and ry <= h + 120.0) {
                        g.drawText(ht, .body_semibold, 14.0, .{ .x = pad_x, .y = ry, .w = ht_w, .h = ht_h }, app.tokens.ink, .left, .top, false);
                        const dot_col: u32 = switch (item.status) {
                            .success => app.tokens.status_release,
                            .restored => pal.accent_light,
                            .failed => 0xFFFF857A,
                        };
                        const status_x = pad_x + content_w - status_w;
                        g.fillCircle(status_x + 5.0, ry + 11.0, 3.5, dot_col);
                        g.drawText(status_lbl, .body_semibold, 12.0, .{ .x = status_x + 14.0, .y = ry, .w = status_w - 14.0, .h = 22.0 }, dot_col, .left, .center, true);
                        if (hist_time_txt.len > 0) {
                            g.drawText(hist_time_txt, .body_regular, 12.0, .{ .x = pad_x, .y = time_y, .w = content_w, .h = 20.0 }, app.tokens.ink_3, .left, .top, false);
                        }
                        if (msg_h > 0.0) {
                            g.drawText(disp_msg, .body_regular, 13.0, .{ .x = pad_x, .y = msg_y, .w = content_w, .h = msg_h }, app.tokens.ink_2, .left, .top, false);
                        }
                        if (bkp_h > 0.0) {
                            g.drawText(item.backup_dir.slice(), .mono, 11.0, .{ .x = pad_x, .y = bkp_y, .w = content_w, .h = bkp_h }, app.tokens.ink_4, .left, .top, false);
                        }
                        g.drawLine(pad_x, line_y, pad_x + content_w, line_y, app.tokens.rule, 1.0);
                    }
                    ry = line_y + 14.0;
                }
                bottom_y = ry + 28.0;
            }
        },
    }

    const total_content_h = bottom_y + scroll_y;
    app.detail_max_scroll = @max(0.0, total_content_h - h + 24.0);
    if (app.detail_scroll.target > app.detail_max_scroll) {
        app.detail_scroll.target = app.detail_max_scroll;
    }
    if (app.detail_scroll.value > app.detail_max_scroll) {
        app.detail_scroll.value = app.detail_max_scroll;
    }
    if (app.detail_max_scroll > 4.0) {
        const track_top: f32 = 48.0;
        const track_h = @max(40.0, h - 60.0);
        const thumb_h = @max(36.0, track_h * (h / total_content_h));
        const frac = std.math.clamp(app.detail_scroll.value / app.detail_max_scroll, 0.0, 1.0);
        const thumb_y = track_top + (track_h - thumb_h) * frac;
        g.fillRoundedRect(.{ .x = w - 8.0, .y = thumb_y, .w = 4.0, .h = thumb_h }, 2.0, 0x48FFFFFF);
    }

    const back_r = d2d.Rect{ .x = pad_x, .y = 54.0, .w = 104.0, .h = 34.0 };
    drawFloatingBackButton(g, app, back_r, app.hover_kind == .detail_back, app.isPressed(.detail_back, 0));
    if (can_hit) app.pushHit(.detail_back, 0, back_r, true);

    g.popOpacity();
}

fn measureSettingsRowHeight(g: *d2d.Gfx, title: []const u8, sub: []const u8, text_w: f32) struct { title_h: f32, sub_h: f32, row_h: f32 } {
    const tm = g.measureText(title, .body_semibold, 14.0, text_w, 80.0, false);
    const sm = g.measureText(sub, .body_regular, 12.0, text_w, 240.0, false);
    const title_h = @max(20.0, @ceil(tm.height) + 2.0);
    const sub_h = @max(18.0, @ceil(sm.height) + 2.0);
    const row_h = @max(58.0, 8.0 + title_h + 4.0 + sub_h + 10.0);
    return .{ .title_h = title_h, .sub_h = sub_h, .row_h = row_h };
}

fn drawSettingsView(g: *d2d.Gfx, app: *state.AppState, pal: state.Palette, w: f32, h: f32, settings_t: f32, allow_hits: bool) void {
    const enter_alpha = spring.smoothstep(0.30, 0.94, settings_t);
    if (enter_alpha <= 0.01) return;

    const ease = spring.smoothstep(0.0, 1.0, settings_t);
    const scale = spring.lerp(0.975, 1.0, ease);
    const slide_base = (1.0 - ease) * 26.0;
    const can_hit = allow_hits and app.screen == .settings and settings_t > 0.65;
    const scroll_y = app.settings_scroll.value;

    const tb_h: f32 = @floatFromInt(app.tokens.titlebar_height);
    g.pushRectClip(.{ .x = 0.0, .y = tb_h, .w = w, .h = @max(1.0, h - tb_h) });
    g.pushOpacity(enter_alpha);
    if (settings_t < 0.996) {
        const dx = (w * (1.0 - scale)) * 0.5;
        const dy = (h * (1.0 - scale)) * 0.5;
        g.setTransform(scale, 0, 0, scale, dx, dy);
    }

    const inner_w = @max(320.0, @min(780.0, w - 64.0));
    const x = (w - inner_w) * 0.5;
    const top_y: f32 = 72.0 + slide_base - scroll_y;

    g.drawText("Cài đặt", .display_bold, 28.0, .{ .x = x, .y = top_y, .w = @max(140.0, inner_w - 116.0), .h = 38.0 }, app.tokens.ink, .left, .center, true);

    const back_r = d2d.Rect{ .x = x + inner_w - 104.0, .y = top_y + 2.0, .w = 104.0, .h = 34.0 };
    drawFloatingBackButton(g, app, back_r, app.hover_kind == .settings_back, app.isPressed(.settings_back, 0));
    if (can_hit) app.pushHit(.settings_back, 0, back_r, true);

    var y = top_y + 62.0;
    g.drawText("Ứng dụng", .body_semibold, 12.5, .{ .x = x, .y = y, .w = inner_w, .h = 20.0 }, app.tokens.ink_3, .left, .center, true);
    y += 26.0;

    {
        const ctrl_w: f32 = 120.0;
        const text_w = @max(140.0, inner_w - 42.0 - ctrl_w - 16.0);
        const ver_sub = if (app.is_portable)
            "GekkaHima Launcher · Bản Portable"
        else
            "GekkaHima Launcher · Bản Cài đặt";
        const rm = measureSettingsRowHeight(g, "Phiên bản", ver_sub, text_w);
        icons.drawTag(g, x + 16.0, y + rm.row_h * 0.5, 17.0, pal.accent_light);
        g.drawText("Phiên bản", .body_semibold, 14.0, .{ .x = x + 42.0, .y = y + 8.0, .w = text_w, .h = rm.title_h }, app.tokens.ink, .left, .top, false);
        g.drawText(ver_sub, .body_regular, 12.0, .{ .x = x + 42.0, .y = y + 12.0 + rm.title_h, .w = text_w, .h = rm.sub_h }, app.tokens.ink_3, .left, .top, false);
        g.drawText("v0.1.6", .mono, 12.5, .{ .x = x + inner_w - ctrl_w, .y = y, .w = ctrl_w, .h = rm.row_h }, app.tokens.ink_2, .right, .center, true);
        g.drawLine(x, y + rm.row_h, x + inner_w, y + rm.row_h, app.tokens.rule, 1.0);
        y += rm.row_h + 8.0;
    }

    {
        const ctrl_w: f32 = 140.0;
        const text_w = @max(140.0, inner_w - 42.0 - ctrl_w - 16.0);
        const dir_sub = "Lưu cài đặt, lịch sử cài bản Việt hóa và bản sao lưu game";
        const rm = measureSettingsRowHeight(g, "Thư mục dữ liệu", dir_sub, text_w);
        icons.drawFolderOpen(g, x + 16.0, y + rm.row_h * 0.5, 17.0, pal.accent_light);
        g.drawText("Thư mục dữ liệu", .body_semibold, 14.0, .{ .x = x + 42.0, .y = y + 8.0, .w = text_w, .h = rm.title_h }, app.tokens.ink, .left, .top, false);
        g.drawText(dir_sub, .body_regular, 12.0, .{ .x = x + 42.0, .y = y + 12.0 + rm.title_h, .w = text_w, .h = rm.sub_h }, app.tokens.ink_3, .left, .top, false);
        const dir_r = d2d.Rect{ .x = x + inner_w - ctrl_w, .y = y + (rm.row_h - 34.0) * 0.5, .w = ctrl_w, .h = 34.0 };
        drawButtonSubtle(g, app, dir_r, "Mở thư mục", app.hover_kind == .settings_open_data_dir, app.isPressed(.settings_open_data_dir, 0));
        if (can_hit) app.pushHit(.settings_open_data_dir, 0, dir_r, true);
        g.drawLine(x, y + rm.row_h, x + inner_w, y + rm.row_h, app.tokens.rule, 1.0);
        y += rm.row_h + 26.0 + (1.0 - ease) * 10.0;
    }

    g.drawText("Cập nhật", .body_semibold, 12.5, .{ .x = x, .y = y, .w = inner_w, .h = 20.0 }, app.tokens.ink_3, .left, .center, true);
    y += 26.0;

    {
        const ctrl_w: f32 = if (app.update_available) 172.0 else 154.0;
        const text_w = @max(140.0, inner_w - 42.0 - ctrl_w - 16.0);
        const upd_sub = if (app.update_status_msg.len > 0)
            app.update_status_msg.slice()
        else
            "Tự động kiểm tra và tải phiên bản mới nhất của ứng dụng";
        const rm = measureSettingsRowHeight(g, "Kiểm tra phiên bản mới", upd_sub, text_w);
        icons.drawRefresh(g, x + 16.0, y + rm.row_h * 0.5, 17.0, pal.accent_light, 0.0);
        g.drawText("Kiểm tra phiên bản mới", .body_semibold, 14.0, .{ .x = x + 42.0, .y = y + 8.0, .w = text_w, .h = rm.title_h }, app.tokens.ink, .left, .top, false);
        g.drawText(upd_sub, .body_regular, 12.0, .{ .x = x + 42.0, .y = y + 12.0 + rm.title_h, .w = text_w, .h = rm.sub_h }, app.tokens.ink_3, .left, .top, false);

        const btn_y = y + (rm.row_h - 34.0) * 0.5;
        if (app.update_available) {
            const inst_r = d2d.Rect{ .x = x + inner_w - ctrl_w, .y = btn_y, .w = ctrl_w, .h = 34.0 };
            if (app.update_installing) {
                drawButtonDisabled(g, app, inst_r, "Đang cập nhật...");
            } else {
                drawButtonAccent(g, app, pal, inst_r, "Cập nhật ngay", false, app.hover_kind == .settings_install_update, app.isPressed(.settings_install_update, 0));
                if (can_hit) app.pushHit(.settings_install_update, 0, inst_r, true);
            }
        } else {
            const upd_r = d2d.Rect{ .x = x + inner_w - ctrl_w, .y = btn_y, .w = ctrl_w, .h = 34.0 };
            if (app.update_checking) {
                drawButtonDisabled(g, app, upd_r, "Đang kiểm tra...");
            } else {
                drawButtonAccent(g, app, pal, upd_r, "Kiểm tra cập nhật", false, app.hover_kind == .settings_check_update, app.isPressed(.settings_check_update, 0));
                if (can_hit) app.pushHit(.settings_check_update, 0, upd_r, true);
            }
        }
        g.drawLine(x, y + rm.row_h, x + inner_w, y + rm.row_h, app.tokens.rule, 1.0);
        y += rm.row_h + 8.0;
    }

    {
        const ctrl_w: f32 = 168.0;
        const text_w = @max(140.0, inner_w - 42.0 - ctrl_w - 16.0);
        const rel_sub = "Mở trang phát hành chính thức trên GitHub Releases";
        const rm = measureSettingsRowHeight(g, "Tải thủ công", rel_sub, text_w);
        icons.drawExternalLink(g, x + 16.0, y + rm.row_h * 0.5, 16.0, pal.accent_light);
        g.drawText("Tải thủ công", .body_semibold, 14.0, .{ .x = x + 42.0, .y = y + 8.0, .w = text_w, .h = rm.title_h }, app.tokens.ink, .left, .top, false);
        g.drawText(rel_sub, .body_regular, 12.0, .{ .x = x + 42.0, .y = y + 12.0 + rm.title_h, .w = text_w, .h = rm.sub_h }, app.tokens.ink_3, .left, .top, false);
        const rel_r = d2d.Rect{ .x = x + inner_w - ctrl_w, .y = y + (rm.row_h - 34.0) * 0.5, .w = ctrl_w, .h = 34.0 };
        drawButtonSubtle(g, app, rel_r, "Mở GitHub Releases", app.hover_kind == .settings_open_releases, app.isPressed(.settings_open_releases, 0));
        if (can_hit) app.pushHit(.settings_open_releases, 0, rel_r, true);
        g.drawLine(x, y + rm.row_h, x + inner_w, y + rm.row_h, app.tokens.rule, 1.0);
        y += rm.row_h + 26.0 + (1.0 - ease) * 14.0;
    }

    g.drawText("Giao diện", .body_semibold, 12.5, .{ .x = x, .y = y, .w = inner_w, .h = 20.0 }, app.tokens.ink_3, .left, .center, true);
    y += 26.0;

    {
        const ctrl_w: f32 = 124.0;
        const text_w = @max(140.0, inner_w - 42.0 - ctrl_w - 16.0);
        const bd_sub = "Làm mờ nhẹ nền cửa sổ theo giao diện Windows";
        const rm = measureSettingsRowHeight(g, "Hiệu ứng nền trong suốt", bd_sub, text_w);
        icons.drawDesktop(g, x + 16.0, y + rm.row_h * 0.5, 17.0, pal.accent_light);
        g.drawText("Hiệu ứng nền trong suốt", .body_semibold, 14.0, .{ .x = x + 42.0, .y = y + 8.0, .w = text_w, .h = rm.title_h }, app.tokens.ink, .left, .top, false);
        g.drawText(bd_sub, .body_regular, 12.0, .{ .x = x + 42.0, .y = y + 12.0 + rm.title_h, .w = text_w, .h = rm.sub_h }, app.tokens.ink_3, .left, .top, false);
        const bd_r = d2d.Rect{ .x = x + inner_w - ctrl_w, .y = y + (rm.row_h - 34.0) * 0.5, .w = ctrl_w, .h = 34.0 };
        drawButtonSubtle(g, app, bd_r, if (app.mica_active) "Đang bật" else "Đang tắt", app.hover_kind == .settings_toggle_backdrop, app.isPressed(.settings_toggle_backdrop, 0));
        if (can_hit) app.pushHit(.settings_toggle_backdrop, 0, bd_r, true);
        y += rm.row_h + 32.0;
    }

    const total_settings_h = y + scroll_y;
    app.settings_max_scroll = @max(0.0, total_settings_h - h + 16.0);
    if (app.settings_scroll.target > app.settings_max_scroll) {
        app.settings_scroll.target = app.settings_max_scroll;
    }
    if (app.settings_scroll.value > app.settings_max_scroll) {
        app.settings_scroll.value = app.settings_max_scroll;
    }
    if (app.settings_max_scroll > 4.0) {
        const track_top: f32 = 48.0;
        const track_h = @max(40.0, h - 60.0);
        const thumb_h = @max(36.0, track_h * (h / total_settings_h));
        const frac = std.math.clamp(app.settings_scroll.value / app.settings_max_scroll, 0.0, 1.0);
        const thumb_y = track_top + (track_h - thumb_h) * frac;
        g.fillRoundedRect(.{ .x = w - 8.0, .y = thumb_y, .w = 4.0, .h = thumb_h }, 2.0, 0x48FFFFFF);
    }

    if (settings_t < 0.996) {
        g.resetTransform();
    }
    g.popOpacity();
    g.popRectClip();
}

fn drawStatusPill(
    g: *d2d.Gfx,
    app: *const state.AppState,
    rel: state.ReleaseState,
    anchor_x: f32,
    y: f32,
    right_aligned: bool,
    alpha: f32,
) void {
    const label = state.releaseLabel(rel);
    const dot_col: u32 = switch (rel) {
        .release => app.tokens.status_release,
        .beta => app.tokens.status_beta,
        .coming_soon => app.tokens.status_soon,
    };
    const m = g.measureText(label, .body_semibold, 11.5, 160.0, 24.0, true);
    const pill_w = m.width + 32.0;
    const pill_h: f32 = 24.0;
    const px = if (right_aligned) anchor_x - pill_w else anchor_x;
    const r = d2d.Rect{ .x = px, .y = y, .w = pill_w, .h = pill_h };

    g.fillRoundedRect(r, 12.0, spring.withAlpha(app.tokens.status_bg, 0.80 * alpha));
    g.drawRoundedRect(r, 12.0, spring.withAlpha(app.tokens.status_border, 0.22 * alpha), 1.0);

    const dot_cx = r.x + 12.0;
    const dot_cy = r.y + pill_h * 0.5;
    g.fillCircle(dot_cx, dot_cy, 6.0, spring.withAlpha(dot_col, 0.30 * alpha));
    g.fillCircle(dot_cx, dot_cy, 3.3, spring.withAlpha(dot_col, alpha));
    g.drawText(label, .body_semibold, 11.5, .{ .x = r.x + 21.0, .y = r.y, .w = pill_w - 26.0, .h = pill_h }, spring.withAlpha(0xFFFFFFFF, 0.96 * alpha), .left, .center, true);
}

fn drawButtonAccent(
    g: *d2d.Gfx,
    app: *const state.AppState,
    pal: state.Palette,
    r: d2d.Rect,
    label: []const u8,
    with_play_icon: bool,
    hovered: bool,
    pressed: bool,
) void {
    const rr = if (pressed) d2d.Rect{ .x = r.x, .y = r.y + 1.0, .w = r.w, .h = r.h } else r;
    const bg = if (pressed) spring.lerpArgb(pal.accent, 0xFF000000, 0.22) else if (hovered) pal.accent_hover else pal.accent;
    g.drawSoftShadow(rr, 8.0, 10.0, if (pressed) 2.0 else 4.0, if (pressed) 0.20 else if (hovered) 0.45 else 0.30);
    g.fillRoundedRect(rr, 8.0, bg);
    if (hovered and !pressed) {
        const rev = [_]d2d.GradientStop{
            .{ .pos = 0.0, .argb = 0x2EFFFFFF },
            .{ .pos = 1.0, .argb = 0x00FFFFFF },
        };
        g.fillRadialGrad(rr, 8.0, app.mouse_x, app.mouse_y, 70.0, 70.0, &rev);
    }
    g.drawSpecularBorder(rr, 8.0, if (pressed) 0x30FFFFFF else 0x55FFFFFF, 0x16000000, 1.0);

    if (with_play_icon) {
        const m = g.measureText(label, .body_semibold, 13.5, rr.w, rr.h, true);
        const group_w = 18.0 + m.width;
        const gx = rr.x + (rr.w - group_w) * 0.5;
        icons.drawPlay(g, gx + 6.0, rr.y + rr.h * 0.5, 13.0, 0xFFFFFFFF);
        g.drawText(label, .body_semibold, 13.5, .{ .x = gx + 18.0, .y = rr.y, .w = m.width + 6.0, .h = rr.h }, 0xFFFFFFFF, .left, .center, true);
    } else {
        g.drawText(label, .body_semibold, 13.5, rr, 0xFFFFFFFF, .center, .center, true);
    }
}

fn drawButtonGlass(g: *d2d.Gfx, app: *const state.AppState, r: d2d.Rect, label: []const u8, hovered: bool, pressed: bool) void {
    const rr = if (pressed) d2d.Rect{ .x = r.x, .y = r.y + 1.0, .w = r.w, .h = r.h } else r;
    g.fillRoundedRect(rr, 8.0, if (pressed) 0xE6111319 else if (hovered) app.tokens.glass_btn_hover else app.tokens.glass_btn);
    if (hovered and !pressed) {
        const rev = [_]d2d.GradientStop{
            .{ .pos = 0.0, .argb = 0x22FFFFFF },
            .{ .pos = 1.0, .argb = 0x00FFFFFF },
        };
        g.fillRadialGrad(rr, 8.0, app.mouse_x, app.mouse_y, 68.0, 68.0, &rev);
    }
    g.drawSpecularBorder(rr, 8.0, if (pressed) 0x26FFFFFF else if (hovered) 0x48FFFFFF else 0x2CFFFFFF, 0x12FFFFFF, 1.0);
    g.drawText(label, .body_semibold, 13.5, rr, 0xF2FFFFFF, .center, .center, true);
}

fn drawButtonGlassWithSteam(g: *d2d.Gfx, app: *const state.AppState, r: d2d.Rect, label: []const u8, hovered: bool, pressed: bool) void {
    const rr = if (pressed) d2d.Rect{ .x = r.x, .y = r.y + 1.0, .w = r.w, .h = r.h } else r;
    g.fillRoundedRect(rr, 8.0, if (pressed) 0xE6111319 else if (hovered) app.tokens.glass_btn_hover else app.tokens.glass_btn);
    g.drawSpecularBorder(rr, 8.0, if (pressed) 0x26FFFFFF else if (hovered) 0x48FFFFFF else 0x2CFFFFFF, 0x12FFFFFF, 1.0);
    const m = g.measureText(label, .body_semibold, 13.0, rr.w, rr.h, true);
    const gx = rr.x + (rr.w - (20.0 + m.width)) * 0.5;
    icons.drawSteam(g, gx + 7.0, rr.y + rr.h * 0.5, 14.5, 0xF0FFFFFF);
    g.drawText(label, .body_semibold, 13.0, .{ .x = gx + 20.0, .y = rr.y, .w = m.width + 6.0, .h = rr.h }, 0xF2FFFFFF, .left, .center, true);
}

fn drawButtonSubtle(g: *d2d.Gfx, app: *const state.AppState, r: d2d.Rect, label: []const u8, hovered: bool, pressed: bool) void {
    const rr = if (pressed) d2d.Rect{ .x = r.x, .y = r.y + 1.0, .w = r.w, .h = r.h } else r;
    g.fillRoundedRect(rr, 8.0, if (pressed) 0x0CFFFFFF else if (hovered) 0x22FFFFFF else 0x12FFFFFF);
    g.drawRoundedRect(rr, 8.0, if (pressed) 0x24FFFFFF else if (hovered) 0x36FFFFFF else 0x1CFFFFFF, 1.0);
    g.drawText(label, .body_medium, 13.0, rr, if (hovered) app.tokens.ink else app.tokens.ink_2, .center, .center, true);
}

fn drawButtonDisabled(g: *d2d.Gfx, app: *const state.AppState, r: d2d.Rect, label: []const u8) void {
    g.fillRoundedRect(r, 8.0, app.tokens.disabled_btn);
    g.drawRoundedRect(r, 8.0, app.tokens.disabled_border, 1.0);
    g.drawText(label, .body_semibold, 13.5, r, app.tokens.disabled_text, .center, .center, true);
}

fn drawButtonDanger(g: *d2d.Gfx, app: *const state.AppState, r: d2d.Rect, label: []const u8, hovered: bool, pressed: bool) void {
    const rr = if (pressed) d2d.Rect{ .x = r.x, .y = r.y + 1.0, .w = r.w, .h = r.h } else r;
    const bg: u32 = if (pressed) 0xFFA22317 else if (hovered) 0xFFD93829 else app.tokens.danger;
    g.drawSoftShadow(rr, 8.0, 10.0, if (pressed) 2.0 else 4.0, if (pressed) 0.18 else if (hovered) 0.42 else 0.28);
    g.fillRoundedRect(rr, 8.0, bg);
    if (hovered and !pressed) {
        const rev = [_]d2d.GradientStop{
            .{ .pos = 0.0, .argb = 0x26FFFFFF },
            .{ .pos = 1.0, .argb = 0x00FFFFFF },
        };
        g.fillRadialGrad(rr, 8.0, app.mouse_x, app.mouse_y, 68.0, 68.0, &rev);
    }
    g.drawSpecularBorder(rr, 8.0, if (pressed) 0x2CFFFFFF else 0x4CFFFFFF, 0x18000000, 1.0);
    g.drawText(label, .body_semibold, 13.5, rr, 0xFFFFFFFF, .center, .center, true);
}

fn drawConfirmUninstallModal(g: *d2d.Gfx, app: *state.AppState, w: f32, h: f32, modal_t: f32) void {
    const fade = spring.smoothstep(0.0, 1.0, modal_t);
    if (fade <= 0.01) return;

    const tb_h: f32 = @floatFromInt(app.tokens.titlebar_height);
    const can_hit = app.confirm_uninstall_open and modal_t > 0.35;

    g.fillRect(.{ .x = 0.0, .y = 0.0, .w = w, .h = tb_h }, spring.withAlpha(0xFF06080D, 0.56 * fade));
    drawCaptionButtons(g, app, w);
    const scrim_r = d2d.Rect{ .x = 0.0, .y = tb_h, .w = w, .h = @max(1.0, h - tb_h) };
    g.fillRect(scrim_r, spring.withAlpha(0xFF06080D, 0.72 * fade));
    if (can_hit) app.pushHit(.modal_scrim, 0, scrim_r, false);

    const idx = app.modal_game_index;
    const title_slice: []const u8 = if (idx < app.game_count) app.games[idx].title.slice() else "";
    var body_buf: [512]u8 = undefined;
    const body_txt = if (title_slice.len > 0)
        (std.fmt.bufPrint(&body_buf, "Bạn có chắc muốn gỡ bản Việt hóa của \"{s}\"?", .{title_slice}) catch "Bạn có chắc muốn gỡ bản Việt hóa này?")
    else
        "Bạn có chắc muốn gỡ bản Việt hóa này?";
    const sub_txt = "Ứng dụng sẽ khôi phục tệp gốc của game từ bản sao lưu.";

    const card_w = @min(460.0, @max(320.0, w - 48.0));
    const inner_w = card_w - 48.0;
    const hdr_txt_w = @max(140.0, inner_w - 46.0);
    const hdr_m = g.measureText("Xác nhận gỡ bản Việt hóa", .display_semibold, 17.0, hdr_txt_w, 80.0, false);
    const hdr_h = @max(34.0, @ceil(hdr_m.height) + 4.0);
    const body_m = g.measureText(body_txt, .body_medium, 13.5, inner_w, 240.0, false);
    const body_h = @max(22.0, @ceil(body_m.height) + 4.0);
    const sub_m = g.measureText(sub_txt, .body_regular, 12.5, inner_w, 160.0, false);
    const sub_h = @max(20.0, @ceil(sub_m.height) + 4.0);

    const footer_h: f32 = 68.0;
    const body_section_h = 24.0 + hdr_h + 14.0 + body_h + 8.0 + sub_h + 22.0;
    const card_h = body_section_h + footer_h;
    const lift_y = (1.0 - fade) * 10.0;
    const card_r = d2d.Rect{
        .x = (w - card_w) * 0.5,
        .y = @max(tb_h + 16.0, tb_h + (h - tb_h - card_h) * 0.46) + lift_y,
        .w = card_w,
        .h = card_h,
    };

    const scale = spring.lerp(0.95, 1.0, fade);
    g.pushOpacity(fade);
    if (modal_t < 0.996) {
        const cx = card_r.x + card_r.w * 0.5;
        const cy = card_r.y + card_r.h * 0.5;
        g.setTransform(scale, 0, 0, scale, cx * (1.0 - scale), cy * (1.0 - scale));
    }

    g.drawSoftShadow(card_r, 14.0, 28.0, 14.0, 0.75 * fade);
    g.pushRoundedClip(card_r, 14.0, 1.0);
    g.fillRect(card_r, 0xFA1F222B);
    const foot_y = card_r.y + body_section_h;
    g.fillRect(.{ .x = card_r.x, .y = foot_y, .w = card_r.w, .h = footer_h }, 0xFA171921);
    g.drawLine(card_r.x, foot_y, card_r.x + card_r.w, foot_y, app.tokens.rule, 1.0);
    g.popRoundedClip();
    g.drawSpecularBorder(card_r, 14.0, 0x3CFFFFFF, 0x16FFFFFF, 1.0);

    if (can_hit) app.pushHit(.modal_card, idx, card_r, false);

    const badge_r = d2d.Rect{ .x = card_r.x + 24.0, .y = card_r.y + 24.0, .w = 34.0, .h = 34.0 };
    g.fillRoundedRect(badge_r, 8.0, 0x34C42B1C);
    g.drawRoundedRect(badge_r, 8.0, 0x58FF7266, 1.0);
    icons.drawShieldAlert(g, badge_r.x + badge_r.w * 0.5, badge_r.y + badge_r.h * 0.5, 17.0, 0xFFFF857A);

    g.drawText(
        "Xác nhận gỡ bản Việt hóa",
        .display_semibold,
        17.0,
        .{ .x = card_r.x + 70.0, .y = card_r.y + 24.0, .w = hdr_txt_w, .h = hdr_h },
        app.tokens.ink,
        .left,
        .center,
        false,
    );

    const body_y = card_r.y + 24.0 + hdr_h + 14.0;
    g.drawText(body_txt, .body_medium, 13.5, .{ .x = card_r.x + 24.0, .y = body_y, .w = inner_w, .h = body_h }, app.tokens.ink_2, .left, .top, false);
    g.drawText(sub_txt, .body_regular, 12.5, .{ .x = card_r.x + 24.0, .y = body_y + body_h + 8.0, .w = inner_w, .h = sub_h }, app.tokens.ink_3, .left, .top, false);

    const btn_h: f32 = 36.0;
    const btn_y = foot_y + (footer_h - btn_h) * 0.5;
    const cancel_w: f32 = 96.0;
    const confirm_w: f32 = 122.0;
    const cancel_r = d2d.Rect{ .x = card_r.x + card_r.w - 24.0 - cancel_w, .y = btn_y, .w = cancel_w, .h = btn_h };
    const confirm_r = d2d.Rect{ .x = cancel_r.x - 10.0 - confirm_w, .y = btn_y, .w = confirm_w, .h = btn_h };

    drawButtonDanger(g, app, confirm_r, "Gỡ cài đặt", app.hover_kind == .modal_confirm, app.isPressed(.modal_confirm, idx));
    drawButtonGlass(g, app, cancel_r, "Hủy", app.hover_kind == .modal_cancel, app.isPressed(.modal_cancel, idx));

    if (can_hit) {
        app.pushHit(.modal_cancel, idx, cancel_r, true);
        app.pushHit(.modal_confirm, idx, confirm_r, true);
    }

    if (modal_t < 0.996) {
        g.resetTransform();
    }
    g.popOpacity();
}

fn drawFloatingBackButton(g: *d2d.Gfx, app: *const state.AppState, r: d2d.Rect, hovered: bool, pressed: bool) void {
    const rr = if (pressed) d2d.Rect{ .x = r.x, .y = r.y + 1.0, .w = r.w, .h = r.h } else r;
    g.fillRoundedRect(rr, 8.0, if (pressed) 0xE6111319 else if (hovered) app.tokens.glass_btn_hover else app.tokens.glass_btn);
    if (hovered and !pressed) {
        const rev = [_]d2d.GradientStop{
            .{ .pos = 0.0, .argb = 0x24FFFFFF },
            .{ .pos = 1.0, .argb = 0x00FFFFFF },
        };
        g.fillRadialGrad(rr, 8.0, app.mouse_x, app.mouse_y, 58.0, 58.0, &rev);
    }
    g.drawSpecularBorder(rr, 8.0, if (pressed) 0x26FFFFFF else if (hovered) 0x4CFFFFFF else 0x2EFFFFFF, 0x14FFFFFF, 1.0);
    icons.drawArrowLeft(g, rr.x + 20.0, rr.y + rr.h * 0.5, 13.5, 0xF2FFFFFF);
    g.drawText("Quay lại", .body_semibold, 13.0, .{ .x = rr.x + 32.0, .y = rr.y, .w = rr.w - 38.0, .h = rr.h }, 0xF5FFFFFF, .left, .center, true);
}

fn drawOfflineBanner(g: *d2d.Gfx, app: *state.AppState, pal: state.Palette, w: f32, detail_t: f32, allow_hits: bool) void {
    const msg = "Chế độ ngoại tuyến · Đang dùng danh sách đã lưu";
    const m = g.measureText(msg, .body_medium, 12.0, @max(180.0, w - 180.0), 28.0, true);
    const retry_w: f32 = 62.0;
    const pill_w = @min(w - 32.0, @ceil(m.width) + 34.0 + retry_w + 16.0);
    const pill_h: f32 = 30.0;
    const pad_x: f32 = if (w < 920.0) 24.0 else 44.0;
    const px = if (detail_t > 0.5) @max(pad_x + 116.0, w - pad_x - pill_w) else (w - pill_w) * 0.5;
    const py: f32 = if (detail_t > 0.5) 56.0 else 48.0;
    const r = d2d.Rect{ .x = px, .y = py, .w = pill_w, .h = pill_h };

    g.fillRoundedRect(r, 8.0, 0xD814171F);
    g.drawSpecularBorder(r, 8.0, 0x30FFFFFF, 0x16FFFFFF, 1.0);
    g.fillCircle(r.x + 14.0, r.y + pill_h * 0.5, 3.5, app.tokens.status_soon);
    g.drawText(
        msg,
        .body_medium,
        12.0,
        .{ .x = r.x + 24.0, .y = r.y, .w = @max(80.0, pill_w - retry_w - 34.0), .h = pill_h },
        app.tokens.ink_2,
        .left,
        .center,
        true,
    );

    const retry_r = d2d.Rect{ .x = r.x + r.w - retry_w - 6.0, .y = r.y + 4.0, .w = retry_w, .h = pill_h - 8.0 };
    const hov = app.hover_kind == .home_retry_catalog;
    const prs = app.isPressed(.home_retry_catalog, 0);
    const rr = if (prs) d2d.Rect{ .x = retry_r.x, .y = retry_r.y + 1.0, .w = retry_r.w, .h = retry_r.h } else retry_r;
    g.fillRoundedRect(rr, 6.0, if (prs) spring.withAlpha(pal.accent, 0.22) else if (hov) spring.withAlpha(pal.accent, 0.34) else 0x18FFFFFF);
    g.drawText("Thử lại", .body_semibold, 11.5, rr, if (hov or prs) 0xFFFFFFFF else pal.accent_light, .center, .center, true);
    if (allow_hits) app.pushHit(.home_retry_catalog, 0, retry_r, true);
}

fn drawFocusRing(g: *d2d.Gfx, app: *const state.AppState, pal: state.Palette, w: f32, h: f32) void {
    const fh = app.focusedHit() orelse return;
    const tb_h: f32 = @floatFromInt(app.tokens.titlebar_height);
    const in_titlebar = fh.kind == .title_refresh or fh.kind == .title_settings;
    const rad: f32 = switch (fh.kind) {
        .card => app.tokens.poster_radius,
        .chevron_left, .chevron_right => fh.rect.w * 0.5,
        .title_refresh, .title_settings, .detail_cancel_install, .pivot_overview, .pivot_versions, .pivot_history => 6.0,
        .home_retry_catalog => if (app.offline_mode) @as(f32, 6.0) else @as(f32, 8.0),
        else => 8.0,
    };
    const ring_r = d2d.Rect{
        .x = fh.rect.x - 2.0,
        .y = fh.rect.y - 2.0,
        .w = fh.rect.w + 4.0,
        .h = fh.rect.h + 4.0,
    };
    const clip_top: f32 = if (in_titlebar) 1.0 else tb_h;
    g.pushRectClip(.{ .x = 1.0, .y = clip_top, .w = @max(1.0, w - 2.0), .h = @max(1.0, h - clip_top - 1.0) });
    g.drawRoundedRect(ring_r, rad + 2.0, pal.accent_light, 2.0);
    g.popRectClip();
}

fn drawTooltip(g: *d2d.Gfx, app: *const state.AppState, w: f32, h: f32) void {
    var target: ?state.HitTarget = null;
    if (app.kb_focus_visible) {
        if (app.focusedHit()) |fh| {
            if (state.hasTooltip(fh.kind)) target = fh;
        }
    }
    if (target == null and state.hasTooltip(app.hover_kind) and app.hover_elapsed >= 0.42 and app.pressed_kind == .none) {
        for (0..app.hit_count) |i| {
            const ht = app.hits[i];
            if (ht.kind == app.hover_kind and ht.index == app.hover_index) {
                target = ht;
                break;
            }
        }
    }
    const anchor_hit = target orelse return;
    const tb_h: f32 = @floatFromInt(app.tokens.titlebar_height);
    if (!state.isTooltipAnchorVisible(anchor_hit.kind, anchor_hit.rect, tb_h, h, app.screen)) return;

    var is_mono = false;
    const tip_txt: []const u8 = switch (anchor_hit.kind) {
        .title_refresh => "Làm mới danh sách",
        .title_settings => "Cài đặt",
        .detail_exe_picker => blk: {
            if (anchor_hit.index < app.game_count) {
                const p = app.games[anchor_hit.index].saved_exe_path.slice();
                if (p.len > 0) {
                    is_mono = true;
                    break :blk p;
                }
            }
            break :blk "Chọn tệp thực thi (.exe) của game";
        },
        else => return,
    };

    const max_w = @max(160.0, @min(520.0, w - 36.0));
    const font: d2d.FontKind = if (is_mono) .mono else .body_medium;
    const sz: f32 = if (is_mono) 11.5 else 12.0;
    const m = g.measureText(tip_txt, font, sz, max_w - 20.0, 220.0, false);
    const single_line = @ceil(m.height) <= sz * 1.65;
    const tip_w = @min(max_w, @max(44.0, @ceil(m.width) + 20.0));
    const tip_h = @max(28.0, @ceil(m.height) + 12.0);
    const tr = state.clampTooltipRect(anchor_hit.rect, tip_w, tip_h, w, h);

    g.drawSoftShadow(tr, 6.0, 10.0, 4.0, 0.50);
    g.fillRoundedRect(tr, 6.0, 0xF2151822);
    g.drawSpecularBorder(tr, 6.0, 0x42FFFFFF, 0x1CFFFFFF, 1.0);
    const pad_y = @max(5.0, (tr.h - @ceil(m.height)) * 0.5);
    g.drawText(
        tip_txt,
        font,
        sz,
        .{ .x = tr.x + 10.0, .y = tr.y + pad_y, .w = @max(24.0, tr.w - 20.0), .h = tr.h - pad_y },
        app.tokens.ink,
        if (single_line) .center else .left,
        .top,
        false,
    );
}

fn drawToast(g: *d2d.Gfx, app: *const state.AppState, pal: state.Palette, w: f32, h: f32) void {
    const txt = app.toastText();
    if (txt.len == 0) return;
    const fade = spring.clamp01(app.toast_spring.value);
    if (fade <= 0.01) return;
    const max_tw = @max(220.0, @min(600.0, w - 48.0));
    const max_text_w = @max(140.0, max_tw - 52.0);
    const m = g.measureText(txt, .body_medium, 13.0, max_text_w, 160.0, false);
    const tw = @min(max_tw, @max(180.0, @ceil(m.width) + 56.0));
    const th = @max(38.0, @ceil(m.height) + 18.0);
    const r = d2d.Rect{
        .x = (w - tw) * 0.5,
        .y = h - th - 20.0 + (1.0 - fade) * 12.0,
        .w = tw,
        .h = th,
    };

    g.pushOpacity(fade);
    g.drawSoftShadow(r, 8.0, 14.0, 6.0, 0.55);
    g.fillRoundedRect(r, 8.0, 0xE8171A23);
    g.drawSpecularBorder(r, 8.0, 0x3CFFFFFF, 0x18FFFFFF, 1.0);
    icons.drawInfo(g, r.x + 20.0, r.y + th * 0.5, 14.5, pal.accent_light);
    const text_pad_y = @max(6.0, (th - @ceil(m.height)) * 0.5);
    g.drawText(txt, .body_medium, 13.0, .{ .x = r.x + 36.0, .y = r.y + text_pad_y, .w = tw - 50.0, .h = th - text_pad_y }, 0xF8FFFFFF, .left, .top, false);
    g.popOpacity();
}
