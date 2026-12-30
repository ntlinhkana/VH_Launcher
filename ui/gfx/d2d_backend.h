#ifndef GH_D2D_BACKEND_H
#define GH_D2D_BACKEND_H

#include <stdint.h>
#include <stddef.h>

#if defined(GH_GFX_BUILD_DLL)
  #define GH_GFX_API __declspec(dllexport)
#elif defined(GH_GFX_USE_DLL)
  #define GH_GFX_API __declspec(dllimport)
#else
  #define GH_GFX_API
#endif

#ifdef __cplusplus
extern "C" {
#endif

typedef struct GhGfx GhGfx;
typedef struct GhBitmap GhBitmap;

typedef enum GhFontKind {
    GH_FONT_DISPLAY_BOLD = 0,
    GH_FONT_DISPLAY_SEMIBOLD = 1,
    GH_FONT_BODY_REGULAR = 2,
    GH_FONT_BODY_MEDIUM = 3,
    GH_FONT_BODY_SEMIBOLD = 4,
    GH_FONT_MONO = 5,
} GhFontKind;

typedef enum GhTextAlign {
    GH_ALIGN_LEFT = 0,
    GH_ALIGN_CENTER = 1,
    GH_ALIGN_RIGHT = 2,
} GhTextAlign;

typedef enum GhVertAlign {
    GH_VALIGN_TOP = 0,
    GH_VALIGN_CENTER = 1,
    GH_VALIGN_BOTTOM = 2,
} GhVertAlign;

typedef struct GhGradientStop {
    float pos;
    uint32_t argb;
} GhGradientStop;

typedef struct GhTextMetrics {
    float width;
    float height;
} GhTextMetrics;

/* OS / DWM / Mica Alt helpers */
GH_GFX_API uint32_t gh_win_build_number(void);
GH_GFX_API int32_t  gh_win_transparency_enabled(void);
GH_GFX_API int32_t  gh_win_apply_backdrop(void *hwnd, int32_t enable_mica_alt);
GH_GFX_API void     gh_win_enable_dpi_awareness(void);
GH_GFX_API float    gh_win_get_dpi_scale(void *hwnd);

/* Native Windows Vista/10/11 IFileOpenDialog (.exe picker, UTF-8 out), URL open & AppData folder open */
GH_GFX_API int32_t  gh_win_pick_exe_dialog(void *owner_hwnd, char *out_utf8, size_t out_cap);
GH_GFX_API int32_t  gh_win_open_url_utf8(const char *url_utf8);
GH_GFX_API int32_t  gh_win_open_appdata_dir(void);

/* Live file hot-reload helper (returns file write time or 0 if missing) */
GH_GFX_API uint64_t gh_win_file_mtime_utf8(const char *path_utf8);
GH_GFX_API int32_t  gh_win_read_file_utf8(const char *path_utf8, uint8_t *out_buf, size_t out_cap, size_t *out_len);

/* D3D11 + DXGI SwapChainForComposition + DirectComposition + Direct2D 1.1 + DirectWrite + WIC */
GH_GFX_API GhGfx   *gh_gfx_create(void *hwnd, uint32_t pixel_w, uint32_t pixel_h, float dpi);
GH_GFX_API void     gh_gfx_destroy(GhGfx *g);
GH_GFX_API int32_t  gh_gfx_resize(GhGfx *g, uint32_t pixel_w, uint32_t pixel_h, float dpi);

GH_GFX_API int32_t  gh_gfx_begin_frame(GhGfx *g, uint32_t clear_argb);
GH_GFX_API int32_t  gh_gfx_end_frame(GhGfx *g);

/* Transform & Clipping */
GH_GFX_API void     gh_gfx_set_transform(GhGfx *g, float m11, float m12, float m21, float m22, float dx, float dy);
GH_GFX_API void     gh_gfx_reset_transform(GhGfx *g);
GH_GFX_API void     gh_gfx_push_rect_clip(GhGfx *g, float x, float y, float w, float h);
GH_GFX_API void     gh_gfx_pop_rect_clip(GhGfx *g);
GH_GFX_API void     gh_gfx_push_rounded_clip(GhGfx *g, float x, float y, float w, float h, float r, float opacity);
GH_GFX_API void     gh_gfx_pop_rounded_clip(GhGfx *g);
GH_GFX_API void     gh_gfx_push_opacity(GhGfx *g, float opacity);
GH_GFX_API void     gh_gfx_pop_opacity(GhGfx *g);
GH_GFX_API void     gh_gfx_push_vertical_fade_mask(GhGfx *g, float x, float y, float w, float h, float solid_until_frac, float bottom_alpha);
GH_GFX_API void     gh_gfx_pop_fade_mask(GhGfx *g);

/* Primitives */
GH_GFX_API void     gh_gfx_fill_rect(GhGfx *g, float x, float y, float w, float h, uint32_t argb);
GH_GFX_API void     gh_gfx_fill_rounded_rect(GhGfx *g, float x, float y, float w, float h, float r, uint32_t argb);
GH_GFX_API void     gh_gfx_draw_rounded_rect(GhGfx *g, float x, float y, float w, float h, float r, uint32_t argb, float stroke_w);
GH_GFX_API void     gh_gfx_draw_specular_border(GhGfx *g, float x, float y, float w, float h, float r, uint32_t top_argb, uint32_t bottom_argb, float stroke_w);
GH_GFX_API void     gh_gfx_fill_circle(GhGfx *g, float cx, float cy, float r, uint32_t argb);
GH_GFX_API void     gh_gfx_draw_circle(GhGfx *g, float cx, float cy, float r, uint32_t argb, float stroke_w);
GH_GFX_API void     gh_gfx_fill_ellipse(GhGfx *g, float cx, float cy, float rx, float ry, uint32_t argb);
GH_GFX_API void     gh_gfx_draw_ellipse(GhGfx *g, float cx, float cy, float rx, float ry, uint32_t argb, float stroke_w);
GH_GFX_API void     gh_gfx_draw_line(GhGfx *g, float x1, float y1, float x2, float y2, uint32_t argb, float stroke_w);
GH_GFX_API void     gh_gfx_draw_polyline(GhGfx *g, const float *pts_xy, uint32_t count, uint32_t argb, float stroke_w, int32_t closed, int32_t filled);

/* Gradients, Ambient Bleed, Acrylic Grain, Fluent Reveal & Soft Shadow */
GH_GFX_API void     gh_gfx_fill_linear_grad(
    GhGfx *g, float x, float y, float w, float h, float r,
    float x0, float y0, float x1, float y1,
    const GhGradientStop *stops, uint32_t stop_count
);
GH_GFX_API void     gh_gfx_fill_radial_grad(
    GhGfx *g, float x, float y, float w, float h, float r,
    float cx, float cy, float rx, float ry,
    const GhGradientStop *stops, uint32_t stop_count
);
GH_GFX_API void     gh_gfx_draw_noise_grain(GhGfx *g, float x, float y, float w, float h, float opacity);
GH_GFX_API void     gh_gfx_draw_soft_shadow(GhGfx *g, float x, float y, float w, float h, float r, float spread, float offset_y, float opacity);

/* DirectWrite Text (Grayscale AA, Ellipsis, Multi-line, Vietnamese + Japanese fallback) */
GH_GFX_API void     gh_gfx_draw_text(
    GhGfx *g,
    const char *utf8, size_t len,
    GhFontKind font_kind, float font_size,
    float x, float y, float w, float h,
    uint32_t argb,
    GhTextAlign align, GhVertAlign valign,
    int32_t single_line_ellipsis
);
GH_GFX_API GhTextMetrics gh_gfx_measure_text(
    GhGfx *g,
    const char *utf8, size_t len,
    GhFontKind font_kind, float font_size,
    float max_w, float max_h,
    int32_t single_line
);

/* WIC Image Decoding & Offscreen GPU Bitmap Cache (ID2D1Bitmap1 + cached ID2D1BitmapBrush1) */
GH_GFX_API GhBitmap *gh_gfx_decode_bitmap(GhGfx *g, const uint8_t *bytes, size_t len);
GH_GFX_API GhBitmap *gh_gfx_decode_bitmap_file_with_palette(GhGfx *g, const char *path_utf8, uint32_t out_palette_6[6]);
GH_GFX_API GhBitmap *gh_gfx_begin_offscreen(GhGfx *g, uint32_t width, uint32_t height);
GH_GFX_API int32_t   gh_gfx_end_offscreen(GhGfx *g);
GH_GFX_API void      gh_gfx_destroy_bitmap(GhBitmap *bmp);
GH_GFX_API void      gh_gfx_draw_bitmap_cover(GhGfx *g, GhBitmap *bmp, float x, float y, float w, float h, float opacity);
GH_GFX_API void      gh_gfx_draw_bitmap_stretch(GhGfx *g, GhBitmap *bmp, float x, float y, float w, float h, float opacity);
GH_GFX_API void      gh_gfx_fill_rounded_bitmap_cover(
    GhGfx *g, GhBitmap *bmp,
    float x, float y, float w, float h, float r,
    float zoom, float offset_x, float offset_y, float opacity
);

#ifdef __cplusplus
}
#endif

#endif
