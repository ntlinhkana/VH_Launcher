const std = @import("std");

pub const SpringConfig = struct {
    stiffness: f32 = 185.0,
    damping: f32 = 25.0,
    epsilon: f32 = 0.0006,
};

/// Exact closed-form analytical damped harmonic oscillator.
/// Unconditionally stable and frame-rate invariant across 60Hz, 120Hz, 144Hz,
/// 240Hz, and arbitrary OS frame hitches (zero Euler integration drift or bounce).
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

    /// Advances the spring analytically by `raw_dt` (clamped <= 0.05s).
    /// Returns true while still moving; snaps cleanly to target at rest.
    pub fn step(self: *Spring, raw_dt: f32, cfg: SpringConfig) bool {
        const dt = std.math.clamp(raw_dt, 0.0001, 0.05);
        const x0 = self.value - self.target;
        const v0 = self.velocity;

        if (@abs(x0) < cfg.epsilon and @abs(v0) < cfg.epsilon) {
            self.value = self.target;
            self.velocity = 0.0;
            return false;
        }

        const k = @max(cfg.stiffness, 1.0);
        const c = @max(cfg.damping, 0.0);
        const omega0 = @sqrt(k);
        const zeta = c / (2.0 * omega0);

        var x: f32 = 0.0;
        var v: f32 = 0.0;

        if (zeta < 0.9999) {
            // Underdamped regime: x(t) = e^(-z*w0*t) * (c1*cos(wd*t) + c2*sin(wd*t))
            const wd = omega0 * @sqrt(@max(1.0 - zeta * zeta, 1e-6));
            const decay = @exp(-zeta * omega0 * dt);
            const c1 = x0;
            const c2 = (v0 + zeta * omega0 * x0) / wd;
            const cos_t = @cos(wd * dt);
            const sin_t = @sin(wd * dt);
            x = decay * (c1 * cos_t + c2 * sin_t);
            v = decay * ((-zeta * omega0 * c1 + wd * c2) * cos_t + (-zeta * omega0 * c2 - wd * c1) * sin_t);
        } else if (zeta <= 1.0001) {
            // Critically damped regime: x(t) = e^(-w0*t) * (c1 + c2*t)
            const decay = @exp(-omega0 * dt);
            const c1 = x0;
            const c2 = v0 + omega0 * x0;
            x = decay * (c1 + c2 * dt);
            v = decay * (c2 - omega0 * (c1 + c2 * dt));
        } else {
            // Overdamped regime: x(t) = c1*e^(r1*t) + c2*e^(r2*t)
            const root = omega0 * @sqrt(@max(zeta * zeta - 1.0, 1e-6));
            const r1 = -zeta * omega0 + root;
            const r2 = -zeta * omega0 - root;
            const inv_diff = 1.0 / (r1 - r2);
            const c1 = (v0 - r2 * x0) * inv_diff;
            const c2 = (r1 * x0 - v0) * inv_diff;
            const e1 = @exp(r1 * dt);
            const e2 = @exp(r2 * dt);
            x = c1 * e1 + c2 * e2;
            v = c1 * r1 * e1 + c2 * r2 * e2;
        }

        self.value = self.target + x;
        self.velocity = v;

        if (@abs(x) < cfg.epsilon and @abs(v) < cfg.epsilon) {
            self.value = self.target;
            self.velocity = 0.0;
            return false;
        }
        return true;
    }
};

/// Fixed-capacity ring buffer with trimmed-median outlier rejection for frame `dt`.
/// Eliminates single-frame Windows scheduler / DWM / wake-from-idle spikes.
pub const DtSmoother = struct {
    const CAP = 5;
    ring: [CAP]f32 = @splat(1.0 / 60.0),
    count: usize = 0,
    head: usize = 0,

    pub fn reset(self: *DtSmoother) void {
        self.count = 0;
        self.head = 0;
    }

    pub fn push(self: *DtSmoother, raw_dt: f32) f32 {
        const clamped = std.math.clamp(raw_dt, 0.001, 0.05);
        self.ring[self.head] = clamped;
        self.head = (self.head + 1) % CAP;
        if (self.count < CAP) self.count += 1;

        var sorted: [CAP]f32 = undefined;
        for (0..self.count) |i| sorted[i] = self.ring[i];
        // Insertion sort on <= 5 elements (O(1) bounded, zero allocation)
        for (1..self.count) |i| {
            const key = sorted[i];
            var j = i;
            while (j > 0 and sorted[j - 1] > key) : (j -= 1) {
                sorted[j] = sorted[j - 1];
            }
            sorted[j] = key;
        }

        if (self.count >= 5) {
            // Trimmed mean of middle 3 samples rejects both high and low outliers
            return (sorted[1] + sorted[2] + sorted[3]) / 3.0;
        } else if (self.count >= 3) {
            return sorted[self.count / 2];
        }
        return clamped;
    }
};

/// Time-windowed circular ring buffer + Ordinary Least Squares (OLS) slope estimator
/// for smooth, glitch-free pointer drag/flick release velocity.
pub const VelocityTracker = struct {
    const CAP = 12;
    const WINDOW_SEC: f64 = 0.095;

    const Sample = struct {
        pos: f32 = 0.0,
        time: f64 = 0.0,
    };

    ring: [CAP]Sample = @splat(.{}),
    count: usize = 0,
    head: usize = 0,

    pub fn reset(self: *VelocityTracker) void {
        self.count = 0;
        self.head = 0;
    }

    pub fn add(self: *VelocityTracker, pos: f32, time_sec: f64) void {
        self.ring[self.head] = .{ .pos = pos, .time = time_sec };
        self.head = (self.head + 1) % CAP;
        if (self.count < CAP) self.count += 1;
    }

    /// Computes OLS velocity (units/sec) across samples inside the recent time window.
    pub fn velocity(self: *const VelocityTracker, now_sec: f64) f32 {
        if (self.count < 2) return 0.0;

        var n: usize = 0;
        var sum_t: f64 = 0.0;
        var sum_x: f64 = 0.0;
        var ts: [CAP]f64 = undefined;
        var xs: [CAP]f64 = undefined;

        for (0..self.count) |i| {
            const idx = (self.head + CAP - 1 - i) % CAP;
            const s = self.ring[idx];
            const age = now_sec - s.time;
            if (age < 0.0 or age > WINDOW_SEC) continue;
            ts[n] = s.time - now_sec;
            xs[n] = @floatCast(s.pos);
            sum_t += ts[n];
            sum_x += xs[n];
            n += 1;
        }
        if (n < 2) return 0.0;

        const nf: f64 = @floatFromInt(n);
        const mean_t = sum_t / nf;
        const mean_x = sum_x / nf;

        var num: f64 = 0.0;
        var den: f64 = 0.0;
        for (0..n) |i| {
            const dt_i = ts[i] - mean_t;
            num += dt_i * (xs[i] - mean_x);
            den += dt_i * dt_i;
        }
        if (den < 1e-7) return 0.0;
        return @floatCast(num / den);
    }
};

/// Finite-state machine for the titlebar Refresh icon:
/// `.idle -> .spinning -> .settling -> .idle`
/// Smoothly ramps angular speed while fetching, then glides via analytical
/// critically damped spring to the next full 2π revolution and snaps to 0 (0% idle CPU).
pub const RefreshSpinner = struct {
    pub const Mode = enum { idle, spinning, settling };

    const TWO_PI: f32 = std.math.pi * 2.0;
    const TARGET_SPEED: f32 = TWO_PI * 1.20; // 1.2 rotations/sec

    mode: Mode = .idle,
    angle: f32 = 0.0,
    ang_vel: f32 = 0.0,
    settle_spring: Spring = Spring.init(0.0),

    pub fn start(self: *RefreshSpinner) void {
        if (self.mode == .settling) {
            self.angle = @mod(self.settle_spring.value, TWO_PI);
            if (self.angle < 0.0) self.angle += TWO_PI;
            self.ang_vel = @max(self.settle_spring.velocity, TARGET_SPEED * 0.35);
        } else if (self.mode == .idle) {
            self.angle = 0.0;
            self.ang_vel = TARGET_SPEED * 0.25;
        }
        self.mode = .spinning;
    }

    pub fn finish(self: *RefreshSpinner) void {
        if (self.mode != .spinning) return;
        const cur = @mod(self.angle, TWO_PI);
        const norm = if (cur < 0.0) cur + TWO_PI else cur;
        // Finish at the next full turn; if almost done (< 0.32 turn left), allow one crisp turn
        const target_angle: f32 = if (TWO_PI - norm < TWO_PI * 0.32) TWO_PI * 2.0 else TWO_PI;
        self.settle_spring.value = norm;
        self.settle_spring.velocity = @max(self.ang_vel, TARGET_SPEED * 0.5);
        self.settle_spring.target = target_angle;
        self.mode = .settling;
    }

    pub fn step(self: *RefreshSpinner, dt: f32) bool {
        switch (self.mode) {
            .idle => return false,
            .spinning => {
                // Smooth exponential ramp up to TARGET_SPEED
                const blend = 1.0 - @exp(-11.0 * dt);
                self.ang_vel = lerp(self.ang_vel, TARGET_SPEED, blend);
                self.angle = @mod(self.angle + self.ang_vel * dt, TWO_PI);
                return true;
            },
            .settling => {
                // Critically damped settle to exact 0 mod 2π (k=110, c=2*sqrt(110)=20.98)
                const cfg = SpringConfig{
                    .stiffness = 110.0,
                    .damping = 21.0,
                    .epsilon = 0.004,
                };
                const moving = self.settle_spring.step(dt, cfg);
                if (!moving) {
                    self.angle = 0.0;
                    self.ang_vel = 0.0;
                    self.mode = .idle;
                    return false;
                }
                self.angle = @mod(self.settle_spring.value, TWO_PI);
                return true;
            },
        }
    }

    pub fn isActive(self: *const RefreshSpinner) bool {
        return self.mode != .idle;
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

/// Perceptually smooth gamma-2.0 linear-light ARGB color interpolation
/// (prevents dark muddy mid-tones when cross-fading luminous adaptive palettes).
pub fn lerpArgb(a: u32, b: u32, t_in: f32) u32 {
    const t = clamp01(t_in);
    const aa: f32 = @floatFromInt((a >> 24) & 0xFF);
    const ar: f32 = @as(f32, @floatFromInt((a >> 16) & 0xFF)) / 255.0;
    const ag: f32 = @as(f32, @floatFromInt((a >> 8) & 0xFF)) / 255.0;
    const ab: f32 = @as(f32, @floatFromInt(a & 0xFF)) / 255.0;

    const ba: f32 = @floatFromInt((b >> 24) & 0xFF);
    const br: f32 = @as(f32, @floatFromInt((b >> 16) & 0xFF)) / 255.0;
    const bg: f32 = @as(f32, @floatFromInt((b >> 8) & 0xFF)) / 255.0;
    const bb: f32 = @as(f32, @floatFromInt(b & 0xFF)) / 255.0;

    const lr = @sqrt(@max(0.0, lerp(ar * ar, br * br, t)));
    const lg = @sqrt(@max(0.0, lerp(ag * ag, bg * bg, t)));
    const lb = @sqrt(@max(0.0, lerp(ab * ab, bb * bb, t)));

    const oa: u32 = @intFromFloat(std.math.clamp(@round(lerp(aa, ba, t)), 0.0, 255.0));
    const or_: u32 = @intFromFloat(std.math.clamp(@round(lr * 255.0), 0.0, 255.0));
    const og: u32 = @intFromFloat(std.math.clamp(@round(lg * 255.0), 0.0, 255.0));
    const ob: u32 = @intFromFloat(std.math.clamp(@round(lb * 255.0), 0.0, 255.0));
    return (oa << 24) | (or_ << 16) | (og << 8) | ob;
}

pub fn withAlpha(argb: u32, alpha: f32) u32 {
    const a: u32 = @intFromFloat(std.math.clamp(@round(clamp01(alpha) * 255.0), 0.0, 255.0));
    return (a << 24) | (argb & 0x00FFFFFF);
}

test "Analytical Spring converges cleanly and is frame-rate invariant across 60Hz and 120Hz" {
    const cfg = SpringConfig{ .stiffness = 185.0, .damping = 25.0 };
    var s60 = Spring.init(0.0);
    s60.target = 1.0;
    for (0..18) |_| _ = s60.step(1.0 / 60.0, cfg); // 0.3s

    var s120 = Spring.init(0.0);
    s120.target = 1.0;
    for (0..36) |_| _ = s120.step(1.0 / 120.0, cfg); // 0.3s

    try std.testing.expectApproxEqAbs(s60.value, s120.value, 0.0002);
    try std.testing.expectApproxEqAbs(s60.velocity, s120.velocity, 0.001);

    var steps: usize = 0;
    while (s60.step(1.0 / 60.0, cfg) and steps < 300) : (steps += 1) {}
    try std.testing.expect(steps < 120);
    try std.testing.expectEqual(@as(f32, 1.0), s60.value);
    try std.testing.expectEqual(@as(f32, 0.0), s60.velocity);
}

test "DtSmoother rejects single-frame OS jitter spike" {
    var sm = DtSmoother{};
    _ = sm.push(0.0166);
    _ = sm.push(0.0167);
    _ = sm.push(0.0166);
    _ = sm.push(0.0167);
    const out = sm.push(0.0500); // OS hitch spike
    try std.testing.expect(out < 0.018);
}

test "VelocityTracker OLS estimates drag velocity accurately" {
    var vt = VelocityTracker{};
    vt.add(0.0, 1.000);
    vt.add(0.2, 1.020);
    vt.add(0.4, 1.040);
    vt.add(0.6, 1.060);
    const v = vt.velocity(1.060);
    try std.testing.expectApproxEqAbs(@as(f32, 10.0), v, 0.05);
}

test "RefreshSpinner spins and settles cleanly back to 0 idle" {
    var sp = RefreshSpinner{};
    try std.testing.expect(!sp.isActive());
    sp.start();
    for (0..25) |_| try std.testing.expect(sp.step(1.0 / 60.0));
    sp.finish();
    var settle_steps: usize = 0;
    while (sp.step(1.0 / 60.0) and settle_steps < 240) : (settle_steps += 1) {}
    try std.testing.expect(!sp.isActive());
    try std.testing.expectEqual(@as(f32, 0.0), sp.angle);
}

test "wrapSignedDistance handles 4-card circular wrap smoothly" {
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), wrapSignedDistance(0, 0.0, 4), 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, -1.0), wrapSignedDistance(3, 0.0, 4), 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), wrapSignedDistance(1, 0.0, 4), 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), wrapSignedDistance(0, 3.0, 4), 0.001);
}
