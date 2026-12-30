const std = @import("std");
const d2d = @import("d2d.zig");

/// DPI-independent crisp Direct2D vector icons (zero blurry bitmaps).

pub fn drawBrandCrescent(g: *d2d.Gfx, cx: f32, cy: f32, size: f32, accent_light: u32) void {
    const r = size * 0.44;
    // Outer soft halo
    const glow_stops = [_]d2d.GradientStop{
        .{ .pos = 0.0, .argb = (0x55 << 24) | (accent_light & 0x00FFFFFF) },
        .{ .pos = 1.0, .argb = 0x00000000 },
    };
    g.fillRadialGrad(
        .{ .x = cx - size * 0.7, .y = cy - size * 0.7, .w = size * 1.4, .h = size * 1.4 },
        0,
        cx,
        cy,
        size * 0.65,
        size * 0.65,
        &glow_stops,
    );

    // Crescent polygon built smoothly from outer arc + offset inner arc
    var pts: [48 * 2]f32 = undefined;
    var n: usize = 0;
    const outer_steps: usize = 24;
    const start_a: f32 = -1.15;
    const end_a: f32 = 3.72;
    for (0..outer_steps) |i| {
        const t = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(outer_steps - 1));
        const a = start_a + (end_a - start_a) * t;
        pts[n * 2] = cx + @cos(a) * r;
        pts[n * 2 + 1] = cy + @sin(a) * r;
        n += 1;
    }
    const inner_cx = cx + r * 0.36;
    const inner_cy = cy - r * 0.24;
    const inner_r = r * 0.80;
    const inner_steps: usize = 20;
    for (0..inner_steps) |i| {
        const t = @as(f32, @floatFromInt(inner_steps - 1 - i)) / @as(f32, @floatFromInt(inner_steps - 1));
        const a = -0.78 + (3.20 - (-0.78)) * t;
        pts[n * 2] = inner_cx + @cos(a) * inner_r;
        pts[n * 2 + 1] = inner_cy + @sin(a) * inner_r;
        n += 1;
    }
    g.drawPolyline(pts[0 .. n * 2], 0xFFF2F7FF, 0, true, true);

    // Tiny twin four-point star sparkle near upper-right horn
    const sx = cx + r * 0.56;
    const sy = cy - r * 0.50;
    const sr = size * 0.14;
    const star = [_]f32{
        sx,            sy - sr,
        sx + sr * 0.3, sy - sr * 0.3,
        sx + sr,       sy,
        sx + sr * 0.3, sy + sr * 0.3,
        sx,            sy + sr,
        sx - sr * 0.3, sy + sr * 0.3,
        sx - sr,       sy,
        sx - sr * 0.3, sy - sr * 0.3,
    };
    g.drawPolyline(&star, accent_light, 0, true, true);
}

pub fn drawSettingsGear(g: *d2d.Gfx, cx: f32, cy: f32, size: f32, color: u32, angle_rad: f32) void {
    const r_inner = size * 0.19;
    const r_ring = size * 0.32;
    const r_tooth = size * 0.43;
    const sw = @max(1.2, size * 0.095);

    g.drawCircle(cx, cy, r_inner, color, sw);
    g.drawCircle(cx, cy, r_ring, color, sw);
    for (0..6) |i| {
        const a = angle_rad + @as(f32, @floatFromInt(i)) * (std.math.pi / 3.0);
        const x1 = cx + @cos(a) * (r_ring - 0.3);
        const y1 = cy + @sin(a) * (r_ring - 0.3);
        const x2 = cx + @cos(a) * r_tooth;
        const y2 = cy + @sin(a) * r_tooth;
        g.drawLine(x1, y1, x2, y2, color, sw * 1.15);
    }
}

pub fn drawChevronLeft(g: *d2d.Gfx, cx: f32, cy: f32, size: f32, color: u32) void {
    const dx = size * 0.18;
    const dy = size * 0.34;
    const pts = [_]f32{
        cx + dx, cy - dy,
        cx - dx, cy,
        cx + dx, cy + dy,
    };
    g.drawPolyline(&pts, color, @max(1.5, size * 0.105), false, false);
}

pub fn drawChevronRight(g: *d2d.Gfx, cx: f32, cy: f32, size: f32, color: u32) void {
    const dx = size * 0.18;
    const dy = size * 0.34;
    const pts = [_]f32{
        cx - dx, cy - dy,
        cx + dx, cy,
        cx - dx, cy + dy,
    };
    g.drawPolyline(&pts, color, @max(1.5, size * 0.105), false, false);
}

pub fn drawArrowLeft(g: *d2d.Gfx, cx: f32, cy: f32, size: f32, color: u32) void {
    const sw = @max(1.35, size * 0.105);
    const half = size * 0.36;
    g.drawLine(cx - half + 0.5, cy, cx + half, cy, color, sw);
    const head = [_]f32{
        cx - half * 0.05, cy - half * 0.78,
        cx - half,        cy,
        cx - half * 0.05, cy + half * 0.78,
    };
    g.drawPolyline(&head, color, sw, false, false);
}

pub fn drawPlay(g: *d2d.Gfx, cx: f32, cy: f32, size: f32, color: u32) void {
    const r = size * 0.36;
    const pts = [_]f32{
        cx - r * 0.65, cy - r * 0.92,
        cx + r * 0.95, cy,
        cx - r * 0.65, cy + r * 0.92,
    };
    g.drawPolyline(&pts, color, 0, true, true);
}

pub fn drawFolderOpen(g: *d2d.Gfx, cx: f32, cy: f32, size: f32, color: u32) void {
    const s = size * 0.44;
    const sw = @max(1.25, size * 0.09);
    const pts = [_]f32{
        cx - s,        cy - s * 0.65,
        cx - s * 0.25, cy - s * 0.65,
        cx - s * 0.05, cy - s * 0.35,
        cx + s,        cy - s * 0.35,
        cx + s,        cy + s * 0.72,
        cx - s,        cy + s * 0.72,
    };
    g.drawPolyline(&pts, color, sw, true, false);
}

pub fn drawSteam(g: *d2d.Gfx, cx: f32, cy: f32, size: f32, color: u32) void {
    const r = size * 0.42;
    const sw = @max(1.25, size * 0.09);
    g.drawCircle(cx, cy, r, color, sw);
    g.drawCircle(cx + r * 0.30, cy - r * 0.22, r * 0.26, color, sw);
    g.fillCircle(cx - r * 0.16, cy + r * 0.30, r * 0.18, color);
    g.drawLine(cx - r * 0.92, cy + r * 0.15, cx - r * 0.16, cy + r * 0.30, color, sw * 1.1);
    g.drawLine(cx - r * 0.05, cy + r * 0.18, cx + r * 0.18, cy - r * 0.05, color, sw);
}

pub fn drawTag(g: *d2d.Gfx, cx: f32, cy: f32, size: f32, color: u32) void {
    const s = size * 0.42;
    const sw = @max(1.25, size * 0.088);
    const pts = [_]f32{
        cx - s,        cy - s,
        cx + s * 0.10, cy - s,
        cx + s,        cy - s * 0.05,
        cx + s * 0.05, cy + s,
        cx - s,        cy - s * 0.05,
    };
    g.drawPolyline(&pts, color, sw, true, false);
    g.fillCircle(cx - s * 0.42, cy - s * 0.42, s * 0.16, color);
}

pub fn drawDesktop(g: *d2d.Gfx, cx: f32, cy: f32, size: f32, color: u32) void {
    const s = size * 0.44;
    const sw = @max(1.25, size * 0.088);
    g.drawRoundedRect(.{ .x = cx - s, .y = cy - s * 0.80, .w = s * 2.0, .h = s * 1.32 }, 2.0, color, sw);
    g.drawLine(cx, cy + s * 0.52, cx, cy + s * 0.92, color, sw);
    g.drawLine(cx - s * 0.45, cy + s * 0.92, cx + s * 0.45, cy + s * 0.92, color, sw);
}

pub fn drawRefresh(g: *d2d.Gfx, cx: f32, cy: f32, size: f32, color: u32, angle_rad: f32) void {
    const r = size * 0.36;
    const sw = @max(1.3, size * 0.09);
    const cos_a = @cos(angle_rad);
    const sin_a = @sin(angle_rad);

    var pts: [18 * 2]f32 = undefined;
    for (0..18) |i| {
        const t = @as(f32, @floatFromInt(i)) / 17.0;
        const a = angle_rad - 0.35 + t * 5.05;
        pts[i * 2] = cx + @cos(a) * r;
        pts[i * 2 + 1] = cy + @sin(a) * r;
    }
    g.drawPolyline(&pts, color, sw, false, false);

    // Rotate arrowhead cleanly around (cx, cy) by angle_rad
    const a0: f32 = -0.35;
    const lx0 = @cos(a0) * r;
    const ly0 = @sin(a0) * r;
    const local_arrow = [_][2]f32{
        .{ lx0 - r * 0.45, ly0 - r * 0.08 },
        .{ lx0 + r * 0.08, ly0 + r * 0.14 },
        .{ lx0 + r * 0.06, ly0 - r * 0.46 },
    };
    var arrow: [6]f32 = undefined;
    for (local_arrow, 0..) |p, idx| {
        arrow[idx * 2] = cx + p[0] * cos_a - p[1] * sin_a;
        arrow[idx * 2 + 1] = cy + p[0] * sin_a + p[1] * cos_a;
    }
    g.drawPolyline(&arrow, color, sw, false, false);
}

pub fn drawExternalLink(g: *d2d.Gfx, cx: f32, cy: f32, size: f32, color: u32) void {
    const s = size * 0.38;
    const sw = @max(1.25, size * 0.09);
    const box = [_]f32{
        cx - s * 0.15, cy - s,
        cx - s,        cy - s,
        cx - s,        cy + s,
        cx + s,        cy + s,
        cx + s,        cy + s * 0.15,
    };
    g.drawPolyline(&box, color, sw, false, false);
    g.drawLine(cx - s * 0.10, cy + s * 0.10, cx + s, cy - s, color, sw);
    const head = [_]f32{
        cx + s * 0.30, cy - s,
        cx + s,        cy - s,
        cx + s,        cy - s * 0.30,
    };
    g.drawPolyline(&head, color, sw, false, false);
}

pub fn drawInfo(g: *d2d.Gfx, cx: f32, cy: f32, size: f32, color: u32) void {
    const r = size * 0.42;
    const sw = @max(1.25, size * 0.095);
    g.drawCircle(cx, cy, r, color, sw);
    g.fillCircle(cx, cy - r * 0.38, sw * 0.65, color);
    g.drawLine(cx, cy - r * 0.05, cx, cy + r * 0.48, color, sw);
}

pub fn drawShieldAlert(g: *d2d.Gfx, cx: f32, cy: f32, size: f32, color: u32) void {
    const s = size * 0.44;
    const sw = @max(1.3, size * 0.09);
    const pts = [_]f32{
        cx,          cy - s,
        cx + s * 0.85, cy - s * 0.62,
        cx + s * 0.80, cy + s * 0.15,
        cx,          cy + s,
        cx - s * 0.80, cy + s * 0.15,
        cx - s * 0.85, cy - s * 0.62,
    };
    g.drawPolyline(&pts, color, sw, true, false);
    g.drawLine(cx, cy - s * 0.38, cx, cy + s * 0.14, color, sw);
    g.fillCircle(cx, cy + s * 0.46, sw * 0.62, color);
}

// Pixel-aligned Windows 11 caption glyphs
pub fn drawCaptionMinimize(g: *d2d.Gfx, cx: f32, cy: f32, color: u32) void {
    g.drawLine(cx - 5.0, cy + 0.5, cx + 5.0, cy + 0.5, color, 1.0);
}

pub fn drawCaptionMaximize(g: *d2d.Gfx, cx: f32, cy: f32, color: u32) void {
    g.drawRoundedRect(.{ .x = cx - 4.5, .y = cy - 4.5, .w = 9.0, .h = 9.0 }, 1.2, color, 1.0);
}

pub fn drawCaptionRestore(g: *d2d.Gfx, cx: f32, cy: f32, color: u32) void {
    g.drawRoundedRect(.{ .x = cx - 4.5, .y = cy - 2.5, .w = 7.5, .h = 7.5 }, 1.0, color, 1.0);
    const back = [_]f32{
        cx - 2.5, cy - 2.5,
        cx - 2.5, cy - 4.5,
        cx + 4.5, cy - 4.5,
        cx + 4.5, cy + 2.5,
        cx + 3.0, cy + 2.5,
    };
    g.drawPolyline(&back, color, 1.0, false, false);
}

pub fn drawCaptionClose(g: *d2d.Gfx, cx: f32, cy: f32, color: u32) void {
    g.drawLine(cx - 4.5, cy - 4.5, cx + 4.5, cy + 4.5, color, 1.15);
    g.drawLine(cx + 4.5, cy - 4.5, cx - 4.5, cy + 4.5, color, 1.15);
}
