const std = @import("std");
const builtin = @import("builtin");
const build_options = @import("build_options");
const lua_host = @import("lua_host.zig");
const core_ffi = @import("core_ffi.zig");
const core_worker = @import("core_worker.zig");
const spring = @import("spring.zig");
const d2d = @import("gfx/d2d.zig");
const state = @import("app_state.zig");
const renderer = @import("renderer.zig");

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
extern "kernel32" fn GetProcAddress(hModule: HINSTANCE, lpProcName: [*:0]const u8) callconv(.winapi) ?*const anyopaque;
extern "kernel32" fn GetModuleFileNameW(hModule: HINSTANCE, lpFilename: [*]u16, nSize: DWORD) callconv(.winapi) DWORD;
extern "kernel32" fn WideCharToMultiByte(cp: UINT, flags: DWORD, wide: [*]const u16, wide_len: i32, out: ?[*]u8, out_cap: i32, def_ch: ?*const u8, used_def: ?*i32) callconv(.winapi) i32;
extern "kernel32" fn CreateMutexW(lpMutexAttributes: ?*anyopaque, bInitialOwner: BOOL, lpName: ?[*:0]const u16) callconv(.winapi) HANDLE;
extern "kernel32" fn CloseHandle(hObject: HANDLE) callconv(.winapi) BOOL;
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
extern "user32" fn GetKeyState(nVirtKey: i32) callconv(.winapi) i16;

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
const LOAD_LIBRARY_SEARCH_APPLICATION_DIR: DWORD = 0x00000200;
const LOAD_LIBRARY_SEARCH_SYSTEM32: DWORD = 0x00000800;
const CP_UTF8: UINT = 65001;

const FnSetDefaultDllDirectories = *const fn (DWORD) callconv(.winapi) BOOL;

fn hardenDllSearchPath() void {
    const k32_name = std.unicode.utf8ToUtf16LeStringLiteral("kernel32.dll");
    const k32 = GetModuleHandleW(k32_name) orelse return;
    const raw = GetProcAddress(k32, "SetDefaultDllDirectories") orelse return;
    const fn_ptr: FnSetDefaultDllDirectories = @ptrCast(@alignCast(raw));
    _ = fn_ptr(LOAD_LIBRARY_SEARCH_APPLICATION_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
}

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

const VK_TAB: WPARAM = 0x09;
const VK_RETURN: WPARAM = 0x0D;
const VK_SHIFT_I32: i32 = 0x10;
const VK_ESCAPE: WPARAM = 0x1B;
const VK_SPACE: WPARAM = 0x20;
const VK_PRIOR: WPARAM = 0x21;
const VK_NEXT: WPARAM = 0x22;
const VK_LEFT: WPARAM = 0x25;
const VK_UP: WPARAM = 0x26;
const VK_RIGHT: WPARAM = 0x27;
const VK_DOWN: WPARAM = 0x28;
const VK_F5: WPARAM = 0x74;
const VK_F9: WPARAM = 0x78;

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
    worker: ?*core_worker.CoreWorker = null,
    app: state.AppState,
    cursor_arrow: HCURSOR = null,
    cursor_hand: HCURSOR = null,
    qpc_freq: i64 = 1,
    last_qpc: i64 = 0,
    anim_running: bool = false,
    needs_redraw: bool = false,
    tracking_mouse: bool = false,
    theme_path: ?[*:0]const u8 = null,
    theme_path_buf: [1024]u8 = @splat(0),
    theme_mtime: u64 = 0,

    fn requestRedraw(self: *ShellCtx) void {
        self.needs_redraw = true;
    }

    fn ensureAnimRunning(self: *ShellCtx) void {
        self.needs_redraw = true;
        if (self.anim_running) return;
        _ = QueryPerformanceCounter(&self.last_qpc);
        self.app.dt_smoother.reset();
        self.anim_running = true;
    }

    fn nowSec(self: *const ShellCtx) f64 {
        var now_qpc: i64 = 0;
        _ = QueryPerformanceCounter(&now_qpc);
        return @as(f64, @floatFromInt(now_qpc)) / @as(f64, @floatFromInt(@max(self.qpc_freq, 1)));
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
        self.requestRedraw();
    }

    fn detectThemeFile(self: *ShellCtx) void {
        var wbuf: [512]u16 = undefined;
        const wlen = GetModuleFileNameW(null, &wbuf, wbuf.len);
        if (wlen > 0 and wlen < wbuf.len) {
            var last_sep: usize = 0;
            for (wbuf[0..wlen], 0..) |ch, idx| {
                if (ch == '\\' or ch == '/') last_sep = idx + 1;
            }
            if (last_sep > 0) {
                const n = WideCharToMultiByte(CP_UTF8, 0, &wbuf, @intCast(last_sep), &self.theme_path_buf, @intCast(self.theme_path_buf.len - 1), null, null);
                const suffix = "themes\\fluent_dark.lua";
                if (n > 0) {
                    const dlen: usize = @intCast(n);
                    if (dlen + suffix.len + 1 <= self.theme_path_buf.len) {
                        @memcpy(self.theme_path_buf[dlen .. dlen + suffix.len], suffix);
                        self.theme_path_buf[dlen + suffix.len] = 0;
                        const candidate: [*:0]const u8 = self.theme_path_buf[0 .. dlen + suffix.len :0];
                        const mt = d2d.winFileMtime(candidate);
                        if (mt != 0) {
                            self.theme_path = candidate;
                            self.theme_mtime = mt;
                            return;
                        }
                    }
                }
            }
        }
        for (THEME_PATHS) |p| {
            const mt = d2d.winFileMtime(p);
            if (mt != 0) {
                self.theme_path = p;
                self.theme_mtime = mt;
                return;
            }
        }
    }

    fn saveUiState(self: *ShellCtx, key: []const u8, val: []const u8) void {
        if (self.worker) |w| {
            var j = core_worker.Job{ .kind = .save_ui_state };
            j.str_a.set(key);
            j.str_b.set(val);
            w.enqueueJob(j);
        }
    }

    fn requestCatalogFetch(self: *ShellCtx, is_manual: bool) void {
        if (self.app.catalog_loading or self.app.op_active) return;
        if (self.worker) |w| {
            self.app.catalog_loading = true;
            self.app.catalog_manual_refresh = is_manual;
            self.app.catalog_error.clear();
            self.app.refresh_spinner.start();
            w.enqueueJob(.{ .kind = .fetch_catalog });
            self.ensureAnimRunning();
        }
    }

    fn openDetailAndLoadVersions(self: *ShellCtx, idx: usize) void {
        if (idx >= self.app.game_count) return;
        self.app.openDetail(idx);
        const gm = &self.app.games[idx];
        self.saveUiState("last-selected-game", gm.id.slice());
        if (!gm.versions_loaded and !gm.versions_loading) {
            if (self.worker) |w| {
                gm.versions_loading = true;
                var j = core_worker.Job{ .kind = .fetch_versions };
                j.str_a.set(gm.slug.slice());
                w.enqueueJob(j);
            }
        }
        self.ensureAnimRunning();
    }

    fn startRealInstall(self: *ShellCtx, idx: usize) void {
        if (idx >= self.app.game_count or self.app.op_active) return;
        const gm = &self.app.games[idx];
        if (gm.release_state == .coming_soon) return;

        if (gm.saved_exe_path.len == 0) {
            var picked_buf: [512]u8 = undefined;
            if (d2d.winPickExeDialog(self.hwnd, &picked_buf)) |picked| {
                gm.saved_exe_path.set(picked);
                if (self.worker) |w| {
                    var sj = core_worker.Job{ .kind = .save_game_dir };
                    sj.str_a.set(gm.id.slice());
                    sj.str_b.set(picked);
                    w.enqueueJob(sj);
                }
            } else {
                self.app.showToast("Hãy chọn tệp thực thi (.exe) của game để cài bản Việt hóa.");
                self.ensureAnimRunning();
                return;
            }
        }

        if (self.worker) |w| {
            self.app.op_active = true;
            self.app.op_is_uninstall = false;
            self.app.op_game_id.set(gm.id.slice());
            self.app.op_stage = core_ffi.GH_STAGE_PREPARE;
            self.app.op_percent = 0;
            self.app.op_bytes_done = 0;
            self.app.op_bytes_total = 0;
            self.app.op_files_done = 0;
            self.app.op_files_total = 0;
            self.app.op_current_file.clear();
            self.app.op_error_msg.clear();

            var j = core_worker.Job{ .kind = .install_patch };
            j.str_a.set(gm.id.slice());
            j.str_b.set(gm.saved_exe_path.slice());
            w.enqueueJob(j);
            self.ensureAnimRunning();
        }
    }

    fn startRealUninstall(self: *ShellCtx, idx: usize) void {
        if (idx >= self.app.game_count or self.app.op_active) return;
        const gm = &self.app.games[idx];
        if (gm.saved_exe_path.len == 0) {
            var picked_buf: [512]u8 = undefined;
            if (d2d.winPickExeDialog(self.hwnd, &picked_buf)) |picked| {
                gm.saved_exe_path.set(picked);
            } else {
                self.app.showToast("Hãy chọn tệp .exe của game cần gỡ bản Việt hóa.");
                self.ensureAnimRunning();
                return;
            }
        }

        if (self.worker) |w| {
            self.app.op_active = true;
            self.app.op_is_uninstall = true;
            self.app.op_game_id.set(gm.id.slice());
            self.app.op_stage = core_ffi.GH_STAGE_RESTORE;
            self.app.op_percent = 0;
            self.app.op_bytes_done = 0;
            self.app.op_bytes_total = 0;
            self.app.op_files_done = 0;
            self.app.op_files_total = 0;
            self.app.op_current_file.clear();
            self.app.op_error_msg.clear();

            var j = core_worker.Job{ .kind = .uninstall_patch };
            j.str_a.set(gm.id.slice());
            j.str_b.set(gm.saved_exe_path.slice());
            w.enqueueJob(j);
            self.ensureAnimRunning();
        }
    }

    fn drainCoreEvents(self: *ShellCtx) void {
        const w = self.worker orelse return;

        if (w.takeProgress()) |prog| {
            self.app.op_stage = prog.stage;
            self.app.op_percent = prog.percent;
            self.app.op_bytes_done = prog.bytes_done;
            self.app.op_bytes_total = prog.bytes_total;
            self.app.op_files_done = prog.files_done;
            self.app.op_files_total = prog.files_total;
            self.app.op_current_file = prog.current_file;
            self.ensureAnimRunning();
        }

        while (w.popEvent()) |ev| {
            defer core_worker.freeEventBuffers(ev);
            switch (ev.kind) {
                .catalog_loaded => {
                    const was_manual = self.app.catalog_manual_refresh;
                    self.app.catalog_loading = false;
                    self.app.catalog_manual_refresh = false;
                    self.app.catalog_error.clear();
                    self.app.is_portable = ev.is_portable;
                    self.app.storage_uses_sqlite = ev.uses_sqlite;
                    if (ev.release_url.len > 0) self.app.release_url.set(ev.release_url.slice());
                    self.app.refresh_spinner.finish();

                    if (!self.app.initial_catalog_loaded and ev.saved_backdrop.len > 0) {
                        const want_mica = !std.mem.eql(u8, ev.saved_backdrop.slice(), "win10");
                        if (want_mica != self.app.mica_requested) {
                            self.app.mica_requested = want_mica;
                            self.applyBackdrop();
                        }
                    }

                    if (ev.history_json_buf) |hj| {
                        core_worker.applyHistoryJson(&self.app, hj);
                    }
                    var applied = false;
                    if (ev.json_buf) |gj| {
                        const g_ptr: ?*d2d.Gfx = if (self.gfx != null) &self.gfx.? else null;
                        applied = core_worker.applyGamesJson(&self.app, g_ptr, w, gj, ev.saved_dirs_json_buf);
                    }
                    if (ev.from_cache) {
                        if (!applied and self.app.game_count == 0) {
                            self.app.offline_mode = false;
                            self.app.catalog_error.set(ev.str_a.slice());
                            self.app.showToast(ev.str_a.slice());
                        } else {
                            self.app.offline_mode = true;
                            self.app.offline_notice.set(ev.str_a.slice());
                            if (!self.app.initial_catalog_loaded) {
                                self.app.initial_catalog_loaded = true;
                                if (ev.last_game_id.len > 0) {
                                    if (self.app.findGameIndexById(ev.last_game_id.slice())) |gi| {
                                        self.app.track_spring.snap(@floatFromInt(gi));
                                    }
                                }
                            } else if (was_manual) {
                                self.app.showToast("Không có kết nối — đang hiển thị danh sách đã lưu.");
                            }
                        }
                    } else {
                        self.app.offline_mode = false;
                        self.app.offline_notice.clear();
                        if (!self.app.initial_catalog_loaded) {
                            self.app.initial_catalog_loaded = true;
                            if (ev.last_game_id.len > 0) {
                                if (self.app.findGameIndexById(ev.last_game_id.slice())) |gi| {
                                    self.app.track_spring.snap(@floatFromInt(gi));
                                }
                            }
                        } else if (was_manual) {
                            self.app.triggerRefreshSettle();
                            self.app.showToast("Đã cập nhật danh sách game.");
                        }
                    }
                    self.ensureAnimRunning();
                },

                .catalog_failed => {
                    self.app.catalog_loading = false;
                    self.app.catalog_manual_refresh = false;
                    self.app.refresh_spinner.finish();
                    self.app.is_portable = ev.is_portable;
                    self.app.storage_uses_sqlite = ev.uses_sqlite;
                    if (ev.release_url.len > 0) self.app.release_url.set(ev.release_url.slice());
                    if (ev.history_json_buf) |hj| {
                        core_worker.applyHistoryJson(&self.app, hj);
                    }
                    self.app.catalog_error.set(ev.str_a.slice());
                    self.app.showToast(ev.str_a.slice());
                    self.ensureAnimRunning();
                },

                .versions_loaded => {
                    if (ev.ok) {
                        if (ev.json_buf) |vj| {
                            core_worker.applyVersionsJson(&self.app, ev.str_a.slice(), vj);
                        }
                    } else {
                        for (0..self.app.game_count) |gi| {
                            if (std.mem.eql(u8, self.app.games[gi].slug.slice(), ev.str_a.slice())) {
                                self.app.games[gi].versions_loading = false;
                            }
                        }
                    }
                    self.requestRedraw();
                },

                .history_updated => {
                    if (ev.json_buf) |hj| core_worker.applyHistoryJson(&self.app, hj);
                    self.requestRedraw();
                },

                .cover_downloaded => {
                    if (ev.ok and self.gfx != null and ev.gen == self.app.catalog_gen) {
                        _ = self.app.applyRealCoverFile(&self.gfx.?, ev.index, ev.str_a.cstr());
                        self.requestRedraw();
                    }
                },

                .patch_finished => {
                    self.app.op_active = false;
                    if (ev.history_json_buf) |hj| {
                        core_worker.applyHistoryJson(&self.app, hj);
                    }
                    if (ev.ok) {
                        self.app.op_error_msg.clear();
                        if (ev.is_uninstall) {
                            self.app.showToast("Đã gỡ bản Việt hóa và khôi phục 100% tệp gốc.");
                        } else {
                            self.app.showToast("Cài đặt bản Việt hóa thành công!");
                        }
                    } else {
                        self.app.op_error_game_id.set(ev.str_a.slice());
                        self.app.op_error_msg.set(ev.str_b.slice());
                        self.app.showToast(ev.str_b.slice());
                    }
                    self.ensureAnimRunning();
                },

                .launch_finished => {
                    self.app.showToast(ev.str_a.slice());
                    self.ensureAnimRunning();
                },

                .update_checked => {
                    self.app.update_checking = false;
                    if (ev.ok) {
                        if (ev.json_buf) |uj| {
                            core_worker.applyPortableUpdateJson(&self.app, uj);
                        }
                    } else {
                        self.app.update_status_msg.set(ev.str_a.slice());
                        self.app.showToast(ev.str_a.slice());
                    }
                    self.ensureAnimRunning();
                },

                .update_installed => {
                    self.app.update_installing = false;
                    if (ev.ok) {
                        self.app.showToast("Đang cập nhật ứng dụng và khởi động lại...");
                        _ = PostMessageW(self.hwnd, WM_CLOSE, 0, 0);
                    } else {
                        self.app.update_status_msg.set(ev.str_a.slice());
                        self.app.showToast(ev.str_a.slice());
                    }
                    self.ensureAnimRunning();
                },
            }
        }
    }

    fn dispatchClick(self: *ShellCtx, hit: state.HitTarget) void {
        const idx = self.app.nearestIndex();
        switch (hit.kind) {
            .none => {},
            .title_refresh => {
                self.requestCatalogFetch(true);
            },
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
            .home_retry_catalog => {
                self.requestCatalogFetch(true);
            },
            .card => {
                if (hit.index == idx) {
                    self.openDetailAndLoadVersions(hit.index);
                } else {
                    self.app.focusGameIndex(hit.index);
                    self.ensureAnimRunning();
                }
            },
            .home_primary_cta => {
                if (idx >= self.app.game_count) return;
                const gm = &self.app.games[idx];
                if (gm.release_state == .coming_soon) return;
                if (gm.is_installed) {
                    if (self.worker) |w| {
                        var j = core_worker.Job{ .kind = .run_game };
                        j.str_a.set(gm.id.slice());
                        w.enqueueJob(j);
                    }
                } else {
                    self.openDetailAndLoadVersions(idx);
                    self.startRealInstall(idx);
                }
            },
            .home_detail_btn => {
                self.openDetailAndLoadVersions(idx);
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
                if (idx >= self.app.game_count) return;
                const gm = &self.app.games[idx];
                if (gm.release_state == .coming_soon) return;
                if (gm.is_installed) {
                    if (self.worker) |w| {
                        var j = core_worker.Job{ .kind = .run_game };
                        j.str_a.set(gm.id.slice());
                        w.enqueueJob(j);
                    }
                } else {
                    self.startRealInstall(idx);
                }
            },
            .detail_steam_btn => {
                if (idx >= self.app.game_count) return;
                const gm = &self.app.games[idx];
                if (gm.steam_id.len > 0) {
                    if (self.worker) |w| {
                        var j = core_worker.Job{ .kind = .run_steam };
                        j.str_a.set(gm.steam_id.slice());
                        w.enqueueJob(j);
                    }
                }
            },
            .detail_uninstall_btn => {
                if (!self.app.op_active and idx < self.app.game_count) {
                    self.app.openConfirmUninstall(idx);
                    self.ensureAnimRunning();
                }
            },
            .modal_scrim, .modal_cancel => {
                self.app.closeConfirmUninstall();
                self.ensureAnimRunning();
            },
            .modal_card => {},
            .modal_confirm => {
                const midx = self.app.modal_game_index;
                self.app.closeConfirmUninstall();
                self.startRealUninstall(midx);
            },
            .detail_exe_picker => {
                if (idx >= self.app.game_count or self.app.op_active) return;
                var picked_buf: [512]u8 = undefined;
                if (d2d.winPickExeDialog(self.hwnd, &picked_buf)) |picked| {
                    const gm = &self.app.games[idx];
                    gm.saved_exe_path.set(picked);
                    if (self.worker) |w| {
                        var j = core_worker.Job{ .kind = .save_game_dir };
                        j.str_a.set(gm.id.slice());
                        j.str_b.set(picked);
                        w.enqueueJob(j);
                    }
                    self.app.showToast("Đã lưu đường dẫn game.");
                    self.ensureAnimRunning();
                }
            },
            .detail_cancel_install => {
                if (self.worker) |w| {
                    w.requestCancel();
                    self.app.showToast("Đang hủy và hoàn tác toàn bộ tệp gốc...");
                    self.ensureAnimRunning();
                }
            },
            .pivot_overview => {
                self.app.pivot_tab = .overview;
                self.app.detail_scroll.target = 0.0;
                self.ensureAnimRunning();
            },
            .pivot_versions => {
                self.app.pivot_tab = .versions;
                self.app.detail_scroll.target = 0.0;
                if (idx < self.app.game_count and !self.app.games[idx].versions_loaded and !self.app.games[idx].versions_loading) {
                    if (self.worker) |w| {
                        self.app.games[idx].versions_loading = true;
                        var j = core_worker.Job{ .kind = .fetch_versions };
                        j.str_a.set(self.app.games[idx].slug.slice());
                        w.enqueueJob(j);
                    }
                }
                self.ensureAnimRunning();
            },
            .pivot_history => {
                self.app.pivot_tab = .history;
                self.app.detail_scroll.target = 0.0;
                self.ensureAnimRunning();
            },
            .settings_check_update => {
                if (!self.app.update_checking) {
                    self.app.update_checking = true;
                    if (self.worker) |w| {
                        w.enqueueJob(.{ .kind = .check_portable_update });
                    }
                    self.ensureAnimRunning();
                }
            },
            .settings_install_update => {
                if (!self.app.update_installing and self.app.update_available) {
                    self.app.update_installing = true;
                    if (self.worker) |w| {
                        w.enqueueJob(.{ .kind = .install_portable_update });
                    }
                    self.ensureAnimRunning();
                }
            },
            .settings_open_releases => {
                const url_c = if (self.app.release_url.len > 0)
                    self.app.release_url.cstr()
                else
                    "https://github.com/ntlinhkana/VH_Launcher/releases";
                _ = d2d.winOpenUrl(url_c);
                self.app.showToast("Đang mở trang tải xuống trên trình duyệt...");
                self.ensureAnimRunning();
            },
            .settings_open_data_dir => {
                if (d2d.winOpenAppDataDir()) {
                    self.app.showToast("Đang mở thư mục dữ liệu...");
                } else {
                    self.app.showToast("Không thể mở thư mục dữ liệu.");
                }
                self.ensureAnimRunning();
            },
            .settings_toggle_backdrop => {
                self.app.mica_requested = !self.app.mica_requested;
                self.applyBackdrop();
                self.saveUiState("native-backdrop-mode", if (self.app.mica_requested) "mica" else "win10");
                self.app.showToast(if (self.app.mica_active)
                    "Đã bật hiệu ứng nền trong suốt."
                else
                    "Đã tắt hiệu ứng nền trong suốt.");
                self.ensureAnimRunning();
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
        WM_NCACTIVATE => return DefWindowProcW(hwnd, msg, wparam, -1),

        core_worker.WM_APP_CORE_EVENT => {
            if (ctx) |c| {
                c.drainCoreEvents();
            }
            return 0;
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
                    const prev_hero_h = c.app.detail_hero_h;
                    c.paintNow();
                    if (c.app.detail_scroll.value > c.app.detail_max_scroll or
                        c.app.settings_scroll.value > c.app.settings_max_scroll or
                        @abs(c.app.detail_hero_h - prev_hero_h) > 1.0)
                    {
                        c.app.detail_scroll.value = std.math.clamp(c.app.detail_scroll.value, 0.0, c.app.detail_max_scroll);
                        c.app.detail_scroll.target = std.math.clamp(c.app.detail_scroll.target, 0.0, c.app.detail_max_scroll);
                        c.app.settings_scroll.value = std.math.clamp(c.app.settings_scroll.value, 0.0, c.app.settings_max_scroll);
                        c.app.settings_scroll.target = std.math.clamp(c.app.settings_scroll.target, 0.0, c.app.settings_max_scroll);
                        c.paintNow();
                    }
                }
                return 0;
            }
        },

        WM_SETTINGCHANGE, WM_DWMCOMPOSITIONCHANGED => {
            if (ctx) |c| {
                c.applyBackdrop();
                c.requestRedraw();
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

                if (c.app.dragging_stage and c.app.game_count > 1) {
                    const dx = mx - c.app.drag_start_x;
                    if (@abs(dx) > 5.0) c.app.drag_moved = true;
                    c.app.drag_last_x = mx;

                    const cards_per_px: f32 = 1.0 / 390.0;
                    var next_val = c.app.drag_start_track - dx * cards_per_px;
                    if (c.app.game_count == 2) {
                        next_val = std.math.clamp(next_val, -0.25, 1.25);
                    }
                    c.app.track_spring.value = next_val;
                    c.app.track_spring.target = next_val;
                    c.app.vel_tracker.add(next_val, c.nowSec());
                    c.requestRedraw();
                    return 0;
                }

                const hit = c.app.hitTest(mx, my);
                const prev_kind = c.app.hover_kind;
                const prev_idx = c.app.hover_index;
                c.app.hover_kind = hit.kind;
                c.app.hover_index = hit.index;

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
                    c.app.hover_elapsed = 0.0;
                    c.ensureAnimRunning();
                } else if (hit.kind == .card or hit.kind == .chevron_left or hit.kind == .chevron_right or
                    hit.kind == .home_primary_cta or hit.kind == .home_detail_btn or hit.kind == .detail_exe_picker or
                    hit.kind == .detail_back or hit.kind == .settings_back or hit.kind == .detail_primary_cta or
                    hit.kind == .modal_cancel or hit.kind == .modal_confirm)
                {
                    c.requestRedraw();
                }
                return 0;
            }
        },

        WM_CAPTURECHANGED => {
            if (ctx) |c| {
                var changed = false;
                if (c.app.pressed_kind != .none) {
                    c.app.pressed_kind = .none;
                    c.app.pressed_index = 0;
                    changed = true;
                }
                if (c.app.dragging_stage) {
                    c.app.dragging_stage = false;
                    var snap_t = @round(c.app.track_spring.value);
                    if (c.app.game_count == 2) snap_t = std.math.clamp(snap_t, 0.0, 1.0);
                    c.app.track_spring.target = snap_t;
                    changed = true;
                }
                if (changed) c.ensureAnimRunning();
                return 0;
            }
        },

        WM_MOUSELEAVE => {
            if (ctx) |c| {
                c.tracking_mouse = false;
                c.app.mouse_inside = false;
                c.app.hover_kind = .none;
                c.app.hover_elapsed = 0.0;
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
                c.app.kb_focus_visible = false;
                c.app.hover_elapsed = 0.0;

                const hit = c.app.hitTest(mx, my);
                c.app.hover_kind = hit.kind;
                c.app.hover_index = hit.index;
                const tb_h: f32 = @floatFromInt(c.app.tokens.titlebar_height);

                if (c.app.screen == .home and c.app.game_count > 1 and c.app.detail_spring.value < 0.15 and my > tb_h and
                    (hit.kind == .none or hit.kind == .card))
                {
                    c.app.dragging_stage = true;
                    c.app.drag_moved = false;
                    c.app.drag_start_x = mx;
                    c.app.drag_last_x = mx;
                    c.app.drag_start_track = c.app.track_spring.value;
                    c.app.drag_velocity_cards = 0.0;
                    c.app.pressed_kind = hit.kind;
                    c.app.pressed_index = hit.index;
                    c.app.vel_tracker.reset();
                    c.app.vel_tracker.add(c.app.track_spring.value, c.nowSec());
                    _ = SetCapture(hwnd);
                    return 0;
                }

                if (hit.kind != .none) {
                    c.app.pressed_kind = hit.kind;
                    c.app.pressed_index = hit.index;
                    _ = SetCapture(hwnd);
                    c.requestRedraw();
                }
                return 0;
            }
        },

        WM_LBUTTONUP => {
            if (ctx) |c| {
                const mx = @as(f32, @floatFromInt(lowordSigned(lparam))) / c.app.dpi_scale;
                const my = @as(f32, @floatFromInt(hiwordSigned(lparam))) / c.app.dpi_scale;
                c.app.mouse_x = mx;
                c.app.mouse_y = my;
                c.app.kb_focus_visible = false;
                c.app.hover_elapsed = 0.0;

                if (c.app.dragging_stage) {
                    const pk = c.app.pressed_kind;
                    const pi = c.app.pressed_index;
                    c.app.dragging_stage = false;
                    c.app.pressed_kind = .none;
                    c.app.pressed_index = 0;
                    _ = ReleaseCapture();
                    if (!c.app.drag_moved) {
                        const up_hit = c.app.hitTest(mx, my);
                        if (up_hit.kind != .none and up_hit.kind == pk and up_hit.index == pi) {
                            c.dispatchClick(up_hit);
                        }
                    } else {
                        const release_vel = c.app.vel_tracker.velocity(c.nowSec());
                        var projected = c.app.track_spring.value + std.math.clamp(release_vel * 0.22, -1.2, 1.2);
                        projected = @round(projected);
                        if (c.app.game_count == 2) projected = std.math.clamp(projected, 0.0, 1.0);
                        c.app.track_spring.target = projected;
                        c.app.track_spring.velocity = std.math.clamp(release_vel, -8.0, 8.0);
                        c.ensureAnimRunning();
                    }
                    return 0;
                }

                if (c.app.pressed_kind != .none) {
                    const pk = c.app.pressed_kind;
                    const pi = c.app.pressed_index;
                    c.app.pressed_kind = .none;
                    c.app.pressed_index = 0;
                    _ = ReleaseCapture();
                    const up_hit = c.app.hitTest(mx, my);
                    c.app.hover_kind = up_hit.kind;
                    c.app.hover_index = up_hit.index;
                    if (up_hit.kind == pk and up_hit.index == pi) {
                        c.dispatchClick(up_hit);
                    } else {
                        c.requestRedraw();
                    }
                    if (state.hasTooltip(c.app.hover_kind)) {
                        c.ensureAnimRunning();
                    }
                    return 0;
                }
            }
        },

        WM_MOUSEWHEEL => {
            if (ctx) |c| {
                if (c.app.confirm_uninstall_open) return 0;
                const delta = hiwordSigned(@bitCast(wparam));
                if (c.app.screen == .home and c.app.game_count > 1 and c.app.detail_spring.value < 0.15) {
                    c.app.stepCarousel(if (delta > 0) -1 else 1);
                    c.ensureAnimRunning();
                } else if (c.app.screen == .detail) {
                    c.app.detail_scroll.target = std.math.clamp(
                        c.app.detail_scroll.target - @as(f32, @floatFromInt(delta)) * 0.65,
                        0.0,
                        c.app.detail_max_scroll,
                    );
                    c.ensureAnimRunning();
                } else if (c.app.screen == .settings and c.app.settings_max_scroll > 0.0) {
                    c.app.settings_scroll.target = std.math.clamp(
                        c.app.settings_scroll.target - @as(f32, @floatFromInt(delta)) * 0.65,
                        0.0,
                        c.app.settings_max_scroll,
                    );
                    c.ensureAnimRunning();
                }
                return 0;
            }
        },

        WM_MOUSEHWHEEL => {
            if (ctx) |c| {
                if (c.app.confirm_uninstall_open) return 0;
                const delta = hiwordSigned(@bitCast(wparam));
                if (c.app.screen == .home and c.app.game_count > 1 and c.app.detail_spring.value < 0.15) {
                    c.app.stepCarousel(if (delta > 0) 1 else -1);
                    c.ensureAnimRunning();
                }
                return 0;
            }
        },

        WM_KEYDOWN => {
            if (ctx) |c| {
                if (c.app.confirm_uninstall_open) {
                    switch (wparam) {
                        VK_ESCAPE => {
                            c.app.closeConfirmUninstall();
                            c.ensureAnimRunning();
                        },
                        VK_TAB, VK_LEFT, VK_RIGHT => {
                            const shift = (GetKeyState(VK_SHIFT_I32) & @as(i16, -32768)) != 0;
                            c.app.kb_focus_visible = true;
                            _ = c.app.moveFocus(if (shift or wparam == VK_LEFT) -1 else 1);
                            c.ensureAnimRunning();
                        },
                        VK_RETURN, VK_SPACE => {
                            if (c.app.focusedHit()) |fh| {
                                c.dispatchClick(fh);
                            } else {
                                c.app.closeConfirmUninstall();
                                c.ensureAnimRunning();
                            }
                        },
                        else => {},
                    }
                    return 0;
                }
                switch (wparam) {
                    VK_TAB => {
                        const shift = (GetKeyState(VK_SHIFT_I32) & @as(i16, -32768)) != 0;
                        c.app.kb_focus_visible = true;
                        if (c.app.moveFocus(if (shift) -1 else 1)) {
                            if (c.app.focusedHit()) |fh| {
                                const is_fixed_chrome = fh.kind == .title_refresh or fh.kind == .title_settings or fh.kind == .detail_back;
                                if (!is_fixed_chrome) {
                                    const tb_h: f32 = @floatFromInt(c.app.tokens.titlebar_height);
                                    if (c.app.screen == .detail and c.app.detail_max_scroll > 0.0) {
                                        if (fh.rect.y < tb_h + 12.0) {
                                            c.app.detail_scroll.target = std.math.clamp(c.app.detail_scroll.target - ((tb_h + 24.0) - fh.rect.y), 0.0, c.app.detail_max_scroll);
                                        } else if (fh.rect.y + fh.rect.h > c.app.dip_h - 16.0) {
                                            c.app.detail_scroll.target = std.math.clamp(c.app.detail_scroll.target + ((fh.rect.y + fh.rect.h) - (c.app.dip_h - 24.0)), 0.0, c.app.detail_max_scroll);
                                        }
                                    } else if (c.app.screen == .settings and c.app.settings_max_scroll > 0.0) {
                                        if (fh.rect.y < tb_h + 12.0) {
                                            c.app.settings_scroll.target = std.math.clamp(c.app.settings_scroll.target - ((tb_h + 24.0) - fh.rect.y), 0.0, c.app.settings_max_scroll);
                                        } else if (fh.rect.y + fh.rect.h > c.app.dip_h - 16.0) {
                                            c.app.settings_scroll.target = std.math.clamp(c.app.settings_scroll.target + ((fh.rect.y + fh.rect.h) - (c.app.dip_h - 24.0)), 0.0, c.app.settings_max_scroll);
                                        }
                                    }
                                }
                            }
                            c.ensureAnimRunning();
                        }
                    },
                    VK_UP, VK_DOWN, VK_PRIOR, VK_NEXT => {
                        const page_step = @max(180.0, c.app.dip_h - 140.0);
                        const delta: f32 = switch (wparam) {
                            VK_UP => -90.0,
                            VK_DOWN => 90.0,
                            VK_PRIOR => -page_step,
                            else => page_step,
                        };
                        if (c.app.screen == .detail and c.app.detail_max_scroll > 0.0) {
                            c.app.detail_scroll.target = std.math.clamp(c.app.detail_scroll.target + delta, 0.0, c.app.detail_max_scroll);
                            c.ensureAnimRunning();
                        } else if (c.app.screen == .settings and c.app.settings_max_scroll > 0.0) {
                            c.app.settings_scroll.target = std.math.clamp(c.app.settings_scroll.target + delta, 0.0, c.app.settings_max_scroll);
                            c.ensureAnimRunning();
                        }
                    },
                    VK_LEFT => {
                        if (c.app.screen == .home and c.app.game_count > 1) {
                            c.app.stepCarousel(-1);
                            c.ensureAnimRunning();
                        }
                    },
                    VK_RIGHT => {
                        if (c.app.screen == .home and c.app.game_count > 1) {
                            c.app.stepCarousel(1);
                            c.ensureAnimRunning();
                        }
                    },
                    VK_RETURN, VK_SPACE => {
                        if (c.app.kb_focus_visible) {
                            if (c.app.focusedHit()) |fh| {
                                c.dispatchClick(fh);
                            }
                        } else if (c.app.screen == .home and c.app.game_count > 0) {
                            c.openDetailAndLoadVersions(c.app.nearestIndex());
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
                        if (comptime builtin.mode == .debug) {
                            c.reloadLuaTheme(true);
                        }
                    },
                    VK_F9 => {
                        if (comptime builtin.mode == .debug) {
                            c.app.mica_requested = !c.app.mica_requested;
                            c.applyBackdrop();
                            c.saveUiState("native-backdrop-mode", if (c.app.mica_requested) "mica" else "win10");
                            c.app.showToast(if (c.app.mica_active)
                                "Đã bật hiệu ứng nền trong suốt."
                            else
                                "Đã tắt hiệu ứng nền trong suốt.");
                            c.ensureAnimRunning();
                        }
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

pub fn runApp() !void {
    hardenDllSearchPath();

    const app_mutex_name = std.unicode.utf8ToUtf16LeStringLiteral("GekkaHimaLauncher_Running");
    const app_mutex = CreateMutexW(null, 0, app_mutex_name);
    defer if (app_mutex != null) {
        _ = CloseHandle(app_mutex);
    };

    d2d.winEnableDpiAwareness();
    _ = CoInitializeEx(null, COINIT_APARTMENTTHREADED);
    defer CoUninitialize();

    const self_test = hasCmdFlag("--self-test");

    var lua = try lua_host.LuaHost.init();
    defer lua.deinit();

    const embedded_theme = @embedFile("fluent_dark.lua");
    const tokens = try lua.evalThemeSource(embedded_theme, "@fluent_dark.lua");

    var core_opt: ?core_ffi.CoreApi = core_ffi.CoreApi.loadDefault() catch null;
    defer if (core_opt) |*c| c.deinit();
    if (core_opt) |*c| {
        c.setRuntimeMode(build_options.is_portable);
    }
    const core_ver: []const u8 = if (core_opt) |*c| c.versionString() else "0.1.6";

    const ctx = try std.heap.c_allocator.create(ShellCtx);
    defer std.heap.c_allocator.destroy(ctx);
    ctx.* = .{
        .lua = lua,
        .core = core_opt,
        .app = .{ .tokens = tokens },
    };
    ctx.app.core_version.set(core_ver);
    ctx.app.is_portable = build_options.is_portable;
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
    _ = SetWindowLongPtrW(hwnd, GWLP_USERDATA, @bitCast(@intFromPtr(ctx)));
    defer _ = SetWindowLongPtrW(hwnd, GWLP_USERDATA, 0);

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

    if (ctx.core != null) {
        const w_ptr = try std.heap.c_allocator.create(core_worker.CoreWorker);
        w_ptr.* = .{ .core = &ctx.core.? };
        w_ptr.init(&ctx.core.?, hwnd);
        ctx.worker = w_ptr;
        ctx.app.catalog_loading = false;
        ctx.requestCatalogFetch(false);
    } else {
        ctx.app.catalog_loading = false;
        ctx.app.catalog_error.set("Thiếu tệp hệ thống của ứng dụng. Hãy cài đặt lại launcher.");
    }
    defer if (ctx.worker) |w| {
        w.deinit();
        std.heap.c_allocator.destroy(w);
    };

    if (self_test) {
        var msg: MSG = undefined;
        var frames: usize = 0;
        while (ctx.app.catalog_loading and frames < 360) : (frames += 1) {
            while (PeekMessageW(&msg, null, 0, 0, PM_REMOVE) != 0) {
                _ = TranslateMessage(&msg);
                _ = DispatchMessageW(&msg);
            }
            ctx.drainCoreEvents();
            _ = ctx.app.tick(1.0 / 60.0);
            ctx.paintNow();
        }
        if (ctx.app.game_count > 0) {
            ctx.openDetailAndLoadVersions(0);
            for (0..45) |_| {
                ctx.drainCoreEvents();
                _ = ctx.app.tick(1.0 / 60.0);
                ctx.paintNow();
            }
            const resize_dims = [_][2]u32{ .{ 780, 580 }, .{ 1440, 900 }, .{ 1280, 800 } };
            for (resize_dims) |dims| {
                ctx.app.dip_w = @floatFromInt(dims[0]);
                ctx.app.dip_h = @floatFromInt(dims[1]);
                if (ctx.gfx) |*g| _ = g.resize(dims[0], dims[1], 96.0);
                ctx.paintNow();
            }
            ctx.app.closeDetailToHome();
            for (0..45) |_| {
                ctx.drainCoreEvents();
                _ = ctx.app.tick(1.0 / 60.0);
                ctx.paintNow();
            }
        }
        ctx.app.openSettings();
        for (0..30) |_| {
            _ = ctx.app.tick(1.0 / 60.0);
            ctx.paintNow();
        }
        ctx.app.dip_w = 780.0;
        ctx.app.dip_h = 580.0;
        if (ctx.gfx) |*g| _ = g.resize(780, 580, 96.0);
        ctx.paintNow();
        ctx.app.dip_w = 1280.0;
        ctx.app.dip_h = 800.0;
        if (ctx.gfx) |*g| _ = g.resize(1280, 800, 96.0);
        ctx.paintNow();
        ctx.app.closeSettings();
        ctx.requestCatalogFetch(true);
        var rframes: usize = 0;
        while ((ctx.app.catalog_loading or ctx.app.refresh_spinner.isActive()) and rframes < 360) : (rframes += 1) {
            while (PeekMessageW(&msg, null, 0, 0, PM_REMOVE) != 0) {
                _ = TranslateMessage(&msg);
                _ = DispatchMessageW(&msg);
            }
            ctx.drainCoreEvents();
            _ = ctx.app.tick(1.0 / 60.0);
            ctx.paintNow();
        }

        var out_buf: [320]u8 = undefined;
        const summary = std.fmt.bufPrint(
            &out_buf,
            "SELF_TEST_OK | Games={d} SQLite={} Portable={} EmbeddedCfg={} RealCover0={} OS={d} Mica={} Core={s}\n",
            .{
                ctx.app.game_count,
                ctx.app.storage_uses_sqlite,
                ctx.app.is_portable,
                build_options.has_embedded_config,
                if (ctx.app.game_count > 0) ctx.app.games[0].has_real_cover else false,
                ctx.app.os_build,
                ctx.app.mica_active,
                ctx.app.coreVersion(),
            },
        ) catch "SELF_TEST_OK\n";
        writeStdout(summary);
        _ = DestroyWindow(hwnd);
        return;
    }

    ctx.paintNow();
    _ = ShowWindow(hwnd, SW_SHOW);
    _ = UpdateWindow(hwnd);

    if (comptime builtin.mode == .debug) {
        if (ctx.theme_path != null) {
            _ = SetTimer(hwnd, TIMER_THEME_WATCH, 1200, null);
        }
    }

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
            if (!ctx.anim_running and ctx.app.hasPendingSpringWork()) {
                ctx.ensureAnimRunning();
            }
        } else {
            if (GetMessageW(&msg, null, 0, 0) <= 0) break;
            _ = TranslateMessage(&msg);
            _ = DispatchMessageW(&msg);
        }
    }
}

pub fn main() !void {
    return runApp();
}
