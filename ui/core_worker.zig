const std = @import("std");
const builtin = @import("builtin");
const build_options = @import("build_options");
const core_ffi = @import("core_ffi.zig");
const state = @import("app_state.zig");
const d2d = @import("gfx/d2d.zig");

pub const WM_APP_CORE_EVENT: u32 = 0x8001;

const HANDLE = ?*anyopaque;
const HWND = ?*anyopaque;
const DWORD = u32;
const BOOL = i32;
const CRITICAL_SECTION = extern struct { opaque_data: [40]u8 };

extern "kernel32" fn InitializeCriticalSection(lpCS: *CRITICAL_SECTION) callconv(.winapi) void;
extern "kernel32" fn DeleteCriticalSection(lpCS: *CRITICAL_SECTION) callconv(.winapi) void;
extern "kernel32" fn EnterCriticalSection(lpCS: *CRITICAL_SECTION) callconv(.winapi) void;
extern "kernel32" fn LeaveCriticalSection(lpCS: *CRITICAL_SECTION) callconv(.winapi) void;
extern "kernel32" fn CreateEventW(lpEventAttributes: ?*anyopaque, bManualReset: BOOL, bInitialState: BOOL, lpName: ?[*:0]const u16) callconv(.winapi) HANDLE;
extern "kernel32" fn SetEvent(hEvent: HANDLE) callconv(.winapi) BOOL;
extern "kernel32" fn WaitForSingleObject(hHandle: HANDLE, dwMilliseconds: DWORD) callconv(.winapi) DWORD;
extern "kernel32" fn CloseHandle(hObject: HANDLE) callconv(.winapi) BOOL;
extern "kernel32" fn CreateThread(
    lpThreadAttributes: ?*anyopaque,
    dwStackSize: usize,
    lpStartAddress: *const fn (?*anyopaque) callconv(.winapi) DWORD,
    lpParameter: ?*anyopaque,
    dwCreationFlags: DWORD,
    lpThreadId: ?*DWORD,
) callconv(.winapi) HANDLE;
extern "kernel32" fn GetTickCount64() callconv(.winapi) u64;
extern "kernel32" fn GetModuleFileNameW(hModule: ?*anyopaque, lpFilename: [*]u16, nSize: u32) callconv(.winapi) u32;
extern "kernel32" fn WideCharToMultiByte(cp: u32, flags: u32, wide: [*]const u16, wide_len: i32, out: ?[*]u8, out_cap: i32, def_ch: ?*const u8, used_def: ?*i32) callconv(.winapi) i32;
extern "user32" fn PostMessageW(hWnd: HWND, Msg: u32, wParam: usize, lParam: isize) callconv(.winapi) BOOL;

const INFINITE: DWORD = 0xFFFFFFFF;
const CP_UTF8: u32 = 65001;

const DEV_CONFIG_CANDIDATES = [_][*:0]const u8{
    "config\\launcher.config.json",
    "..\\..\\..\\src-tauri\\config\\launcher.config.json",
};

fn buildExeRelativePathUtf8(rel_subpath: []const u8, out_buf: *[1024]u8) ?[*:0]const u8 {
    var wbuf: [512]u16 = undefined;
    const wlen = GetModuleFileNameW(null, &wbuf, wbuf.len);
    if (wlen == 0 or wlen >= wbuf.len) return null;
    var last_sep: usize = 0;
    for (wbuf[0..wlen], 0..) |ch, idx| {
        if (ch == '\\' or ch == '/') last_sep = idx + 1;
    }
    if (last_sep == 0) return null;
    const dir_utf8_len = WideCharToMultiByte(CP_UTF8, 0, &wbuf, @intCast(last_sep), out_buf, @intCast(out_buf.len - 1), null, null);
    if (dir_utf8_len <= 0) return null;
    const dlen: usize = @intCast(dir_utf8_len);
    if (dlen + rel_subpath.len + 1 > out_buf.len) return null;
    @memcpy(out_buf[dlen .. dlen + rel_subpath.len], rel_subpath);
    out_buf[dlen + rel_subpath.len] = 0;
    return out_buf[0 .. dlen + rel_subpath.len :0];
}

fn findBundledConfigReadOnly(out_buf: *[1024]u8) ?[*:0]const u8 {
    if (buildExeRelativePathUtf8("config\\launcher.config.json", out_buf)) |p| {
        if (d2d.winFileMtime(p) != 0) return p;
    }
    if (comptime builtin.mode == .debug) {
        for (DEV_CONFIG_CANDIDATES) |p| {
            if (d2d.winFileMtime(p) != 0) return p;
        }
    }
    return null;
}

pub const JobKind = enum {
    fetch_catalog,
    fetch_versions,
    save_game_dir,
    save_ui_state,
    install_patch,
    uninstall_patch,
    run_game,
    run_steam,
    check_portable_update,
    install_portable_update,
};

pub const Job = struct {
    kind: JobKind = .fetch_catalog,
    str_a: state.FixedStr(512) = .{},
    str_b: state.FixedStr(512) = .{},
};

pub const CoverRequest = struct {
    gen: u64 = 0,
    game_index: usize = 0,
    url: state.FixedStr(512) = .{},
};

pub const CoverResult = struct {
    game_index: usize = 0,
    local_path: state.FixedStr(512) = .{},
};

pub const ProgressSnapshot = struct {
    dirty: bool = false,
    stage: i32 = 0,
    percent: i32 = 0,
    bytes_done: i64 = 0,
    bytes_total: i64 = 0,
    files_done: i32 = 0,
    files_total: i32 = 0,
    current_file: state.FixedStr(256) = .{},
};

pub const EventKind = enum {
    catalog_loaded,
    catalog_failed,
    versions_loaded,
    history_updated,
    patch_finished,
    launch_finished,
    update_checked,
    update_installed,
    cover_downloaded,
};

pub const CoreEvent = struct {
    kind: EventKind = .catalog_loaded,
    ok: bool = true,
    from_cache: bool = false,
    is_uninstall: bool = false,
    update_available: bool = false,
    is_portable: bool = build_options.is_portable,
    uses_sqlite: bool = true,
    gen: u64 = 0,
    index: usize = 0,
    str_a: state.FixedStr(512) = .{},
    str_b: state.FixedStr(512) = .{},
    json_buf: ?[]u8 = null,
    history_json_buf: ?[]u8 = null,
    saved_dirs_json_buf: ?[]u8 = null,
    last_game_id: state.FixedStr(96) = .{},
    saved_backdrop: state.FixedStr(32) = .{},
    release_url: state.FixedStr(256) = .{},
};

const QUEUE_CAP = 32;

pub const CoreWorker = struct {
    core: *core_ffi.CoreApi,
    hwnd: HWND = null,
    core_initialized: bool = false,
    stop_flag: std.atomic.Value(i32) = std.atomic.Value(i32).init(0),
    cancel_flag: i32 = 0,

    cs: CRITICAL_SECTION = undefined,
    wake_ev: HANDLE = null,
    thread: HANDLE = null,
    jobs: [QUEUE_CAP]Job = undefined,
    job_head: usize = 0,
    job_tail: usize = 0,
    job_count: usize = 0,

    cover_cs: CRITICAL_SECTION = undefined,
    cover_ev: HANDLE = null,
    cover_thread: HANDLE = null,
    cover_reqs: [QUEUE_CAP]CoverRequest = undefined,
    cover_head: usize = 0,
    cover_tail: usize = 0,
    cover_count: usize = 0,

    ev_cs: CRITICAL_SECTION = undefined,
    events: [QUEUE_CAP]CoreEvent = undefined,
    ev_head: usize = 0,
    ev_tail: usize = 0,
    ev_count: usize = 0,

    prog_cs: CRITICAL_SECTION = undefined,
    progress: ProgressSnapshot = .{},
    last_prog_post_ms: u64 = 0,

    pub fn init(self: *CoreWorker, core: *core_ffi.CoreApi, hwnd: HWND) void {
        self.core = core;
        self.hwnd = hwnd;
        self.core_initialized = false;
        self.stop_flag.store(0, .release);
        self.cancel_flag = 0;

        InitializeCriticalSection(&self.cs);
        InitializeCriticalSection(&self.cover_cs);
        InitializeCriticalSection(&self.ev_cs);
        InitializeCriticalSection(&self.prog_cs);

        self.wake_ev = CreateEventW(null, 0, 0, null);
        self.cover_ev = CreateEventW(null, 0, 0, null);

        self.thread = CreateThread(null, 0, coreThreadMain, self, 0, null);
        self.cover_thread = CreateThread(null, 0, coverThreadMain, self, 0, null);
    }

    pub fn deinit(self: *CoreWorker) void {
        self.stop_flag.store(1, .release);
        @atomicStore(i32, &self.cancel_flag, 1, .release);
        if (self.wake_ev != null) _ = SetEvent(self.wake_ev);
        if (self.cover_ev != null) _ = SetEvent(self.cover_ev);

        if (self.thread != null) {
            _ = WaitForSingleObject(self.thread, 3000);
            _ = CloseHandle(self.thread);
            self.thread = null;
        }
        if (self.cover_thread != null) {
            _ = WaitForSingleObject(self.cover_thread, 2000);
            _ = CloseHandle(self.cover_thread);
            self.cover_thread = null;
        }

        while (self.popEvent()) |ev| {
            freeEventBuffers(ev);
        }

        if (self.wake_ev != null) _ = CloseHandle(self.wake_ev);
        if (self.cover_ev != null) _ = CloseHandle(self.cover_ev);
        DeleteCriticalSection(&self.cs);
        DeleteCriticalSection(&self.cover_cs);
        DeleteCriticalSection(&self.ev_cs);
        DeleteCriticalSection(&self.prog_cs);
    }

    pub fn requestCancel(self: *CoreWorker) void {
        @atomicStore(i32, &self.cancel_flag, 1, .release);
    }

    pub fn resetCancel(self: *CoreWorker) void {
        @atomicStore(i32, &self.cancel_flag, 0, .release);
    }

    pub fn enqueueJob(self: *CoreWorker, job: Job) void {
        EnterCriticalSection(&self.cs);
        if (self.job_count < QUEUE_CAP) {
            self.jobs[self.job_tail] = job;
            self.job_tail = (self.job_tail + 1) % QUEUE_CAP;
            self.job_count += 1;
        }
        LeaveCriticalSection(&self.cs);
        if (self.wake_ev != null) _ = SetEvent(self.wake_ev);
    }

    pub fn enqueueCover(self: *CoreWorker, gen: u64, game_index: usize, url: []const u8) void {
        if (url.len == 0) return;
        EnterCriticalSection(&self.cover_cs);
        if (self.cover_count < QUEUE_CAP) {
            var req = CoverRequest{ .gen = gen, .game_index = game_index };
            req.url.set(url);
            self.cover_reqs[self.cover_tail] = req;
            self.cover_tail = (self.cover_tail + 1) % QUEUE_CAP;
            self.cover_count += 1;
        }
        LeaveCriticalSection(&self.cover_cs);
        if (self.cover_ev != null) _ = SetEvent(self.cover_ev);
    }

    fn pushEvent(self: *CoreWorker, ev: CoreEvent) void {
        EnterCriticalSection(&self.ev_cs);
        if (self.ev_count < QUEUE_CAP) {
            self.events[self.ev_tail] = ev;
            self.ev_tail = (self.ev_tail + 1) % QUEUE_CAP;
            self.ev_count += 1;
        } else {
            freeEventBuffers(ev);
        }
        LeaveCriticalSection(&self.ev_cs);
        if (self.hwnd != null) {
            _ = PostMessageW(self.hwnd, WM_APP_CORE_EVENT, 0, 0);
        }
    }

    pub fn popEvent(self: *CoreWorker) ?CoreEvent {
        EnterCriticalSection(&self.ev_cs);
        defer LeaveCriticalSection(&self.ev_cs);
        if (self.ev_count == 0) return null;
        const ev = self.events[self.ev_head];
        self.ev_head = (self.ev_head + 1) % QUEUE_CAP;
        self.ev_count -= 1;
        return ev;
    }

    pub fn takeProgress(self: *CoreWorker) ?ProgressSnapshot {
        EnterCriticalSection(&self.prog_cs);
        defer LeaveCriticalSection(&self.prog_cs);
        if (!self.progress.dirty) return null;
        const snap = self.progress;
        self.progress.dirty = false;
        return snap;
    }

    fn popJob(self: *CoreWorker) ?Job {
        EnterCriticalSection(&self.cs);
        defer LeaveCriticalSection(&self.cs);
        if (self.job_count == 0) return null;
        const j = self.jobs[self.job_head];
        self.job_head = (self.job_head + 1) % QUEUE_CAP;
        self.job_count -= 1;
        return j;
    }

    fn popCoverReq(self: *CoreWorker) ?CoverRequest {
        EnterCriticalSection(&self.cover_cs);
        defer LeaveCriticalSection(&self.cover_cs);
        if (self.cover_count == 0) return null;
        const r = self.cover_reqs[self.cover_head];
        self.cover_head = (self.cover_head + 1) % QUEUE_CAP;
        self.cover_count -= 1;
        return r;
    }

    fn dupeSlice(s: []const u8) ?[]u8 {
        return std.heap.c_allocator.dupe(u8, s) catch null;
    }

    fn executeJob(self: *CoreWorker, job: *const Job) void {
        var err_buf: [512]u8 = undefined;
        @memset(&err_buf, 0);

        switch (job.kind) {
            .fetch_catalog => {
                if (!self.core_initialized) {
                    self.core.setRuntimeMode(build_options.is_portable);

                    const embedded_cfg: [:0]const u8 = @embedFile("embedded_config.json");
                    self.core.setEmbeddedDefaults(
                        if (embedded_cfg.len > 0) embedded_cfg.ptr else null,
                        if (build_options.api_base_url.len > 0) build_options.api_base_url.ptr else null,
                        if (build_options.api_secret.len > 0) build_options.api_secret.ptr else null,
                    );

                    var cfg_path_buf: [1024]u8 = undefined;
                    const bundled = findBundledConfigReadOnly(&cfg_path_buf);
                    if (self.core.initCoreWithMsg(null, bundled, false, &err_buf)) |init_err| {
                        var ev = CoreEvent{ .kind = .catalog_failed, .ok = false };
                        ev.str_a.set(init_err);
                        self.pushEvent(ev);
                        return;
                    }
                    self.core_initialized = true;
                }

                var ev = CoreEvent{
                    .kind = .catalog_loaded,
                    .ok = true,
                    .is_portable = self.core.isPortable(),
                    .uses_sqlite = self.core.storageUsesSqlite(),
                };

                if (self.core.getUiState("last-selected-game") catch null) |lg| {
                    defer lg.deinit();
                    ev.last_game_id.set(lg.slice());
                }
                if (self.core.getUiState("native-backdrop-mode") catch null) |bm| {
                    defer bm.deinit();
                    ev.saved_backdrop.set(bm.slice());
                }
                if (self.core.getReleaseUrl() catch null) |ru| {
                    defer ru.deinit();
                    ev.release_url.set(ru.slice());
                }

                if (self.core.getPatchHistoryJson(null) catch null) |hist| {
                    defer hist.deinit();
                    ev.history_json_buf = dupeSlice(hist.slice());
                }

                const games_res = self.core.getGamesJson(&err_buf) catch {
                    const emsg = std.mem.sliceTo(&err_buf, 0);
                    const err_txt = if (emsg.len > 0) emsg else "Không thể tải danh sách game từ máy chủ.";
                    if (self.core.getUiState("cached-catalog-json") catch null) |cached| {
                        defer cached.deinit();
                        if (hasValidCachedCatalogJson(cached.slice())) {
                            ev.from_cache = true;
                            ev.str_a.set(err_txt);
                            ev.json_buf = dupeSlice(cached.slice());
                            ev.saved_dirs_json_buf = self.buildSavedDirsJson(cached.slice());
                            self.pushEvent(ev);
                            return;
                        }
                    }
                    var fev = CoreEvent{
                        .kind = .catalog_failed,
                        .ok = false,
                        .is_portable = ev.is_portable,
                        .uses_sqlite = ev.uses_sqlite,
                        .history_json_buf = ev.history_json_buf,
                        .release_url = ev.release_url,
                    };
                    fev.str_a.set(err_txt);
                    self.pushEvent(fev);
                    return;
                };
                defer games_res.deinit();
                if (hasValidCachedCatalogJson(games_res.slice())) {
                    self.core.setUiState("cached-catalog-json", games_res.ptr) catch {};
                }
                ev.json_buf = dupeSlice(games_res.slice());

                ev.saved_dirs_json_buf = self.buildSavedDirsJson(games_res.slice());
                self.pushEvent(ev);
            },

            .fetch_versions => {
                const res = self.core.getGameVersionsJson(job.str_a.cstr(), &err_buf) catch {
                    var ev = CoreEvent{ .kind = .versions_loaded, .ok = false };
                    ev.str_a.set(job.str_a.slice());
                    ev.str_b.set(std.mem.sliceTo(&err_buf, 0));
                    self.pushEvent(ev);
                    return;
                };
                defer res.deinit();
                var ev = CoreEvent{ .kind = .versions_loaded, .ok = true };
                ev.str_a.set(job.str_a.slice());
                ev.json_buf = dupeSlice(res.slice());
                self.pushEvent(ev);
            },

            .save_game_dir => {
                self.core.setGameDir(job.str_a.cstr(), job.str_b.cstr()) catch {};
            },

            .save_ui_state => {
                self.core.setUiState(job.str_a.cstr(), job.str_b.cstr()) catch {};
            },

            .install_patch => {
                self.resetCancel();
                self.core.setGameDir(job.str_a.cstr(), job.str_b.cstr()) catch {};
                const res = self.core.installPatchJson(
                    job.str_a.cstr(),
                    job.str_b.cstr(),
                    &self.cancel_flag,
                    workerProgressCallback,
                    self,
                    &err_buf,
                ) catch {
                    var ev = CoreEvent{ .kind = .patch_finished, .ok = false, .is_uninstall = false };
                    ev.str_a.set(job.str_a.slice());
                    const emsg = std.mem.sliceTo(&err_buf, 0);
                    ev.str_b.set(if (emsg.len > 0) emsg else "Cài đặt thất bại — đã hoàn tác tệp gốc.");
                    if (self.core.getPatchHistoryJson(null) catch null) |hist| {
                        defer hist.deinit();
                        ev.history_json_buf = dupeSlice(hist.slice());
                    }
                    self.pushEvent(ev);
                    return;
                };
                defer res.deinit();
                var ev = CoreEvent{ .kind = .patch_finished, .ok = true, .is_uninstall = false };
                ev.str_a.set(job.str_a.slice());
                ev.json_buf = dupeSlice(res.slice());
                if (self.core.getPatchHistoryJson(null) catch null) |hist| {
                    defer hist.deinit();
                    ev.history_json_buf = dupeSlice(hist.slice());
                }
                self.pushEvent(ev);
            },

            .uninstall_patch => {
                self.resetCancel();
                const res = self.core.uninstallPatchJson(
                    job.str_a.cstr(),
                    job.str_b.cstr(),
                    &self.cancel_flag,
                    workerProgressCallback,
                    self,
                    &err_buf,
                ) catch {
                    var ev = CoreEvent{ .kind = .patch_finished, .ok = false, .is_uninstall = true };
                    ev.str_a.set(job.str_a.slice());
                    const emsg = std.mem.sliceTo(&err_buf, 0);
                    ev.str_b.set(if (emsg.len > 0) emsg else "Không thể gỡ bản Việt hóa.");
                    if (self.core.getPatchHistoryJson(null) catch null) |hist| {
                        defer hist.deinit();
                        ev.history_json_buf = dupeSlice(hist.slice());
                    }
                    self.pushEvent(ev);
                    return;
                };
                defer res.deinit();
                var ev = CoreEvent{ .kind = .patch_finished, .ok = true, .is_uninstall = true };
                ev.str_a.set(job.str_a.slice());
                ev.json_buf = dupeSlice(res.slice());
                if (self.core.getPatchHistoryJson(null) catch null) |hist| {
                    defer hist.deinit();
                    ev.history_json_buf = dupeSlice(hist.slice());
                }
                self.pushEvent(ev);
            },

            .run_game => {
                var ev = CoreEvent{ .kind = .launch_finished, .ok = true };
                self.core.runGame(job.str_a.cstr(), &err_buf) catch {
                    ev.ok = false;
                    const emsg = std.mem.sliceTo(&err_buf, 0);
                    ev.str_a.set(if (emsg.len > 0) emsg else "Không thể khởi chạy tệp thực thi của game.");
                    self.pushEvent(ev);
                    return;
                };
                ev.str_a.set("Đã khởi chạy game.");
                self.pushEvent(ev);
            },

            .run_steam => {
                var ev = CoreEvent{ .kind = .launch_finished, .ok = true };
                self.core.runSteam(job.str_a.cstr(), &err_buf) catch {
                    ev.ok = false;
                    const emsg = std.mem.sliceTo(&err_buf, 0);
                    ev.str_a.set(if (emsg.len > 0) emsg else "Không thể mở Steam.");
                    self.pushEvent(ev);
                    return;
                };
                ev.str_a.set("Đang mở game qua Steam...");
                self.pushEvent(ev);
            },

            .check_portable_update => {
                const res = self.core.getPortableUpdateInfoJson(state.APP_VERSION, &err_buf) catch {
                    var ev = CoreEvent{ .kind = .update_checked, .ok = false };
                    const emsg = std.mem.sliceTo(&err_buf, 0);
                    ev.str_a.set(if (emsg.len > 0) emsg else "Không thể kiểm tra cập nhật từ GitHub.");
                    self.pushEvent(ev);
                    return;
                };
                defer res.deinit();
                var ev = CoreEvent{ .kind = .update_checked, .ok = true };
                ev.json_buf = dupeSlice(res.slice());
                self.pushEvent(ev);
            },

            .install_portable_update => {
                self.resetCancel();
                const res = self.core.installPortableUpdateJson(state.APP_VERSION, &self.cancel_flag, &err_buf) catch {
                    var ev = CoreEvent{ .kind = .update_installed, .ok = false };
                    const emsg = std.mem.sliceTo(&err_buf, 0);
                    const fallback_err = if (build_options.is_portable)
                        "Cập nhật Portable thất bại."
                    else
                        "Cập nhật bản cài đặt thất bại.";
                    ev.str_a.set(if (emsg.len > 0) emsg else fallback_err);
                    self.pushEvent(ev);
                    return;
                };
                defer res.deinit();
                var ev = CoreEvent{ .kind = .update_installed, .ok = true };
                ev.json_buf = dupeSlice(res.slice());
                self.pushEvent(ev);
            },
        }
    }

    fn buildSavedDirsJson(self: *CoreWorker, games_json: []const u8) ?[]u8 {
        const GameIdOnly = struct { id: []const u8 = "" };
        const parsed = std.json.parseFromSlice([]GameIdOnly, std.heap.c_allocator, games_json, .{
            .ignore_unknown_fields = true,
        }) catch return null;
        defer parsed.deinit();

        var out: std.ArrayList(u8) = .empty;
        defer out.deinit(std.heap.c_allocator);
        out.append(std.heap.c_allocator, '[') catch return null;

        var first = true;
        for (parsed.value) |g| {
            if (g.id.len == 0) continue;
            var id_c: state.FixedStr(96) = .{};
            id_c.set(g.id);
            const maybe_dir = self.core.getGameDir(id_c.cstr()) catch null;
            if (maybe_dir) |d| {
                defer d.deinit();
                if (!first) out.append(std.heap.c_allocator, ',') catch return null;
                first = false;
                appendJsonPair(&out, g.id, d.slice()) catch return null;
            }
        }
        out.append(std.heap.c_allocator, ']') catch return null;
        return std.heap.c_allocator.dupe(u8, out.items) catch null;
    }
};

fn appendJsonEscaped(out: *std.ArrayList(u8), s: []const u8) !void {
    try out.append(std.heap.c_allocator, '"');
    for (s) |ch| {
        switch (ch) {
            '"' => try out.appendSlice(std.heap.c_allocator, "\\\""),
            '\\' => try out.appendSlice(std.heap.c_allocator, "\\\\"),
            '\n' => try out.appendSlice(std.heap.c_allocator, "\\n"),
            '\r' => try out.appendSlice(std.heap.c_allocator, "\\r"),
            '\t' => try out.appendSlice(std.heap.c_allocator, "\\t"),
            else => try out.append(std.heap.c_allocator, ch),
        }
    }
    try out.append(std.heap.c_allocator, '"');
}

fn appendJsonPair(out: *std.ArrayList(u8), id: []const u8, dir: []const u8) !void {
    try out.appendSlice(std.heap.c_allocator, "{\"id\":");
    try appendJsonEscaped(out, id);
    try out.appendSlice(std.heap.c_allocator, ",\"dir\":");
    try appendJsonEscaped(out, dir);
    try out.append(std.heap.c_allocator, '}');
}

pub fn freeEventBuffers(ev: CoreEvent) void {
    if (ev.json_buf) |b| std.heap.c_allocator.free(b);
    if (ev.history_json_buf) |b| std.heap.c_allocator.free(b);
    if (ev.saved_dirs_json_buf) |b| std.heap.c_allocator.free(b);
}

fn workerProgressCallback(
    stage: i32,
    percent: i32,
    bytes_done: i64,
    bytes_total: i64,
    files_done: i32,
    files_total: i32,
    current_file: [*:0]const u8,
    user_data: ?*anyopaque,
) callconv(.c) void {
    const self: *CoreWorker = @ptrCast(@alignCast(user_data orelse return));
    const file_slice = std.mem.span(current_file);

    EnterCriticalSection(&self.prog_cs);
    self.progress.stage = stage;
    self.progress.percent = percent;
    self.progress.bytes_done = bytes_done;
    self.progress.bytes_total = bytes_total;
    self.progress.files_done = files_done;
    self.progress.files_total = files_total;
    self.progress.current_file.set(file_slice);
    self.progress.dirty = true;
    const now_ms = GetTickCount64();
    const should_post = (now_ms - self.last_prog_post_ms >= 32) or (percent >= 100) or (stage == core_ffi.GH_STAGE_ROLLBACK);
    if (should_post) self.last_prog_post_ms = now_ms;
    LeaveCriticalSection(&self.prog_cs);

    if (should_post and self.hwnd != null) {
        _ = PostMessageW(self.hwnd, WM_APP_CORE_EVENT, 1, 0);
    }
}

fn coreThreadMain(param: ?*anyopaque) callconv(.winapi) DWORD {
    const self: *CoreWorker = @ptrCast(@alignCast(param orelse return 0));
    self.core.threadAttach();
    defer self.core.threadDetach();
    while (self.stop_flag.load(.acquire) == 0) {
        if (self.popJob()) |job| {
            self.executeJob(&job);
        } else {
            _ = WaitForSingleObject(self.wake_ev, INFINITE);
        }
    }
    return 0;
}

fn coverThreadMain(param: ?*anyopaque) callconv(.winapi) DWORD {
    const self: *CoreWorker = @ptrCast(@alignCast(param orelse return 0));
    self.core.threadAttach();
    defer self.core.threadDetach();
    var err_buf: [256]u8 = undefined;
    while (self.stop_flag.load(.acquire) == 0) {
        if (self.popCoverReq()) |req| {
            @memset(&err_buf, 0);
            const path_owned = self.core.fetchCoverFile(req.url.cstr(), &err_buf) catch continue;
            defer path_owned.deinit();
            var ev = CoreEvent{
                .kind = .cover_downloaded,
                .ok = true,
                .gen = req.gen,
                .index = req.game_index,
            };
            ev.str_a.set(path_owned.slice());
            self.pushEvent(ev);
        } else {
            _ = WaitForSingleObject(self.cover_ev, INFINITE);
        }
    }
    return 0;
}

const JsonGameDto = struct {
    id: []const u8 = "",
    slug: []const u8 = "",
    title: []const u8 = "",
    description: []const u8 = "",
    note: []const u8 = "",
    vietnameseVersion: []const u8 = "",
    credits: []const u8 = "",
    imageUrl: []const u8 = "",
    releaseState: []const u8 = "Release",
    patchManifestUrl: []const u8 = "",
    updatedAt: []const u8 = "",
    latestVersion: []const u8 = "",
    latestChangelog: []const u8 = "",
    latestPublishedAt: []const u8 = "",
    engineProfileId: []const u8 = "",
    steamId: []const u8 = "",
};

const JsonVersionDto = struct {
    version: []const u8 = "",
    changelog: []const u8 = "",
    publishedAt: []const u8 = "",
};

const JsonHistoryDto = struct {
    id: i64 = 0,
    gameId: []const u8 = "",
    installedVersion: []const u8 = "",
    installedAt: []const u8 = "",
    backupDir: []const u8 = "",
    status: []const u8 = "success",
    message: []const u8 = "",
};

const JsonSavedDirDto = struct {
    id: []const u8 = "",
    dir: []const u8 = "",
};

const JsonPortableUpdateDto = struct {
    currentVersion: []const u8 = "",
    latestVersion: []const u8 = "",
    updateAvailable: bool = false,
    releaseNotes: []const u8 = "",
};

pub fn applyHistoryJson(app: *state.AppState, json_bytes: []const u8) void {
    const parsed = std.json.parseFromSlice([]JsonHistoryDto, std.heap.c_allocator, json_bytes, .{
        .ignore_unknown_fields = true,
    }) catch return;
    defer parsed.deinit();

    app.history_count = 0;
    for (parsed.value) |item| {
        if (app.history_count >= state.MAX_HISTORY) break;
        var h = &app.history[app.history_count];
        h.* = .{};
        h.id = item.id;
        h.game_id.set(item.gameId);
        h.installed_version.set(item.installedVersion);
        h.installed_at.set(item.installedAt);
        h.backup_dir.set(item.backupDir);
        h.status = state.parseHistoryStatus(item.status);
        h.message.set(item.message);
        app.history_count += 1;
    }
    app.recomputeInstallStatesFromHistory();
}

pub fn hasValidCachedCatalogJson(json_bytes: []const u8) bool {
    if (json_bytes.len < 2) return false;
    const parsed = std.json.parseFromSlice([]JsonGameDto, std.heap.c_allocator, json_bytes, .{
        .ignore_unknown_fields = true,
    }) catch return false;
    defer parsed.deinit();
    if (parsed.value.len == 0) return false;
    for (parsed.value) |dto| {
        if (dto.id.len > 0 and dto.title.len > 0) return true;
    }
    return false;
}

pub fn applyGamesJson(app: *state.AppState, g_opt: ?*d2d.Gfx, worker: *CoreWorker, json_bytes: []const u8, saved_dirs_json: ?[]const u8) bool {
    const parsed = std.json.parseFromSlice([]JsonGameDto, std.heap.c_allocator, json_bytes, .{
        .ignore_unknown_fields = true,
    }) catch return false;
    defer parsed.deinit();
    if (parsed.value.len == 0) return false;

    var prev_active_id: state.FixedStr(96) = .{};
    if (app.game_count > 0) {
        prev_active_id.set(app.games[app.nearestIndex()].id.slice());
    }
    var old_count: usize = app.game_count;
    var old_games: []state.LiveGame = &.{};
    if (old_count > 0) {
        if (std.heap.c_allocator.alloc(state.LiveGame, old_count)) |buf| {
            old_games = buf;
            for (0..old_count) |k| old_games[k] = app.games[k];
        } else |_| {
            app.releaseGpuCaches();
            old_count = 0;
        }
    }
    defer if (old_games.len > 0) std.heap.c_allocator.free(old_games);
    var transferred_gpu: [state.MAX_GAMES]bool = @splat(false);

    app.catalog_gen +%= 1;
    const gen = app.catalog_gen;
    app.game_count = 0;

    for (parsed.value, 0..) |dto, i| {
        if (i >= state.MAX_GAMES) break;
        var gm = &app.games[i];
        gm.* = .{};
        gm.id.set(dto.id);
        gm.slug.set(dto.slug);
        gm.title.set(dto.title);
        gm.description.set(dto.description);
        gm.note.set(dto.note);
        gm.vietnamese_version.set(if (dto.vietnameseVersion.len > 0) dto.vietnameseVersion else dto.latestVersion);
        gm.credits.set(dto.credits);
        gm.image_url.set(dto.imageUrl);
        gm.release_state = state.parseReleaseState(dto.releaseState);
        gm.engine_profile.set(if (dto.engineProfileId.len > 0) dto.engineProfileId else "Native");
        gm.steam_id.set(dto.steamId);
        gm.patch_manifest_url.set(dto.patchManifestUrl);
        gm.updated_at.set(dto.updatedAt);
        gm.latest_version.set(dto.latestVersion);
        gm.latest_changelog.set(dto.latestChangelog);
        gm.latest_published_at.set(dto.latestPublishedAt);
        gm.palette = state.defaultPaletteForIndex(i);
        gm.motif = state.fallbackMotifForSlug(dto.slug, i);

        if (dto.latestVersion.len > 0) {
            gm.versions[0].version.set(dto.latestVersion);
            gm.versions[0].published_at.set(dto.latestPublishedAt);
            gm.versions[0].changelog.set(dto.latestChangelog);
            gm.version_count = 1;
        }

        for (0..old_count) |k| {
            if (!std.mem.eql(u8, old_games[k].id.slice(), dto.id)) continue;
            gm.saved_exe_path = old_games[k].saved_exe_path;
            if (old_games[k].versions_loaded) {
                gm.versions = old_games[k].versions;
                gm.version_count = old_games[k].version_count;
                gm.versions_loaded = true;
            }
            if (!transferred_gpu[k] and std.mem.eql(u8, old_games[k].image_url.slice(), dto.imageUrl) and old_games[k].cover_bitmap != null) {
                gm.cover_bitmap = old_games[k].cover_bitmap;
                gm.ambient_bitmap = old_games[k].ambient_bitmap;
                gm.palette = old_games[k].palette;
                gm.has_real_cover = old_games[k].has_real_cover;
                transferred_gpu[k] = true;
            }
            break;
        }

        app.game_count += 1;
    }

    for (0..old_count) |k| {
        if (transferred_gpu[k]) continue;
        if (old_games[k].cover_bitmap) |bmp| d2d.Gfx.destroyBitmap(bmp);
        if (old_games[k].ambient_bitmap) |abmp| d2d.Gfx.destroyBitmap(abmp);
    }

    if (saved_dirs_json) |sdj| {
        if (std.json.parseFromSlice([]JsonSavedDirDto, std.heap.c_allocator, sdj, .{ .ignore_unknown_fields = true })) |sd_parsed| {
            defer sd_parsed.deinit();
            for (sd_parsed.value) |entry| {
                if (app.findGameIndexById(entry.id)) |gi| {
                    app.games[gi].saved_exe_path.set(entry.dir);
                }
            }
        } else |_| {}
    }

    app.recomputeInstallStatesFromHistory();

    if (old_count > 0 and prev_active_id.len > 0 and app.game_count > 0) {
        if (app.findGameIndexById(prev_active_id.slice())) |new_idx| {
            if (new_idx != app.nearestIndex()) {
                app.focusGameIndex(new_idx);
            }
        } else {
            const clamped = @min(app.nearestIndex(), app.game_count - 1);
            app.focusGameIndex(clamped);
        }
    }

    for (0..app.game_count) |gi| {
        if (app.games[gi].cover_bitmap == null or app.games[gi].ambient_bitmap == null) {
            if (g_opt) |g| app.bakeFallbackCoverForGame(g, gi);
        }
        if (!app.games[gi].has_real_cover) {
            const img_url = app.games[gi].image_url.slice();
            if (img_url.len > 0) {
                worker.enqueueCover(gen, gi, img_url);
            }
        }
    }
    return app.game_count > 0;
}

pub fn applyVersionsJson(app: *state.AppState, slug: []const u8, json_bytes: []const u8) void {
    const parsed = std.json.parseFromSlice([]JsonVersionDto, std.heap.c_allocator, json_bytes, .{
        .ignore_unknown_fields = true,
    }) catch return;
    defer parsed.deinit();

    for (0..app.game_count) |gi| {
        if (!std.mem.eql(u8, app.games[gi].slug.slice(), slug)) continue;
        app.games[gi].version_count = 0;
        for (parsed.value) |v| {
            if (app.games[gi].version_count >= state.MAX_VERSIONS) break;
            var slot = &app.games[gi].versions[app.games[gi].version_count];
            slot.* = .{};
            slot.version.set(v.version);
            slot.published_at.set(v.publishedAt);
            slot.changelog.set(v.changelog);
            app.games[gi].version_count += 1;
        }
        app.games[gi].versions_loaded = true;
        app.games[gi].versions_loading = false;
        break;
    }
}

pub fn applyPortableUpdateJson(app: *state.AppState, json_bytes: []const u8) void {
    const parsed = std.json.parseFromSlice(JsonPortableUpdateDto, std.heap.c_allocator, json_bytes, .{
        .ignore_unknown_fields = true,
    }) catch return;
    defer parsed.deinit();
    const dto = parsed.value;
    app.update_available = dto.updateAvailable;
    app.update_latest_ver.set(dto.latestVersion);
    if (dto.updateAvailable) {
        var buf: [160]u8 = undefined;
        const msg = std.fmt.bufPrint(&buf, "Có phiên bản mới v{s} (hiện tại v{s}).", .{ dto.latestVersion, dto.currentVersion }) catch "Có phiên bản mới.";
        app.update_status_msg.set(msg);
        app.showToast(msg);
    } else {
        var buf: [160]u8 = undefined;
        const msg = std.fmt.bufPrint(&buf, "Bạn đang dùng phiên bản mới nhất (v{s}).", .{dto.currentVersion}) catch "Bạn đang dùng bản mới nhất.";
        app.update_status_msg.set(msg);
        app.showToast(msg);
    }
}

test "hasValidCachedCatalogJson rejects empty or malformed payloads and accepts valid game array" {
    try std.testing.expect(!hasValidCachedCatalogJson(""));
    try std.testing.expect(!hasValidCachedCatalogJson("{}"));
    try std.testing.expect(!hasValidCachedCatalogJson("[]"));
    try std.testing.expect(!hasValidCachedCatalogJson("[{\"id\":\"\",\"title\":\"Missing ID\"}]"));
    try std.testing.expect(hasValidCachedCatalogJson("[{\"id\":\"1\",\"slug\":\"dream\",\"title\":\"Dreamin' Her\"}]"));
}
