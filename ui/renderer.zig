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
    const show_under = settings_t < 0.995;
    const allow_under_hits = settings_t < 0.12;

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
        drawSettingsView(g, app, pal, w, h, settings_t);
    }

    drawTitlebar(g, app, pal, w, detail_t, settings_t);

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
    const cy = h * 0.48;
    icons.drawBrandCrescent(g, cx, cy - 54.0, 44.0, pal.accent_light);

    if (app.catalog_loading) {
        g.drawText(
            "Đang kết nối máy chủ GekkaHima...",
            .display_semibold,
            20.0,
            .{ .x = cx - 260.0, .y = cy - 8.0, .w = 520.0, .h = 30.0 },
            app.tokens.ink,
            .center,
            .center,
            true,
        );
        g.drawText(
            "Đang tải danh sách bản Việt hóa...",
            .body_regular,
            13.0,
            .{ .x = cx - 260.0, .y = cy + 24.0, .w = 520.0, .h = 22.0 },
            app.tokens.ink_3,
            .center,
            .center,
            true,
        );

        const track_r = d2d.Rect{ .x = cx - 140.0, .y = cy + 62.0, .w = 280.0, .h = 4.0 };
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
        g.drawText(
            "Không thể kết nối máy chủ danh mục",
            .display_semibold,
            20.0,
            .{ .x = cx - 280.0, .y = cy - 8.0, .w = 560.0, .h = 30.0 },
            app.tokens.ink,
            .center,
            .center,
            true,
        );
        const err_txt = if (app.catalog_error.len > 0)
            app.catalog_error.slice()
        else
            "Hãy kiểm tra kết nối mạng hoặc cấu hình API rồi thử lại.";
        g.drawText(
            err_txt,
            .body_regular,
            13.0,
            .{ .x = cx - 320.0, .y = cy + 26.0, .w = 640.0, .h = 42.0 },
            app.tokens.ink_2,
            .center,
            .top,
            false,
        );

        const retry_r = d2d.Rect{ .x = cx - 72.0, .y = cy + 80.0, .w = 144.0, .h = 38.0 };
        drawButtonAccent(g, app, pal, retry_r, "Thử lại", false, app.hover_kind == .home_retry_catalog);
        if (allow_hits) app.pushHit(.home_retry_catalog, 0, retry_r, true);
    }
}

fn drawTitlebar(g: *d2d.Gfx, app: *state.AppState, pal: state.Palette, w: f32, detail_t: f32, settings_t: f32) void {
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
    const close_r = d2d.Rect{ .x = w - cap_w, .y = 0, .w = cap_w, .h = tb_h };
    const max_r = d2d.Rect{ .x = w - cap_w * 2.0, .y = 0, .w = cap_w, .h = tb_h };
    const min_r = d2d.Rect{ .x = w - cap_w * 3.0, .y = 0, .w = cap_w, .h = tb_h };
    const gear_r = d2d.Rect{ .x = min_r.x - 40.0, .y = 4.0, .w = 34.0, .h = tb_h - 8.0 };
    const ref_r = d2d.Rect{ .x = gear_r.x - 38.0, .y = 4.0, .w = 34.0, .h = tb_h - 8.0 };

    const ref_hover = app.hover_kind == .title_refresh;
    const ref_spinning = app.refresh_spinner.isActive() or app.catalog_loading;
    if (ref_spinning) {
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
    app.pushHit(.title_refresh, 0, ref_r, !app.catalog_loading and !app.op_active);

    const gear_hover = app.hover_kind == .title_settings;
    if (settings_t > 0.02) {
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
    app.pushHit(.title_settings, 0, gear_r, true);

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

fn homePosterMetrics(app: *const state.AppState, w: f32, h: f32) struct { pw: f32, ph: f32, cx: f32, top_y: f32 } {
    const scale_fit = @min(1.0, @min((w - 180.0) / app.tokens.poster_width, (h - 330.0) / app.tokens.poster_height));
    const pw = app.tokens.poster_width * @max(0.74, scale_fit);
    const ph = pw * (9.0 / 16.0);
    const cx = w * 0.5;
    const top_y = @max(64.0, (h - ph - 220.0) * 0.44 + 28.0);
    return .{ .pw = pw, .ph = ph, .cx = cx, .top_y = top_y };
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
    const m = homePosterMetrics(app, w, h);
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

        drawChevronButton(g, app, left_r, true, app.chevron_l_hover.value, home_fade);
        drawChevronButton(g, app, right_r, false, app.chevron_r_hover.value, home_fade);
        if (allow_hits and detail_t < 0.20) {
            app.pushHit(.chevron_left, 0, left_r, true);
            app.pushHit(.chevron_right, 0, right_r, true);
        }
    }

    const active = &app.games[nearest];
    const frac_dist = @abs(app.cardSignedDistance(nearest));
    const settle_fade = 1.0 - spring.smoothstep(0.08, 0.48, frac_dist);
    const ref_t = spring.clamp01(app.refresh_settle.value);
    const info_alpha = home_fade * settle_fade * spring.lerp(0.84, 1.0, ref_t);
    if (info_alpha > 0.02) {
        const shift_y = (1.0 - settle_fade) * 8.0 + (1.0 - ref_t) * 6.0 + detail_t * 22.0;
        const info_y = m.top_y + m.ph + 28.0 + shift_y;
        const info_w = @min(720.0, w - 120.0);
        const info_x = (w - info_w) * 0.5;

        g.pushOpacity(info_alpha);

        g.drawText(
            active.title.slice(),
            .display_bold,
            26.0,
            .{ .x = info_x, .y = info_y, .w = info_w, .h = 38.0 },
            app.tokens.ink,
            .center,
            .center,
            true,
        );

        g.drawText(
            active.description.slice(),
            .body_regular,
            13.5,
            .{ .x = info_x + 30.0, .y = info_y + 44.0, .w = info_w - 60.0, .h = 44.0 },
            app.tokens.ink_2,
            .center,
            .top,
            false,
        );

        const btn_y = info_y + 102.0;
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
            drawButtonAccent(g, app, pal, cta_r, cta_label, is_installed, app.hover_kind == .home_primary_cta);
            if (allow_hits and detail_t < 0.20) app.pushHit(.home_primary_cta, nearest, cta_r, true);
        }

        drawButtonGlass(g, app, sec_r, "Chi tiết", app.hover_kind == .home_detail_btn);
        if (allow_hits and detail_t < 0.20) app.pushHit(.home_detail_btn, nearest, sec_r, true);

        g.popOpacity();
    }
}

fn drawChevronButton(g: *d2d.Gfx, app: *const state.AppState, r: d2d.Rect, is_left: bool, hover_t: f32, alpha: f32) void {
    const bg = spring.lerpArgb(app.tokens.glass_btn, app.tokens.glass_btn_hover, hover_t);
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
    const m = homePosterMetrics(app, w, h);
    const nearest = app.nearestIndex();
    const game = &app.games[nearest];
    const scroll_y = app.detail_scroll.value;

    const sx = m.cx - m.pw * 0.5;
    const sy = m.top_y;
    const hero_h = app.tokens.detail_hero_height;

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
        const left_scrim = [_]d2d.GradientStop{
            .{ .pos = 0.0, .argb = spring.withAlpha(0xFF0A0C12, 0.82 * left_scrim_a) },
            .{ .pos = 0.56, .argb = spring.withAlpha(0xFF0A0C12, 0.42 * left_scrim_a) },
            .{ .pos = 1.0, .argb = spring.withAlpha(0xFF0A0C12, 0.08 * left_scrim_a) },
        };
        g.fillLinearGrad(r, rad, r.x, r.y, r.x + r.w * 0.84, r.y, &left_scrim);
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
    const hero_h = app.tokens.detail_hero_height;
    const pad_x = @max(36.0, (w - 1120.0) * 0.5);
    const content_w = w - pad_x * 2.0;
    const can_hit = allow_hits and app.screen == .detail and detail_t > 0.7;

    g.pushOpacity(ui_alpha);

    const hero_y = -scroll_y;
    const foot_y = hero_y + 132.0 + shift_y;

    const ver_disp = if (game.vietnamese_version.len > 0) game.vietnamese_version.slice() else "0.0.0";
    var meta_buf: [160]u8 = undefined;
    const meta_txt = std.fmt.bufPrint(&meta_buf, "{s}  ·  {s}", .{
        ver_disp,
        game.engine_profile.slice(),
    }) catch ver_disp;
    const meta_m = g.measureText(meta_txt, .body_semibold, 13.0, 460.0, 24.0, true);
    g.drawText(meta_txt, .body_semibold, 13.0, .{ .x = pad_x, .y = foot_y, .w = meta_m.width + 10.0, .h = 24.0 }, pal.accent_light, .left, .center, true);
    drawStatusPill(g, app, game.release_state, pad_x + meta_m.width + 18.0, foot_y, false, 1.0);

    g.drawText(game.title.slice(), .display_bold, 30.0, .{ .x = pad_x, .y = foot_y + 30.0, .w = content_w, .h = 42.0 }, app.tokens.ink, .left, .center, true);

    const sub_line = if (game.credits.len > 0) game.credits.slice() else game.slug.slice();
    g.drawText(sub_line, .body_medium, 13.5, .{ .x = pad_x, .y = foot_y + 72.0, .w = content_w, .h = 22.0 }, app.tokens.ink_2, .left, .center, true);
    g.drawText(game.description.slice(), .body_regular, 13.5, .{ .x = pad_x, .y = foot_y + 100.0, .w = @min(700.0, content_w), .h = 44.0 }, app.tokens.ink_2, .left, .top, false);

    const bar_y = foot_y + 156.0;
    const btn_h: f32 = 38.0;
    var cur_x = pad_x;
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
        drawButtonAccent(g, app, pal, play_r, "Chơi ngay", true, app.hover_kind == .detail_primary_cta);
        if (can_hit) app.pushHit(.detail_primary_cta, idx, play_r, true);
        cur_x += play_r.w + 10.0;

        if (game.steam_id.len > 0) {
            const st_r = d2d.Rect{ .x = cur_x, .y = bar_y, .w = 152.0, .h = btn_h };
            drawButtonGlassWithSteam(g, app, st_r, "Mở qua Steam", app.hover_kind == .detail_steam_btn);
            if (can_hit) app.pushHit(.detail_steam_btn, idx, st_r, true);
            cur_x += st_r.w + 10.0;
        }

        const un_r = d2d.Rect{ .x = cur_x, .y = bar_y, .w = 112.0, .h = btn_h };
        drawButtonSubtle(g, app, un_r, "Gỡ cài đặt", app.hover_kind == .detail_uninstall_btn);
        if (can_hit) app.pushHit(.detail_uninstall_btn, idx, un_r, true);
        cur_x += un_r.w + 12.0;
    } else {
        var cta_buf: [96]u8 = undefined;
        const label = std.fmt.bufPrint(&cta_buf, "Cài bản Việt hóa {s}", .{ver_disp}) catch "Cài bản Việt hóa";
        const cta_r = d2d.Rect{ .x = cur_x, .y = bar_y, .w = 212.0, .h = btn_h };
        drawButtonAccent(g, app, pal, cta_r, label, false, app.hover_kind == .detail_primary_cta);
        if (can_hit) app.pushHit(.detail_primary_cta, idx, cta_r, true);
        cur_x += cta_r.w + 10.0;

        if (game.steam_id.len > 0) {
            const st_r = d2d.Rect{ .x = cur_x, .y = bar_y, .w = 148.0, .h = btn_h };
            drawButtonGlassWithSteam(g, app, st_r, "Mở qua Steam", app.hover_kind == .detail_steam_btn);
            if (can_hit) app.pushHit(.detail_steam_btn, idx, st_r, true);
            cur_x += st_r.w + 10.0;
        }
    }

    if (!is_soon) {
        const avail_w = @max(220.0, pad_x + content_w - cur_x);
        const path_w = @min(430.0, avail_w);
        const path_r = d2d.Rect{ .x = cur_x, .y = bar_y, .w = path_w, .h = btn_h };
        const path_hover = app.hover_kind == .detail_exe_picker;
        g.fillRoundedRect(path_r, 8.0, if (path_hover) 0xD821242E else 0xB014171F);
        if (path_hover) {
            const rev = [_]d2d.GradientStop{
                .{ .pos = 0.0, .argb = 0x1EFFFFFF },
                .{ .pos = 1.0, .argb = 0x00FFFFFF },
            };
            g.fillRadialGrad(path_r, 8.0, app.mouse_x, app.mouse_y, 90.0, 90.0, &rev);
        }
        g.drawSpecularBorder(path_r, 8.0, if (path_hover) 0x42FFFFFF else 0x24FFFFFF, 0x14FFFFFF, 1.0);
        icons.drawFolderOpen(g, path_r.x + 18.0, path_r.y + path_r.h * 0.5, 14.0, pal.accent_light);
        const exe_txt = game.saved_exe_path.slice();
        const display_exe = if (exe_txt.len > 0) exe_txt else "Chọn tệp thực thi (.exe) của game...";
        g.drawText(
            display_exe,
            .mono,
            11.5,
            .{ .x = path_r.x + 34.0, .y = path_r.y, .w = path_r.w - 80.0, .h = path_r.h },
            if (exe_txt.len > 0) app.tokens.ink_2 else app.tokens.ink_3,
            .left,
            .center,
            true,
        );
        g.drawText(
            if (exe_txt.len > 0) "Đổi" else "Chọn",
            .body_semibold,
            12.0,
            .{ .x = path_r.x + path_r.w - 46.0, .y = path_r.y, .w = 36.0, .h = path_r.h },
            pal.accent_light,
            .right,
            .center,
            true,
        );
        if (can_hit and !is_busy) app.pushHit(.detail_exe_picker, idx, path_r, true);
    }

    var body_top_y = hero_y + hero_h + 12.0 + shift_y * 1.2;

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
        g.drawText(head_txt, .body_medium, 12.5, .{ .x = pad_x, .y = prog_y, .w = prog_w - 130.0, .h = 22.0 }, app.tokens.ink, .left, .center, true);

        var pct_buf: [16]u8 = undefined;
        const pct_txt = std.fmt.bufPrint(&pct_buf, "{d}%", .{pct_clamped}) catch "0%";
        g.drawText(pct_txt, .mono, 12.5, .{ .x = pad_x + prog_w - 120.0, .y = prog_y, .w = 52.0, .h = 22.0 }, pal.accent_light, .right, .center, true);

        const cancel_r = d2d.Rect{ .x = pad_x + prog_w - 58.0, .y = prog_y - 2.0, .w = 58.0, .h = 24.0 };
        const cancel_hover = app.hover_kind == .detail_cancel_install;
        g.fillRoundedRect(cancel_r, 5.0, if (cancel_hover) app.tokens.danger_bg else 0x22C42B1C);
        g.drawRoundedRect(cancel_r, 5.0, app.tokens.danger_border, 1.0);
        g.drawText("Hủy", .body_semibold, 11.5, cancel_r, 0xFFFFB4AC, .center, .center, true);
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
        g.drawText(sub_txt, .mono, 11.0, .{ .x = pad_x, .y = prog_y + 39.0, .w = prog_w, .h = 18.0 }, app.tokens.ink_3, .left, .center, true);
        body_top_y = @max(body_top_y, prog_y + 70.0);
    } else if (has_err) {
        const alert_y = bar_y + btn_h + 16.0;
        const alert_r = d2d.Rect{ .x = pad_x, .y = alert_y, .w = @min(760.0, content_w), .h = 54.0 };
        g.fillRoundedRect(alert_r, 8.0, app.tokens.danger_bg);
        g.drawRoundedRect(alert_r, 8.0, app.tokens.danger_border, 1.0);
        icons.drawShieldAlert(g, alert_r.x + 22.0, alert_r.y + 27.0, 17.0, 0xFFFF8F85);
        g.drawText(
            app.op_error_msg.slice(),
            .body_medium,
            12.5,
            .{ .x = alert_r.x + 42.0, .y = alert_r.y + 6.0, .w = alert_r.w - 56.0, .h = 42.0 },
            0xFFFFDFDC,
            .left,
            .center,
            false,
        );
        body_top_y = @max(body_top_y, alert_y + 68.0);
    }

    const pivot_y = body_top_y;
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

    const tabs = [_]struct { tab: state.PivotTab, hit: state.HitKind, label: []const u8, w: f32 }{
        .{ .tab = .overview, .hit = .pivot_overview, .label = t0_lbl, .w = 92.0 },
        .{ .tab = .versions, .hit = .pivot_versions, .label = t1_lbl, .w = 104.0 },
        .{ .tab = .history, .hit = .pivot_history, .label = t2_lbl, .w = 92.0 },
    };

    var tx = pad_x;
    for (tabs) |tb| {
        const tr = d2d.Rect{ .x = tx, .y = pivot_y, .w = tb.w, .h = 38.0 };
        const is_sel = app.pivot_tab == tb.tab;
        const is_hov = app.hover_kind == tb.hit;
        if (is_sel) {
            if (!app.pivot_initialized) {
                app.pivot_x_spring.snap(tr.x);
                app.pivot_w_spring.snap(tr.w);
                app.pivot_initialized = true;
            } else {
                app.pivot_x_spring.target = tr.x;
                app.pivot_w_spring.target = tr.w;
            }
        }
        g.drawText(
            tb.label,
            if (is_sel) .body_semibold else .body_medium,
            13.5,
            tr,
            if (is_sel) app.tokens.ink else if (is_hov) app.tokens.ink_2 else app.tokens.ink_3,
            .left,
            .center,
            true,
        );
        if (can_hit) app.pushHit(tb.hit, 0, tr, true);
        tx += tb.w + 22.0;
    }

    g.fillRoundedRect(
        .{ .x = app.pivot_x_spring.value, .y = pivot_y + 36.0, .w = app.pivot_w_spring.value - 12.0, .h = 2.5 },
        1.25,
        pal.accent_light,
    );

    const content_y = pivot_y + 56.0;
    var bottom_y = content_y;

    switch (app.pivot_tab) {
        .overview => {
            const left_w = content_w * 0.52;
            const right_x = pad_x + left_w + 48.0;
            const right_w = content_w - left_w - 48.0;

            g.drawText("GIỚI THIỆU & GHI CHÚ BẢN DỊCH", .body_semibold, 11.0, .{ .x = pad_x, .y = content_y, .w = left_w, .h = 18.0 }, app.tokens.ink_3, .left, .center, true);
            g.drawText(game.description.slice(), .body_regular, 13.5, .{ .x = pad_x, .y = content_y + 26.0, .w = left_w, .h = 84.0 }, app.tokens.ink_2, .left, .top, false);

            const note_txt = if (game.note.len > 0)
                game.note.slice()
            else
                "Tự động kiểm tra tính toàn vẹn và sao lưu tệp gốc để khôi phục an toàn.";
            const note_y = content_y + 114.0;
            g.fillRoundedRect(.{ .x = pad_x, .y = note_y, .w = 3.0, .h = 44.0 }, 1.5, pal.accent_light);
            g.drawText(note_txt, .body_regular, 13.0, .{ .x = pad_x + 14.0, .y = note_y, .w = left_w - 14.0, .h = 48.0 }, app.tokens.ink_3, .left, .top, false);

            g.drawText("THÔNG TIN KỸ THUẬT", .body_semibold, 11.0, .{ .x = right_x, .y = content_y, .w = right_w, .h = 18.0 }, app.tokens.ink_3, .left, .center, true);
            const kv_rows = [_]struct { k: []const u8, v: []const u8, mono: bool }{
                .{ .k = "Phiên bản Việt hóa", .v = ver_disp, .mono = false },
                .{ .k = "Thực hiện", .v = if (game.credits.len > 0) game.credits.slice() else "GekkaHima Team", .mono = false },
                .{ .k = "Engine", .v = game.engine_profile.slice(), .mono = false },
                .{ .k = "Steam AppID", .v = if (game.steam_id.len > 0) game.steam_id.slice() else "Không áp dụng", .mono = game.steam_id.len > 0 },
                .{ .k = "Bản sao lưu gốc", .v = if (game.backup_dir.len > 0) game.backup_dir.slice() else "Chưa tạo bản sao lưu", .mono = game.backup_dir.len > 0 },
            };
            var ry = content_y + 24.0;
            for (kv_rows) |kv| {
                g.drawText(kv.k, .body_regular, 12.5, .{ .x = right_x, .y = ry, .w = 138.0, .h = 34.0 }, app.tokens.ink_3, .left, .center, true);
                g.drawText(
                    kv.v,
                    if (kv.mono) .mono else .body_medium,
                    if (kv.mono) 11.5 else 12.5,
                    .{ .x = right_x + 144.0, .y = ry, .w = right_w - 144.0, .h = 34.0 },
                    app.tokens.ink,
                    .right,
                    .center,
                    true,
                );
                g.drawLine(right_x, ry + 34.0, right_x + right_w, ry + 34.0, app.tokens.rule, 1.0);
                ry += 35.0;
            }
            bottom_y = @max(note_y + 72.0, ry + 36.0);
        },
        .versions => {
            if (game.version_count == 0) {
                g.drawText(
                    if (game.versions_loading) "Đang tải danh sách phiên bản..." else "Chưa có phiên bản phát hành công khai cho tựa game này.",
                    .body_regular,
                    13.5,
                    .{ .x = pad_x, .y = content_y + 8.0, .w = content_w, .h = 36.0 },
                    app.tokens.ink_3,
                    .left,
                    .center,
                    false,
                );
                bottom_y = content_y + 80.0;
            } else {
                var ry = content_y;
                for (0..game.version_count) |vi| {
                    const ver = &game.versions[vi];
                    var vt_buf: [96]u8 = undefined;
                    const vt = std.fmt.bufPrint(&vt_buf, "Phiên bản {s}", .{ver.version.slice()}) catch ver.version.slice();
                    g.drawText(vt, .body_semibold, 14.0, .{ .x = pad_x, .y = ry, .w = 320.0, .h = 22.0 }, app.tokens.ink, .left, .center, true);
                    var date_buf: [64]u8 = undefined;
                    const pub_txt = formatTimestampLocal(ver.published_at.slice(), "Chưa có ngày", &date_buf);
                    g.drawText(pub_txt, .body_medium, 12.0, .{ .x = pad_x + content_w - 220.0, .y = ry, .w = 220.0, .h = 22.0 }, app.tokens.ink_3, .right, .center, true);
                    const clog = if (ver.changelog.len > 0) ver.changelog.slice() else "Cập nhật gói tài nguyên Việt hóa.";
                    g.drawText(clog, .body_regular, 13.0, .{ .x = pad_x, .y = ry + 26.0, .w = content_w, .h = 44.0 }, app.tokens.ink_2, .left, .top, false);
                    g.drawLine(pad_x, ry + 76.0, pad_x + content_w, ry + 76.0, app.tokens.rule, 1.0);
                    ry += 90.0;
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
                    .{ .x = pad_x, .y = content_y + 8.0, .w = content_w, .h = 36.0 },
                    app.tokens.ink_3,
                    .left,
                    .center,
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
                    g.drawText(ht, .body_semibold, 14.0, .{ .x = pad_x, .y = ry, .w = 240.0, .h = 22.0 }, app.tokens.ink, .left, .center, true);

                    const dot_col: u32 = switch (item.status) {
                        .success => app.tokens.status_release,
                        .restored => pal.accent_light,
                        .failed => 0xFFFF857A,
                    };
                    g.fillCircle(pad_x + content_w - 110.0, ry + 11.0, 3.5, dot_col);
                    g.drawText(state.historyStatusLabel(item.status), .body_semibold, 12.0, .{ .x = pad_x + content_w - 102.0, .y = ry, .w = 102.0, .h = 22.0 }, dot_col, .left, .center, true);

                    var hist_date_buf: [64]u8 = undefined;
                    const hist_time_txt = formatTimestampLocal(item.installed_at.slice(), "", &hist_date_buf);
                    g.drawText(hist_time_txt, .body_regular, 12.0, .{ .x = pad_x, .y = ry + 22.0, .w = 280.0, .h = 18.0 }, app.tokens.ink_3, .left, .center, true);
                    g.drawText(item.message.slice(), .body_regular, 13.0, .{ .x = pad_x, .y = ry + 42.0, .w = content_w, .h = 22.0 }, app.tokens.ink_2, .left, .center, true);
                    g.drawText(item.backup_dir.slice(), .mono, 11.0, .{ .x = pad_x, .y = ry + 64.0, .w = content_w, .h = 18.0 }, app.tokens.ink_4, .left, .center, true);
                    g.drawLine(pad_x, ry + 88.0, pad_x + content_w, ry + 88.0, app.tokens.rule, 1.0);
                    ry += 102.0;
                }
                bottom_y = ry + 28.0;
            }
        },
    }

    const total_content_h = bottom_y + scroll_y;
    app.detail_max_scroll = @max(0.0, total_content_h - h + 24.0);
    if (app.detail_max_scroll > 4.0) {
        const track_top: f32 = 48.0;
        const track_h = h - 60.0;
        const thumb_h = @max(36.0, track_h * (h / total_content_h));
        const frac = scroll_y / app.detail_max_scroll;
        const thumb_y = track_top + (track_h - thumb_h) * frac;
        g.fillRoundedRect(.{ .x = w - 8.0, .y = thumb_y, .w = 4.0, .h = thumb_h }, 2.0, 0x48FFFFFF);
    }

    const back_r = d2d.Rect{ .x = pad_x, .y = 54.0, .w = 104.0, .h = 34.0 };
    drawFloatingBackButton(g, app, back_r, app.hover_kind == .detail_back);
    if (can_hit) app.pushHit(.detail_back, 0, back_r, true);

    g.popOpacity();
}

fn drawSettingsView(g: *d2d.Gfx, app: *state.AppState, pal: state.Palette, w: f32, h: f32, settings_t: f32) void {
    const enter_alpha = spring.smoothstep(0.30, 0.94, settings_t);
    if (enter_alpha <= 0.01) return;

    const ease = spring.smoothstep(0.0, 1.0, settings_t);
    const scale = spring.lerp(0.975, 1.0, ease);
    const slide_base = (1.0 - ease) * 26.0;
    const can_hit = app.screen == .settings and settings_t > 0.65;

    g.pushOpacity(enter_alpha);
    if (settings_t < 0.996) {
        const dx = (w * (1.0 - scale)) * 0.5;
        const dy = (h * (1.0 - scale)) * 0.5;
        g.setTransform(scale, 0, 0, scale, dx, dy);
    }

    const inner_w = @min(780.0, w - 80.0);
    const x = (w - inner_w) * 0.5;
    const top_y: f32 = 76.0 + slide_base;

    g.drawText("Cài đặt", .display_bold, 28.0, .{ .x = x, .y = top_y, .w = 240.0, .h = 38.0 }, app.tokens.ink, .left, .center, true);

    const back_r = d2d.Rect{ .x = x + inner_w - 104.0, .y = top_y + 2.0, .w = 104.0, .h = 34.0 };
    drawFloatingBackButton(g, app, back_r, app.hover_kind == .settings_back);
    if (can_hit) app.pushHit(.settings_back, 0, back_r, true);

    var y = top_y + 66.0;
    g.drawText("ỨNG DỤNG", .body_semibold, 11.0, .{ .x = x, .y = y, .w = inner_w, .h = 18.0 }, app.tokens.ink_3, .left, .center, true);
    y += 26.0;

    icons.drawTag(g, x + 16.0, y + 26.0, 17.0, pal.accent_light);
    g.drawText("Phiên bản", .body_semibold, 14.0, .{ .x = x + 42.0, .y = y + 6.0, .w = 340.0, .h = 20.0 }, app.tokens.ink, .left, .center, true);
    const ver_sub = if (app.is_portable)
        "GekkaHima Launcher · Bản Portable"
    else
        "GekkaHima Launcher · Bản Cài đặt";
    g.drawText(ver_sub, .body_regular, 12.0, .{ .x = x + 42.0, .y = y + 28.0, .w = 480.0, .h = 18.0 }, app.tokens.ink_3, .left, .center, true);
    g.drawText("v0.1.6", .mono, 12.5, .{ .x = x + inner_w - 140.0, .y = y, .w = 140.0, .h = 54.0 }, app.tokens.ink_2, .right, .center, true);
    g.drawLine(x, y + 58.0, x + inner_w, y + 58.0, app.tokens.rule, 1.0);
    y += 66.0;

    icons.drawFolderOpen(g, x + 16.0, y + 26.0, 17.0, pal.accent_light);
    g.drawText("Thư mục dữ liệu", .body_semibold, 14.0, .{ .x = x + 42.0, .y = y + 6.0, .w = 340.0, .h = 20.0 }, app.tokens.ink, .left, .center, true);
    g.drawText("Lưu cài đặt, lịch sử cài bản Việt hóa và bản sao lưu game", .body_regular, 12.0, .{ .x = x + 42.0, .y = y + 28.0, .w = 480.0, .h = 18.0 }, app.tokens.ink_3, .left, .center, true);
    const dir_r = d2d.Rect{ .x = x + inner_w - 140.0, .y = y + 10.0, .w = 140.0, .h = 34.0 };
    drawButtonSubtle(g, app, dir_r, "Mở thư mục", app.hover_kind == .settings_open_data_dir);
    if (can_hit) app.pushHit(.settings_open_data_dir, 0, dir_r, true);
    g.drawLine(x, y + 58.0, x + inner_w, y + 58.0, app.tokens.rule, 1.0);
    y += 86.0 + (1.0 - ease) * 10.0;

    g.drawText("CẬP NHẬT", .body_semibold, 11.0, .{ .x = x, .y = y, .w = inner_w, .h = 18.0 }, app.tokens.ink_3, .left, .center, true);
    y += 26.0;

    icons.drawRefresh(g, x + 16.0, y + 26.0, 17.0, pal.accent_light, 0.0);
    g.drawText("Kiểm tra phiên bản mới", .body_semibold, 14.0, .{ .x = x + 42.0, .y = y + 6.0, .w = 340.0, .h = 20.0 }, app.tokens.ink, .left, .center, true);
    const upd_sub = if (app.update_status_msg.len > 0)
        app.update_status_msg.slice()
    else
        "Tự động kiểm tra và tải phiên bản mới nhất của ứng dụng";
    g.drawText(upd_sub, .body_regular, 12.0, .{ .x = x + 42.0, .y = y + 28.0, .w = 460.0, .h = 18.0 }, app.tokens.ink_3, .left, .center, true);

    if (app.update_available) {
        const inst_r = d2d.Rect{ .x = x + inner_w - 172.0, .y = y + 10.0, .w = 172.0, .h = 34.0 };
        if (app.update_installing) {
            drawButtonDisabled(g, app, inst_r, "Đang cập nhật...");
        } else {
            drawButtonAccent(g, app, pal, inst_r, "Cập nhật ngay", false, app.hover_kind == .settings_install_update);
            if (can_hit) app.pushHit(.settings_install_update, 0, inst_r, true);
        }
    } else {
        const upd_r = d2d.Rect{ .x = x + inner_w - 154.0, .y = y + 10.0, .w = 154.0, .h = 34.0 };
        if (app.update_checking) {
            drawButtonDisabled(g, app, upd_r, "Đang kiểm tra...");
        } else {
            drawButtonAccent(g, app, pal, upd_r, "Kiểm tra cập nhật", false, app.hover_kind == .settings_check_update);
            if (can_hit) app.pushHit(.settings_check_update, 0, upd_r, true);
        }
    }
    g.drawLine(x, y + 58.0, x + inner_w, y + 58.0, app.tokens.rule, 1.0);
    y += 66.0;

    icons.drawExternalLink(g, x + 16.0, y + 26.0, 16.0, pal.accent_light);
    g.drawText("Tải thủ công", .body_semibold, 14.0, .{ .x = x + 42.0, .y = y + 6.0, .w = 360.0, .h = 20.0 }, app.tokens.ink, .left, .center, true);
    g.drawText("Mở trang phát hành chính thức trên GitHub Releases", .body_regular, 12.0, .{ .x = x + 42.0, .y = y + 28.0, .w = 460.0, .h = 18.0 }, app.tokens.ink_3, .left, .center, true);
    const rel_r = d2d.Rect{ .x = x + inner_w - 168.0, .y = y + 10.0, .w = 168.0, .h = 34.0 };
    drawButtonSubtle(g, app, rel_r, "Mở GitHub Releases", app.hover_kind == .settings_open_releases);
    if (can_hit) app.pushHit(.settings_open_releases, 0, rel_r, true);
    g.drawLine(x, y + 58.0, x + inner_w, y + 58.0, app.tokens.rule, 1.0);
    y += 86.0 + (1.0 - ease) * 14.0;

    g.drawText("GIAO DIỆN", .body_semibold, 11.0, .{ .x = x, .y = y, .w = inner_w, .h = 18.0 }, app.tokens.ink_3, .left, .center, true);
    y += 26.0;

    icons.drawDesktop(g, x + 16.0, y + 26.0, 17.0, pal.accent_light);
    g.drawText("Hiệu ứng nền trong suốt", .body_semibold, 14.0, .{ .x = x + 42.0, .y = y + 6.0, .w = 340.0, .h = 20.0 }, app.tokens.ink, .left, .center, true);
    g.drawText("Làm mờ nhẹ nền cửa sổ theo giao diện Windows", .body_regular, 12.0, .{ .x = x + 42.0, .y = y + 28.0, .w = 460.0, .h = 18.0 }, app.tokens.ink_3, .left, .center, true);
    const bd_r = d2d.Rect{ .x = x + inner_w - 124.0, .y = y + 10.0, .w = 124.0, .h = 34.0 };
    drawButtonSubtle(g, app, bd_r, if (app.mica_active) "Đang bật" else "Đang tắt", app.hover_kind == .settings_toggle_backdrop);
    if (can_hit) app.pushHit(.settings_toggle_backdrop, 0, bd_r, true);

    if (settings_t < 0.996) {
        g.resetTransform();
    }
    g.popOpacity();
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
) void {
    const bg = if (hovered) pal.accent_hover else pal.accent;
    g.drawSoftShadow(r, 8.0, 10.0, 4.0, if (hovered) 0.45 else 0.30);
    g.fillRoundedRect(r, 8.0, bg);
    if (hovered) {
        const rev = [_]d2d.GradientStop{
            .{ .pos = 0.0, .argb = 0x2EFFFFFF },
            .{ .pos = 1.0, .argb = 0x00FFFFFF },
        };
        g.fillRadialGrad(r, 8.0, app.mouse_x, app.mouse_y, 70.0, 70.0, &rev);
    }
    g.drawSpecularBorder(r, 8.0, 0x55FFFFFF, 0x16000000, 1.0);

    if (with_play_icon) {
        const m = g.measureText(label, .body_semibold, 13.5, r.w, r.h, true);
        const group_w = 18.0 + m.width;
        const gx = r.x + (r.w - group_w) * 0.5;
        icons.drawPlay(g, gx + 6.0, r.y + r.h * 0.5, 13.0, 0xFFFFFFFF);
        g.drawText(label, .body_semibold, 13.5, .{ .x = gx + 18.0, .y = r.y, .w = m.width + 6.0, .h = r.h }, 0xFFFFFFFF, .left, .center, true);
    } else {
        g.drawText(label, .body_semibold, 13.5, r, 0xFFFFFFFF, .center, .center, true);
    }
}

fn drawButtonGlass(g: *d2d.Gfx, app: *const state.AppState, r: d2d.Rect, label: []const u8, hovered: bool) void {
    g.fillRoundedRect(r, 8.0, if (hovered) app.tokens.glass_btn_hover else app.tokens.glass_btn);
    if (hovered) {
        const rev = [_]d2d.GradientStop{
            .{ .pos = 0.0, .argb = 0x22FFFFFF },
            .{ .pos = 1.0, .argb = 0x00FFFFFF },
        };
        g.fillRadialGrad(r, 8.0, app.mouse_x, app.mouse_y, 68.0, 68.0, &rev);
    }
    g.drawSpecularBorder(r, 8.0, if (hovered) 0x48FFFFFF else 0x2CFFFFFF, 0x12FFFFFF, 1.0);
    g.drawText(label, .body_semibold, 13.5, r, 0xF2FFFFFF, .center, .center, true);
}

fn drawButtonGlassWithSteam(g: *d2d.Gfx, app: *const state.AppState, r: d2d.Rect, label: []const u8, hovered: bool) void {
    g.fillRoundedRect(r, 8.0, if (hovered) app.tokens.glass_btn_hover else app.tokens.glass_btn);
    g.drawSpecularBorder(r, 8.0, if (hovered) 0x48FFFFFF else 0x2CFFFFFF, 0x12FFFFFF, 1.0);
    const m = g.measureText(label, .body_semibold, 13.0, r.w, r.h, true);
    const gx = r.x + (r.w - (20.0 + m.width)) * 0.5;
    icons.drawSteam(g, gx + 7.0, r.y + r.h * 0.5, 14.5, 0xF0FFFFFF);
    g.drawText(label, .body_semibold, 13.0, .{ .x = gx + 20.0, .y = r.y, .w = m.width + 6.0, .h = r.h }, 0xF2FFFFFF, .left, .center, true);
}

fn drawButtonSubtle(g: *d2d.Gfx, app: *const state.AppState, r: d2d.Rect, label: []const u8, hovered: bool) void {
    g.fillRoundedRect(r, 8.0, if (hovered) 0x22FFFFFF else 0x12FFFFFF);
    g.drawRoundedRect(r, 8.0, if (hovered) 0x36FFFFFF else 0x1CFFFFFF, 1.0);
    g.drawText(label, .body_medium, 13.0, r, if (hovered) app.tokens.ink else app.tokens.ink_2, .center, .center, true);
}

fn drawButtonDisabled(g: *d2d.Gfx, app: *const state.AppState, r: d2d.Rect, label: []const u8) void {
    g.fillRoundedRect(r, 8.0, app.tokens.disabled_btn);
    g.drawRoundedRect(r, 8.0, app.tokens.disabled_border, 1.0);
    g.drawText(label, .body_semibold, 13.5, r, app.tokens.disabled_text, .center, .center, true);
}

fn drawFloatingBackButton(g: *d2d.Gfx, app: *const state.AppState, r: d2d.Rect, hovered: bool) void {
    g.fillRoundedRect(r, 8.0, if (hovered) app.tokens.glass_btn_hover else app.tokens.glass_btn);
    if (hovered) {
        const rev = [_]d2d.GradientStop{
            .{ .pos = 0.0, .argb = 0x24FFFFFF },
            .{ .pos = 1.0, .argb = 0x00FFFFFF },
        };
        g.fillRadialGrad(r, 8.0, app.mouse_x, app.mouse_y, 58.0, 58.0, &rev);
    }
    g.drawSpecularBorder(r, 8.0, if (hovered) 0x4CFFFFFF else 0x2EFFFFFF, 0x14FFFFFF, 1.0);
    icons.drawArrowLeft(g, r.x + 20.0, r.y + r.h * 0.5, 13.5, 0xF2FFFFFF);
    g.drawText("Quay lại", .body_semibold, 13.0, .{ .x = r.x + 32.0, .y = r.y, .w = r.w - 38.0, .h = r.h }, 0xF5FFFFFF, .left, .center, true);
}

fn drawToast(g: *d2d.Gfx, app: *const state.AppState, pal: state.Palette, w: f32, h: f32) void {
    const txt = app.toastText();
    if (txt.len == 0) return;
    const fade = spring.clamp01(app.toast_spring.value);
    if (fade <= 0.01) return;
    const m = g.measureText(txt, .body_medium, 13.0, 560.0, 36.0, true);
    const tw = @min(600.0, m.width + 54.0);
    const th: f32 = 38.0;
    const r = d2d.Rect{
        .x = (w - tw) * 0.5,
        .y = h - 58.0 + (1.0 - fade) * 12.0,
        .w = tw,
        .h = th,
    };

    g.pushOpacity(fade);
    g.drawSoftShadow(r, 10.0, 14.0, 6.0, 0.55);
    g.fillRoundedRect(r, 10.0, 0xE8171A23);
    g.drawSpecularBorder(r, 10.0, 0x3CFFFFFF, 0x18FFFFFF, 1.0);
    icons.drawInfo(g, r.x + 20.0, r.y + th * 0.5, 14.5, pal.accent_light);
    g.drawText(txt, .body_medium, 13.0, .{ .x = r.x + 34.0, .y = r.y, .w = tw - 48.0, .h = th }, 0xF8FFFFFF, .left, .center, true);
    g.popOpacity();
}
