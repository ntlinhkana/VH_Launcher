const app = @import("main.zig");

export fn gh_app_main() callconv(.c) i32 {
    app.runApp() catch return 1;
    return 0;
}
