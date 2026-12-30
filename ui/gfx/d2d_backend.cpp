#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#define _WIN32_WINNT 0x0A00

#include "d2d_backend.h"

#include <windows.h>
#include <dwmapi.h>
#include <d3d11.h>
#include <dxgi1_2.h>
#include <dcomp.h>
#include <d2d1_1.h>
#include <dwrite.h>
#include <wincodec.h>
#include <shobjidl.h>
#include <shlobj.h>
#include <shellapi.h>

#include <stdlib.h>
#include <string.h>
#include <math.h>

/* Explicit IIDs/CLSIDs so linking has zero dependency on MinGW uuid quirks */
static const GUID GH_IID_IDXGIDevice          = {0x54ec77fa, 0x1377, 0x44e6, {0x8c, 0x32, 0x88, 0xfd, 0x5f, 0x44, 0xc8, 0x4c}};
static const GUID GH_IID_IDXGIFactory2        = {0x50c83a1c, 0xe072, 0x4c48, {0x87, 0xb0, 0x36, 0x30, 0xfa, 0x36, 0xa6, 0xd0}};
static const GUID GH_IID_IDXGISurface         = {0xcafcb56c, 0x6ac3, 0x4889, {0xbf, 0x47, 0x9e, 0x23, 0xbb, 0xd2, 0x60, 0xec}};
static const GUID GH_IID_IDCompositionDevice  = {0xc37ea93a, 0xe7aa, 0x450d, {0xb1, 0x6f, 0x97, 0x46, 0xcb, 0x04, 0x07, 0xf3}};
static const GUID GH_IID_ID2D1Factory1        = {0xbb12d362, 0xdaee, 0x4b9a, {0xaa, 0x1d, 0x14, 0xba, 0x40, 0x1c, 0xfa, 0x1f}};
static const GUID GH_IID_IDWriteFactory       = {0xb859ee5a, 0xd838, 0x4b5b, {0xa2, 0xe8, 0x1a, 0xdc, 0x7d, 0x93, 0xdb, 0x48}};
static const GUID GH_CLSID_WICImagingFactory  = {0xcacaf262, 0x9370, 0x4615, {0xa1, 0x3b, 0x9f, 0x55, 0x39, 0xda, 0x4c, 0x0a}};
static const GUID GH_IID_IWICImagingFactory   = {0xec5ec8a9, 0xc395, 0x4314, {0x9c, 0x77, 0x54, 0xd7, 0xa9, 0x35, 0xff, 0x70}};
static const GUID GH_WIC_32BPP_PBGRA          = {0x6fddc324, 0x4e03, 0x4bfe, {0xb1, 0x85, 0x3d, 0x77, 0x76, 0x8d, 0xc9, 0x10}};
static const GUID GH_CLSID_FileOpenDialog     = {0xdc1c5a9c, 0xe88a, 0x4dde, {0xa5, 0xa1, 0x60, 0xf8, 0x2a, 0x20, 0xae, 0xf7}};
static const GUID GH_IID_IFileOpenDialog      = {0xd57c7288, 0xd4ad, 0x4768, {0xbe, 0x02, 0x9d, 0x96, 0x95, 0x32, 0xd9, 0x60}};

template <typename T>
static inline void safe_release(T **pp) {
    if (pp && *pp) {
        (*pp)->Release();
        *pp = nullptr;
    }
}

static inline D2D1_COLOR_F argb_to_d2d(uint32_t argb) {
    D2D1_COLOR_F c;
    c.a = (float)((argb >> 24) & 0xFF) / 255.0f;
    c.r = (float)((argb >> 16) & 0xFF) / 255.0f;
    c.g = (float)((argb >> 8)  & 0xFF) / 255.0f;
    c.b = (float)(argb         & 0xFF) / 255.0f;
    return c;
}

static int utf8_to_wide(const char *utf8, size_t len, wchar_t *out, int out_cap) {
    if (!utf8 || len == 0 || !out || out_cap <= 0) {
        if (out && out_cap > 0) out[0] = L'\0';
        return 0;
    }
    int n = MultiByteToWideChar(CP_UTF8, 0, utf8, (int)len, out, out_cap - 1);
    if (n < 0) n = 0;
    if (n >= out_cap) n = out_cap - 1;
    out[n] = L'\0';
    return n;
}

/* ── OS / DWM / Mica Alt / DPI / File Dialog Helpers ────────────────────── */

typedef LONG (WINAPI *RtlGetVersionFn)(PRTL_OSVERSIONINFOW);
typedef BOOL (WINAPI *SetProcessDpiAwarenessContextFn)(HANDLE);
typedef UINT (WINAPI *GetDpiForWindowFn)(HWND);

extern "C" GH_GFX_API uint32_t gh_win_build_number(void) {
    HMODULE ntdll = GetModuleHandleW(L"ntdll.dll");
    if (!ntdll) return 0;
    RtlGetVersionFn fn = (RtlGetVersionFn)(void *)GetProcAddress(ntdll, "RtlGetVersion");
    if (!fn) return 0;
    RTL_OSVERSIONINFOW vi;
    memset(&vi, 0, sizeof(vi));
    vi.dwOSVersionInfoSize = sizeof(vi);
    if (fn(&vi) == 0) {
        return (uint32_t)vi.dwBuildNumber;
    }
    return 0;
}

extern "C" GH_GFX_API int32_t gh_win_transparency_enabled(void) {
    DWORD value = 1;
    DWORD size = sizeof(value);
    HKEY key = nullptr;
    if (RegOpenKeyExW(
            HKEY_CURRENT_USER,
            L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
            0, KEY_READ, &key) == ERROR_SUCCESS) {
        RegQueryValueExW(key, L"EnableTransparency", nullptr, nullptr, (LPBYTE)&value, &size);
        RegCloseKey(key);
    }
    return value != 0 ? 1 : 0;
}

extern "C" GH_GFX_API int32_t gh_win_apply_backdrop(void *hwnd_ptr, int32_t enable_mica_alt) {
    HWND hwnd = (HWND)hwnd_ptr;
    if (!hwnd) return 0;

    /* Immersive dark mode (20) */
    BOOL dark = TRUE;
    DwmSetWindowAttribute(hwnd, 20, &dark, sizeof(dark));

    uint32_t build = gh_win_build_number();
    /* Rounded window corners on Windows 11 (Build >= 22000) */
    if (build >= 22000) {
        DWORD corner = 2; /* DWMWCP_ROUND */
        DwmSetWindowAttribute(hwnd, 33, &corner, sizeof(corner));
    }

    /* Extend glass frame across entire client area so Mica Alt + shadow composite cleanly */
    MARGINS margins = { -1, -1, -1, -1 };
    DwmExtendFrameIntoClientArea(hwnd, &margins);

    /* System backdrop type (38): 4 = DWMSBT_TABBEDWINDOW (Mica Alt), 1 = DWMSBT_NONE */
    if (build >= 22621) {
        DWORD backdrop = (enable_mica_alt && gh_win_transparency_enabled()) ? 4 : 1;
        HRESULT hr = DwmSetWindowAttribute(hwnd, 38, &backdrop, sizeof(backdrop));
        if (SUCCEEDED(hr) && backdrop == 4) {
            return 1;
        }
        return 0;
    }
    return 0;
}

extern "C" GH_GFX_API void gh_win_enable_dpi_awareness(void) {
    HMODULE user32 = GetModuleHandleW(L"user32.dll");
    if (user32) {
        SetProcessDpiAwarenessContextFn fn =
            (SetProcessDpiAwarenessContextFn)(void *)GetProcAddress(user32, "SetProcessDpiAwarenessContext");
        if (fn) {
            /* DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 = (HANDLE)-4 */
            if (fn((HANDLE)(INT_PTR)-4)) return;
            /* DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE = (HANDLE)-3 */
            if (fn((HANDLE)(INT_PTR)-3)) return;
        }
    }
    SetProcessDPIAware();
}

extern "C" GH_GFX_API float gh_win_get_dpi_scale(void *hwnd_ptr) {
    HWND hwnd = (HWND)hwnd_ptr;
    HMODULE user32 = GetModuleHandleW(L"user32.dll");
    if (user32 && hwnd) {
        GetDpiForWindowFn fn = (GetDpiForWindowFn)(void *)GetProcAddress(user32, "GetDpiForWindow");
        if (fn) {
            UINT dpi = fn(hwnd);
            if (dpi >= 96) return (float)dpi / 96.0f;
        }
    }
    HDC hdc = GetDC(hwnd);
    int logpx = hdc ? GetDeviceCaps(hdc, LOGPIXELSX) : 96;
    if (hdc) ReleaseDC(hwnd, hdc);
    return (logpx >= 96) ? ((float)logpx / 96.0f) : 1.0f;
}

extern "C" GH_GFX_API int32_t gh_win_pick_exe_dialog(void *owner_hwnd, char *out_utf8, size_t out_cap) {
    if (!out_utf8 || out_cap < 2) return 0;
    out_utf8[0] = '\0';

    IFileOpenDialog *dlg = nullptr;
    HRESULT hr = CoCreateInstance(
        GH_CLSID_FileOpenDialog, nullptr, CLSCTX_INPROC_SERVER,
        GH_IID_IFileOpenDialog, (void **)&dlg);
    if (FAILED(hr) || !dlg) return 0;

    static const COMDLG_FILTERSPEC filters[2] = {
        { L"T\u1ec7p th\u1ef1c thi Game (*.exe)", L"*.exe" },
        { L"T\u1ea5t c\u1ea3 t\u1ec7p (*.*)", L"*.*" },
    };
    dlg->SetFileTypes(2, filters);
    dlg->SetFileTypeIndex(1);
    dlg->SetTitle(L"Ch\u1ecdn t\u1ec7p th\u1ef1c thi (.exe) c\u1ee7a game");

    DWORD opts = 0;
    if (SUCCEEDED(dlg->GetOptions(&opts))) {
        dlg->SetOptions(opts | FOS_FORCEFILESYSTEM | FOS_FILEMUSTEXIST | FOS_PATHMUSTEXIST);
    }

    int32_t ok = 0;
    if (SUCCEEDED(dlg->Show((HWND)owner_hwnd))) {
        IShellItem *item = nullptr;
        if (SUCCEEDED(dlg->GetResult(&item)) && item) {
            PWSTR wpath = nullptr;
            if (SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH, &wpath)) && wpath) {
                int n = WideCharToMultiByte(CP_UTF8, 0, wpath, -1, out_utf8, (int)out_cap, nullptr, nullptr);
                if (n > 1) ok = 1;
                CoTaskMemFree(wpath);
            }
            item->Release();
        }
    }
    dlg->Release();
    return ok;
}

extern "C" GH_GFX_API int32_t gh_win_open_url_utf8(const char *url_utf8) {
    if (!url_utf8) return 0;
    /* Only allow safe https:// URLs */
    if (strncmp(url_utf8, "https://", 8) != 0) return 0;
    wchar_t wurl[1024];
    if (utf8_to_wide(url_utf8, strlen(url_utf8), wurl, 1024) <= 0) return 0;
    HINSTANCE res = ShellExecuteW(nullptr, L"open", wurl, nullptr, nullptr, SW_SHOWNORMAL);
    return ((INT_PTR)res > 32) ? 1 : 0;
}

extern "C" GH_GFX_API int32_t gh_win_open_appdata_dir(void) {
    wchar_t base[MAX_PATH];
    memset(base, 0, sizeof(base));
    if (SHGetFolderPathW(nullptr, CSIDL_APPDATA | CSIDL_FLAG_CREATE, nullptr, 0, base) != S_OK) {
        return 0;
    }
    wchar_t dir[MAX_PATH + 64];
    size_t blen = wcslen(base);
    if (blen == 0 || blen >= MAX_PATH) return 0;
    memcpy(dir, base, blen * sizeof(wchar_t));
    if (dir[blen - 1] != L'\\' && dir[blen - 1] != L'/') {
        dir[blen++] = L'\\';
    }
    const wchar_t suffix[] = L"com.gekkahima.launcher";
    memcpy(dir + blen, suffix, sizeof(suffix));
    CreateDirectoryW(dir, nullptr);
    HINSTANCE res = ShellExecuteW(nullptr, L"open", dir, nullptr, nullptr, SW_SHOWNORMAL);
    return ((INT_PTR)res > 32) ? 1 : 0;
}

extern "C" GH_GFX_API uint64_t gh_win_file_mtime_utf8(const char *path_utf8) {
    if (!path_utf8) return 0;
    wchar_t wpath[1024];
    if (utf8_to_wide(path_utf8, strlen(path_utf8), wpath, 1024) <= 0) return 0;
    WIN32_FILE_ATTRIBUTE_DATA fad;
    if (!GetFileAttributesExW(wpath, GetFileExInfoStandard, &fad)) return 0;
    return (((uint64_t)fad.ftLastWriteTime.dwHighDateTime) << 32) | (uint64_t)fad.ftLastWriteTime.dwLowDateTime;
}

extern "C" GH_GFX_API int32_t gh_win_read_file_utf8(const char *path_utf8, uint8_t *out_buf, size_t out_cap, size_t *out_len) {
    if (out_len) *out_len = 0;
    if (!path_utf8 || !out_buf || out_cap == 0) return 0;
    wchar_t wpath[1024];
    if (utf8_to_wide(path_utf8, strlen(path_utf8), wpath, 1024) <= 0) return 0;
    HANDLE h = CreateFileW(wpath, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) return 0;
    LARGE_INTEGER sz;
    int32_t ok = 0;
    if (GetFileSizeEx(h, &sz) && sz.QuadPart >= 0 && (size_t)sz.QuadPart <= out_cap) {
        DWORD read_bytes = 0;
        if (ReadFile(h, out_buf, (DWORD)sz.QuadPart, &read_bytes, nullptr)) {
            if (out_len) *out_len = (size_t)read_bytes;
            ok = 1;
        }
    }
    CloseHandle(h);
    return ok;
}

/* ── Direct2D 1.1 / DirectComposition / DirectWrite / WIC Context ───────── */

#define GH_FORMAT_CACHE_CAP 64
#define GH_CLIP_STACK_CAP   16

struct GhFontEntry {
    uint64_t key;
    IDWriteTextFormat *fmt;
};

struct GhBitmap {
    ID2D1Bitmap1 *bmp;
    ID2D1BitmapBrush1 *brush;
    float width;
    float height;
};

struct GhGfx {
    HWND hwnd;
    uint32_t pixel_w;
    uint32_t pixel_h;
    float dpi;

    ID3D11Device *d3d_device;
    ID3D11DeviceContext *d3d_ctx;
    IDXGIDevice *dxgi_device;
    IDXGISwapChain1 *swapchain;

    IDCompositionDevice *dcomp_device;
    IDCompositionTarget *dcomp_target;
    IDCompositionVisual *dcomp_visual;

    ID2D1Factory1 *d2d_factory;
    ID2D1Device *d2d_device;
    ID2D1DeviceContext *dc;
    ID2D1Bitmap1 *target_bmp;

    ID2D1SolidColorBrush *solid_brush;
    ID2D1StrokeStyle *round_stroke;
    ID2D1Bitmap1 *noise_bmp;
    ID2D1BitmapBrush1 *noise_brush;

    IDWriteFactory *dwrite;
    wchar_t font_display[64];
    wchar_t font_body[64];
    wchar_t font_mono[64];
    GhFontEntry format_cache[GH_FORMAT_CACHE_CAP];
    int format_cache_count;

    IWICImagingFactory *wic;

    ID2D1RoundedRectangleGeometry *clip_geoms[GH_CLIP_STACK_CAP];
    uint8_t clip_is_axis[GH_CLIP_STACK_CAP];
    int clip_depth;
    uint8_t opacity_pushed[GH_CLIP_STACK_CAP];
    int opacity_depth;
    ID2D1LinearGradientBrush *fade_brushes[GH_CLIP_STACK_CAP];
    int fade_depth;
    int in_frame;
    int in_offscreen;
};

static inline D2D1_RECT_F clamp_to_viewport(GhGfx *g, float x, float y, float w, float h) {
    float dip_w = (float)g->pixel_w * 96.0f / (g->dpi > 1.0f ? g->dpi : 96.0f);
    float dip_h = (float)g->pixel_h * 96.0f / (g->dpi > 1.0f ? g->dpi : 96.0f);
    float l = x < 0.0f ? 0.0f : x;
    float t = y < 0.0f ? 0.0f : y;
    float r = (x + w) > dip_w ? dip_w : (x + w);
    float b = (y + h) > dip_h ? dip_h : (y + h);
    if (r < l) r = l;
    if (b < t) b = t;
    D2D1_RECT_F rc = { l, t, r, b };
    return rc;
}

static void detect_best_font(IDWriteFactory *dw, const wchar_t *preferred, const wchar_t *fallback, wchar_t *out, size_t out_cap) {
    wcsncpy(out, fallback, out_cap - 1);
    out[out_cap - 1] = L'\0';
    if (!dw) return;
    IDWriteFontCollection *col = nullptr;
    if (SUCCEEDED(dw->GetSystemFontCollection(&col, FALSE)) && col) {
        UINT32 idx = 0;
        BOOL exists = FALSE;
        if (SUCCEEDED(col->FindFamilyName(preferred, &idx, &exists)) && exists) {
            wcsncpy(out, preferred, out_cap - 1);
            out[out_cap - 1] = L'\0';
        }
        col->Release();
    }
}

static int bind_swapchain_target(GhGfx *g) {
    if (!g || !g->swapchain || !g->dc) return 0;
    safe_release(&g->target_bmp);
    g->dc->SetTarget(nullptr);

    IDXGISurface *surface = nullptr;
    HRESULT hr = g->swapchain->GetBuffer(0, GH_IID_IDXGISurface, (void **)&surface);
    if (FAILED(hr) || !surface) return 0;

    D2D1_BITMAP_PROPERTIES1 props;
    memset(&props, 0, sizeof(props));
    props.pixelFormat.format = DXGI_FORMAT_B8G8R8A8_UNORM;
    props.pixelFormat.alphaMode = D2D1_ALPHA_MODE_PREMULTIPLIED;
    props.dpiX = g->dpi;
    props.dpiY = g->dpi;
    props.bitmapOptions = (D2D1_BITMAP_OPTIONS)(D2D1_BITMAP_OPTIONS_TARGET | D2D1_BITMAP_OPTIONS_CANNOT_DRAW);

    hr = g->dc->CreateBitmapFromDxgiSurface(surface, &props, &g->target_bmp);
    surface->Release();
    if (FAILED(hr) || !g->target_bmp) return 0;

    g->dc->SetTarget(g->target_bmp);
    g->dc->SetDpi(g->dpi, g->dpi);
    g->dc->SetUnitMode(D2D1_UNIT_MODE_DIPS);
    g->dc->SetAntialiasMode(D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
    /* Grayscale AA avoids ClearType color fringing on translucent Mica/glass surfaces */
    g->dc->SetTextAntialiasMode(D2D1_TEXT_ANTIALIAS_MODE_GRAYSCALE);
    return 1;
}

static void create_noise_grain(GhGfx *g) {
    if (!g || !g->dc) return;
    static const uint32_t W = 64, H = 64;
    uint32_t pixels[W * H];
    uint32_t seed = 0x5A17C39Du;
    for (uint32_t i = 0; i < W * H; ++i) {
        seed = seed * 1664525u + 1013904223u;
        uint32_t v = (seed >> 24) & 0xFFu;
        /* Premultiplied white noise pixel with gentle contrast */
        uint32_t a = (v > 128u) ? ((v - 128u) * 2u) : 0u;
        uint32_t premul = a;
        pixels[i] = (a << 24) | (premul << 16) | (premul << 8) | premul;
    }

    D2D1_BITMAP_PROPERTIES1 bp;
    memset(&bp, 0, sizeof(bp));
    bp.pixelFormat.format = DXGI_FORMAT_B8G8R8A8_UNORM;
    bp.pixelFormat.alphaMode = D2D1_ALPHA_MODE_PREMULTIPLIED;
    bp.dpiX = 96.0f;
    bp.dpiY = 96.0f;

    D2D1_SIZE_U sz = { W, H };
    if (SUCCEEDED(g->dc->CreateBitmap(sz, pixels, W * 4, &bp, &g->noise_bmp)) && g->noise_bmp) {
        D2D1_BITMAP_BRUSH_PROPERTIES1 bbp;
        bbp.extendModeX = D2D1_EXTEND_MODE_WRAP;
        bbp.extendModeY = D2D1_EXTEND_MODE_WRAP;
        bbp.interpolationMode = D2D1_INTERPOLATION_MODE_NEAREST_NEIGHBOR;
        g->dc->CreateBitmapBrush(g->noise_bmp, &bbp, nullptr, &g->noise_brush);
    }
}

extern "C" GH_GFX_API GhGfx *gh_gfx_create(void *hwnd_ptr, uint32_t pixel_w, uint32_t pixel_h, float dpi) {
    HWND hwnd = (HWND)hwnd_ptr;
    if (!hwnd) return nullptr;
    if (pixel_w < 16) pixel_w = 16;
    if (pixel_h < 16) pixel_h = 16;
    if (dpi < 96.0f) dpi = 96.0f;

    GhGfx *g = (GhGfx *)calloc(1, sizeof(GhGfx));
    if (!g) return nullptr;
    g->hwnd = hwnd;
    g->pixel_w = pixel_w;
    g->pixel_h = pixel_h;
    g->dpi = dpi;

    /* 1. D3D11 Device (Hardware first, WARP fallback for headless/VM) */
    D3D_FEATURE_LEVEL levels[] = {
        D3D_FEATURE_LEVEL_11_1, D3D_FEATURE_LEVEL_11_0,
        D3D_FEATURE_LEVEL_10_1, D3D_FEATURE_LEVEL_10_0
    };
    UINT flags = D3D11_CREATE_DEVICE_BGRA_SUPPORT;
    HRESULT hr = D3D11CreateDevice(
        nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr, flags,
        levels, 4, D3D11_SDK_VERSION,
        &g->d3d_device, nullptr, &g->d3d_ctx);
    if (FAILED(hr)) {
        hr = D3D11CreateDevice(
            nullptr, D3D_DRIVER_TYPE_WARP, nullptr, flags,
            levels, 4, D3D11_SDK_VERSION,
            &g->d3d_device, nullptr, &g->d3d_ctx);
    }
    if (FAILED(hr) || !g->d3d_device) {
        gh_gfx_destroy(g);
        return nullptr;
    }

    hr = g->d3d_device->QueryInterface(GH_IID_IDXGIDevice, (void **)&g->dxgi_device);
    if (FAILED(hr) || !g->dxgi_device) {
        gh_gfx_destroy(g);
        return nullptr;
    }

    /* 2. DXGI SwapChainForComposition (Premultiplied Alpha for Mica Alt!) */
    IDXGIAdapter *adapter = nullptr;
    IDXGIFactory2 *dxgi_factory = nullptr;
    if (FAILED(g->dxgi_device->GetAdapter(&adapter)) || !adapter) {
        gh_gfx_destroy(g);
        return nullptr;
    }
    hr = adapter->GetParent(GH_IID_IDXGIFactory2, (void **)&dxgi_factory);
    adapter->Release();
    if (FAILED(hr) || !dxgi_factory) {
        gh_gfx_destroy(g);
        return nullptr;
    }

    DXGI_SWAP_CHAIN_DESC1 scd;
    memset(&scd, 0, sizeof(scd));
    scd.Width = pixel_w;
    scd.Height = pixel_h;
    scd.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
    scd.SampleDesc.Count = 1;
    scd.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
    scd.BufferCount = 2;
    scd.Scaling = DXGI_SCALING_STRETCH;
    scd.SwapEffect = DXGI_SWAP_EFFECT_FLIP_SEQUENTIAL;
    scd.AlphaMode = DXGI_ALPHA_MODE_PREMULTIPLIED;

    hr = dxgi_factory->CreateSwapChainForComposition(g->dxgi_device, &scd, nullptr, &g->swapchain);
    dxgi_factory->Release();
    if (FAILED(hr) || !g->swapchain) {
        gh_gfx_destroy(g);
        return nullptr;
    }

    /* 3. DirectComposition Visual Tree */
    hr = DCompositionCreateDevice(g->dxgi_device, GH_IID_IDCompositionDevice, (void **)&g->dcomp_device);
    if (FAILED(hr) || !g->dcomp_device) {
        gh_gfx_destroy(g);
        return nullptr;
    }
    hr = g->dcomp_device->CreateTargetForHwnd(hwnd, TRUE, &g->dcomp_target);
    if (FAILED(hr) || !g->dcomp_target) {
        gh_gfx_destroy(g);
        return nullptr;
    }
    hr = g->dcomp_device->CreateVisual(&g->dcomp_visual);
    if (FAILED(hr) || !g->dcomp_visual) {
        gh_gfx_destroy(g);
        return nullptr;
    }
    g->dcomp_visual->SetContent(g->swapchain);
    g->dcomp_target->SetRoot(g->dcomp_visual);
    g->dcomp_device->Commit();

    /* 4. Direct2D 1.1 Factory, Device & DeviceContext */
    D2D1_FACTORY_OPTIONS fopts;
    fopts.debugLevel = D2D1_DEBUG_LEVEL_NONE;
    hr = D2D1CreateFactory(
        D2D1_FACTORY_TYPE_SINGLE_THREADED,
        GH_IID_ID2D1Factory1,
        &fopts,
        (void **)&g->d2d_factory);
    if (FAILED(hr) || !g->d2d_factory) {
        gh_gfx_destroy(g);
        return nullptr;
    }
    hr = g->d2d_factory->CreateDevice(g->dxgi_device, &g->d2d_device);
    if (FAILED(hr) || !g->d2d_device) {
        gh_gfx_destroy(g);
        return nullptr;
    }
    hr = g->d2d_device->CreateDeviceContext(D2D1_DEVICE_CONTEXT_OPTIONS_NONE, &g->dc);
    if (FAILED(hr) || !g->dc) {
        gh_gfx_destroy(g);
        return nullptr;
    }

    if (!bind_swapchain_target(g)) {
        gh_gfx_destroy(g);
        return nullptr;
    }

    D2D1_COLOR_F white = { 1.0f, 1.0f, 1.0f, 1.0f };
    g->dc->CreateSolidColorBrush(&white, nullptr, &g->solid_brush);

    D2D1_STROKE_STYLE_PROPERTIES ssp;
    memset(&ssp, 0, sizeof(ssp));
    ssp.startCap = D2D1_CAP_STYLE_ROUND;
    ssp.endCap = D2D1_CAP_STYLE_ROUND;
    ssp.dashCap = D2D1_CAP_STYLE_ROUND;
    ssp.lineJoin = D2D1_LINE_JOIN_ROUND;
    ssp.miterLimit = 10.0f;
    g->d2d_factory->CreateStrokeStyle(&ssp, nullptr, 0, &g->round_stroke);

    create_noise_grain(g);

    /* 5. DirectWrite Factory & Best System Fonts (Win11 Segoe UI Variable -> Win10 Segoe UI) */
    hr = DWriteCreateFactory(
        DWRITE_FACTORY_TYPE_SHARED,
        GH_IID_IDWriteFactory,
        (IUnknown **)&g->dwrite);
    if (SUCCEEDED(hr) && g->dwrite) {
        detect_best_font(g->dwrite, L"Segoe UI Variable Display", L"Segoe UI", g->font_display, 64);
        detect_best_font(g->dwrite, L"Segoe UI Variable Text", L"Segoe UI", g->font_body, 64);
        detect_best_font(g->dwrite, L"Cascadia Code", L"Consolas", g->font_mono, 64);
    }

    /* 6. WIC Imaging Factory (for remote cover art PNG/JPEG/WebP decoding) */
    CoCreateInstance(
        GH_CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER,
        GH_IID_IWICImagingFactory, (void **)&g->wic);

    return g;
}

extern "C" GH_GFX_API void gh_gfx_destroy(GhGfx *g) {
    if (!g) return;
    for (int i = 0; i < g->format_cache_count; ++i) {
        safe_release(&g->format_cache[i].fmt);
    }
    for (int i = 0; i < g->clip_depth; ++i) {
        safe_release(&g->clip_geoms[i]);
    }
    for (int i = 0; i < g->fade_depth; ++i) {
        safe_release(&g->fade_brushes[i]);
    }
    safe_release(&g->wic);
    safe_release(&g->dwrite);
    safe_release(&g->noise_brush);
    safe_release(&g->noise_bmp);
    safe_release(&g->round_stroke);
    safe_release(&g->solid_brush);
    safe_release(&g->target_bmp);
    safe_release(&g->dc);
    safe_release(&g->d2d_device);
    safe_release(&g->d2d_factory);
    safe_release(&g->dcomp_visual);
    safe_release(&g->dcomp_target);
    safe_release(&g->dcomp_device);
    safe_release(&g->swapchain);
    safe_release(&g->dxgi_device);
    safe_release(&g->d3d_ctx);
    safe_release(&g->d3d_device);
    free(g);
}

extern "C" GH_GFX_API int32_t gh_gfx_resize(GhGfx *g, uint32_t pixel_w, uint32_t pixel_h, float dpi) {
    if (!g || !g->swapchain || !g->dc) return 0;
    if (pixel_w == 0 || pixel_h == 0) return 1;
    if (dpi < 96.0f) dpi = 96.0f;

    if (pixel_w == g->pixel_w && pixel_h == g->pixel_h) {
        g->dpi = dpi;
        g->dc->SetDpi(dpi, dpi);
        return 1;
    }

    safe_release(&g->target_bmp);
    g->dc->SetTarget(nullptr);

    HRESULT hr = g->swapchain->ResizeBuffers(2, pixel_w, pixel_h, DXGI_FORMAT_B8G8R8A8_UNORM, 0);
    if (FAILED(hr)) return 0;

    g->pixel_w = pixel_w;
    g->pixel_h = pixel_h;
    g->dpi = dpi;
    if (!bind_swapchain_target(g)) return 0;
    if (g->dcomp_device) g->dcomp_device->Commit();
    return 1;
}

extern "C" GH_GFX_API int32_t gh_gfx_begin_frame(GhGfx *g, uint32_t clear_argb) {
    if (!g || !g->dc || !g->target_bmp || g->in_offscreen) return 0;
    g->clip_depth = 0;
    g->opacity_depth = 0;
    g->fade_depth = 0;
    g->dc->BeginDraw();
    g->in_frame = 1;

    D2D1_MATRIX_3X2_F ident = { 1.0f, 0.0f, 0.0f, 1.0f, 0.0f, 0.0f };
    g->dc->SetTransform(&ident);

    /* Transparent clear first so DirectComposition alpha blends cleanly with Mica Alt */
    D2D1_COLOR_F zero = { 0.0f, 0.0f, 0.0f, 0.0f };
    g->dc->Clear(&zero);

    if ((clear_argb >> 24) != 0 && g->solid_brush) {
        float dip_w = (float)g->pixel_w * 96.0f / g->dpi;
        float dip_h = (float)g->pixel_h * 96.0f / g->dpi;
        D2D1_COLOR_F col = argb_to_d2d(clear_argb);
        g->solid_brush->SetColor(&col);
        D2D1_RECT_F r = { 0.0f, 0.0f, dip_w, dip_h };
        g->dc->FillRectangle(&r, g->solid_brush);
    }
    return 1;
}

extern "C" GH_GFX_API int32_t gh_gfx_end_frame(GhGfx *g) {
    if (!g || !g->dc || !g->in_frame) return 0;
    g->in_frame = 0;
    HRESULT hr = g->dc->EndDraw();
    if (FAILED(hr)) return 0;

    /* Present with vsync (1) for tear-free smooth spring motion */
    hr = g->swapchain->Present(1, 0);
    if (g->dcomp_device) g->dcomp_device->Commit();
    return SUCCEEDED(hr) ? 1 : 0;
}

/* ── Transforms & Clipping ──────────────────────────────────────────────── */

extern "C" GH_GFX_API void gh_gfx_set_transform(GhGfx *g, float m11, float m12, float m21, float m22, float dx, float dy) {
    if (!g || !g->dc) return;
    D2D1_MATRIX_3X2_F m = { m11, m12, m21, m22, dx, dy };
    g->dc->SetTransform(&m);
}

extern "C" GH_GFX_API void gh_gfx_reset_transform(GhGfx *g) {
    if (!g || !g->dc) return;
    D2D1_MATRIX_3X2_F ident = { 1.0f, 0.0f, 0.0f, 1.0f, 0.0f, 0.0f };
    g->dc->SetTransform(&ident);
}

extern "C" GH_GFX_API void gh_gfx_push_rect_clip(GhGfx *g, float x, float y, float w, float h) {
    if (!g || !g->dc) return;
    D2D1_RECT_F r = { x, y, x + w, y + h };
    g->dc->PushAxisAlignedClip(&r, D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
}

extern "C" GH_GFX_API void gh_gfx_pop_rect_clip(GhGfx *g) {
    if (!g || !g->dc) return;
    g->dc->PopAxisAlignedClip();
}

extern "C" GH_GFX_API void gh_gfx_push_rounded_clip(GhGfx *g, float x, float y, float w, float h, float r, float opacity) {
    if (!g || !g->dc || !g->d2d_factory || g->clip_depth >= GH_CLIP_STACK_CAP) return;
    if (r <= 0.25f && opacity >= 0.999f) {
        D2D1_RECT_F rc = { x, y, x + w, y + h };
        g->dc->PushAxisAlignedClip(&rc, D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
        g->clip_geoms[g->clip_depth] = nullptr;
        g->clip_is_axis[g->clip_depth] = 1;
        g->clip_depth++;
        return;
    }

    D2D1_ROUNDED_RECT rr;
    rr.rect.left = x;
    rr.rect.top = y;
    rr.rect.right = x + w;
    rr.rect.bottom = y + h;
    rr.radiusX = r;
    rr.radiusY = r;

    ID2D1RoundedRectangleGeometry *geom = nullptr;
    if (FAILED(g->d2d_factory->CreateRoundedRectangleGeometry(&rr, &geom)) || !geom) return;

    D2D1_LAYER_PARAMETERS1 lp;
    lp.contentBounds = clamp_to_viewport(g, x, y, w, h);
    lp.geometricMask = geom;
    lp.maskAntialiasMode = D2D1_ANTIALIAS_MODE_PER_PRIMITIVE;
    lp.maskTransform = { 1.0f, 0.0f, 0.0f, 1.0f, 0.0f, 0.0f };
    lp.opacity = opacity;
    lp.opacityBrush = nullptr;
    lp.layerOptions = D2D1_LAYER_OPTIONS1_NONE;

    g->dc->PushLayer(&lp, nullptr);
    g->clip_geoms[g->clip_depth] = geom;
    g->clip_is_axis[g->clip_depth] = 0;
    g->clip_depth++;
}

extern "C" GH_GFX_API void gh_gfx_pop_rounded_clip(GhGfx *g) {
    if (!g || !g->dc || g->clip_depth <= 0) return;
    g->clip_depth--;
    if (g->clip_is_axis[g->clip_depth]) {
        g->dc->PopAxisAlignedClip();
        g->clip_is_axis[g->clip_depth] = 0;
    } else {
        g->dc->PopLayer();
        safe_release(&g->clip_geoms[g->clip_depth]);
    }
}

extern "C" GH_GFX_API void gh_gfx_push_opacity(GhGfx *g, float opacity) {
    if (!g || !g->dc || g->opacity_depth >= GH_CLIP_STACK_CAP) return;
    if (opacity >= 0.998f) {
        g->opacity_pushed[g->opacity_depth++] = 0;
        return;
    }
    if (opacity < 0.0f) opacity = 0.0f;
    float dip_w = (float)g->pixel_w * 96.0f / (g->dpi > 1.0f ? g->dpi : 96.0f);
    float dip_h = (float)g->pixel_h * 96.0f / (g->dpi > 1.0f ? g->dpi : 96.0f);
    D2D1_LAYER_PARAMETERS1 lp;
    lp.contentBounds = { 0.0f, 0.0f, dip_w, dip_h };
    lp.geometricMask = nullptr;
    lp.maskAntialiasMode = D2D1_ANTIALIAS_MODE_PER_PRIMITIVE;
    lp.maskTransform = { 1.0f, 0.0f, 0.0f, 1.0f, 0.0f, 0.0f };
    lp.opacity = opacity;
    lp.opacityBrush = nullptr;
    lp.layerOptions = D2D1_LAYER_OPTIONS1_NONE;
    g->dc->PushLayer(&lp, nullptr);
    g->opacity_pushed[g->opacity_depth++] = 1;
}

extern "C" GH_GFX_API void gh_gfx_pop_opacity(GhGfx *g) {
    if (!g || !g->dc || g->opacity_depth <= 0) return;
    g->opacity_depth--;
    if (g->opacity_pushed[g->opacity_depth]) {
        g->dc->PopLayer();
        g->opacity_pushed[g->opacity_depth] = 0;
    }
}

extern "C" GH_GFX_API void gh_gfx_push_vertical_fade_mask(GhGfx *g, float x, float y, float w, float h, float solid_until_frac, float bottom_alpha) {
    if (!g || !g->dc || g->fade_depth >= GH_CLIP_STACK_CAP) return;
    if (solid_until_frac < 0.0f) solid_until_frac = 0.0f;
    if (solid_until_frac > 0.95f) solid_until_frac = 0.95f;
    if (bottom_alpha < 0.0f) bottom_alpha = 0.0f;
    if (bottom_alpha > 1.0f) bottom_alpha = 1.0f;
    float mid = solid_until_frac + (1.0f - solid_until_frac) * 0.55f;
    float mid_alpha = bottom_alpha + (1.0f - bottom_alpha) * 0.36f;

    D2D1_GRADIENT_STOP stops[4];
    stops[0].position = 0.0f;             stops[0].color = { 1.0f, 1.0f, 1.0f, 1.0f };
    stops[1].position = solid_until_frac; stops[1].color = { 1.0f, 1.0f, 1.0f, 0.96f + 0.04f * bottom_alpha };
    stops[2].position = mid;              stops[2].color = { 1.0f, 1.0f, 1.0f, mid_alpha };
    stops[3].position = 1.0f;             stops[3].color = { 1.0f, 1.0f, 1.0f, bottom_alpha };

    ID2D1GradientStopCollection *col = nullptr;
    if (FAILED(g->dc->CreateGradientStopCollection(stops, 4, D2D1_GAMMA_2_2, D2D1_EXTEND_MODE_CLAMP, &col)) || !col) {
        g->fade_brushes[g->fade_depth++] = nullptr;
        return;
    }

    D2D1_LINEAR_GRADIENT_BRUSH_PROPERTIES lgp = { { x, y }, { x, y + h } };
    ID2D1LinearGradientBrush *mask_brush = nullptr;
    if (SUCCEEDED(g->dc->CreateLinearGradientBrush(&lgp, nullptr, col, &mask_brush)) && mask_brush) {
        D2D1_LAYER_PARAMETERS1 lp;
        lp.contentBounds = clamp_to_viewport(g, x, y, w, h);
        lp.geometricMask = nullptr;
        lp.maskAntialiasMode = D2D1_ANTIALIAS_MODE_PER_PRIMITIVE;
        lp.maskTransform = { 1.0f, 0.0f, 0.0f, 1.0f, 0.0f, 0.0f };
        lp.opacity = 1.0f;
        lp.opacityBrush = mask_brush;
        lp.layerOptions = D2D1_LAYER_OPTIONS1_NONE;
        g->dc->PushLayer(&lp, nullptr);
        g->fade_brushes[g->fade_depth++] = mask_brush;
    } else {
        g->fade_brushes[g->fade_depth++] = nullptr;
    }
    col->Release();
}

extern "C" GH_GFX_API void gh_gfx_pop_fade_mask(GhGfx *g) {
    if (!g || !g->dc || g->fade_depth <= 0) return;
    g->fade_depth--;
    if (g->fade_brushes[g->fade_depth]) {
        g->dc->PopLayer();
        safe_release(&g->fade_brushes[g->fade_depth]);
    }
}

/* ── Primitives ─────────────────────────────────────────────────────────── */

extern "C" GH_GFX_API void gh_gfx_fill_rect(GhGfx *g, float x, float y, float w, float h, uint32_t argb) {
    if (!g || !g->dc || !g->solid_brush || (argb >> 24) == 0) return;
    D2D1_COLOR_F col = argb_to_d2d(argb);
    g->solid_brush->SetColor(&col);
    D2D1_RECT_F r = { x, y, x + w, y + h };
    g->dc->FillRectangle(&r, g->solid_brush);
}

extern "C" GH_GFX_API void gh_gfx_fill_rounded_rect(GhGfx *g, float x, float y, float w, float h, float r, uint32_t argb) {
    if (!g || !g->dc || !g->solid_brush || (argb >> 24) == 0) return;
    D2D1_COLOR_F col = argb_to_d2d(argb);
    g->solid_brush->SetColor(&col);
    D2D1_ROUNDED_RECT rr = { { x, y, x + w, y + h }, r, r };
    g->dc->FillRoundedRectangle(&rr, g->solid_brush);
}

extern "C" GH_GFX_API void gh_gfx_draw_rounded_rect(GhGfx *g, float x, float y, float w, float h, float r, uint32_t argb, float stroke_w) {
    if (!g || !g->dc || !g->solid_brush || (argb >> 24) == 0 || stroke_w <= 0.0f) return;
    D2D1_COLOR_F col = argb_to_d2d(argb);
    g->solid_brush->SetColor(&col);
    float inset = stroke_w * 0.5f;
    D2D1_ROUNDED_RECT rr = { { x + inset, y + inset, x + w - inset, y + h - inset }, r, r };
    g->dc->DrawRoundedRectangle(&rr, g->solid_brush, stroke_w, nullptr);
}

extern "C" GH_GFX_API void gh_gfx_draw_specular_border(GhGfx *g, float x, float y, float w, float h, float r, uint32_t top_argb, uint32_t bottom_argb, float stroke_w) {
    if (!g || !g->dc || stroke_w <= 0.0f) return;
    D2D1_GRADIENT_STOP stops[3];
    stops[0].position = 0.0f;  stops[0].color = argb_to_d2d(top_argb);
    stops[1].position = 0.28f; stops[1].color = argb_to_d2d(bottom_argb);
    stops[2].position = 1.0f;  stops[2].color = argb_to_d2d(bottom_argb);

    ID2D1GradientStopCollection *col = nullptr;
    if (FAILED(g->dc->CreateGradientStopCollection(stops, 3, D2D1_GAMMA_2_2, D2D1_EXTEND_MODE_CLAMP, &col)) || !col) return;

    D2D1_LINEAR_GRADIENT_BRUSH_PROPERTIES lgp = { { x, y }, { x, y + h } };
    ID2D1LinearGradientBrush *brush = nullptr;
    if (SUCCEEDED(g->dc->CreateLinearGradientBrush(&lgp, nullptr, col, &brush)) && brush) {
        float inset = stroke_w * 0.5f;
        D2D1_ROUNDED_RECT rr = { { x + inset, y + inset, x + w - inset, y + h - inset }, r, r };
        g->dc->DrawRoundedRectangle(&rr, brush, stroke_w, nullptr);
        brush->Release();
    }
    col->Release();
}

extern "C" GH_GFX_API void gh_gfx_fill_circle(GhGfx *g, float cx, float cy, float r, uint32_t argb) {
    gh_gfx_fill_ellipse(g, cx, cy, r, r, argb);
}

extern "C" GH_GFX_API void gh_gfx_draw_circle(GhGfx *g, float cx, float cy, float r, uint32_t argb, float stroke_w) {
    gh_gfx_draw_ellipse(g, cx, cy, r, r, argb, stroke_w);
}

extern "C" GH_GFX_API void gh_gfx_fill_ellipse(GhGfx *g, float cx, float cy, float rx, float ry, uint32_t argb) {
    if (!g || !g->dc || !g->solid_brush || (argb >> 24) == 0) return;
    D2D1_COLOR_F col = argb_to_d2d(argb);
    g->solid_brush->SetColor(&col);
    D2D1_ELLIPSE e = { { cx, cy }, rx, ry };
    g->dc->FillEllipse(&e, g->solid_brush);
}

extern "C" GH_GFX_API void gh_gfx_draw_ellipse(GhGfx *g, float cx, float cy, float rx, float ry, uint32_t argb, float stroke_w) {
    if (!g || !g->dc || !g->solid_brush || (argb >> 24) == 0 || stroke_w <= 0.0f) return;
    D2D1_COLOR_F col = argb_to_d2d(argb);
    g->solid_brush->SetColor(&col);
    D2D1_ELLIPSE e = { { cx, cy }, rx, ry };
    g->dc->DrawEllipse(&e, g->solid_brush, stroke_w, g->round_stroke);
}

extern "C" GH_GFX_API void gh_gfx_draw_line(GhGfx *g, float x1, float y1, float x2, float y2, uint32_t argb, float stroke_w) {
    if (!g || !g->dc || !g->solid_brush || (argb >> 24) == 0 || stroke_w <= 0.0f) return;
    D2D1_COLOR_F col = argb_to_d2d(argb);
    g->solid_brush->SetColor(&col);
    D2D1_POINT_2F p1 = { x1, y1 };
    D2D1_POINT_2F p2 = { x2, y2 };
    g->dc->DrawLine(p1, p2, g->solid_brush, stroke_w, g->round_stroke);
}

extern "C" GH_GFX_API void gh_gfx_draw_polyline(GhGfx *g, const float *pts_xy, uint32_t count, uint32_t argb, float stroke_w, int32_t closed, int32_t filled) {
    if (!g || !g->dc || !g->d2d_factory || !g->solid_brush || !pts_xy || count < 2 || (argb >> 24) == 0) return;

    ID2D1PathGeometry *path = nullptr;
    if (FAILED(g->d2d_factory->CreatePathGeometry(&path)) || !path) return;
    ID2D1GeometrySink *sink = nullptr;
    if (SUCCEEDED(path->Open(&sink)) && sink) {
        D2D1_POINT_2F start = { pts_xy[0], pts_xy[1] };
        sink->BeginFigure(start, filled ? D2D1_FIGURE_BEGIN_FILLED : D2D1_FIGURE_BEGIN_HOLLOW);
        for (uint32_t i = 1; i < count; ++i) {
            D2D1_POINT_2F pt = { pts_xy[i * 2], pts_xy[i * 2 + 1] };
            sink->AddLine(pt);
        }
        sink->EndFigure((closed || filled) ? D2D1_FIGURE_END_CLOSED : D2D1_FIGURE_END_OPEN);
        sink->Close();
        sink->Release();

        D2D1_COLOR_F col = argb_to_d2d(argb);
        g->solid_brush->SetColor(&col);
        if (filled) {
            g->dc->FillGeometry(path, g->solid_brush, nullptr);
        } else if (stroke_w > 0.0f) {
            g->dc->DrawGeometry(path, g->solid_brush, stroke_w, g->round_stroke);
        }
    }
    path->Release();
}

/* ── Gradients, Ambient Bleed, Grain & Soft Shadows ─────────────────────── */

extern "C" GH_GFX_API void gh_gfx_fill_linear_grad(
    GhGfx *g, float x, float y, float w, float h, float r,
    float x0, float y0, float x1, float y1,
    const GhGradientStop *stops_in, uint32_t stop_count
) {
    if (!g || !g->dc || !stops_in || stop_count < 2) return;
    if (stop_count > 16) stop_count = 16;
    D2D1_GRADIENT_STOP stops[16];
    for (uint32_t i = 0; i < stop_count; ++i) {
        stops[i].position = stops_in[i].pos;
        stops[i].color = argb_to_d2d(stops_in[i].argb);
    }

    ID2D1GradientStopCollection *col = nullptr;
    if (FAILED(g->dc->CreateGradientStopCollection(stops, stop_count, D2D1_GAMMA_2_2, D2D1_EXTEND_MODE_CLAMP, &col)) || !col) return;

    D2D1_LINEAR_GRADIENT_BRUSH_PROPERTIES lgp = { { x0, y0 }, { x1, y1 } };
    ID2D1LinearGradientBrush *brush = nullptr;
    if (SUCCEEDED(g->dc->CreateLinearGradientBrush(&lgp, nullptr, col, &brush)) && brush) {
        if (r > 0.01f) {
            D2D1_ROUNDED_RECT rr = { { x, y, x + w, y + h }, r, r };
            g->dc->FillRoundedRectangle(&rr, brush);
        } else {
            D2D1_RECT_F rc = { x, y, x + w, y + h };
            g->dc->FillRectangle(&rc, brush);
        }
        brush->Release();
    }
    col->Release();
}

extern "C" GH_GFX_API void gh_gfx_fill_radial_grad(
    GhGfx *g, float x, float y, float w, float h, float r,
    float cx, float cy, float rx, float ry,
    const GhGradientStop *stops_in, uint32_t stop_count
) {
    if (!g || !g->dc || !stops_in || stop_count < 2 || rx <= 0.1f || ry <= 0.1f) return;
    if (stop_count > 16) stop_count = 16;
    D2D1_GRADIENT_STOP stops[16];
    for (uint32_t i = 0; i < stop_count; ++i) {
        stops[i].position = stops_in[i].pos;
        stops[i].color = argb_to_d2d(stops_in[i].argb);
    }

    ID2D1GradientStopCollection *col = nullptr;
    if (FAILED(g->dc->CreateGradientStopCollection(stops, stop_count, D2D1_GAMMA_2_2, D2D1_EXTEND_MODE_CLAMP, &col)) || !col) return;

    D2D1_RADIAL_GRADIENT_BRUSH_PROPERTIES rgp = { { cx, cy }, { 0.0f, 0.0f }, rx, ry };
    ID2D1RadialGradientBrush *brush = nullptr;
    if (SUCCEEDED(g->dc->CreateRadialGradientBrush(&rgp, nullptr, col, &brush)) && brush) {
        if (r > 0.01f) {
            D2D1_ROUNDED_RECT rr = { { x, y, x + w, y + h }, r, r };
            g->dc->FillRoundedRectangle(&rr, brush);
        } else {
            D2D1_RECT_F rc = { x, y, x + w, y + h };
            g->dc->FillRectangle(&rc, brush);
        }
        brush->Release();
    }
    col->Release();
}

extern "C" GH_GFX_API void gh_gfx_draw_noise_grain(GhGfx *g, float x, float y, float w, float h, float opacity) {
    if (!g || !g->dc || !g->noise_brush || opacity <= 0.001f) return;
    g->noise_brush->SetOpacity(opacity);
    D2D1_RECT_F rc = { x, y, x + w, y + h };
    g->dc->FillRectangle(&rc, g->noise_brush);
}

extern "C" GH_GFX_API void gh_gfx_draw_soft_shadow(GhGfx *g, float x, float y, float w, float h, float r, float spread, float offset_y, float opacity) {
    if (!g || !g->dc || !g->solid_brush || opacity <= 0.005f) return;
    /* 4-layer soft concentric rounded shadow (fast GPU fill) */
    static const int LAYERS = 4;
    for (int i = LAYERS; i >= 1; --i) {
        float t = (float)i / (float)LAYERS;
        float ex = spread * t;
        float ey = spread * t * 0.85f;
        float a = opacity * (1.0f - t * 0.74f) * 0.34f;
        uint32_t alpha_u8 = (uint32_t)(a * 255.0f);
        if (alpha_u8 > 255) alpha_u8 = 255;
        if (alpha_u8 == 0) continue;
        D2D1_COLOR_F col = { 0.0f, 0.0f, 0.0f, (float)alpha_u8 / 255.0f };
        g->solid_brush->SetColor(&col);
        D2D1_ROUNDED_RECT rr = {
            { x - ex, y + offset_y * t - ey * 0.35f, x + w + ex, y + h + offset_y * t + ey },
            r + ex * 0.65f,
            r + ex * 0.65f
        };
        g->dc->FillRoundedRectangle(&rr, g->solid_brush);
    }
}

/* ── DirectWrite Text (Vietnamese + Japanese, Grayscale AA, Ellipsis) ───── */

static IDWriteTextFormat *get_cached_format(
    GhGfx *g, GhFontKind kind, float size,
    GhTextAlign align, GhVertAlign valign, int32_t single_line
) {
    if (!g || !g->dwrite) return nullptr;
    uint32_t size_q = (uint32_t)(size * 10.0f + 0.5f);
    uint64_t key =
        ((uint64_t)kind) |
        (((uint64_t)size_q) << 8) |
        (((uint64_t)align) << 24) |
        (((uint64_t)valign) << 28) |
        (((uint64_t)(single_line ? 1 : 0)) << 32);

    for (int i = 0; i < g->format_cache_count; ++i) {
        if (g->format_cache[i].key == key) return g->format_cache[i].fmt;
    }

    const wchar_t *family = g->font_body;
    DWRITE_FONT_WEIGHT weight = DWRITE_FONT_WEIGHT_REGULAR;
    switch (kind) {
        case GH_FONT_DISPLAY_BOLD:     family = g->font_display; weight = DWRITE_FONT_WEIGHT_BOLD; break;
        case GH_FONT_DISPLAY_SEMIBOLD: family = g->font_display; weight = DWRITE_FONT_WEIGHT_SEMI_BOLD; break;
        case GH_FONT_BODY_REGULAR:     family = g->font_body;    weight = DWRITE_FONT_WEIGHT_REGULAR; break;
        case GH_FONT_BODY_MEDIUM:      family = g->font_body;    weight = DWRITE_FONT_WEIGHT_MEDIUM; break;
        case GH_FONT_BODY_SEMIBOLD:    family = g->font_body;    weight = DWRITE_FONT_WEIGHT_SEMI_BOLD; break;
        case GH_FONT_MONO:             family = g->font_mono;    weight = DWRITE_FONT_WEIGHT_REGULAR; break;
    }

    IDWriteTextFormat *fmt = nullptr;
    HRESULT hr = g->dwrite->CreateTextFormat(
        family, nullptr, weight, DWRITE_FONT_STYLE_NORMAL, DWRITE_FONT_STRETCH_NORMAL,
        size, L"vi-VN", &fmt);
    if (FAILED(hr) || !fmt) return nullptr;

    DWRITE_TEXT_ALIGNMENT ta = DWRITE_TEXT_ALIGNMENT_LEADING;
    if (align == GH_ALIGN_CENTER) ta = DWRITE_TEXT_ALIGNMENT_CENTER;
    else if (align == GH_ALIGN_RIGHT) ta = DWRITE_TEXT_ALIGNMENT_TRAILING;
    fmt->SetTextAlignment(ta);

    DWRITE_PARAGRAPH_ALIGNMENT pa = DWRITE_PARAGRAPH_ALIGNMENT_NEAR;
    if (valign == GH_VALIGN_CENTER) pa = DWRITE_PARAGRAPH_ALIGNMENT_CENTER;
    else if (valign == GH_VALIGN_BOTTOM) pa = DWRITE_PARAGRAPH_ALIGNMENT_FAR;
    fmt->SetParagraphAlignment(pa);

    if (single_line) {
        fmt->SetWordWrapping(DWRITE_WORD_WRAPPING_NO_WRAP);
        IDWriteInlineObject *ellipsis = nullptr;
        if (SUCCEEDED(g->dwrite->CreateEllipsisTrimmingSign(fmt, &ellipsis)) && ellipsis) {
            DWRITE_TRIMMING trim = { DWRITE_TRIMMING_GRANULARITY_CHARACTER, 0, 0 };
            fmt->SetTrimming(&trim, ellipsis);
            ellipsis->Release();
        }
    } else {
        fmt->SetWordWrapping(DWRITE_WORD_WRAPPING_WRAP);
    }

    if (g->format_cache_count < GH_FORMAT_CACHE_CAP) {
        g->format_cache[g->format_cache_count].key = key;
        g->format_cache[g->format_cache_count].fmt = fmt;
        g->format_cache_count++;
    } else {
        safe_release(&g->format_cache[0].fmt);
        g->format_cache[0].key = key;
        g->format_cache[0].fmt = fmt;
    }
    return fmt;
}

extern "C" GH_GFX_API void gh_gfx_draw_text(
    GhGfx *g,
    const char *utf8, size_t len,
    GhFontKind font_kind, float font_size,
    float x, float y, float w, float h,
    uint32_t argb,
    GhTextAlign align, GhVertAlign valign,
    int32_t single_line_ellipsis
) {
    if (!g || !g->dc || !g->solid_brush || !utf8 || len == 0 || (argb >> 24) == 0) return;
    IDWriteTextFormat *fmt = get_cached_format(g, font_kind, font_size, align, valign, single_line_ellipsis);
    if (!fmt) return;

    wchar_t wbuf[2048];
    int wlen = utf8_to_wide(utf8, len, wbuf, 2048);
    if (wlen <= 0) return;

    D2D1_COLOR_F col = argb_to_d2d(argb);
    g->solid_brush->SetColor(&col);
    D2D1_RECT_F rc = { x, y, x + w, y + h };
    g->dc->DrawText(
        wbuf, (UINT32)wlen, fmt, &rc, g->solid_brush,
        D2D1_DRAW_TEXT_OPTIONS_CLIP,
        DWRITE_MEASURING_MODE_NATURAL);
}

extern "C" GH_GFX_API GhTextMetrics gh_gfx_measure_text(
    GhGfx *g,
    const char *utf8, size_t len,
    GhFontKind font_kind, float font_size,
    float max_w, float max_h,
    int32_t single_line
) {
    GhTextMetrics out = { 0.0f, 0.0f };
    if (!g || !g->dwrite || !utf8 || len == 0) return out;
    IDWriteTextFormat *fmt = get_cached_format(g, font_kind, font_size, GH_ALIGN_LEFT, GH_VALIGN_TOP, single_line);
    if (!fmt) return out;

    wchar_t wbuf[2048];
    int wlen = utf8_to_wide(utf8, len, wbuf, 2048);
    if (wlen <= 0) return out;

    IDWriteTextLayout *layout = nullptr;
    if (SUCCEEDED(g->dwrite->CreateTextLayout(wbuf, (UINT32)wlen, fmt, max_w, max_h, &layout)) && layout) {
        DWRITE_TEXT_METRICS tm;
        if (SUCCEEDED(layout->GetMetrics(&tm))) {
            out.width = tm.widthIncludingTrailingWhitespace;
            out.height = tm.height;
        }
        layout->Release();
    }
    return out;
}

/* ── WIC Image Decoding -> ID2D1Bitmap1 ─────────────────────────────────── */

static GhBitmap *wrap_d2d_bitmap(GhGfx *g, ID2D1Bitmap1 *bmp) {
    if (!g || !g->dc || !bmp) return nullptr;
    GhBitmap *out = (GhBitmap *)calloc(1, sizeof(GhBitmap));
    if (!out) {
        bmp->Release();
        return nullptr;
    }
    D2D1_SIZE_F sz = bmp->GetSize();
    out->bmp = bmp;
    out->width = sz.width;
    out->height = sz.height;

    D2D1_BITMAP_BRUSH_PROPERTIES1 bbp;
    bbp.extendModeX = D2D1_EXTEND_MODE_CLAMP;
    bbp.extendModeY = D2D1_EXTEND_MODE_CLAMP;
    bbp.interpolationMode = D2D1_INTERPOLATION_MODE_LINEAR;
    g->dc->CreateBitmapBrush(bmp, &bbp, nullptr, &out->brush);
    return out;
}

extern "C" GH_GFX_API GhBitmap *gh_gfx_begin_offscreen(GhGfx *g, uint32_t width, uint32_t height) {
    if (!g || !g->dc || g->in_frame || g->in_offscreen || width == 0 || height == 0) return nullptr;

    D2D1_BITMAP_PROPERTIES1 bp;
    memset(&bp, 0, sizeof(bp));
    bp.pixelFormat.format = DXGI_FORMAT_B8G8R8A8_UNORM;
    bp.pixelFormat.alphaMode = D2D1_ALPHA_MODE_PREMULTIPLIED;
    bp.dpiX = 96.0f;
    bp.dpiY = 96.0f;
    bp.bitmapOptions = D2D1_BITMAP_OPTIONS_TARGET;

    ID2D1Bitmap1 *bmp = nullptr;
    D2D1_SIZE_U sz = { width, height };
    if (FAILED(g->dc->CreateBitmap(sz, nullptr, 0, &bp, &bmp)) || !bmp) return nullptr;

    GhBitmap *out = wrap_d2d_bitmap(g, bmp);
    if (!out) return nullptr;

    g->dc->SetTarget(out->bmp);
    g->dc->SetDpi(96.0f, 96.0f);
    g->dc->BeginDraw();
    D2D1_MATRIX_3X2_F ident = { 1.0f, 0.0f, 0.0f, 1.0f, 0.0f, 0.0f };
    g->dc->SetTransform(&ident);
    D2D1_COLOR_F zero = { 0.0f, 0.0f, 0.0f, 0.0f };
    g->dc->Clear(&zero);
    g->in_offscreen = 1;
    return out;
}

extern "C" GH_GFX_API int32_t gh_gfx_end_offscreen(GhGfx *g) {
    if (!g || !g->dc || !g->in_offscreen) return 0;
    g->in_offscreen = 0;
    HRESULT hr = g->dc->EndDraw();
    g->dc->SetTarget(g->target_bmp);
    g->dc->SetDpi(g->dpi, g->dpi);
    return SUCCEEDED(hr) ? 1 : 0;
}

static uint32_t hsv_to_argb(float h, float s, float v) {
    while (h < 0.0f) h += 360.0f;
    while (h >= 360.0f) h -= 360.0f;
    if (s < 0.0f) s = 0.0f; if (s > 1.0f) s = 1.0f;
    if (v < 0.0f) v = 0.0f; if (v > 1.0f) v = 1.0f;
    float c = v * s;
    float x = c * (1.0f - fabsf(fmodf(h / 60.0f, 2.0f) - 1.0f));
    float m = v - c;
    float r = 0, gr = 0, b = 0;
    if (h < 60.0f)       { r = c; gr = x; b = 0; }
    else if (h < 120.0f) { r = x; gr = c; b = 0; }
    else if (h < 180.0f) { r = 0; gr = c; b = x; }
    else if (h < 240.0f) { r = 0; gr = x; b = c; }
    else if (h < 300.0f) { r = x; gr = 0; b = c; }
    else                 { r = c; gr = 0; b = x; }
    uint32_t ri = (uint32_t)((r + m) * 255.0f + 0.5f);
    uint32_t gi = (uint32_t)((gr + m) * 255.0f + 0.5f);
    uint32_t bi = (uint32_t)((b + m) * 255.0f + 0.5f);
    if (ri > 255) ri = 255; if (gi > 255) gi = 255; if (bi > 255) bi = 255;
    return 0xFF000000u | (ri << 16) | (gi << 8) | bi;
}

static void rgb_to_hsv(float r, float g, float b, float *h, float *s, float *v) {
    float mx = r > g ? (r > b ? r : b) : (g > b ? g : b);
    float mn = r < g ? (r < b ? r : b) : (g < b ? g : b);
    float d = mx - mn;
    *v = mx;
    *s = (mx > 0.0001f) ? (d / mx) : 0.0f;
    if (d <= 0.0001f) { *h = 215.0f; return; }
    if (mx == r)      *h = 60.0f * fmodf((g - b) / d, 6.0f);
    else if (mx == g) *h = 60.0f * (((b - r) / d) + 2.0f);
    else              *h = 60.0f * (((r - g) / d) + 4.0f);
    if (*h < 0.0f) *h += 360.0f;
}

static void extract_palette_from_wic(IWICImagingFactory *wic, IWICBitmapSource *src, uint32_t out_pal[6]) {
    /* Defaults in case image is pure monochrome */
    out_pal[0] = 0xFF1A6EE8; /* accent */
    out_pal[1] = 0xFF2B7FFF; /* accent_hover */
    out_pal[2] = 0xFF70CCFF; /* accent_light */
    out_pal[3] = 0xFF1D6CE0; /* ambient_a */
    out_pal[4] = 0xFF7A2E68; /* ambient_b */
    out_pal[5] = 0xFF0A1426; /* ambient_c */
    if (!wic || !src) return;

    IWICBitmapScaler *scaler = nullptr;
    if (FAILED(wic->CreateBitmapScaler(&scaler)) || !scaler) return;
    const UINT SW = 16, SH = 9;
    HRESULT hr = scaler->Initialize(src, SW, SH, WICBitmapInterpolationModeLinear);
    uint8_t px[SW * SH * 4];
    if (SUCCEEDED(hr)) {
        hr = scaler->CopyPixels(nullptr, SW * 4, sizeof(px), px);
    }
    scaler->Release();
    if (FAILED(hr)) return;

    /* 12-bin vibrant hue histogram to find primary & complementary secondary hues */
    float bin_w[12];
    float bin_h[12];
    float bin_s[12];
    memset(bin_w, 0, sizeof(bin_w));
    memset(bin_h, 0, sizeof(bin_h));
    memset(bin_s, 0, sizeof(bin_s));

    for (UINT i = 0; i < SW * SH; ++i) {
        float b = (float)px[i * 4 + 0] / 255.0f;
        float g = (float)px[i * 4 + 1] / 255.0f;
        float r = (float)px[i * 4 + 2] / 255.0f;
        float h, s, v;
        rgb_to_hsv(r, g, b, &h, &s, &v);
        if (s < 0.14f || v < 0.14f) continue;
        float weight = s * (0.4f + 0.6f * v);
        int bin = ((int)(h / 30.0f)) % 12;
        if (bin < 0) bin += 12;
        bin_w[bin] += weight;
        bin_h[bin] += h * weight;
        bin_s[bin] += s * weight;
    }

    int best1 = -1, best2 = -1;
    for (int i = 0; i < 12; ++i) {
        if (bin_w[i] > 0.05f && (best1 < 0 || bin_w[i] > bin_w[best1])) best1 = i;
    }
    if (best1 < 0) return;
    float h1 = bin_h[best1] / bin_w[best1];
    float s1 = bin_s[best1] / bin_w[best1];

    for (int i = 0; i < 12; ++i) {
        if (i == best1) continue;
        int dist = abs(i - best1);
        if (dist > 6) dist = 12 - dist;
        if (dist < 2) continue;
        if (bin_w[i] > 0.05f && (best2 < 0 || bin_w[i] > bin_w[best2])) best2 = i;
    }
    float h2 = (best2 >= 0) ? (bin_h[best2] / bin_w[best2]) : fmodf(h1 + 42.0f, 360.0f);

    /* Clamp saturation & value for crisp Fluent 2 dark-mode button contrast & luminous text accent */
    float acc_s = s1 < 0.52f ? 0.52f : (s1 > 0.84f ? 0.84f : s1);
    float acc_v = 0.72f;
    if (h1 >= 42.0f && h1 <= 165.0f) acc_v = 0.60f; /* keep greens/yellows rich for crisp white CTA text */

    out_pal[0] = hsv_to_argb(h1, acc_s, acc_v);                 /* accent */
    out_pal[1] = hsv_to_argb(h1, acc_s, acc_v + 0.10f);         /* accent_hover */
    out_pal[2] = hsv_to_argb(h1, acc_s * 0.62f, 0.98f);         /* accent_light */
    out_pal[3] = hsv_to_argb(h1, acc_s * 0.90f, 0.80f);         /* ambient_a */
    out_pal[4] = hsv_to_argb(h2, 0.68f, 0.72f);                 /* ambient_b */
    out_pal[5] = hsv_to_argb(h1, 0.55f, 0.15f);                 /* ambient_c */
}

extern "C" GH_GFX_API GhBitmap *gh_gfx_decode_bitmap_file_with_palette(GhGfx *g, const char *path_utf8, uint32_t out_palette_6[6]) {
    if (!g || !g->wic || !g->dc || !path_utf8 || path_utf8[0] == '\0') return nullptr;
    wchar_t wpath[1024];
    if (utf8_to_wide(path_utf8, strlen(path_utf8), wpath, 1024) <= 0) return nullptr;

    IWICBitmapDecoder *decoder = nullptr;
    HRESULT hr = g->wic->CreateDecoderFromFilename(wpath, nullptr, GENERIC_READ, WICDecodeMetadataCacheOnLoad, &decoder);
    if (FAILED(hr) || !decoder) return nullptr;

    IWICBitmapFrameDecode *frame = nullptr;
    hr = decoder->GetFrame(0, &frame);
    decoder->Release();
    if (FAILED(hr) || !frame) return nullptr;

    IWICFormatConverter *conv = nullptr;
    hr = g->wic->CreateFormatConverter(&conv);
    if (SUCCEEDED(hr) && conv) {
        hr = conv->Initialize(frame, GH_WIC_32BPP_PBGRA, WICBitmapDitherTypeNone, nullptr, 0.0, WICBitmapPaletteTypeMedianCut);
    }
    frame->Release();
    if (FAILED(hr) || !conv) {
        safe_release(&conv);
        return nullptr;
    }

    if (out_palette_6) {
        extract_palette_from_wic(g->wic, conv, out_palette_6);
    }

    ID2D1Bitmap1 *bmp = nullptr;
    D2D1_BITMAP_PROPERTIES1 bp;
    memset(&bp, 0, sizeof(bp));
    bp.pixelFormat.format = DXGI_FORMAT_B8G8R8A8_UNORM;
    bp.pixelFormat.alphaMode = D2D1_ALPHA_MODE_PREMULTIPLIED;
    bp.dpiX = 96.0f;
    bp.dpiY = 96.0f;
    hr = g->dc->CreateBitmapFromWicBitmap(conv, &bp, &bmp);
    conv->Release();
    if (FAILED(hr) || !bmp) return nullptr;

    return wrap_d2d_bitmap(g, bmp);
}

extern "C" GH_GFX_API GhBitmap *gh_gfx_decode_bitmap(GhGfx *g, const uint8_t *bytes, size_t len) {
    if (!g || !g->wic || !g->dc || !bytes || len == 0) return nullptr;

    IWICStream *stream = nullptr;
    if (FAILED(g->wic->CreateStream(&stream)) || !stream) return nullptr;
    if (FAILED(stream->InitializeFromMemory((BYTE *)bytes, (DWORD)len))) {
        stream->Release();
        return nullptr;
    }

    IWICBitmapDecoder *decoder = nullptr;
    HRESULT hr = g->wic->CreateDecoderFromStream(stream, nullptr, WICDecodeMetadataCacheOnLoad, &decoder);
    stream->Release();
    if (FAILED(hr) || !decoder) return nullptr;

    IWICBitmapFrameDecode *frame = nullptr;
    hr = decoder->GetFrame(0, &frame);
    decoder->Release();
    if (FAILED(hr) || !frame) return nullptr;

    IWICFormatConverter *conv = nullptr;
    hr = g->wic->CreateFormatConverter(&conv);
    if (SUCCEEDED(hr) && conv) {
        hr = conv->Initialize(frame, GH_WIC_32BPP_PBGRA, WICBitmapDitherTypeNone, nullptr, 0.0, WICBitmapPaletteTypeMedianCut);
    }
    frame->Release();
    if (FAILED(hr) || !conv) {
        safe_release(&conv);
        return nullptr;
    }

    ID2D1Bitmap1 *bmp = nullptr;
    D2D1_BITMAP_PROPERTIES1 bp;
    memset(&bp, 0, sizeof(bp));
    bp.pixelFormat.format = DXGI_FORMAT_B8G8R8A8_UNORM;
    bp.pixelFormat.alphaMode = D2D1_ALPHA_MODE_PREMULTIPLIED;
    bp.dpiX = 96.0f;
    bp.dpiY = 96.0f;
    hr = g->dc->CreateBitmapFromWicBitmap(conv, &bp, &bmp);
    conv->Release();
    if (FAILED(hr) || !bmp) return nullptr;

    return wrap_d2d_bitmap(g, bmp);
}

extern "C" GH_GFX_API void gh_gfx_destroy_bitmap(GhBitmap *bmp) {
    if (!bmp) return;
    safe_release(&bmp->brush);
    safe_release(&bmp->bmp);
    free(bmp);
}

extern "C" GH_GFX_API void gh_gfx_draw_bitmap_cover(GhGfx *g, GhBitmap *bmp, float x, float y, float w, float h, float opacity) {
    if (!g || !g->dc || !bmp || !bmp->bmp || w <= 0.1f || h <= 0.1f || opacity <= 0.001f) return;
    /* Aspect-preserving center-crop (object-fit: cover, anchored slightly upper-center for hero framing) */
    float src_aspect = bmp->width / (bmp->height > 0.0f ? bmp->height : 1.0f);
    float dst_aspect = w / h;
    D2D1_RECT_F src = { 0.0f, 0.0f, bmp->width, bmp->height };
    if (src_aspect > dst_aspect) {
        float crop_w = bmp->height * dst_aspect;
        float ox = (bmp->width - crop_w) * 0.5f;
        src.left = ox;
        src.right = ox + crop_w;
    } else {
        float crop_h = bmp->width / dst_aspect;
        float oy = (bmp->height - crop_h) * 0.42f;
        src.top = oy;
        src.bottom = oy + crop_h;
    }
    D2D1_RECT_F dst = { x, y, x + w, y + h };
    g->dc->DrawBitmap(bmp->bmp, &dst, opacity, D2D1_INTERPOLATION_MODE_LINEAR, &src, nullptr);
}

extern "C" GH_GFX_API void gh_gfx_draw_bitmap_stretch(GhGfx *g, GhBitmap *bmp, float x, float y, float w, float h, float opacity) {
    if (!g || !g->dc || !bmp || !bmp->bmp || w <= 0.1f || h <= 0.1f || opacity <= 0.001f) return;
    D2D1_RECT_F dst = { x, y, x + w, y + h };
    g->dc->DrawBitmap(bmp->bmp, &dst, opacity, D2D1_INTERPOLATION_MODE_LINEAR, nullptr, nullptr);
}

extern "C" GH_GFX_API void gh_gfx_fill_rounded_bitmap_cover(
    GhGfx *g, GhBitmap *bmp,
    float x, float y, float w, float h, float r,
    float zoom, float offset_x, float offset_y, float opacity
) {
    if (!g || !g->dc || !bmp || !bmp->brush || bmp->width <= 0.1f || bmp->height <= 0.1f || w <= 0.1f || h <= 0.1f || opacity <= 0.001f) return;
    if (zoom < 1.0f) zoom = 1.0f;

    /* Compute exact cover scale + parallax transform — ZERO PushLayer needed! */
    float scale_x = (w * zoom) / bmp->width;
    float scale_y = (h * zoom) / bmp->height;
    float s = scale_x > scale_y ? scale_x : scale_y;
    float drawn_w = bmp->width * s;
    float drawn_h = bmp->height * s;
    float max_ox = (drawn_w - w) * 0.5f;
    float max_oy = (drawn_h - h) * 0.44f;
    if (offset_x > max_ox) offset_x = max_ox;
    if (offset_x < -max_ox) offset_x = -max_ox;
    if (offset_y > max_oy) offset_y = max_oy;
    if (offset_y < -max_oy) offset_y = -max_oy;
    float dx = x + (w - drawn_w) * 0.5f + offset_x;
    float dy = y + (h - drawn_h) * 0.44f + offset_y;

    D2D1_MATRIX_3X2_F xf = { s, 0.0f, 0.0f, s, dx, dy };
    bmp->brush->SetTransform(&xf);
    bmp->brush->SetOpacity(opacity);

    if (r > 0.25f) {
        D2D1_ROUNDED_RECT rr = { { x, y, x + w, y + h }, r, r };
        g->dc->FillRoundedRectangle(&rr, bmp->brush);
    } else {
        D2D1_RECT_F rc = { x, y, x + w, y + h };
        g->dc->FillRectangle(&rc, bmp->brush);
    }
}
