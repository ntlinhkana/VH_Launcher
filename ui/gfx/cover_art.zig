const std = @import("std");
const d2d = @import("d2d.zig");

pub const CoverMotif = enum {
    dreaminher,
    cyanotype,
    katanegai,
    holyundead,
};

/// Computes an aspect-preserving 16:9 "object-fit: cover" rectangle that completely
/// covers `target` without any horizontal/vertical stretching during card-to-hero zoom.
fn coverRect16x9(target: d2d.Rect) d2d.Rect {
    if (target.w <= 0.1 or target.h <= 0.1) return target;
    const src_aspect: f32 = 16.0 / 9.0;
    const dst_aspect: f32 = target.w / target.h;
    if (dst_aspect > src_aspect) {
        const cw = target.w;
        const ch = cw / src_aspect;
        // Anchor slightly toward upper third so moons, suns & rose windows stay framed in wide banners
        const oy = (target.h - ch) * 0.42;
        return .{ .x = target.x, .y = target.y + oy, .w = cw, .h = ch };
    } else {
        const ch = target.h;
        const cw = ch * src_aspect;
        const ox = (target.w - cw) * 0.5;
        return .{ .x = target.x + ox, .y = target.y, .w = cw, .h = ch };
    }
}

/// Renders either a decoded WIC bitmap cover (aspect-preserving cover crop)
/// or rich procedural painterly key visuals directly in Direct2D 1.1 with
/// strict 16:9 cover-crop framing (zero stretch or jump during Home <-> Detail zoom).
pub fn drawCoverArt(
    g: *d2d.Gfx,
    motif: CoverMotif,
    bitmap: ?*d2d.GhBitmap,
    rect: d2d.Rect,
    opacity: f32,
) void {
    if (opacity <= 0.005) return;
    if (bitmap) |bmp| {
        g.drawBitmapCover(bmp, rect, opacity);
        return;
    }

    const r = coverRect16x9(rect);
    switch (motif) {
        .dreaminher => drawDreaminHer(g, r),
        .cyanotype => drawCyanotype(g, r),
        .katanegai => drawKatanegai(g, r),
        .holyundead => drawHolyUndead(g, r),
    }
}

fn drawDreaminHer(g: *d2d.Gfx, r: d2d.Rect) void {
    // Deep cobalt-to-violet nocturnal sky
    const sky = [_]d2d.GradientStop{
        .{ .pos = 0.0, .argb = 0xFF0A142F },
        .{ .pos = 0.48, .argb = 0xFF192B63 },
        .{ .pos = 0.78, .argb = 0xFF3E265B },
        .{ .pos = 1.0, .argb = 0xFF0E1325 },
    };
    g.fillLinearGrad(r, 0, r.x, r.y, r.x + r.w * 0.25, r.y + r.h, &sky);

    // Dreamy magenta nebula glow left-bottom
    const neb = [_]d2d.GradientStop{
        .{ .pos = 0.0, .argb = 0x88B84492 },
        .{ .pos = 0.55, .argb = 0x33763278 },
        .{ .pos = 1.0, .argb = 0x00000000 },
    };
    g.fillRadialGrad(r, 0, r.x + r.w * 0.24, r.y + r.h * 0.74, r.w * 0.45, r.h * 0.52, &neb);

    // Ethereal azure moonlight aura
    const moon_cx = r.x + r.w * 0.68;
    const moon_cy = r.y + r.h * 0.34;
    const halo = [_]d2d.GradientStop{
        .{ .pos = 0.0, .argb = 0xDD96E4FF },
        .{ .pos = 0.28, .argb = 0x773698F5 },
        .{ .pos = 0.65, .argb = 0x221F64D4 },
        .{ .pos = 1.0, .argb = 0x00000000 },
    };
    g.fillRadialGrad(r, 0, moon_cx, moon_cy, r.w * 0.34, r.h * 0.52, &halo);

    // Luminous full/crescent dream moon
    const mr = @min(r.w, r.h) * 0.165;
    g.fillCircle(moon_cx, moon_cy, mr, 0xFFF2FAFF);
    g.fillCircle(moon_cx + mr * 0.26, moon_cy - mr * 0.14, mr * 0.82, 0x381D3A7A);

    // Distant silhouette mountains & dream lake
    const lake_y = r.y + r.h * 0.72;
    const mtn1 = [_]f32{
        r.x,               lake_y,
        r.x + r.w * 0.18,  r.y + r.h * 0.56,
        r.x + r.w * 0.36,  r.y + r.h * 0.64,
        r.x + r.w * 0.54,  r.y + r.h * 0.52,
        r.x + r.w * 0.76,  r.y + r.h * 0.61,
        r.x + r.w,         r.y + r.h * 0.55,
        r.x + r.w,         r.y + r.h,
        r.x,               r.y + r.h,
    };
    g.drawPolyline(&mtn1, 0xCC111936, 0, true, true);

    // Moonlit lake surface + shimmer reflection
    const water = [_]d2d.GradientStop{
        .{ .pos = 0.0, .argb = 0xDD17244A },
        .{ .pos = 1.0, .argb = 0xFF0A0F22 },
    };
    g.fillLinearGrad(.{ .x = r.x, .y = lake_y, .w = r.w, .h = r.h * 0.28 }, 0, r.x, lake_y, r.x, r.y + r.h, &water);
    for (0..7) |i| {
        const fi: f32 = @floatFromInt(i);
        const ry = lake_y + 8.0 + fi * (r.h * 0.032);
        const rw = mr * (1.5 - fi * 0.15);
        g.fillEllipse(moon_cx, ry, rw, 2.2, 0x558EDBFF);
    }

    // Crisp floating starlight motes
    const stars = [_][3]f32{
        .{ 0.14, 0.22, 2.2 }, .{ 0.26, 0.16, 1.5 }, .{ 0.38, 0.28, 2.6 },
        .{ 0.48, 0.18, 1.8 }, .{ 0.56, 0.36, 1.4 }, .{ 0.84, 0.20, 2.4 },
        .{ 0.90, 0.42, 1.8 }, .{ 0.22, 0.46, 1.6 }, .{ 0.78, 0.50, 2.0 },
    };
    for (stars) |st| {
        const sx = r.x + r.w * st[0];
        const sy = r.y + r.h * st[1];
        g.fillCircle(sx, sy, st[2] * 2.2, 0x337CE0FF);
        g.fillCircle(sx, sy, st[2], 0xEEFFFFFF);
    }

    // Atmospheric moonlit mist bands & luminous drifting bokeh motes
    const mist = [_]d2d.GradientStop{
        .{ .pos = 0.0, .argb = 0x557AA8FF },
        .{ .pos = 0.6, .argb = 0x226840A6 },
        .{ .pos = 1.0, .argb = 0x00000000 },
    };
    g.fillRadialGrad(r, 0, r.x + r.w * 0.42, lake_y, r.w * 0.48, r.h * 0.18, &mist);

    // Delicate luminous dream-ribbon arcs drifting across night sky
    g.drawEllipse(r.x + r.w * 0.56, r.y + r.h * 0.42, r.w * 0.42, r.h * 0.24, 0x289AD8FF, 1.3);
    g.drawEllipse(r.x + r.w * 0.52, r.y + r.h * 0.46, r.w * 0.34, r.h * 0.16, 0x20E088CC, 1.1);

    // Glowing firefly bokeh orbs over the lake
    const bokeh = [_][3]f32{
        .{ 0.26, 0.72, 7.0 }, .{ 0.35, 0.66, 4.5 }, .{ 0.44, 0.78, 6.0 },
        .{ 0.20, 0.62, 3.8 }, .{ 0.52, 0.70, 5.2 }, .{ 0.76, 0.68, 4.4 },
    };
    for (bokeh) |bk| {
        const bx = r.x + r.w * bk[0];
        const by = r.y + r.h * bk[1];
        g.fillCircle(bx, by, bk[2] * 2.0, 0x2270CCFF);
        g.fillCircle(bx, by, bk[2], 0x44BCEBFF);
    }
}

fn drawCyanotype(g: *d2d.Gfx, r: d2d.Rect) void {
    // Sunlit teal-cyan Prussian blue & warm gold studio wash
    const bg = [_]d2d.GradientStop{
        .{ .pos = 0.0, .argb = 0xFF093448 },
        .{ .pos = 0.45, .argb = 0xFF0E687B },
        .{ .pos = 0.80, .argb = 0xFF288B8F },
        .{ .pos = 1.0, .argb = 0xFF0B2531 },
    };
    g.fillLinearGrad(r, 0, r.x, r.y, r.x + r.w, r.y + r.h, &bg);

    // Golden summer sunlight burst from upper-left
    const sun_cx = r.x + r.w * 0.30;
    const sun_cy = r.y + r.h * 0.28;
    const sun = [_]d2d.GradientStop{
        .{ .pos = 0.0, .argb = 0xEEFFEAB0 },
        .{ .pos = 0.26, .argb = 0x88F0B954 },
        .{ .pos = 0.62, .argb = 0x2648D5C6 },
        .{ .pos = 1.0, .argb = 0x00000000 },
    };
    g.fillRadialGrad(r, 0, sun_cx, sun_cy, r.w * 0.46, r.h * 0.64, &sun);

    // Delicate architectural blueprint grid / optical rings
    g.drawCircle(sun_cx, sun_cy, @min(r.w, r.h) * 0.28, 0x33D6FFF9, 1.1);
    g.drawCircle(sun_cx, sun_cy, @min(r.w, r.h) * 0.46, 0x22A8F4EE, 1.0);
    g.drawCircle(r.x + r.w * 0.72, r.y + r.h * 0.56, @min(r.w, r.h) * 0.34, 0x285EEAD4, 1.1);

    // Diagonal sunbeams / camera glass refractions
    const beam1 = [_]f32{
        r.x + r.w * 0.14, r.y,
        r.x + r.w * 0.38, r.y,
        r.x + r.w * 0.74, r.y + r.h,
        r.x + r.w * 0.46, r.y + r.h,
    };
    g.drawPolyline(&beam1, 0x1AFFF5D6, 0, true, true);

    // Soft layered summer clouds on right horizon
    g.fillEllipse(r.x + r.w * 0.68, r.y + r.h * 0.66, r.w * 0.26, r.h * 0.14, 0x38D6FFF9);
    g.fillEllipse(r.x + r.w * 0.80, r.y + r.h * 0.60, r.w * 0.20, r.h * 0.13, 0x44F4FFFE);
    g.fillEllipse(r.x + r.w * 0.54, r.y + r.h * 0.72, r.w * 0.22, r.h * 0.11, 0x2CA3F0E6);

    // Floating cyanotype paper frames / floating motes
    g.drawRoundedRect(.{ .x = r.x + r.w * 0.62, .y = r.y + r.h * 0.20, .w = r.w * 0.22, .h = r.h * 0.30 }, 4, 0x44E6FFF9, 1.2);
    g.fillRoundedRect(.{ .x = r.x + r.w * 0.635, .y = r.y + r.h * 0.22, .w = r.w * 0.19, .h = r.h * 0.22 }, 2, 0x305EEAD4);

    // Horizon ocean sweep
    const sea = [_]d2d.GradientStop{
        .{ .pos = 0.0, .argb = 0xAA0C4B5A },
        .{ .pos = 1.0, .argb = 0xEE061C26 },
    };
    g.fillLinearGrad(.{ .x = r.x, .y = r.y + r.h * 0.75, .w = r.w, .h = r.h * 0.25 }, 0, r.x, r.y + r.h * 0.75, r.x, r.y + r.h, &sea);
}

fn drawKatanegai(g: *d2d.Gfx, r: d2d.Rect) void {
    // Crimson-amber autumn twilight sky
    const sky = [_]d2d.GradientStop{
        .{ .pos = 0.0, .argb = 0xFF230E24 },
        .{ .pos = 0.42, .argb = 0xFF7B1E43 },
        .{ .pos = 0.76, .argb = 0xFFCC5539 },
        .{ .pos = 1.0, .argb = 0xFF280D1B },
    };
    g.fillLinearGrad(r, 0, r.x, r.y, r.x, r.y + r.h, &sky);

    // Giant low twilight sun
    const sun_cx = r.x + r.w * 0.56;
    const sun_cy = r.y + r.h * 0.52;
    const glow = [_]d2d.GradientStop{
        .{ .pos = 0.0, .argb = 0xEEFFD39E },
        .{ .pos = 0.32, .argb = 0x99F2644B },
        .{ .pos = 0.72, .argb = 0x26C42558 },
        .{ .pos = 1.0, .argb = 0x00000000 },
    };
    g.fillRadialGrad(r, 0, sun_cx, sun_cy, r.w * 0.42, r.h * 0.58, &glow);
    g.fillCircle(sun_cx, sun_cy, @min(r.w, r.h) * 0.19, 0xFFFFDFB2);

    // Distant hillside silhouette
    const hill = [_]f32{
        r.x,              r.y + r.h * 0.68,
        r.x + r.w * 0.30, r.y + r.h * 0.60,
        r.x + r.w * 0.65, r.y + r.h * 0.69,
        r.x + r.w,        r.y + r.h * 0.56,
        r.x + r.w,        r.y + r.h,
        r.x,              r.y + r.h,
    };
    g.drawPolyline(&hill, 0xEE1B0914, 0, true, true);

    // Iconic Japanese Torii shrine gate silhouette
    const tx = r.x + r.w * 0.66;
    const ty = r.y + r.h * 0.34;
    const tw = r.w * 0.24;
    const th = r.h * 0.52;
    const torii_col: u32 = 0xF21A0812;
    // Top kasagi beam
    g.fillRoundedRect(.{ .x = tx - tw * 0.58, .y = ty, .w = tw * 1.16, .h = th * 0.075 }, 3, torii_col);
    // Secondary nuki beam
    g.fillRect(.{ .x = tx - tw * 0.46, .y = ty + th * 0.16, .w = tw * 0.92, .h = th * 0.055 }, torii_col);
    // Twin pillars
    g.fillRect(.{ .x = tx - tw * 0.34, .y = ty + th * 0.06, .w = tw * 0.085, .h = th * 0.94 }, torii_col);
    g.fillRect(.{ .x = tx + tw * 0.255, .y = ty + th * 0.06, .w = tw * 0.085, .h = th * 0.94 }, torii_col);
    // Center tablet
    g.fillRect(.{ .x = tx - tw * 0.045, .y = ty + th * 0.06, .w = tw * 0.09, .h = th * 0.14 }, torii_col);

    // Drifting camellia / sakura twilight petals
    const petals = [_][3]f32{
        .{ 0.16, 0.30, 5.5 }, .{ 0.24, 0.48, 4.2 }, .{ 0.33, 0.26, 6.0 },
        .{ 0.42, 0.62, 4.5 }, .{ 0.51, 0.34, 5.0 }, .{ 0.80, 0.25, 4.8 },
        .{ 0.88, 0.46, 5.4 }, .{ 0.28, 0.72, 3.8 }, .{ 0.46, 0.20, 3.5 },
    };
    for (petals) |p| {
        g.fillEllipse(r.x + r.w * p[0], r.y + r.h * p[1], p[2], p[2] * 0.58, 0xCCFFA8C4);
    }
}

fn drawHolyUndead(g: *d2d.Gfx, r: d2d.Rect) void {
    // Cathedral obsidian-gold & spectral emerald atmosphere
    const bg = [_]d2d.GradientStop{
        .{ .pos = 0.0, .argb = 0xFF19130A },
        .{ .pos = 0.50, .argb = 0xFF3A2910 },
        .{ .pos = 0.82, .argb = 0xFF163732 },
        .{ .pos = 1.0, .argb = 0xFF0E1311 },
    };
    g.fillLinearGrad(r, 0, r.x, r.y, r.x + r.w * 0.3, r.y + r.h, &bg);

    // Radiant holy amber halo
    const cx = r.x + r.w * 0.50;
    const cy = r.y + r.h * 0.42;
    const halo = [_]d2d.GradientStop{
        .{ .pos = 0.0, .argb = 0xEEFFF1B8 },
        .{ .pos = 0.28, .argb = 0x99E5A530 },
        .{ .pos = 0.65, .argb = 0x26288E72 },
        .{ .pos = 1.0, .argb = 0x00000000 },
    };
    g.fillRadialGrad(r, 0, cx, cy, r.w * 0.42, r.h * 0.62, &halo);

    // Gothic stained-glass rose window geometry
    const rr = @min(r.w, r.h) * 0.34;
    g.drawCircle(cx, cy, rr, 0x88FFE08A, 2.2);
    g.drawCircle(cx, cy, rr * 0.72, 0x66F5C451, 1.5);
    g.drawCircle(cx, cy, rr * 0.30, 0xAAFFF4C2, 1.6);

    for (0..12) |i| {
        const a = @as(f32, @floatFromInt(i)) * (std.math.pi / 6.0);
        g.drawLine(
            cx + @cos(a) * rr * 0.30,
            cy + @sin(a) * rr * 0.30,
            cx + @cos(a) * rr,
            cy + @sin(a) * rr,
            0x55F7CC62,
            1.2,
        );
    }

    // Spectral emerald mist rising from cathedral floor
    const mist = [_]d2d.GradientStop{
        .{ .pos = 0.0, .argb = 0x6636B892 },
        .{ .pos = 1.0, .argb = 0x00000000 },
    };
    g.fillRadialGrad(r, 0, r.x + r.w * 0.25, r.y + r.h * 0.88, r.w * 0.38, r.h * 0.34, &mist);
    g.fillRadialGrad(r, 0, r.x + r.w * 0.78, r.y + r.h * 0.85, r.w * 0.36, r.h * 0.34, &mist);

    // Cathedral colonnade silhouettes framing edges
    g.fillRect(.{ .x = r.x + r.w * 0.07, .y = r.y, .w = r.w * 0.055, .h = r.h }, 0xAA100D08);
    g.fillRect(.{ .x = r.x + r.w * 0.875, .y = r.y, .w = r.w * 0.055, .h = r.h }, 0xAA100D08);

    // Floating golden & spectral embers
    const embers = [_][4]f32{
        .{ 0.22, 0.70, 2.5, 1.0 }, .{ 0.31, 0.56, 2.0, 0.0 }, .{ 0.68, 0.62, 2.8, 1.0 },
        .{ 0.76, 0.74, 2.2, 0.0 }, .{ 0.42, 0.25, 2.4, 0.0 }, .{ 0.60, 0.28, 2.1, 0.0 },
    };
    for (embers) |e| {
        const col: u32 = if (e[3] > 0.5) 0xCC5EEAD4 else 0xEEFFE394;
        g.fillCircle(r.x + r.w * e[0], r.y + r.h * e[1], e[2] * 2.4, (0x33 << 24) | (col & 0x00FFFFFF));
        g.fillCircle(r.x + r.w * e[0], r.y + r.h * e[1], e[2], col);
    }
}
