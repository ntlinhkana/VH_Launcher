const std = @import("std");

pub const GhGfx = opaque {};
pub const GhBitmap = opaque {};

pub const FontKind = enum(c_int) {
    display_bold = 0,
    display_semibold = 1,
    body_regular = 2,
    body_medium = 3,
    body_semibold = 4,
    mono = 5,
};

pub const TextAlign = enum(c_int) {
    left = 0,
    center = 1,
    right = 2,
};

pub const VertAlign = enum(c_int) {
    top = 0,
    center = 1,
    bottom = 2,
};

pub const GradientStop = extern struct {
    pos: f32,
    argb: u32,
};

pub const TextMetrics = extern struct {
    width: f32,
    height: f32,
};

pub const Rect = struct {
    x: f32 = 0,
    y: f32 = 0,
    w: f32 = 0,
    h: f32 = 0,

    pub fn contains(self: Rect, px: f32, py: f32) bool {
        return px >= self.x and px <= self.x + self.w and py >= self.y and py <= self.y + self.h;
    }

    pub fn inset(self: Rect, d: f32) Rect {
        return .{
            .x = self.x + d,
            .y = self.y + d,
            .w = @max(0.0, self.w - d * 2.0),
            .h = @max(0.0, self.h - d * 2.0),
        };
    }
};

// Externs from d2d_backend.cpp
extern "c" fn gh_win_build_number() u32;
extern "c" fn gh_win_transparency_enabled() i32;
extern "c" fn gh_win_apply_backdrop(hwnd: ?*anyopaque, enable_mica_alt: i32) i32;
extern "c" fn gh_win_enable_dpi_awareness() void;
extern "c" fn gh_win_get_dpi_scale(hwnd: ?*anyopaque) f32;
extern "c" fn gh_win_pick_exe_dialog(owner_hwnd: ?*anyopaque, out_utf8: [*]u8, out_cap: usize) i32;
extern "c" fn gh_win_open_url_utf8(url_utf8: [*:0]const u8) i32;
extern "c" fn gh_win_open_appdata_dir() i32;
extern "c" fn gh_win_file_mtime_utf8(path_utf8: [*:0]const u8) u64;
extern "c" fn gh_win_read_file_utf8(path_utf8: [*:0]const u8, out_buf: [*]u8, out_cap: usize, out_len: ?*usize) i32;

extern "c" fn gh_gfx_create(hwnd: ?*anyopaque, pixel_w: u32, pixel_h: u32, dpi: f32) ?*GhGfx;
extern "c" fn gh_gfx_destroy(g: *GhGfx) void;
extern "c" fn gh_gfx_resize(g: *GhGfx, pixel_w: u32, pixel_h: u32, dpi: f32) i32;
extern "c" fn gh_gfx_begin_frame(g: *GhGfx, clear_argb: u32) i32;
extern "c" fn gh_gfx_end_frame(g: *GhGfx) i32;

extern "c" fn gh_gfx_set_transform(g: *GhGfx, m11: f32, m12: f32, m21: f32, m22: f32, dx: f32, dy: f32) void;
extern "c" fn gh_gfx_reset_transform(g: *GhGfx) void;
extern "c" fn gh_gfx_push_rect_clip(g: *GhGfx, x: f32, y: f32, w: f32, h: f32) void;
extern "c" fn gh_gfx_pop_rect_clip(g: *GhGfx) void;
extern "c" fn gh_gfx_push_rounded_clip(g: *GhGfx, x: f32, y: f32, w: f32, h: f32, r: f32, opacity: f32) void;
extern "c" fn gh_gfx_pop_rounded_clip(g: *GhGfx) void;
extern "c" fn gh_gfx_push_opacity(g: *GhGfx, opacity: f32) void;
extern "c" fn gh_gfx_pop_opacity(g: *GhGfx) void;
extern "c" fn gh_gfx_push_vertical_fade_mask(g: *GhGfx, x: f32, y: f32, w: f32, h: f32, solid_until_frac: f32, bottom_alpha: f32) void;
extern "c" fn gh_gfx_pop_fade_mask(g: *GhGfx) void;

extern "c" fn gh_gfx_fill_rect(g: *GhGfx, x: f32, y: f32, w: f32, h: f32, argb: u32) void;
extern "c" fn gh_gfx_fill_rounded_rect(g: *GhGfx, x: f32, y: f32, w: f32, h: f32, r: f32, argb: u32) void;
extern "c" fn gh_gfx_draw_rounded_rect(g: *GhGfx, x: f32, y: f32, w: f32, h: f32, r: f32, argb: u32, stroke_w: f32) void;
extern "c" fn gh_gfx_draw_specular_border(g: *GhGfx, x: f32, y: f32, w: f32, h: f32, r: f32, top_argb: u32, bottom_argb: u32, stroke_w: f32) void;
extern "c" fn gh_gfx_fill_circle(g: *GhGfx, cx: f32, cy: f32, r: f32, argb: u32) void;
extern "c" fn gh_gfx_draw_circle(g: *GhGfx, cx: f32, cy: f32, r: f32, argb: u32, stroke_w: f32) void;
extern "c" fn gh_gfx_fill_ellipse(g: *GhGfx, cx: f32, cy: f32, rx: f32, ry: f32, argb: u32) void;
extern "c" fn gh_gfx_draw_ellipse(g: *GhGfx, cx: f32, cy: f32, rx: f32, ry: f32, argb: u32, stroke_w: f32) void;
extern "c" fn gh_gfx_draw_line(g: *GhGfx, x1: f32, y1: f32, x2: f32, y2: f32, argb: u32, stroke_w: f32) void;
extern "c" fn gh_gfx_draw_polyline(g: *GhGfx, pts_xy: [*]const f32, count: u32, argb: u32, stroke_w: f32, closed: i32, filled: i32) void;

extern "c" fn gh_gfx_fill_linear_grad(g: *GhGfx, x: f32, y: f32, w: f32, h: f32, r: f32, x0: f32, y0: f32, x1: f32, y1: f32, stops: [*]const GradientStop, stop_count: u32) void;
extern "c" fn gh_gfx_fill_radial_grad(g: *GhGfx, x: f32, y: f32, w: f32, h: f32, r: f32, cx: f32, cy: f32, rx: f32, ry: f32, stops: [*]const GradientStop, stop_count: u32) void;
extern "c" fn gh_gfx_draw_noise_grain(g: *GhGfx, x: f32, y: f32, w: f32, h: f32, opacity: f32) void;
extern "c" fn gh_gfx_draw_soft_shadow(g: *GhGfx, x: f32, y: f32, w: f32, h: f32, r: f32, spread: f32, offset_y: f32, opacity: f32) void;

extern "c" fn gh_gfx_draw_text(g: *GhGfx, utf8: [*]const u8, len: usize, font_kind: FontKind, font_size: f32, x: f32, y: f32, w: f32, h: f32, argb: u32, align_: TextAlign, valign: VertAlign, single_line_ellipsis: i32) void;
extern "c" fn gh_gfx_measure_text(g: *GhGfx, utf8: [*]const u8, len: usize, font_kind: FontKind, font_size: f32, max_w: f32, max_h: f32, single_line: i32) TextMetrics;

extern "c" fn gh_gfx_decode_bitmap(g: *GhGfx, bytes: [*]const u8, len: usize) ?*GhBitmap;
extern "c" fn gh_gfx_decode_bitmap_file_with_palette(g: *GhGfx, path_utf8: [*:0]const u8, out_palette_6: *[6]u32) ?*GhBitmap;
extern "c" fn gh_gfx_begin_offscreen(g: *GhGfx, width: u32, height: u32) ?*GhBitmap;
extern "c" fn gh_gfx_end_offscreen(g: *GhGfx) i32;
extern "c" fn gh_gfx_destroy_bitmap(bmp: *GhBitmap) void;
extern "c" fn gh_gfx_draw_bitmap_cover(g: *GhGfx, bmp: *GhBitmap, x: f32, y: f32, w: f32, h: f32, opacity: f32) void;
extern "c" fn gh_gfx_draw_bitmap_stretch(g: *GhGfx, bmp: *GhBitmap, x: f32, y: f32, w: f32, h: f32, opacity: f32) void;
extern "c" fn gh_gfx_fill_rounded_bitmap_cover(g: *GhGfx, bmp: *GhBitmap, x: f32, y: f32, w: f32, h: f32, r: f32, zoom: f32, offset_x: f32, offset_y: f32, opacity: f32) void;

// OS utility wrappers
pub fn winBuildNumber() u32 {
    return gh_win_build_number();
}

pub fn winTransparencyEnabled() bool {
    return gh_win_transparency_enabled() != 0;
}

pub fn winApplyBackdrop(hwnd: ?*anyopaque, enable_mica_alt: bool) bool {
    return gh_win_apply_backdrop(hwnd, if (enable_mica_alt) 1 else 0) != 0;
}

pub fn winEnableDpiAwareness() void {
    gh_win_enable_dpi_awareness();
}

pub fn winGetDpiScale(hwnd: ?*anyopaque) f32 {
    return gh_win_get_dpi_scale(hwnd);
}

pub fn winPickExeDialog(owner_hwnd: ?*anyopaque, out_buf: []u8) ?[]const u8 {
    if (gh_win_pick_exe_dialog(owner_hwnd, out_buf.ptr, out_buf.len) == 0) return null;
    const len = std.mem.indexOfScalar(u8, out_buf, 0) orelse out_buf.len;
    return out_buf[0..len];
}

pub fn winOpenUrl(url: [*:0]const u8) bool {
    return gh_win_open_url_utf8(url) != 0;
}

pub fn winOpenAppDataDir() bool {
    return gh_win_open_appdata_dir() != 0;
}

pub fn winFileMtime(path: [*:0]const u8) u64 {
    return gh_win_file_mtime_utf8(path);
}

pub fn winReadFile(path: [*:0]const u8, buf: []u8) ?[]const u8 {
    var len: usize = 0;
    if (gh_win_read_file_utf8(path, buf.ptr, buf.len, &len) == 0) return null;
    return buf[0..len];
}

// High-level Direct2D / DirectWrite / WIC wrapper
pub const Gfx = struct {
    handle: *GhGfx,

    pub fn create(hwnd: ?*anyopaque, pixel_w: u32, pixel_h: u32, dpi: f32) !Gfx {
        const h = gh_gfx_create(hwnd, pixel_w, pixel_h, dpi) orelse return error.GfxCreateFailed;
        return .{ .handle = h };
    }

    pub fn destroy(self: *Gfx) void {
        gh_gfx_destroy(self.handle);
    }

    pub fn resize(self: *Gfx, pixel_w: u32, pixel_h: u32, dpi: f32) bool {
        return gh_gfx_resize(self.handle, pixel_w, pixel_h, dpi) != 0;
    }

    pub fn beginFrame(self: *Gfx, clear_argb: u32) bool {
        return gh_gfx_begin_frame(self.handle, clear_argb) != 0;
    }

    pub fn endFrame(self: *Gfx) bool {
        return gh_gfx_end_frame(self.handle) != 0;
    }

    pub fn setTransform(self: *Gfx, m11: f32, m12: f32, m21: f32, m22: f32, dx: f32, dy: f32) void {
        gh_gfx_set_transform(self.handle, m11, m12, m21, m22, dx, dy);
    }

    pub fn resetTransform(self: *Gfx) void {
        gh_gfx_reset_transform(self.handle);
    }

    pub fn pushRectClip(self: *Gfx, r: Rect) void {
        gh_gfx_push_rect_clip(self.handle, r.x, r.y, r.w, r.h);
    }

    pub fn popRectClip(self: *Gfx) void {
        gh_gfx_pop_rect_clip(self.handle);
    }

    pub fn pushRoundedClip(self: *Gfx, r: Rect, radius: f32, opacity: f32) void {
        gh_gfx_push_rounded_clip(self.handle, r.x, r.y, r.w, r.h, radius, opacity);
    }

    pub fn popRoundedClip(self: *Gfx) void {
        gh_gfx_pop_rounded_clip(self.handle);
    }

    pub fn pushOpacity(self: *Gfx, opacity: f32) void {
        gh_gfx_push_opacity(self.handle, opacity);
    }

    pub fn popOpacity(self: *Gfx) void {
        gh_gfx_pop_opacity(self.handle);
    }

    pub fn pushVerticalFadeMask(self: *Gfx, r: Rect, solid_until_frac: f32, bottom_alpha: f32) void {
        gh_gfx_push_vertical_fade_mask(self.handle, r.x, r.y, r.w, r.h, solid_until_frac, bottom_alpha);
    }

    pub fn popFadeMask(self: *Gfx) void {
        gh_gfx_pop_fade_mask(self.handle);
    }

    pub fn fillRect(self: *Gfx, r: Rect, argb: u32) void {
        gh_gfx_fill_rect(self.handle, r.x, r.y, r.w, r.h, argb);
    }

    pub fn fillRoundedRect(self: *Gfx, r: Rect, radius: f32, argb: u32) void {
        gh_gfx_fill_rounded_rect(self.handle, r.x, r.y, r.w, r.h, radius, argb);
    }

    pub fn drawRoundedRect(self: *Gfx, r: Rect, radius: f32, argb: u32, stroke_w: f32) void {
        gh_gfx_draw_rounded_rect(self.handle, r.x, r.y, r.w, r.h, radius, argb, stroke_w);
    }

    pub fn drawSpecularBorder(self: *Gfx, r: Rect, radius: f32, top_argb: u32, bottom_argb: u32, stroke_w: f32) void {
        gh_gfx_draw_specular_border(self.handle, r.x, r.y, r.w, r.h, radius, top_argb, bottom_argb, stroke_w);
    }

    pub fn fillCircle(self: *Gfx, cx: f32, cy: f32, radius: f32, argb: u32) void {
        gh_gfx_fill_circle(self.handle, cx, cy, radius, argb);
    }

    pub fn drawCircle(self: *Gfx, cx: f32, cy: f32, radius: f32, argb: u32, stroke_w: f32) void {
        gh_gfx_draw_circle(self.handle, cx, cy, radius, argb, stroke_w);
    }

    pub fn fillEllipse(self: *Gfx, cx: f32, cy: f32, rx: f32, ry: f32, argb: u32) void {
        gh_gfx_fill_ellipse(self.handle, cx, cy, rx, ry, argb);
    }

    pub fn drawEllipse(self: *Gfx, cx: f32, cy: f32, rx: f32, ry: f32, argb: u32, stroke_w: f32) void {
        gh_gfx_draw_ellipse(self.handle, cx, cy, rx, ry, argb, stroke_w);
    }

    pub fn drawLine(self: *Gfx, x1: f32, y1: f32, x2: f32, y2: f32, argb: u32, stroke_w: f32) void {
        gh_gfx_draw_line(self.handle, x1, y1, x2, y2, argb, stroke_w);
    }

    pub fn drawPolyline(self: *Gfx, pts_xy: []const f32, argb: u32, stroke_w: f32, closed: bool, filled: bool) void {
        if (pts_xy.len < 4) return;
        gh_gfx_draw_polyline(
            self.handle,
            pts_xy.ptr,
            @intCast(pts_xy.len / 2),
            argb,
            stroke_w,
            if (closed) 1 else 0,
            if (filled) 1 else 0,
        );
    }

    pub fn fillLinearGrad(
        self: *Gfx,
        r: Rect,
        radius: f32,
        x0: f32,
        y0: f32,
        x1: f32,
        y1: f32,
        stops: []const GradientStop,
    ) void {
        gh_gfx_fill_linear_grad(self.handle, r.x, r.y, r.w, r.h, radius, x0, y0, x1, y1, stops.ptr, @intCast(stops.len));
    }

    pub fn fillRadialGrad(
        self: *Gfx,
        r: Rect,
        radius: f32,
        cx: f32,
        cy: f32,
        rx: f32,
        ry: f32,
        stops: []const GradientStop,
    ) void {
        gh_gfx_fill_radial_grad(self.handle, r.x, r.y, r.w, r.h, radius, cx, cy, rx, ry, stops.ptr, @intCast(stops.len));
    }

    pub fn drawNoiseGrain(self: *Gfx, r: Rect, opacity: f32) void {
        gh_gfx_draw_noise_grain(self.handle, r.x, r.y, r.w, r.h, opacity);
    }

    pub fn drawSoftShadow(self: *Gfx, r: Rect, radius: f32, spread: f32, offset_y: f32, opacity: f32) void {
        gh_gfx_draw_soft_shadow(self.handle, r.x, r.y, r.w, r.h, radius, spread, offset_y, opacity);
    }

    pub fn drawText(
        self: *Gfx,
        text: []const u8,
        font: FontKind,
        size: f32,
        r: Rect,
        argb: u32,
        align_: TextAlign,
        valign: VertAlign,
        single_line_ellipsis: bool,
    ) void {
        if (text.len == 0) return;
        gh_gfx_draw_text(
            self.handle,
            text.ptr,
            text.len,
            font,
            size,
            r.x,
            r.y,
            r.w,
            r.h,
            argb,
            align_,
            valign,
            if (single_line_ellipsis) 1 else 0,
        );
    }

    pub fn measureText(
        self: *Gfx,
        text: []const u8,
        font: FontKind,
        size: f32,
        max_w: f32,
        max_h: f32,
        single_line: bool,
    ) TextMetrics {
        if (text.len == 0) return .{ .width = 0, .height = 0 };
        return gh_gfx_measure_text(self.handle, text.ptr, text.len, font, size, max_w, max_h, if (single_line) 1 else 0);
    }

    pub fn decodeBitmap(self: *Gfx, bytes: []const u8) ?*GhBitmap {
        if (bytes.len == 0) return null;
        return gh_gfx_decode_bitmap(self.handle, bytes.ptr, bytes.len);
    }

    pub fn decodeBitmapFileWithPalette(self: *Gfx, path_utf8: [*:0]const u8, out_palette: *[6]u32) ?*GhBitmap {
        return gh_gfx_decode_bitmap_file_with_palette(self.handle, path_utf8, out_palette);
    }

    pub fn beginOffscreen(self: *Gfx, width: u32, height: u32) ?*GhBitmap {
        return gh_gfx_begin_offscreen(self.handle, width, height);
    }

    pub fn endOffscreen(self: *Gfx) bool {
        return gh_gfx_end_offscreen(self.handle) != 0;
    }

    pub fn destroyBitmap(bmp: *GhBitmap) void {
        gh_gfx_destroy_bitmap(bmp);
    }

    pub fn drawBitmapCover(self: *Gfx, bmp: *GhBitmap, r: Rect, opacity: f32) void {
        gh_gfx_draw_bitmap_cover(self.handle, bmp, r.x, r.y, r.w, r.h, opacity);
    }

    pub fn drawBitmapStretch(self: *Gfx, bmp: *GhBitmap, r: Rect, opacity: f32) void {
        gh_gfx_draw_bitmap_stretch(self.handle, bmp, r.x, r.y, r.w, r.h, opacity);
    }

    pub fn fillRoundedBitmapCover(
        self: *Gfx,
        bmp: *GhBitmap,
        r: Rect,
        radius: f32,
        zoom: f32,
        offset_x: f32,
        offset_y: f32,
        opacity: f32,
    ) void {
        gh_gfx_fill_rounded_bitmap_cover(self.handle, bmp, r.x, r.y, r.w, r.h, radius, zoom, offset_x, offset_y, opacity);
    }
};
