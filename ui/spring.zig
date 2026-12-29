const std = @import("std");

pub const SpringConfig = struct {
    stiffness: f32 = 185.0,
    damping: f32 = 25.0,
    epsilon: f32 = 0.0006,
};

pub const Spring = struct {
    value: f32 = 0.0,
    velocity: f32 = 0.0,
    target: f32 = 0.0,

    pub fn init(initial: f32) Spring {
        return .{ .value = initial, .velocity = 0.0, .target = initial };
    }

    pub fn snap(self: *Spring, v: f32) void {
        self.value = v;
        self.target = v;
        self.velocity = 0.0;
    }

    /// 2 sub-steps semi-implicit Euler with clamped dt (<= 0.05s).
    /// Returns true while still moving; snaps cleanly to target at rest.
    pub fn step(self: *Spring, raw_dt: f32, cfg: SpringConfig) bool {
        const dt = std.math.clamp(raw_dt, 0.0001, 0.05);
        const sub_dt = dt * 0.5;
        inline for (0..2) |_| {
            const force = -cfg.stiffness * (self.value - self.target) - cfg.damping * self.velocity;
            self.velocity += force * sub_dt;
            self.value += self.velocity * sub_dt;
        }
        if (@abs(self.value - self.target) < cfg.epsilon and @abs(self.velocity) < cfg.epsilon) {
            self.value = self.target;
            self.velocity = 0.0;
            return false;
        }
        return true;
    }
};

pub fn wrapSignedDistance(index: usize, center: f32, count: usize) f32 {
    if (count == 0) return 0.0;
    const n: f32 = @floatFromInt(count);
    const idx_f: f32 = @floatFromInt(index);
    var d = @mod(idx_f - center, n);
    if (d > n * 0.5) d -= n;
    return d;
}

pub fn modIndex(n: i32, len: usize) usize {
    if (len == 0) return 0;
    const m: i32 = @intCast(len);
    const r = @mod(n, m);
    return @intCast(r);
}

pub fn clamp01(x: f32) f32 {
    return std.math.clamp(x, 0.0, 1.0);
}

pub fn smoothstep(edge0: f32, edge1: f32, x: f32) f32 {
    if (edge1 == edge0) return if (x < edge0) 0.0 else 1.0;
    const t = clamp01((x - edge0) / (edge1 - edge0));
    return t * t * (3.0 - 2.0 * t);
}

pub fn lerp(a: f32, b: f32, t: f32) f32 {
    return a + (b - a) * t;
}

pub fn lerpArgb(a: u32, b: u32, t_in: f32) u32 {
    const t = clamp01(t_in);
    const aa: f32 = @floatFromInt((a >> 24) & 0xFF);
    const ar: f32 = @floatFromInt((a >> 16) & 0xFF);
    const ag: f32 = @floatFromInt((a >> 8) & 0xFF);
    const ab: f32 = @floatFromInt(a & 0xFF);

    const ba: f32 = @floatFromInt((b >> 24) & 0xFF);
    const br: f32 = @floatFromInt((b >> 16) & 0xFF);
    const bg: f32 = @floatFromInt((b >> 8) & 0xFF);
    const bb: f32 = @floatFromInt(b & 0xFF);

    const oa: u32 = @intFromFloat(std.math.clamp(@round(lerp(aa, ba, t)), 0.0, 255.0));
    const or_: u32 = @intFromFloat(std.math.clamp(@round(lerp(ar, br, t)), 0.0, 255.0));
    const og: u32 = @intFromFloat(std.math.clamp(@round(lerp(ag, bg, t)), 0.0, 255.0));
    const ob: u32 = @intFromFloat(std.math.clamp(@round(lerp(ab, bb, t)), 0.0, 255.0));
    return (oa << 24) | (or_ << 16) | (og << 8) | ob;
}

pub fn withAlpha(argb: u32, alpha: f32) u32 {
    const a: u32 = @intFromFloat(std.math.clamp(@round(clamp01(alpha) * 255.0), 0.0, 255.0));
    return (a << 24) | (argb & 0x00FFFFFF);
}

test "Spring converges cleanly to target and snaps to rest" {
    var s = Spring.init(0.0);
    s.target = 1.0;
    const cfg = SpringConfig{ .stiffness = 185.0, .damping = 25.0 };
    var steps: usize = 0;
    while (s.step(1.0 / 60.0, cfg) and steps < 300) : (steps += 1) {}
    try std.testing.expect(steps < 120);
    try std.testing.expectEqual(@as(f32, 1.0), s.value);
    try std.testing.expectEqual(@as(f32, 0.0), s.velocity);
}

test "wrapSignedDistance handles 4-card circular wrap smoothly" {
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), wrapSignedDistance(0, 0.0, 4), 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, -1.0), wrapSignedDistance(3, 0.0, 4), 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), wrapSignedDistance(1, 0.0, 4), 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), wrapSignedDistance(0, 3.0, 4), 0.001);
}
