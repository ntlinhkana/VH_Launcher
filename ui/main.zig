const std = @import("std");
const lua_host = @import("lua_host.zig");
const core_ffi = @import("core_ffi.zig");
const spring = @import("spring.zig");
const d2d = @import("gfx/d2d.zig");
const state = @import("app_state.zig");
const renderer = @import("renderer.zig");

// ── Minimal Win32 FFI Declarations (Zig 0.17.1 independent) ───────────────

const HWND = ?*anyopaque;
const HINSTANCE = ?*anyopaque;
const HICON = ?*anyopaque;
const HCURSOR = ?*anyopaque;
const HBRUSH = ?*anyopaque;
const HMENU = ?*anyopaque;
const HMONITOR = ?*anyopaque;
const HANDLE = ?*anyopaque;
const WPARAM = usize;
const LPARAM = isize;
const LRESULT = isize;
const BOOL = i32;
const UINT = u32;
const DWORD = u32;
const LONG = i32;
const WORD = u16;
const ATOM = u16;
const WNDPROC = *const fn (HWND, UINT, WPARAM, LPARAM) callconv(.winapi) LRESULT;

const POINT = extern struct { x: LONG, y: LONG };
const RECT = extern struct { left: LONG, top: LONG, right: LONG, bottom: LONG };
const MINMAXINFO = extern struct {
    ptReserved: POINT,
    ptMaxSize: POINT,
    ptMaxPosition: POINT,
    ptMinTrackSize: POINT,
    ptMaxTrackSize: POINT,
};
const NCCALCSIZE_PARAMS = extern struct {
    rgrc: [3]RECT,
    lppos: ?*anyopaque,
};
const MONITORINFO = extern struct {
    cbSize: DWORD,
    rcMonitor: RECT,
    rcWork: RECT,
    dwFlags: DWORD,
};
const MSG = extern struct {
    hwnd: HWND,
    message: UINT,
    wParam: WPARAM,
    lParam: LPARAM,
    time: DWORD,
    pt: POINT,
    lPrivate: DWORD,
};
const WNDCLASSEXW = extern struct {
    cbSize: UINT,
    style: UINT,
    lpfnWndProc: WNDPROC,
    cbClsExtra: i32,
    cbWndExtra: i32,
    hInstance: HINSTANCE,
    hIcon: HICON,
    hCursor: HCURSOR,
    hbrBackground: HBRUSH,
    lpszMenuName: ?[*:0]const u16,
    lpszClassName: [*:0]const u16,
    hIconSm: HICON,
};
const TRACKMOUSEEVENT = extern struct {
    cbSize: DWORD,
    dwFlags: DWORD,
    hwndTrack: HWND,
    dwHoverTime: DWORD,
};
const PAINTSTRUCT = extern struct {
    hdc: ?*anyopaque,
    fErase: BOOL,
    rcPaint: RECT,
    fRestore: BOOL,
    fIncUpdate: BOOL,
    rgbReserved: [32]u8,
};

extern "kernel32" fn GetModuleHandleW(lpModuleName: ?[*:0]const u16) callconv(.winapi) HINSTANCE;
extern "kernel32" fn QueryPerformanceCounter(lpPerformanceCount: *i64) callconv(.winapi) BOOL;
extern "kernel32" fn QueryPerformanceFrequency(lpFrequency: *i64) callconv(.winapi) BOOL;
extern "kernel32" fn GetCommandLineW() callconv(.winapi) [*:0]const u16;
extern "kernel32" fn GetStdHandle(nStdHandle: DWORD) callconv(.winapi) HANDLE;
extern "kernel32" fn WriteFile(hFile: HANDLE, lpBuffer: [*]const u8, nNumberOfBytesToWrite: DWORD, lpNumberOfBytesWritten: ?*DWORD, lpOverlapped: ?*anyopaque) callconv(.winapi) BOOL;

extern "ole32" fn CoInitializeEx(pvReserved: ?*anyopaque, dwCoInit: DWORD) callconv(.winapi) i32;
extern "ole32" fn CoUninitialize() callconv(.winapi) void;

extern "user32" fn RegisterClassExW(lpWndClass: *const WNDCLASSEXW) callconv(.winapi) ATOM;
extern "user32" fn CreateWindowExW(
    dwExStyle: DWORD,
    lpClassName: [*:0]const u16,
    lpWindowName: [*:0]const u16,
    dwStyle: DWORD,
    X: i32,
    Y: i32,
    nWidth: i32,
    nHeight: i32,
    hWndParent: HWND,
    hMenu: HMENU,
    hInstance: HINSTANCE,
    lpParam: ?*anyopaque,
) callconv(.winapi) HWND;
extern "user32" fn DestroyWindow(hWnd: HWND) callconv(.winapi) BOOL;
extern "user32" fn ShowWindow(hWnd: HWND, nCmdShow: i32) callconv(.winapi) BOOL;
extern "user32" fn UpdateWindow(hWnd: HWND) callconv(.winapi) BOOL;
extern "user32" fn DefWindowProcW(hWnd: HWND, Msg: UINT, wParam: WPARAM, lParam: LPARAM) callconv(.winapi) LRESULT;
extern "user32" fn GetMessageW(lpMsg: *MSG, hWnd: HWND, wMsgFilterMin: UINT, wMsgFilterMax: UINT) callconv(.winapi) BOOL;
extern "user32" fn PeekMessageW(lpMsg: *MSG, hWnd: HWND, wMsgFilterMin: UINT, wMsgFilterMax: UINT, wRemoveMsg: UINT) callconv(.winapi) BOOL;
extern "user32" fn TranslateMessage(lpMsg: *const MSG) callconv(.winapi) BOOL;
extern "user32" fn DispatchMessageW(lpMsg: *const MSG) callconv(.winapi) LRESULT;
extern "user32" fn PostQuitMessage(nExitCode: i32) callconv(.winapi) void;
extern "user32" fn PostMessageW(hWnd: HWND, Msg: UINT, wParam: WPARAM, lParam: LPARAM) callconv(.winapi) BOOL;
extern "user32" fn GetClientRect(hWnd: HWND, lpRect: *RECT) callconv(.winapi) BOOL;
extern "user32" fn GetWindowRect(hWnd: HWND, lpRect: *RECT) callconv(.winapi) BOOL;
extern "user32" fn SetWindowPos(hWnd: HWND, hWndInsertAfter: HWND, X: i32, Y: i32, cx: i32, cy: i32, uFlags: UINT) callconv(.winapi) BOOL;
extern "user32" fn IsZoomed(hWnd: HWND) callconv(.winapi) BOOL;
extern "user32" fn MonitorFromWindow(hWnd: HWND, dwFlags: DWORD) callconv(.winapi) HMONITOR;
extern "user32" fn GetMonitorInfoW(hMonitor: HMONITOR, lpmi: *MONITORINFO) callconv(.winapi) BOOL;
extern "user32" fn GetSystemMetrics(nIndex: i32) callconv(.winapi) i32;
extern "user32" fn LoadIconW(hInstance: HINSTANCE, lpIconName: usize) callconv(.winapi) HICON;
extern "user32" fn LoadCursorW(hInstance: HINSTANCE, lpCursorName: usize) callconv(.winapi) HCURSOR;
extern "user32" fn SetCursor(hCursor: HCURSOR) callconv(.winapi) HCURSOR;
extern "user32" fn SetCapture(hWnd: HWND) callconv(.winapi) HWND;
extern "user32" fn ReleaseCapture() callconv(.winapi) BOOL;
extern "user32" fn TrackMouseEvent(lpEventTrack: *TRACKMOUSEEVENT) callconv(.winapi) BOOL;
extern "user32" fn SetTimer(hWnd: HWND, nIDEvent: usize, uElapse: UINT, lpTimerFunc: ?*anyopaque) callconv(.winapi) usize;
extern "user32" fn KillTimer(hWnd: HWND, uIDEvent: usize) callconv(.winapi) BOOL;
extern "user32" fn BeginPaint(hWnd: HWND, lpPaint: *PAINTSTRUCT) callconv(.winapi) ?*anyopaque;
extern "user32" fn EndPaint(hWnd: HWND, lpPaint: *const PAINTSTRUCT) callconv(.winapi) BOOL;
extern "user32" fn SetWindowLongPtrW(hWnd: HWND, nIndex: i32, dwNewLong: isize) callconv(.winapi) isize;
extern "user32" fn GetWindowLongPtrW(hWnd: HWND, nIndex: i32) callconv(.winapi) isize;
extern "user32" fn InvalidateRect(hWnd: HWND, lpRect: ?*const RECT, bErase: BOOL) callconv(.winapi) BOOL;

// Win32 Constants
const COINIT_APARTMENTTHREADED: DWORD = 0x2;
const CS_HREDRAW: UINT = 0x0002;
const CS_VREDRAW: UINT = 0x0001;
const CS_DBLCLKS: UINT = 0x0008;
const WS_OVERLAPPEDWINDOW: DWORD = 0x00CF0000;
const WS_EX_NOREDIRECTIONBITMAP: DWORD = 0x00200000;
const SW_SHOW: i32 = 5;
const SW_MINIMIZE: i32 = 6;
const SW_MAXIMIZE: i32 = 3;
const SW_RESTORE: i32 = 9;
const SWP_FRAMECHANGED: UINT = 0x0020;
const SWP_NOZORDER: UINT = 0x0004;
const SWP_NOACTIVATE: UINT = 0x0010;
const SWP_NOMOVE: UINT = 0x0002;
const SWP_NOSIZE: UINT = 0x0001;
const MONITOR_DEFAULTTONEAREST: DWORD = 2;
const GWLP_USERDATA: i32 = -21;
const IDC_ARROW: usize = 32512;
const IDC_HAND: usize = 32649;
const TME_LEAVE: DWORD = 0x00000002;
const SM_CXSCREEN: i32 = 0;
const SM_CYSCREEN: i32 = 1;
const STD_OUTPUT_HANDLE: DWORD = 0xFFFFFFF5;

const WM_DESTROY: UINT = 0x0002;
const WM_SIZE: UINT = 0x0005;
const WM_PAINT: UINT = 0x000F;
const WM_CLOSE: UINT = 0x0010;
const WM_QUIT: UINT = 0x0012;
const WM_ERASEBKGND: UINT = 0x0014;
const WM_SETTINGCHANGE: UINT = 0x001A;
const WM_SETCURSOR: UINT = 0x0020;
const WM_GETMINMAXINFO: UINT = 0x0024;
const WM_NCCALCSIZE: UINT = 0x0083;
const WM_NCHITTEST: UINT = 0x0084;
const WM_NCPAINT: UINT = 0x0085;
const WM_NCACTIVATE: UINT = 0x0086;
const WM_KEYDOWN: UINT = 0x0100;
const WM_TIMER: UINT = 0x0113;
const WM_MOUSEMOVE: UINT = 0x0200;
const WM_LBUTTONDOWN: UINT = 0x0201;
const WM_LBUTTONUP: UINT = 0x0202;
const WM_MOUSEWHEEL: UINT = 0x020A;
const WM_MOUSEHWHEEL: UINT = 0x020E;
const WM_CAPTURECHANGED: UINT = 0x0215;
const WM_MOUSELEAVE: UINT = 0x02A3;
const WM_DPICHANGED: UINT = 0x02E0;
const WM_DWMCOMPOSITIONCHANGED: UINT = 0x031E;
const PM_REMOVE: UINT = 0x0001;

const HTCLIENT: LRESULT = 1;
const HTCAPTION: LRESULT = 2;
const HTLEFT: LRESULT = 10;
const HTRIGHT: LRESULT = 11;
const HTTOP: LRESULT = 12;
const HTTOPLEFT: LRESULT = 13;
const HTTOPRIGHT: LRESULT = 14;
const HTBOTTOM: LRESULT = 15;
const HTBOTTOMLEFT: LRESULT = 16;
const HTBOTTOMRIGHT: LRESULT = 17;

const VK_RETURN: WPARAM = 0x0D;
const VK_ESCAPE: WPARAM = 0x1B;
const VK_SPACE: WPARAM = 0x20;
const VK_LEFT: WPARAM = 0x25;
const VK_RIGHT: WPARAM = 0x27;
const VK_F5: WPARAM = 0x74;
const VK_F8: WPARAM = 0x77;
const VK_F9: WPARAM = 0x78;

const TIMER_ANIM: usize = 1;
const TIMER_THEME_WATCH: usize = 2;

const THEME_PATHS = [_][*:0]const u8{
    "themes\\fluent_dark.lua",
    "..\\..\\themes\\fluent_dark.lua",
    "native\\themes\\fluent_dark.lua",
};

const ShellCtx = struct {
    hwnd: HWND = null,
    gfx: ?d2d.Gfx = null,
    lua: lua_host.LuaHost,
    core: ?core_ffi.CoreApi = null,
    app: state.AppState,
    cursor_arrow: HCURSOR = null,
    cursor_hand: HCURSOR = null,
    qpc_freq: i64 = 1,
    last_qpc: i64 = 0,
    drag_last_qpc: i64 = 0,
    anim_running: bool = false,
    needs_redraw: bool = false,
    tracking_mouse: bool = false,
    theme_path: ?[*:0]const u8 = null,
    theme_mtime: u64 = 0,

    fn nowSec(self: *const ShellCtx) f64 {
        var c: i64 = 0;
        _ = QueryPerformanceCounter(&c);
        return @as(f64, @floatFromInt(c)) / @as(f64, @floatFromInt(self.qpc_freq));
    }

    fn requestRedraw(self: *ShellCtx) void {
        self.needs_redraw = true;
    }

    fn ensureAnimRunning(self: *ShellCtx) void {
        self.needs_redraw = true;
        if (self.anim_running) return;
        _ = QueryPerformanceCounter(&self.last_qpc);
        self.anim_running = true;
    }

    fn stopAnim(self: *ShellCtx) void {
        self.anim_running = false;
    }

    fn paintNow(self: *ShellCtx) void {
        if (self.gfx) |*g| {
            renderer.render(g, &self.app);
        }
    }

    fn applyBackdrop(self: *ShellCtx) void {
        if (self.hwnd == null) return;
        self.app.mica_active = d2d.winApplyBackdrop(self.hwnd, self.app.mica_requested);
    }

    fn reloadLuaTheme(self: *ShellCtx, notify: bool) void {
        var buf: [65536]u8 = undefined;
        var loaded = false;
        if (self.theme_path) |p| {
            if (d2d.winReadFile(p, &buf)) |src| {
                if (self.lua.evalThemeSource(src, "@fluent_dark.lua")) |toks| {
                    self.app.tokens = toks;
                    self.theme_mtime = d2d.winFileMtime(p);
                    loaded = true;
                } else |_| {
                    if (notify) self.app.showToast("Lỗi cú pháp fluent_dark.lua — giữ nguyên chủ đề hiện tại.");
                    return;
                }
            }
        }
        if (!loaded) {
            const embedded = @embedFile("fluent_dark.lua");
            if (self.lua.evalThemeSource(embedded, "@fluent_dark.lua")) |toks| {
                self.app.tokens = toks;
                loaded = true;
            } else |_| {}
        }
        if (loaded and notify) {
            self.app.showToast("Đã nạp lại chủ đề Lua 5.5.1 (fluent_dark.lua).");
            self.ensureAnimRunning();
        }
        self.paintNow();
    }

    fn detectThemeFile(self: *ShellCtx) void {
        for (THEME_PATHS) |p| {
            const mt = d2d.winFileMtime(p);
            if (mt != 0) {
                self.theme_path = p;
                self.theme_mtime = mt;
                return;
            }
        }
    }

    fn dispatchClick(self: *ShellCtx, hit: state.HitTarget) void {
        const idx = self.app.nearestIndex();
        switch (hit.kind) {
            .none => {},
            .title_settings => {
                self.app.openSettings();
                self.ensureAnimRunning();
            },
            .caption_min => {
                _ = ShowWindow(self.hwnd, SW_MINIMIZE);
            },
            .caption_max => {
                _ = ShowWindow(self.hwnd, if (IsZoomed(self.hwnd) != 0) SW_RESTORE else SW_MAXIMIZE);
            },
            .caption_close => {
                _ = PostMessageW(self.hwnd, WM_CLOSE, 0, 0);
            },
            .chevron_left => {
                self.app.stepCarousel(-1);
                self.ensureAnimRunning();
            },
            .chevron_right => {
                self.app.stepCarousel(1);
                self.ensureAnimRunning();
            },
            .card => {
                if (hit.index == idx) {
                    self.app.openDetail(hit.index);
                } else {
                    self.app.focusGameIndex(hit.index);
                }
                self.ensureAnimRunning();
            },
            .home_primary_cta => {
                const g = &state.sample_games[idx];
                if (g.release_state == .coming_soon) return;
                if (self.app.scenarios[idx] == .installed) {
                    var msg_buf: [128]u8 = undefined;
                    const msg = std.fmt.bufPrint(&msg_buf, "Đang khởi động {s}...", .{g.short_title}) catch "Đang khởi động...";
                    self.app.showToast(msg);
                    self.app.openDetail(idx);
                } else {
                    self.app.scenarios[idx] = .installing;
                    self.app.install_progress = 0.08;
                    self.app.openDetail(idx);
                }
                self.ensureAnimRunning();
            },
            .home_detail_btn => {
                self.app.openDetail(idx);
                self.ensureAnimRunning();
            },
            .detail_back => {
                self.app.closeDetailToHome();
                self.ensureAnimRunning();
            },
            .settings_back => {
                self.app.closeSettings();
                self.ensureAnimRunning();
            },
            .detail_primary_cta => {
                const g = &state.sample_games[idx];
                if (g.release_state == .coming_soon) return;
                if (self.app.scenarios[idx] == .installed) {
                    var msg_buf: [128]u8 = undefined;
                    const msg = std.fmt.bufPrint(&msg_buf, "Đang khởi động {s}...", .{g.short_title}) catch "Đang khởi động...";
                    self.app.showToast(msg);
                } else {
                    self.app.scenarios[idx] = .installing;
                    self.app.install_progress = 0.08;
                }
                self.ensureAnimRunning();
            },
            .detail_steam_btn => {
                const g = &state.sample_games[idx];
                if (g.steam_id) |sid| {
                    var msg_buf: [128]u8 = undefined;
                    const msg = std.fmt.bufPrint(&msg_buf, "Mở qua Steam (AppID {s})", .{sid}) catch "Mở qua Steam";
                    self.app.showToast(msg);
                    self.ensureAnimRunning();
                }
            },
            .detail_uninstall_btn => {
                self.app.scenarios[idx] = .idle;
                self.app.showToast("Đã gỡ bản Việt hóa và khôi phục tệp gốc từ bản sao lưu.");
                self.ensureAnimRunning();
            },
            .detail_exe_picker => {
                var picked_buf: [512]u8 = undefined;
                if (d2d.winPickExeDialog(self.hwnd, &picked_buf)) |picked| {
                    self.app.setExeOverride(idx, picked);
                    self.app.showToast("Đã cập nhật đường dẫn tệp thực thi Unicode.");
                    self.ensureAnimRunning();
                }
            },
            .detail_cancel_install => {
                self.app.scenarios[idx] = .idle;
                self.app.install_progress = 0.0;
                self.app.showToast("Đã hủy cài đặt và hoàn tác 100% tệp gốc.");
                self.ensureAnimRunning();
            },
            .pivot_overview => {
                self.app.pivot_tab = .overview;
                self.app.detail_scroll.target = 0.0;
                self.ensureAnimRunning();
            },
            .pivot_versions => {
                self.app.pivot_tab = .versions;
                self.app.detail_scroll.target = 0.0;
                self.ensureAnimRunning();
            },
            .pivot_history => {
                self.app.pivot_tab = .history;
                self.app.detail_scroll.target = 0.0;
                self.ensureAnimRunning();
            },
            .settings_check_update => {
                self.app.showToast("Bạn đang sử dụng phiên bản mới nhất (v0.1.6).");
                self.ensureAnimRunning();
            },
            .settings_open_releases => {
                _ = d2d.winOpenUrl("https://github.com/hian699/VH_Launcher/releases");
                self.app.showToast("Đang mở trang GitHub Releases trên trình duyệt...");
                self.ensureAnimRunning();
            },
            .settings_toggle_backdrop => {
                self.app.mica_requested = !self.app.mica_requested;
                self.applyBackdrop();
                self.app.showToast(if (self.app.mica_active)
                    "Đã bật nền Windows 11 Mica Alt."
                else
                    "Đã chuyển sang chế độ nền đặc (Windows 10 Fallback).");
                self.ensureAnimRunning();
            },
            .settings_reload_theme => {
                self.reloadLuaTheme(true);
            },
        }
        self.requestRedraw();
    }
};

fn lowordSigned(v: isize) i32 {
    const u: u32 = @truncate(@as(usize, @bitCast(v)));
    const s: i16 = @bitCast(@as(u16, @truncate(u & 0xFFFF)));
    return @intCast(s);
}

fn hiwordSigned(v: isize) i32 {
    const u: u32 = @truncate(@as(usize, @bitCast(v)));
    const s: i16 = @bitCast(@as(u16, @truncate((u >> 16) & 0xFFFF)));
    return @intCast(s);
}

fn wndProc(hwnd: HWND, msg: UINT, wparam: WPARAM, lparam: LPARAM) callconv(.winapi) LRESULT {
    const ptr = GetWindowLongPtrW(hwnd, GWLP_USERDATA);
    const ctx: ?*ShellCtx = if (ptr != 0) @ptrFromInt(@as(usize, @bitCast(ptr))) else null;

    switch (msg) {
        WM_ERASEBKGND => return 1,

        WM_NCPAINT => return 0,

        WM_NCACTIVATE => {
            // Pass lParam = -1 so Windows updates active window state without painting legacy caption buttons
            return DefWindowProcW(hwnd, msg, wparam, -1);
        },

        WM_NCCALCSIZE => {
            if (wparam != 0) {
                if (IsZoomed(hwnd) != 0) {
                    const params: *NCCALCSIZE_PARAMS = @ptrFromInt(@as(usize, @bitCast(lparam)));
                    const mon = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
                    var mi: MONITORINFO = undefined;
                    mi.cbSize = @sizeOf(MONITORINFO);
                    if (GetMonitorInfoW(mon, &mi) != 0) {
                        params.rgrc[0] = mi.rcWork;
                    }
                }
                return 0;
            }
            return DefWindowProcW(hwnd, msg, wparam, lparam);
        },

        WM_GETMINMAXINFO => {
            if (ctx) |c| {
                const mmi: *MINMAXINFO = @ptrFromInt(@as(usize, @bitCast(lparam)));
                const s = c.app.dpi_scale;
                mmi.ptMinTrackSize.x = @intFromFloat(@as(f32, @floatFromInt(c.app.tokens.window_min_width)) * s);
                mmi.ptMinTrackSize.y = @intFromFloat(@as(f32, @floatFromInt(c.app.tokens.window_min_height)) * s);
                return 0;
            }
        },

        WM_NCHITTEST => {
            if (ctx) |c| {
                const sx = lowordSigned(lparam);
                const sy = hiwordSigned(lparam);
                var wr: RECT = undefined;
                _ = GetWindowRect(hwnd, &wr);
                const lx = sx - wr.left;
                const ly = sy - wr.top;
                const ww = wr.right - wr.left;
                const wh = wr.bottom - wr.top;

                const zoomed = IsZoomed(hwnd) != 0;
                const border: i32 = @intFromFloat(@round(7.0 * c.app.dpi_scale));
                if (!zoomed) {
                    const on_left = lx < border;
                    const on_right = lx >= ww - border;
                    const on_top = ly < border;
                    const on_bot = ly >= wh - border;
                    if (on_top and on_left) return HTTOPLEFT;
                    if (on_top and on_right) return HTTOPRIGHT;
                    if (on_bot and on_left) return HTBOTTOMLEFT;
                    if (on_bot and on_right) return HTBOTTOMRIGHT;
                    if (on_left) return HTLEFT;
                    if (on_right) return HTRIGHT;
                    if (on_top) return HTTOP;
                    if (on_bot) return HTBOTTOM;
                }

                const dip_x = @as(f32, @floatFromInt(lx)) / c.app.dpi_scale;
                const dip_y = @as(f32, @floatFromInt(ly)) / c.app.dpi_scale;
                const tb_h: f32 = @floatFromInt(c.app.tokens.titlebar_height);
                if (dip_y < tb_h) {
                    const hit = c.app.hitTest(dip_x, dip_y);
                    if (hit.kind == .none) {
                        return HTCAPTION;
                    }
                }
                return HTCLIENT;
            }
        },

        WM_SETCURSOR => {
            if (ctx) |c| {
                const hit_code = lowordSigned(@bitCast(lparam));
                if (hit_code == HTCLIENT) {
                    const hit = c.app.hitTest(c.app.mouse_x, c.app.mouse_y);
                    const cur = if (hit.kind != .none and hit.hand_cursor) c.cursor_hand else c.cursor_arrow;
                    _ = SetCursor(cur);
                    return 1;
                }
            }
        },

        WM_DPICHANGED => {
            if (ctx) |c| {
                const new_dpi_u16: u16 = @truncate(wparam & 0xFFFF);
                const new_dpi: f32 = @max(96.0, @as(f32, @floatFromInt(new_dpi_u16)));
                c.app.dpi_scale = new_dpi / 96.0;
                const suggested: *const RECT = @ptrFromInt(@as(usize, @bitCast(lparam)));
                _ = SetWindowPos(
                    hwnd,
                    null,
                    suggested.left,
                    suggested.top,
                    suggested.right - suggested.left,
                    suggested.bottom - suggested.top,
                    SWP_NOZORDER | SWP_NOACTIVATE,
                );
                return 0;
            }
        },

        WM_SIZE => {
            if (ctx) |c| {
                const lp_u: usize = @bitCast(lparam);
                const pw: u32 = @truncate(lp_u & 0xFFFF);
                const ph: u32 = @truncate((lp_u >> 16) & 0xFFFF);
                c.app.is_maximized = IsZoomed(hwnd) != 0;
                if (pw > 0 and ph > 0) {
                    c.app.dpi_scale = d2d.winGetDpiScale(hwnd);
                    c.app.dip_w = @as(f32, @floatFromInt(pw)) / c.app.dpi_scale;
                    c.app.dip_h = @as(f32, @floatFromInt(ph)) / c.app.dpi_scale;
                    if (c.gfx) |*g| {
                        _ = g.resize(pw, ph, c.app.dpi_scale * 96.0);
                    }
                    c.paintNow();
                }
                return 0;
            }
        },

        WM_SETTINGCHANGE, WM_DWMCOMPOSITIONCHANGED => {
            if (ctx) |c| {
                c.applyBackdrop();
                c.paintNow();
            }
        },

        WM_MOUSEMOVE => {
            if (ctx) |c| {
                if (!c.tracking_mouse) {
                    var tme = TRACKMOUSEEVENT{
                        .cbSize = @sizeOf(TRACKMOUSEEVENT),
                        .dwFlags = TME_LEAVE,
                        .hwndTrack = hwnd,
                        .dwHoverTime = 0,
                    };
                    _ = TrackMouseEvent(&tme);
                    c.tracking_mouse = true;
                }

                const mx = @as(f32, @floatFromInt(lowordSigned(lparam))) / c.app.dpi_scale;
                const my = @as(f32, @floatFromInt(hiwordSigned(lparam))) / c.app.dpi_scale;
                c.app.mouse_x = mx;
                c.app.mouse_y = my;
                c.app.mouse_inside = true;

                if (c.app.dragging_stage) {
                    const dx = mx - c.app.drag_start_x;
                    if (@abs(dx) > 5.0) c.app.drag_moved = true;
                    const step_dx = mx - c.app.drag_last_x;
                    var now_qpc: i64 = 0;
                    _ = QueryPerformanceCounter(&now_qpc);
                    const dt_drag = std.math.clamp(
                        @as(f32, @floatCast(@as(f64, @floatFromInt(now_qpc - c.drag_last_qpc)) / @as(f64, @floatFromInt(c.qpc_freq)))),
                        0.004,
                        0.05,
                    );
                    c.drag_last_qpc = now_qpc;
                    c.app.drag_last_x = mx;

                    const cards_per_px: f32 = 1.0 / 390.0;
                    c.app.track_spring.value = c.app.drag_start_track - dx * cards_per_px;
                    c.app.track_spring.target = c.app.track_spring.value;
                    const inst_vel = -(step_dx * cards_per_px) / dt_drag;
                    c.app.drag_velocity_cards = c.app.drag_velocity_cards * 0.52 + inst_vel * 0.48;
                    c.requestRedraw();
                    return 0;
                }

                const hit = c.app.hitTest(mx, my);
                const prev_kind = c.app.hover_kind;
                const prev_idx = c.app.hover_index;
                c.app.hover_kind = hit.kind;
                c.app.hover_index = hit.index;

                // Subtle 2D artwork hover parallax on active center poster
                if (c.app.screen == .home and c.app.detail_spring.value < 0.05 and hit.kind == .card and hit.index == c.app.nearestIndex()) {
                    const nx = ((mx - hit.rect.x) / @max(1.0, hit.rect.w) - 0.5) * 2.0;
                    const ny = ((my - hit.rect.y) / @max(1.0, hit.rect.h) - 0.5) * 2.0;
                    c.app.tilt_x_spring.target = -nx * 10.0;
                    c.app.tilt_y_spring.target = -ny * 7.0;
                    c.ensureAnimRunning();
                } else if (c.app.tilt_x_spring.target != 0.0 or c.app.tilt_y_spring.target != 0.0) {
                    c.app.tilt_x_spring.target = 0.0;
                    c.app.tilt_y_spring.target = 0.0;
                    c.ensureAnimRunning();
                }

                if (prev_kind != hit.kind or prev_idx != hit.index) {
                    c.ensureAnimRunning();
                } else if (hit.kind == .card or hit.kind == .chevron_left or hit.kind == .chevron_right or
                    hit.kind == .home_primary_cta or hit.kind == .home_detail_btn or hit.kind == .detail_exe_picker or
                    hit.kind == .detail_back or hit.kind == .settings_back or hit.kind == .detail_primary_cta)
                {
                    // Coalesced redraw at VSync cadence (never blocks WM_MOUSEMOVE!)
                    c.requestRedraw();
                }
                return 0;
            }
        },

        WM_CAPTURECHANGED => {
            if (ctx) |c| {
                if (c.app.dragging_stage) {
                    c.app.dragging_stage = false;
                    c.app.track_spring.target = @round(c.app.track_spring.value);
                    c.ensureAnimRunning();
                }
                return 0;
            }
        },

        WM_MOUSELEAVE => {
            if (ctx) |c| {
                c.tracking_mouse = false;
                c.app.mouse_inside = false;
                c.app.hover_kind = .none;
                c.app.tilt_x_spring.target = 0.0;
                c.app.tilt_y_spring.target = 0.0;
                c.ensureAnimRunning();
                return 0;
            }
        },

        WM_LBUTTONDOWN => {
            if (ctx) |c| {
                const mx = @as(f32, @floatFromInt(lowordSigned(lparam))) / c.app.dpi_scale;
                const my = @as(f32, @floatFromInt(hiwordSigned(lparam))) / c.app.dpi_scale;
                c.app.mouse_x = mx;
                c.app.mouse_y = my;

                const hit = c.app.hitTest(mx, my);
                const tb_h: f32 = @floatFromInt(c.app.tokens.titlebar_height);

                // Allow smooth drag-to-flick anywhere on the Home poster stage
                if (c.app.screen == .home and c.app.detail_spring.value < 0.15 and my > tb_h and
                    (hit.kind == .none or hit.kind == .card))
                {
                    c.app.dragging_stage = true;
                    c.app.drag_moved = false;
                    c.app.drag_start_x = mx;
                    c.app.drag_last_x = mx;
                    c.app.drag_start_track = c.app.track_spring.value;
                    c.app.drag_velocity_cards = 0.0;
                    _ = QueryPerformanceCounter(&c.drag_last_qpc);
                    _ = SetCapture(hwnd);
                    return 0;
                }

                c.dispatchClick(hit);
                return 0;
            }
        },

        WM_LBUTTONUP => {
            if (ctx) |c| {
                if (c.app.dragging_stage) {
                    _ = ReleaseCapture();
                    c.app.dragging_stage = false;
                    const mx = @as(f32, @floatFromInt(lowordSigned(lparam))) / c.app.dpi_scale;
                    const my = @as(f32, @floatFromInt(hiwordSigned(lparam))) / c.app.dpi_scale;
                    if (!c.app.drag_moved) {
                        c.dispatchClick(c.app.hitTest(mx, my));
                    } else {
                        const projected = c.app.track_spring.value + std.math.clamp(c.app.drag_velocity_cards * 0.22, -1.2, 1.2);
                        c.app.track_spring.target = @round(projected);
                        c.app.track_spring.velocity = std.math.clamp(c.app.drag_velocity_cards, -8.0, 8.0);
                        c.ensureAnimRunning();
                    }
                    return 0;
                }
            }
        },

        WM_MOUSEWHEEL => {
            if (ctx) |c| {
                const delta = hiwordSigned(@bitCast(wparam));
                if (c.app.screen == .home and c.app.detail_spring.value < 0.15) {
                    c.app.stepCarousel(if (delta > 0) -1 else 1);
                    c.ensureAnimRunning();
                } else if (c.app.screen == .detail) {
                    c.app.detail_scroll.target = std.math.clamp(
                        c.app.detail_scroll.target - @as(f32, @floatFromInt(delta)) * 0.65,
                        0.0,
                        c.app.detail_max_scroll,
                    );
                    c.ensureAnimRunning();
                }
                return 0;
            }
        },

        WM_MOUSEHWHEEL => {
            if (ctx) |c| {
                const delta = hiwordSigned(@bitCast(wparam));
                if (c.app.screen == .home and c.app.detail_spring.value < 0.15) {
                    c.app.stepCarousel(if (delta > 0) 1 else -1);
                    c.ensureAnimRunning();
                }
                return 0;
            }
        },

        WM_KEYDOWN => {
            if (ctx) |c| {
                switch (wparam) {
                    VK_LEFT => {
                        if (c.app.screen == .home) {
                            c.app.stepCarousel(-1);
                            c.ensureAnimRunning();
                        }
                    },
                    VK_RIGHT => {
                        if (c.app.screen == .home) {
                            c.app.stepCarousel(1);
                            c.ensureAnimRunning();
                        }
                    },
                    VK_RETURN, VK_SPACE => {
                        if (c.app.screen == .home) {
                            c.app.openDetail(c.app.nearestIndex());
                            c.ensureAnimRunning();
                        }
                    },
                    VK_ESCAPE => {
                        if (c.app.screen == .settings) {
                            c.app.closeSettings();
                            c.ensureAnimRunning();
                        } else if (c.app.screen == .detail) {
                            c.app.closeDetailToHome();
                            c.ensureAnimRunning();
                        }
                    },
                    VK_F5 => {
                        c.reloadLuaTheme(true);
                    },
                    VK_F8 => {
                        if (c.app.screen == .detail) {
                            const idx = c.app.nearestIndex();
                            c.app.scenarios[idx] = if (c.app.scenarios[idx] == .rollback_error)
                                (if (state.sample_games[idx].installed_default) .installed else .idle)
                            else
                                .rollback_error;
                            c.paintNow();
                        }
                    },
                    VK_F9 => {
                        c.app.mica_requested = !c.app.mica_requested;
                        c.applyBackdrop();
                        c.app.showToast(if (c.app.mica_active)
                            "Đã bật nền Windows 11 Mica Alt (F9)."
                        else
                            "Đã chuyển sang nền đặc Windows 10 Fallback (F9).");
                        c.ensureAnimRunning();
                    },
                    else => {},
                }
                return 0;
            }
        },

        WM_TIMER => {
            if (ctx) |c| {
                if (wparam == TIMER_THEME_WATCH) {
                    if (c.theme_path) |p| {
                        const mt = d2d.winFileMtime(p);
                        if (mt != 0 and mt != c.theme_mtime) {
                            c.reloadLuaTheme(true);
                        }
                    }
                    return 0;
                }
            }
        },

        WM_PAINT => {
            var ps: PAINTSTRUCT = undefined;
            _ = BeginPaint(hwnd, &ps);
            if (ctx) |c| {
                c.paintNow();
            }
            _ = EndPaint(hwnd, &ps);
            return 0;
        },

        WM_CLOSE => {
            _ = DestroyWindow(hwnd);
            return 0;
        },

        WM_DESTROY => {
            if (ctx) |c| {
                c.stopAnim();
                _ = KillTimer(hwnd, TIMER_THEME_WATCH);
            }
            PostQuitMessage(0);
            return 0;
        },

        else => {},
    }
    return DefWindowProcW(hwnd, msg, wparam, lparam);
}

fn hasCmdFlag(needle_ascii: []const u8) bool {
    const wcmd = GetCommandLineW();
    var i: usize = 0;
    while (wcmd[i] != 0) : (i += 1) {
        var ok = true;
        for (needle_ascii, 0..) |ch, j| {
            if (wcmd[i + j] != @as(u16, ch)) {
                ok = false;
                break;
            }
        }
        if (ok) return true;
    }
    return false;
}

fn writeStdout(msg: []const u8) void {
    const h = GetStdHandle(STD_OUTPUT_HANDLE);
    if (h == null) return;
    var written: DWORD = 0;
    _ = WriteFile(h, msg.ptr, @intCast(msg.len), &written, null);
}

pub fn main() !void {
    d2d.winEnableDpiAwareness();
    _ = CoInitializeEx(null, COINIT_APARTMENTTHREADED);
    defer CoUninitialize();

    const self_test = hasCmdFlag("--self-test");

    var lua = try lua_host.LuaHost.init();
    defer lua.deinit();

    const embedded_theme = @embedFile("fluent_dark.lua");
    const tokens = try lua.evalThemeSource(embedded_theme, "@fluent_dark.lua");

    // Load Free Pascal core DLL (non-fatal fallback string only if absent)
    var core_opt: ?core_ffi.CoreApi = core_ffi.CoreApi.loadDefault() catch null;
    defer if (core_opt) |*c| c.deinit();
    const core_ver: []const u8 = if (core_opt) |*c| c.versionString() else "0.1.6";

    var ctx = ShellCtx{
        .lua = lua,
        .core = core_opt,
        .app = state.AppState.init(tokens, core_ver),
    };
    ctx.app.os_build = d2d.winBuildNumber();
    _ = QueryPerformanceFrequency(&ctx.qpc_freq);
    _ = QueryPerformanceCounter(&ctx.last_qpc);
    ctx.detectThemeFile();
    if (ctx.theme_path != null) {
        ctx.reloadLuaTheme(false);
    }

    const hinst = GetModuleHandleW(null);
    ctx.cursor_arrow = LoadCursorW(null, IDC_ARROW);
    ctx.cursor_hand = LoadCursorW(null, IDC_HAND);

    const class_name = std.unicode.utf8ToUtf16LeStringLiteral("GekkaHimaLauncherNativeWnd");
    const win_title = std.unicode.utf8ToUtf16LeStringLiteral("GekkaHima Launcher");

    var wc = WNDCLASSEXW{
        .cbSize = @sizeOf(WNDCLASSEXW),
        .style = CS_HREDRAW | CS_VREDRAW | CS_DBLCLKS,
        .lpfnWndProc = wndProc,
        .cbClsExtra = 0,
        .cbWndExtra = 0,
        .hInstance = hinst,
        .hIcon = LoadIconW(hinst, 1),
        .hCursor = ctx.cursor_arrow,
        .hbrBackground = null,
        .lpszMenuName = null,
        .lpszClassName = class_name,
        .hIconSm = LoadIconW(hinst, 1),
    };
    _ = RegisterClassExW(&wc);

    // Center initial window on primary monitor scaled by DPI
    const init_scale = d2d.winGetDpiScale(null);
    const init_w: i32 = @intFromFloat(@as(f32, @floatFromInt(ctx.app.tokens.window_width)) * init_scale);
    const init_h: i32 = @intFromFloat(@as(f32, @floatFromInt(ctx.app.tokens.window_height)) * init_scale);
    const scr_w = GetSystemMetrics(SM_CXSCREEN);
    const scr_h = GetSystemMetrics(SM_CYSCREEN);
    const pos_x = @divTrunc(@max(0, scr_w - init_w), 2);
    const pos_y = @divTrunc(@max(0, scr_h - init_h), 2);

    const hwnd = CreateWindowExW(
        WS_EX_NOREDIRECTIONBITMAP,
        class_name,
        win_title,
        WS_OVERLAPPEDWINDOW,
        pos_x,
        pos_y,
        init_w,
        init_h,
        null,
        null,
        hinst,
        null,
    );
    if (hwnd == null) return error.CreateWindowFailed;

    ctx.hwnd = hwnd;
    _ = SetWindowLongPtrW(hwnd, GWLP_USERDATA, @bitCast(@intFromPtr(&ctx)));

    // Apply Win11 Mica Alt + dark mode + rounded corners + frameless frame extension
    ctx.applyBackdrop();
    _ = SetWindowPos(hwnd, null, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_FRAMECHANGED);

    var cr: RECT = undefined;
    _ = GetClientRect(hwnd, &cr);
    const pw: u32 = @intCast(@max(16, cr.right - cr.left));
    const ph: u32 = @intCast(@max(16, cr.bottom - cr.top));
    ctx.app.dpi_scale = d2d.winGetDpiScale(hwnd);
    ctx.app.dip_w = @as(f32, @floatFromInt(pw)) / ctx.app.dpi_scale;
    ctx.app.dip_h = @as(f32, @floatFromInt(ph)) / ctx.app.dpi_scale;

    ctx.gfx = try d2d.Gfx.create(hwnd, pw, ph, ctx.app.dpi_scale * 96.0);
    defer {
        ctx.app.releaseGpuCaches();
        if (ctx.gfx) |*g| g.destroy();
    }

    // Pre-bake GPU cover artworks (1280x720) & soft ambient glows (320x200) ONCE into VRAM!
    if (ctx.gfx) |*g| {
        ctx.app.bakeGpuCaches(g);
    }

    if (self_test) {
        // Automated headless smoke test across Home, Detail, Zoom-Out, and Settings!
        ctx.paintNow();
        ctx.app.openDetail(0);
        for (0..60) |_| {
            _ = ctx.app.tick(1.0 / 60.0);
            ctx.paintNow();
        }
        ctx.app.closeDetailToHome();
        for (0..60) |_| {
            _ = ctx.app.tick(1.0 / 60.0);
            ctx.paintNow();
        }
        ctx.app.openSettings();
        for (0..40) |_| {
            _ = ctx.app.tick(1.0 / 60.0);
            ctx.paintNow();
        }
        var out_buf: [256]u8 = undefined;
        const summary = std.fmt.bufPrint(
            &out_buf,
            "SELF_TEST_OK | OS={d} Mica={} DPI={d:.2} Lua={d:.0} Core={s} Theme='{s}'\n",
            .{
                ctx.app.os_build,
                ctx.app.mica_active,
                ctx.app.dpi_scale,
                ctx.lua.versionNumber(),
                ctx.app.coreVersion(),
                ctx.app.tokens.name(),
            },
        ) catch "SELF_TEST_OK\n";
        writeStdout(summary);
        _ = DestroyWindow(hwnd);
        return;
    }

    // Paint initial crisp frame before showing window (zero white flash!)
    ctx.paintNow();
    _ = ShowWindow(hwnd, SW_SHOW);
    _ = UpdateWindow(hwnd);

    // Lightweight hot-reload file-mtime watcher (only when external fluent_dark.lua exists)
    if (ctx.theme_path != null) {
        _ = SetTimer(hwnd, TIMER_THEME_WATCH, 1200, null);
    }

    // VSync-paced frame loop when animating/dirty; blocks in kernel GetMessageW when idle (0% CPU/GPU!)
    var msg: MSG = undefined;
    while (true) {
        if (ctx.anim_running or ctx.needs_redraw) {
            while (PeekMessageW(&msg, null, 0, 0, PM_REMOVE) != 0) {
                if (msg.message == WM_QUIT) return;
                _ = TranslateMessage(&msg);
                _ = DispatchMessageW(&msg);
            }
            var now: i64 = 0;
            _ = QueryPerformanceCounter(&now);
            const dt: f32 = @floatCast(@as(f64, @floatFromInt(now - ctx.last_qpc)) / @as(f64, @floatFromInt(ctx.qpc_freq)));
            ctx.last_qpc = now;
            if (ctx.anim_running) {
                const more = ctx.app.tick(dt);
                if (!more) ctx.anim_running = false;
            }
            ctx.needs_redraw = false;
            ctx.paintNow();
        } else {
            if (GetMessageW(&msg, null, 0, 0) <= 0) break;
            _ = TranslateMessage(&msg);
            _ = DispatchMessageW(&msg);
        }
    }
}
