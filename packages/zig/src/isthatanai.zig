//! is-that-an-ai native — núcleo del detector en Zig puro (solo `std`).
//!
//! Reproduce exactamente `spec/SPEC.md` y la referencia de Python
//! (`packages/python/isthatanai/detector.py`). Solo números: nunca contenido de
//! texto, teclas, rutas ni ventanas. Sin red, disco, variables de entorno,
//! reloj del sistema ni aleatoriedad. Sin estado global mutable: cada
//! instancia de `Detector` es independiente y usa el allocator que recibe.
//!
//! Memoria acotada: 4096 punteros y 2048 elementos para click/key/scroll/input/button/axis/discrete.
//! Al superar la capacidad se descarta la muestra más antigua. Fall closed:
//! ante config hostil, integridad rota o evidencia insuficiente el estado es
//! `measuring`, nunca `human`.

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const MAX_AGE_MS: f64 = 15000.0;
pub const DEFAULT_CONFIRMATIONS: i32 = 3;
pub const HUMAN_MAX: f64 = 0.22;
pub const AI_MIN: f64 = 0.45;
pub const EVIDENCE_MIN: f64 = 0.35;
pub const HUMAN_EVIDENCE_MIN: f64 = 0.50;
pub const HUMAN_SPAN_MS: f64 = 1500.0;
pub const DECISIVE: f64 = 0.80;
pub const STRONG: f64 = 0.60;
pub const CAP_POINTER: usize = 4096;
pub const CAP_EVENT: usize = 2048;
pub const CAP_POINTER_MAX: usize = 16384;
pub const CAP_EVENT_MAX: usize = 8192;
pub const FNV_OFFSET: u64 = 14695981039346656037;
pub const FNV_PRIME: u64 = 1099511628211;
pub const REPLAY_WINDOW: usize = 32;
pub const FINGERPRINT_CAP: usize = 1024;
pub const FEEDLOG_CAP: usize = 8192;
pub const EXACT_CAP: usize = 8192;
pub const AUDIT_CAP: usize = 1024;
pub const MAX_HOLD_MS: f64 = 10000.0;
pub const MAX_SIGNATURES: usize = 8;

/// Catálogo de firmas en orden canónico (desempate de riesgos iguales).
pub const SIGNATURE_IDS = [MAX_SIGNATURES][:0]const u8{
    "openai-skydive",
    "os-computer-use",
    "cdp-automation",
    "cloud-browser-agent",
    "llm-text-agent",
    "headless-input-agent",
    "challenge-evader",
    "replay-attack",
};

pub const State = enum {
    measuring,
    human,
    ai,
};

pub const Signature = struct {
    id: [:0]const u8 = "",
    risk: f64 = 0.0,
    confidence: f64 = 0.0,
};

pub const Config = struct {
    /// 1000..120000; fuera de rango se acota; NaN/no finito -> 15000.
    max_age_ms: f64 = MAX_AGE_MS,
    /// 1..10; fuera de rango se acota; NaN/no finito -> 3.
    confirmations: f64 = 3.0,
    /// Modo decisivo (opt-in explícito): firma top >= 0.80 decide `ai`.
    decisive_signatures: bool = false,
    /// MAX MODE (diagnostico): solo efectivo junto con el reconocimiento etico.
    max_mode: bool = false,
    /// Reconocimiento etico del desarrollador para MAX MODE (obligatorio).
    max_mode_ethics_ack: bool = false,
};

pub const Verdict = struct {
    state: State = .measuring,
    score: f64 = 0.0,
    confidence: f64 = 0.0,
    span_ms: f64 = 0.0,
    signature: ?[:0]const u8 = null,
    signature_risk: f64 = 0.0,
    signatures: [MAX_SIGNATURES]Signature = @splat(Signature{}),
    signature_count: usize = 0,
    rejected: u64 = 0,

    /// Vista de las firmas retenidas (ordenadas por riesgo descendente).
    pub fn signatureSlice(self: *const Verdict) []const Signature {
        return self.signatures[0..self.signature_count];
    }
};

// ------------------------------------------------------------------ datos

const Point = struct {
    x: f64,
    y: f64,
    t: f64,
    kind: i32,
    pointer_type: i32,
    trusted: i32,
};

const Click = struct {
    x: f64,
    y: f64,
    t: f64,
    kind: i32,
    button: i32,
    trusted: i32,
};

const Key = struct {
    t: f64,
    kind: i32,
    category: i32,
    trusted: i32,
};

const Scroll = struct {
    dx: f64,
    dy: f64,
    t: f64,
    trusted: i32,
    source: i32,
};

const Input = struct {
    t: f64,
    input_type: i32,
    trusted: i32,
};

const Button = struct {
    t: f64,
    kind: i32,
    button: i32,
    trusted: i32,
};

const Axis = struct {
    t: f64,
    axis: i32,
    value: f64,
    trusted: i32,
};

const Discrete = struct {
    t: f64,
    category: i32,
    trusted: i32,
};

const Challenge = struct {
    t: f64,
    category: i32,
    trusted: i32,
};

const ExactKey = struct {
    t: f64,
    kind: i32,
    key: i32,
    trusted: i32,
};

const ExactClick = struct {
    x: f64,
    y: f64,
    t: f64,
    kind: i32,
    button: i32,
    trusted: i32,
};

const BufferKind = enum(usize) {
    points = 0,
    clicks = 1,
    keys = 2,
    scrolls = 3,
    inputs = 4,
    buttons = 5,
    axes = 6,
    discretes = 7,
    challenges = 8,
};

const FeedLogEntry = struct {
    seq: u64,
    buffer: BufferKind,
    t: f64,
};

const Metrics = struct {
    burst: ?f64 = null,
    cadence: ?f64 = null,
    click_hold: ?f64 = null,
    warp: ?f64 = null,
    no_approach: ?f64 = null,
    hover: ?f64 = null,
    density: ?f64 = null,
    untrusted: ?f64 = null,
    click_rhythm: ?f64 = null,
    key_rhythm: ?f64 = null,
    zero_hold: ?f64 = null,
    key_hold: ?f64 = null,
    paste: ?f64 = null,
    orphan_text: ?f64 = null,
    text_rhythm: ?f64 = null,
    exact_rhythm: ?f64 = null,
    scroll_uniformity: ?f64 = null,
    button_rhythm: ?f64 = null,
    button_hold: ?f64 = null,
    zero_button_hold: ?f64 = null,
    discrete_rhythm: ?f64 = null,
    discrete_burst: ?f64 = null,
    axis_uniformity: ?f64 = null,
    challenge_risk: ?f64 = null,
};

const Volume = struct {
    moves: f64 = 0.0,
    downs: f64 = 0.0,
    key_downs: f64 = 0.0,
    inputs: f64 = 0.0,
    wheel_scrolls: f64 = 0.0,
    clicks: f64 = 0.0,
    keys: f64 = 0.0,
    global_events: f64 = 0.0,
    click_intervals: f64 = 0.0,
    button_downs: f64 = 0.0,
    discrete_events: f64 = 0.0,
    axis_samples: f64 = 0.0,
    challenges: f64 = 0.0,
    answered: f64 = 0.0,
    navigation: f64 = 0.0,
    /// -1.0 es el centinela de "sin trustedShare" (< 8 eventos globales).
    trusted_share: f64 = -1.0,
};

const Computed = struct {
    metrics: Metrics,
    volume: Volume,
};

const Metric = enum {
    burst,
    cadence,
    click_hold,
    warp,
    no_approach,
    hover,
    density,
    untrusted,
    click_rhythm,
    key_rhythm,
    zero_hold,
    key_hold,
    paste,
    orphan_text,
    text_rhythm,
    exact_rhythm,
    scroll_uniformity,
    button_rhythm,
    button_hold,
    zero_button_hold,
    discrete_rhythm,
    discrete_burst,
    axis_uniformity,
    challenge_risk,
};

const WeightEntry = struct {
    metric: Metric,
    weight: f64,
};

const FoundSignature = struct {
    id: [:0]const u8,
    risk: f64,
    confidence: f64,
    order: usize,
};

// ------------------------------------------------------------------ utilidades

fn clamp(value: f64, low: f64, high: f64) f64 {
    if (std.math.isNan(value)) return low;
    if (value < low) return low;
    if (value > high) return high;
    return value;
}

fn linear(value: f64, low: f64, high: f64) f64 {
    if (high <= low) return 0.0;
    return clamp((value - low) / (high - low), 0.0, 1.0);
}

fn mean(values: []const f64) f64 {
    if (values.len == 0) return 0.0;
    var total: f64 = 0.0;
    for (values) |value| total += value;
    return total / @as(f64, @floatFromInt(values.len));
}

fn median(allocator: Allocator, values: []const f64) !f64 {
    if (values.len == 0) return 0.0;
    const ordered = try allocator.dupe(f64, values);
    defer allocator.free(ordered);
    std.mem.sort(f64, ordered, {}, std.sort.asc(f64));
    const middle = ordered.len / 2;
    if (ordered.len % 2 == 1) return ordered[middle];
    return (ordered[middle - 1] + ordered[middle]) / 2.0;
}

fn stddev(values: []const f64) f64 {
    if (values.len == 0) return 0.0;
    const mu = mean(values);
    var total: f64 = 0.0;
    for (values) |value| {
        const delta = value - mu;
        total += delta * delta;
    }
    return std.math.sqrt(total / @as(f64, @floatFromInt(values.len)));
}

fn cv(values: []const f64) f64 {
    const mu = mean(values);
    if (mu <= 0.0) return 0.0;
    return stddev(values) / mu;
}

fn distance(dx: f64, dy: f64) f64 {
    return std.math.sqrt(dx * dx + dy * dy);
}

/// floor(v) como i64 con saturacion (cuantizacion canonica SPEC 3.6).
fn floorI64(value: f64) i64 {
    const floored = @floor(value);
    if (floored >= 9.0e18) return 9000000000000000000;
    if (floored <= -9.0e18) return -9000000000000000000;
    return @intFromFloat(floored);
}

fn round100(value: f64) i64 {
    return floorI64(value * 100.0 + 0.5);
}

fn round1000(value: f64) i64 {
    return floorI64(value * 1000.0 + 0.5);
}

/// FNV-1a 64 sobre cada i64 en little-endian (SPEC 3.6).
fn fnvUpdate(current: u64, ints: []const i64) u64 {
    var value = current;
    for (ints) |number| {
        const bits: u64 = @bitCast(number);
        var byte_index: usize = 0;
        while (byte_index < 8) : (byte_index += 1) {
            const byte: u8 = @truncate(bits >> @as(u6, @intCast(byte_index * 8)));
            value ^= byte;
            value *%= FNV_PRIME;
        }
    }
    return value;
}

/// Append acotado FIFO (capacidad preasignada): descarta el mas antiguo.
fn appendBounded(comptime T: type, list: *std.ArrayList(T), cap: usize, item: T) void {
    if (list.items.len >= cap) {
        const excess = list.items.len + 1 - cap;
        std.mem.copyForwards(T, list.items[0 .. list.items.len - excess], list.items[excess..]);
        list.shrinkRetainingCapacity(list.items.len - excess);
    }
    list.appendAssumeCapacity(item);
}

fn lessPointT(_: void, a: Point, b: Point) bool {
    return a.t < b.t;
}

fn lessClickT(_: void, a: Click, b: Click) bool {
    return a.t < b.t;
}

fn lessKeyT(_: void, a: Key, b: Key) bool {
    return a.t < b.t;
}

fn lessScrollT(_: void, a: Scroll, b: Scroll) bool {
    return a.t < b.t;
}

fn lessInputT(_: void, a: Input, b: Input) bool {
    return a.t < b.t;
}

fn lessButtonT(_: void, a: Button, b: Button) bool {
    return a.t < b.t;
}

fn lessAxisT(_: void, a: Axis, b: Axis) bool {
    return a.t < b.t;
}

fn lessDiscreteT(_: void, a: Discrete, b: Discrete) bool {
    return a.t < b.t;
}

fn lessChallengeT(_: void, a: Challenge, b: Challenge) bool {
    return a.t < b.t;
}

fn lessFoundSignature(_: void, a: FoundSignature, b: FoundSignature) bool {
    if (a.risk > b.risk) return true;
    if (a.risk < b.risk) return false;
    return a.order < b.order;
}

/// Calcula intervalos positivos entre marcas de tiempo finitas (orden ascendente),
/// igual que `intervals` de la referencia.
fn collectIntervals(allocator: Allocator, times: []const f64, out: *std.ArrayList(f64)) !void {
    var ordered: std.ArrayList(f64) = .empty;
    defer ordered.deinit(allocator);
    for (times) |value| {
        if (std.math.isFinite(value)) try ordered.append(allocator, value);
    }
    std.mem.sort(f64, ordered.items, {}, std.sort.asc(f64));
    if (ordered.items.len < 2) return;
    var index: usize = 1;
    while (index < ordered.items.len) : (index += 1) {
        const gap = ordered.items[index] - ordered.items[index - 1];
        if (gap > 0.0) try out.append(allocator, gap);
    }
}

fn formulaRhythm(allocator: Allocator, values: []const f64) !?f64 {
    if (values.len < 8) return null;
    const mu = mean(values);
    const deviation = stddev(values);
    const variation = if (mu > 0.0) deviation / mu else 1.0;
    const center = try median(allocator, values);
    var exact_count: usize = 0;
    for (values) |value| {
        if (@abs(value - center) <= 0.5) exact_count += 1;
    }
    const exact = @as(f64, @floatFromInt(exact_count)) / @as(f64, @floatFromInt(values.len));
    // Guarda de calibracion: a ritmo lento (mu > 600 ms, p. ej. escaneo por
    // interruptor a ~1 s/item) el termino CV no penaliza; el exacto sigue activo.
    const a: f64 = if (mu > 600.0) 0.0 else 1.0 - linear(variation, 0.02, 0.25);
    const b = linear(exact, 0.5, 0.9);
    return @max(a, b);
}

fn metricValue(metrics: Metrics, metric: Metric) ?f64 {
    return switch (metric) {
        .burst => metrics.burst,
        .cadence => metrics.cadence,
        .click_hold => metrics.click_hold,
        .warp => metrics.warp,
        .no_approach => metrics.no_approach,
        .hover => metrics.hover,
        .density => metrics.density,
        .untrusted => metrics.untrusted,
        .click_rhythm => metrics.click_rhythm,
        .key_rhythm => metrics.key_rhythm,
        .zero_hold => metrics.zero_hold,
        .key_hold => metrics.key_hold,
        .paste => metrics.paste,
        .orphan_text => metrics.orphan_text,
        .text_rhythm => metrics.text_rhythm,
        .exact_rhythm => metrics.exact_rhythm,
        .scroll_uniformity => metrics.scroll_uniformity,
        .button_rhythm => metrics.button_rhythm,
        .button_hold => metrics.button_hold,
        .zero_button_hold => metrics.zero_button_hold,
        .discrete_rhythm => metrics.discrete_rhythm,
        .discrete_burst => metrics.discrete_burst,
        .axis_uniformity => metrics.axis_uniformity,
        .challenge_risk => metrics.challenge_risk,
    };
}

fn weighted(metrics: Metrics, weights: []const WeightEntry) ?f64 {
    var total: f64 = 0.0;
    var accumulated: f64 = 0.0;
    for (weights) |entry| {
        const value = metricValue(metrics, entry.metric) orelse continue;
        total += entry.weight;
        accumulated += entry.weight * value;
    }
    if (total <= 0.0) return null;
    return clamp(accumulated / total, 0.0, 1.0);
}

fn combine(metrics: Metrics, weights: []const WeightEntry, min_strong: f64) f64 {
    var total: f64 = 0.0;
    var accumulated: f64 = 0.0;
    var strong: f64 = 0.0;
    for (weights) |entry| {
        const value = metricValue(metrics, entry.metric) orelse continue;
        total += entry.weight;
        accumulated += entry.weight * value;
        if (value >= STRONG) strong += 1.0;
    }
    if (total <= 0.0) return 0.0;
    const base = accumulated / total;
    const factor = linear(strong, 1.0, @max(2.0, min_strong));
    return clamp(base * factor, 0.0, 1.0);
}

// ------------------------------------------------------------------ configuración

fn normalizeConfig(config: Config) Config {
    var out = config;
    if (!std.math.isFinite(config.max_age_ms)) {
        out.max_age_ms = MAX_AGE_MS;
    } else {
        out.max_age_ms = @trunc(clamp(config.max_age_ms, 1000.0, 120000.0));
    }
    if (!std.math.isFinite(config.confirmations)) {
        out.confirmations = @floatFromInt(DEFAULT_CONFIRMATIONS);
    } else {
        out.confirmations = @trunc(clamp(config.confirmations, 1.0, 10.0));
    }
    return out;
}

/// Objetivo de confirmaciones como entero seguro (1..10) ante config hostil.
fn confirmationTarget(config: Config) i32 {
    if (!std.math.isFinite(config.confirmations)) return DEFAULT_CONFIRMATIONS;
    return @intFromFloat(@trunc(clamp(config.confirmations, 1.0, 10.0)));
}

// ------------------------------------------------------------------ detector

fn jsonStr(buf: *std.ArrayList(u8), allocator: Allocator, text: []const u8) Allocator.Error!void {
    try buf.appendSlice(allocator, text);
}

fn jsonFloat(buf: *std.ArrayList(u8), allocator: Allocator, value: f64) Allocator.Error!void {
    const text = try std.fmt.allocPrint(allocator, "{d}", .{value});
    defer allocator.free(text);
    try buf.appendSlice(allocator, text);
}

fn jsonInt(buf: *std.ArrayList(u8), allocator: Allocator, value: anytype) Allocator.Error!void {
    const text = try std.fmt.allocPrint(allocator, "{d}", .{value});
    defer allocator.free(text);
    try buf.appendSlice(allocator, text);
}

fn jsonBool(buf: *std.ArrayList(u8), allocator: Allocator, value: bool) Allocator.Error!void {
    try buf.appendSlice(allocator, if (value) "true" else "false");
}

fn quantStats(comptime T: type, items: []const T) struct { total: usize, matched: usize } {
    var total: usize = 0;
    var matched: usize = 0;
    for (items) |item| {
        total += 1;
        if (@mod(floorI64(item.t + 0.5), 4) == 0) matched += 1;
    }
    return .{ .total = total, .matched = matched };
}

pub const Detector = struct {
    allocator: Allocator,
    config: Config,
    points: std.ArrayList(Point),
    clicks: std.ArrayList(Click),
    keys: std.ArrayList(Key),
    scrolls: std.ArrayList(Scroll),
    inputs: std.ArrayList(Input),
    buttons: std.ArrayList(Button),
    axes: std.ArrayList(Axis),
    discretes: std.ArrayList(Discrete),
    challenges: std.ArrayList(Challenge),
    exact_keys: std.ArrayList(ExactKey),
    exact_clicks: std.ArrayList(ExactClick),
    feed_log: std.ArrayList(FeedLogEntry),
    audit: std.ArrayList([]const u8),
    fingerprints: std.ArrayList(u64),
    max_mode: bool,
    stream_hash: u64,
    window_hash: u64,
    window_count: usize,
    window_first: [6]i64,
    window_first_len: usize,
    window_first_valid: bool,
    window_varied: bool,
    replay_suspected: bool,
    seen: [9]bool,
    seq: u64,
    sensitive_omitted: u64,
    last_time: f64,
    last: [9]f64,
    accepted: u64,
    rejected: u64,
    rollbacks: u64,
    integrity_failed: bool,
    ai_counter: i32,
    human_counter: i32,
    state: State,

    /// Crea un detector con buffers preasignados a las capacidades MAX
    /// (16384 / 8192); el cap logico en ingesta es 4096 / 2048 salvo en MAX
    /// MODE, donde es x4. No hay asignaciones en la ruta de ingesta.
    pub fn init(allocator: Allocator, config: Config) Allocator.Error!Detector {
        const cfg = normalizeConfig(config);
        var points = try std.ArrayList(Point).initCapacity(allocator, CAP_POINTER_MAX);
        errdefer points.deinit(allocator);
        var clicks = try std.ArrayList(Click).initCapacity(allocator, CAP_EVENT_MAX);
        errdefer clicks.deinit(allocator);
        var keys = try std.ArrayList(Key).initCapacity(allocator, CAP_EVENT_MAX);
        errdefer keys.deinit(allocator);
        var scrolls = try std.ArrayList(Scroll).initCapacity(allocator, CAP_EVENT_MAX);
        errdefer scrolls.deinit(allocator);
        var inputs = try std.ArrayList(Input).initCapacity(allocator, CAP_EVENT_MAX);
        errdefer inputs.deinit(allocator);
        var buttons = try std.ArrayList(Button).initCapacity(allocator, CAP_EVENT_MAX);
        errdefer buttons.deinit(allocator);
        var axes = try std.ArrayList(Axis).initCapacity(allocator, CAP_EVENT_MAX);
        errdefer axes.deinit(allocator);
        var discretes = try std.ArrayList(Discrete).initCapacity(allocator, CAP_EVENT_MAX);
        errdefer discretes.deinit(allocator);
        var challenges = try std.ArrayList(Challenge).initCapacity(allocator, CAP_EVENT_MAX);
        errdefer challenges.deinit(allocator);
        var exact_keys = try std.ArrayList(ExactKey).initCapacity(allocator, EXACT_CAP);
        errdefer exact_keys.deinit(allocator);
        var exact_clicks = try std.ArrayList(ExactClick).initCapacity(allocator, EXACT_CAP);
        errdefer exact_clicks.deinit(allocator);
        var feed_log = try std.ArrayList(FeedLogEntry).initCapacity(allocator, FEEDLOG_CAP);
        errdefer feed_log.deinit(allocator);
        var audit = try std.ArrayList([]const u8).initCapacity(allocator, AUDIT_CAP);
        errdefer audit.deinit(allocator);
        var fingerprints = try std.ArrayList(u64).initCapacity(allocator, FINGERPRINT_CAP);
        errdefer fingerprints.deinit(allocator);
        var detector = Detector{
            .allocator = allocator,
            .config = cfg,
            .points = points,
            .clicks = clicks,
            .keys = keys,
            .scrolls = scrolls,
            .inputs = inputs,
            .buttons = buttons,
            .axes = axes,
            .discretes = discretes,
            .challenges = challenges,
            .exact_keys = exact_keys,
            .exact_clicks = exact_clicks,
            .feed_log = feed_log,
            .audit = audit,
            .fingerprints = fingerprints,
            .max_mode = cfg.max_mode and cfg.max_mode_ethics_ack,
            .stream_hash = FNV_OFFSET,
            .window_hash = FNV_OFFSET,
            .window_count = 0,
            .window_first = [_]i64{ 0, 0, 0, 0, 0, 0 },
            .window_first_len = 0,
            .window_first_valid = false,
            .window_varied = false,
            .replay_suspected = false,
            .seen = [_]bool{ false, false, false, false, false, false, false, false, false },
            .seq = 0,
            .sensitive_omitted = 0,
            .last_time = 0.0,
            .last = [_]f64{ 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0 },
            .accepted = 0,
            .rejected = 0,
            .rollbacks = 0,
            .integrity_failed = false,
            .ai_counter = 0,
            .human_counter = 0,
            .state = .measuring,
        };
        if (cfg.max_mode and cfg.max_mode_ethics_ack) {
            detector.auditEvent("max_mode_enabled");
        } else if (cfg.max_mode) {
            detector.auditEvent("max_mode_denied");
        }
        return detector;
    }

    pub fn deinit(self: *Detector) void {
        self.points.deinit(self.allocator);
        self.clicks.deinit(self.allocator);
        self.keys.deinit(self.allocator);
        self.scrolls.deinit(self.allocator);
        self.inputs.deinit(self.allocator);
        self.buttons.deinit(self.allocator);
        self.axes.deinit(self.allocator);
        self.discretes.deinit(self.allocator);
        self.challenges.deinit(self.allocator);
        self.exact_keys.deinit(self.allocator);
        self.exact_clicks.deinit(self.allocator);
        self.feed_log.deinit(self.allocator);
        self.audit.deinit(self.allocator);
        self.fingerprints.deinit(self.allocator);
        self.* = undefined;
    }

    pub fn reset(self: *Detector) void {
        self.points.clearRetainingCapacity();
        self.clicks.clearRetainingCapacity();
        self.keys.clearRetainingCapacity();
        self.scrolls.clearRetainingCapacity();
        self.inputs.clearRetainingCapacity();
        self.buttons.clearRetainingCapacity();
        self.axes.clearRetainingCapacity();
        self.discretes.clearRetainingCapacity();
        self.challenges.clearRetainingCapacity();
        self.exact_keys.clearRetainingCapacity();
        self.exact_clicks.clearRetainingCapacity();
        self.feed_log.clearRetainingCapacity();
        self.stream_hash = FNV_OFFSET;
        self.window_hash = FNV_OFFSET;
        self.window_count = 0;
        self.window_first_valid = false;
        self.window_first_len = 0;
        self.window_varied = false;
        self.replay_suspected = false;
        self.seen = [_]bool{ false, false, false, false, false, false, false, false, false };
        self.seq = 0;
        // Las huellas de replay SOBREVIVEN al reset (anti-replay), igual que
        // la auditoria, sensitive_omitted y el estado max_mode.
        self.last_time = 0.0;
        self.last = [_]f64{ 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0 };
        self.accepted = 0;
        self.rejected = 0;
        self.rollbacks = 0;
        self.integrity_failed = false;
        self.ai_counter = 0;
        self.human_counter = 0;
        self.state = .measuring;
    }

    /// Hash de cadena FNV-1a del stream (estado actual; FNV_OFFSET sin muestras).
    pub fn streamHash(self: *const Detector) u64 {
        return self.stream_hash;
    }

    fn auditEvent(self: *Detector, name: []const u8) void {
        appendBounded([]const u8, &self.audit, AUDIT_CAP, name);
    }

    /// Activa/desactiva MAX MODE. Sin reconocimiento etico se deniega (y audita).
    pub fn setMaxMode(self: *Detector, enabled: bool, ack: bool) bool {
        if (enabled and !ack) {
            self.auditEvent("max_mode_denied");
            return false;
        }
        self.max_mode = enabled;
        self.auditEvent(if (self.max_mode) "max_mode_enabled" else "max_mode_disabled");
        return true;
    }

    /// Vacia trazas exactas y registro de orden (la auditoria queda).
    pub fn clearMaxTrace(self: *Detector) void {
        self.exact_keys.clearRetainingCapacity();
        self.exact_clicks.clearRetainingCapacity();
        self.feed_log.clearRetainingCapacity();
        self.auditEvent("trace_cleared");
    }

    pub fn rejectedCount(self: *const Detector) u64 {
        return self.rejected;
    }

    pub fn recentPointCount(self: *const Detector) usize {
        return self.points.items.len;
    }

    fn rejectSample(self: *Detector) void {
        self.rejected +|= 1;
    }

    fn acceptItem(
        self: *Detector,
        buffer: BufferKind,
        time_value: f64,
        comptime T: type,
        target: *std.ArrayList(T),
        item: T,
        base: []const i64,
    ) bool {
        const idx = @backingInt(buffer);
        const previous = self.last[idx];
        if (time_value < previous - 5.0) {
            self.rollbacks +|= 1;
            self.rejectSample();
            if (self.rollbacks >= 3) self.integrity_failed = true;
            return false;
        }
        const dt_ms: i64 = if (!self.seen[idx]) 0 else floorI64(time_value - previous + 0.5);
        self.seen[idx] = true;
        if (time_value > self.last[idx]) self.last[idx] = time_value;
        if (time_value > self.last_time) self.last_time = time_value;
        self.accepted +|= 1;
        const cap: usize = if (buffer == .points)
            (if (self.max_mode) CAP_POINTER_MAX else CAP_POINTER)
        else if (self.max_mode) CAP_EVENT_MAX else CAP_EVENT;
        if (target.items.len >= cap) {
            const excess = target.items.len + 1 - cap;
            std.mem.copyForwards(T, target.items[0 .. target.items.len - excess], target.items[excess..]);
            target.shrinkRetainingCapacity(target.items.len - excess);
        }
        target.appendAssumeCapacity(item);
        // Integridad v1.2: hash de cadena, ventana de replay y feed log MAX.
        var stream_tuple: [6]i64 = undefined;
        @memcpy(stream_tuple[0..base.len], base);
        stream_tuple[base.len] = floorI64(time_value + 0.5);
        self.stream_hash = fnvUpdate(self.stream_hash, stream_tuple[0 .. base.len + 1]);
        var window_tuple: [6]i64 = undefined;
        @memcpy(window_tuple[0..base.len], base);
        window_tuple[base.len] = dt_ms;
        self.window_hash = fnvUpdate(self.window_hash, window_tuple[0 .. base.len + 1]);
        const window_len = base.len + 1;
        if (!self.window_first_valid) {
            @memcpy(self.window_first[0..window_len], window_tuple[0..window_len]);
            self.window_first_len = window_len;
            self.window_first_valid = true;
        } else if (window_len != self.window_first_len or
            !std.mem.eql(i64, window_tuple[0..window_len], self.window_first[0..self.window_first_len]))
        {
            self.window_varied = true;
        }
        self.window_count += 1;
        if (self.window_count == REPLAY_WINDOW) {
            if (self.window_varied) {
                const fingerprint = self.window_hash;
                var found = false;
                for (self.fingerprints.items) |known| {
                    if (known == fingerprint) {
                        found = true;
                        break;
                    }
                }
                if (found) {
                    self.replay_suspected = true;
                } else {
                    appendBounded(u64, &self.fingerprints, FINGERPRINT_CAP, fingerprint);
                }
            }
            self.window_hash = FNV_OFFSET;
            self.window_count = 0;
            self.window_first_valid = false;
            self.window_first_len = 0;
            self.window_varied = false;
        }
        if (self.max_mode) {
            appendBounded(FeedLogEntry, &self.feed_log, FEEDLOG_CAP, .{
                .seq = self.seq,
                .buffer = buffer,
                .t = time_value,
            });
            self.seq +|= 1;
        }
        return true;
    }

    /// Ingesta de puntero. Devuelve true si se acepto, false si se rechazo.
    pub fn feedPointer(
        self: *Detector,
        x: f64,
        y: f64,
        t: f64,
        kind: i32,
        pointer_type: i32,
        trusted: i32,
    ) bool {
        if (!(std.math.isFinite(x) and std.math.isFinite(y) and std.math.isFinite(t)) or t < 0.0) {
            self.rejectSample();
            return false;
        }
        if (!(kind == 0 or kind == 1 or kind == 2) or
            !(pointer_type >= 0 and pointer_type <= 3))
        {
            self.rejectSample();
            return false;
        }
        const trust: i32 = if (trusted != 0) 1 else 0;
        const base = [_]i64{ 0, round100(x), round100(y), @intCast(kind), @intCast(pointer_type) };
        return self.acceptItem(.points, t, Point, &self.points, .{
            .x = x,
            .y = y,
            .t = t,
            .kind = kind,
            .pointer_type = pointer_type,
            .trusted = trust,
        }, base[0..]);
    }

    pub fn feedClick(
        self: *Detector,
        x: f64,
        y: f64,
        t: f64,
        kind: i32,
        button: i32,
        trusted: i32,
    ) bool {
        if (!(std.math.isFinite(x) and std.math.isFinite(y) and std.math.isFinite(t)) or t < 0.0) {
            self.rejectSample();
            return false;
        }
        if (!(kind == 0 or kind == 1)) {
            self.rejectSample();
            return false;
        }
        const trust: i32 = if (trusted != 0) 1 else 0;
        const base = [_]i64{ 1, round100(x), round100(y), @intCast(kind), @intCast(button) };
        return self.acceptItem(.clicks, t, Click, &self.clicks, .{
            .x = x,
            .y = y,
            .t = t,
            .kind = kind,
            .button = button,
            .trusted = trust,
        }, base[0..]);
    }

    pub fn feedKey(self: *Detector, t: f64, kind: i32, category: i32, trusted: i32) bool {
        if (!std.math.isFinite(t) or t < 0.0 or !(kind == 0 or kind == 1) or
            !(category >= 0 and category <= 7))
        {
            self.rejectSample();
            return false;
        }
        const trust: i32 = if (trusted != 0) 1 else 0;
        const base = [_]i64{ 2, @intCast(kind), @intCast(category) };
        return self.acceptItem(.keys, t, Key, &self.keys, .{
            .t = t,
            .kind = kind,
            .category = category,
            .trusted = trust,
        }, base[0..]);
    }

    pub fn feedScroll(
        self: *Detector,
        dx: f64,
        dy: f64,
        t: f64,
        trusted: i32,
        source: i32,
    ) bool {
        if (!(std.math.isFinite(dx) and std.math.isFinite(dy) and std.math.isFinite(t)) or t < 0.0 or
            !(source == 0 or source == 1))
        {
            self.rejectSample();
            return false;
        }
        const trust: i32 = if (trusted != 0) 1 else 0;
        const base = [_]i64{ 3, round100(dx), round100(dy), @intCast(source) };
        return self.acceptItem(.scrolls, t, Scroll, &self.scrolls, .{
            .dx = dx,
            .dy = dy,
            .t = t,
            .trusted = trust,
            .source = source,
        }, base[0..]);
    }

    pub fn feedInput(self: *Detector, t: f64, input_type: i32, trusted: i32) bool {
        if (!std.math.isFinite(t) or t < 0.0 or !(input_type >= 0 and input_type <= 5)) {
            self.rejectSample();
            return false;
        }
        const trust: i32 = if (trusted != 0) 1 else 0;
        const base = [_]i64{ 4, @intCast(input_type) };
        return self.acceptItem(.inputs, t, Input, &self.inputs, .{
            .t = t,
            .input_type = input_type,
            .trusted = trust,
        }, base[0..]);
    }

    /// Ingesta v1.1 de boton discreto sin raton. kind 0 down | 1 up, button 0..255.
    pub fn feedButton(self: *Detector, t: f64, kind: i32, button: i32, trusted: i32) bool {
        if (!std.math.isFinite(t) or t < 0.0 or !(kind == 0 or kind == 1) or
            !(button >= 0 and button <= 255))
        {
            self.rejectSample();
            return false;
        }
        const trust: i32 = if (trusted != 0) 1 else 0;
        const base = [_]i64{ 5, @intCast(kind), @intCast(button) };
        return self.acceptItem(.buttons, t, Button, &self.buttons, .{
            .t = t,
            .kind = kind,
            .button = button,
            .trusted = trust,
        }, base[0..]);
    }

    /// Ingesta v1.1 de muestra analogica. axis 0..3, value finito.
    pub fn feedAxis(self: *Detector, t: f64, axis: i32, value: f64, trusted: i32) bool {
        if (!std.math.isFinite(t) or !std.math.isFinite(value) or t < 0.0 or
            !(axis >= 0 and axis <= 3))
        {
            self.rejectSample();
            return false;
        }
        const trust: i32 = if (trusted != 0) 1 else 0;
        const base = [_]i64{ 6, @intCast(axis), round1000(value) };
        return self.acceptItem(.axes, t, Axis, &self.axes, .{
            .t = t,
            .axis = axis,
            .value = value,
            .trusted = trust,
        }, base[0..]);
    }

    /// Ingesta v1.1 de suceso categorico sin posicion. category 0..15.
    pub fn feedDiscrete(self: *Detector, t: f64, category: i32, trusted: i32) bool {
        if (!std.math.isFinite(t) or t < 0.0 or !(category >= 0 and category <= 15)) {
            self.rejectSample();
            return false;
        }
        const trust: i32 = if (trusted != 0) 1 else 0;
        const base = [_]i64{ 7, @intCast(category) };
        return self.acceptItem(.discretes, t, Discrete, &self.discretes, .{
            .t = t,
            .category = category,
            .trusted = trust,
        }, base[0..]);
    }

    /// Ingesta v1.2 de estimulo de desafio del host (impredecible).
    pub fn feedChallenge(self: *Detector, t: f64, category: i32, trusted: i32) bool {
        if (!std.math.isFinite(t) or t < 0.0 or !(category >= 0 and category <= 15)) {
            self.rejectSample();
            return false;
        }
        const trust: i32 = if (trusted != 0) 1 else 0;
        const base = [_]i64{ 8, @intCast(category) };
        return self.acceptItem(.challenges, t, Challenge, &self.challenges, .{
            .t = t,
            .category = category,
            .trusted = trust,
        }, base[0..]);
    }

    /// MAX MODE: identidad exacta de tecla (id opaco, nunca el caracter).
    /// Alimenta el buffer numerico normal; la identidad solo se guarda si
    /// MAX MODE esta activo y la muestra no es sensible (si es sensible se
    /// descarta la identidad y se cuenta en sensitive_omitted).
    pub fn feedKeyExact(
        self: *Detector,
        t: f64,
        kind: i32,
        key_id: i32,
        category: i32,
        trusted: i32,
        sensitive: bool,
    ) bool {
        if (!std.math.isFinite(t) or t < 0.0 or !(kind == 0 or kind == 1) or
            !(key_id >= 0 and key_id <= 1023) or
            !(category >= 0 and category <= 7))
        {
            self.rejectSample();
            return false;
        }
        const trust: i32 = if (trusted != 0) 1 else 0;
        const base = [_]i64{ 2, @intCast(kind), @intCast(category) };
        const accepted = self.acceptItem(.keys, t, Key, &self.keys, .{
            .t = t,
            .kind = kind,
            .category = category,
            .trusted = trust,
        }, base[0..]);
        if (!accepted) return false;
        if (sensitive) {
            self.sensitive_omitted +|= 1;
        } else if (self.max_mode) {
            appendBounded(ExactKey, &self.exact_keys, EXACT_CAP, .{
                .t = t,
                .kind = kind,
                .key = key_id,
                .trusted = trust,
            });
        }
        return true;
    }

    /// MAX MODE: clic exacto (posicion completa) salvo muestra sensible.
    pub fn feedClickExact(
        self: *Detector,
        x: f64,
        y: f64,
        t: f64,
        kind: i32,
        button: i32,
        trusted: i32,
        sensitive: bool,
    ) bool {
        if (!(std.math.isFinite(x) and std.math.isFinite(y) and std.math.isFinite(t)) or t < 0.0 or
            !(kind == 0 or kind == 1))
        {
            self.rejectSample();
            return false;
        }
        const trust: i32 = if (trusted != 0) 1 else 0;
        const base = [_]i64{ 1, round100(x), round100(y), @intCast(kind), @intCast(button) };
        const accepted = self.acceptItem(.clicks, t, Click, &self.clicks, .{
            .x = x,
            .y = y,
            .t = t,
            .kind = kind,
            .button = button,
            .trusted = trust,
        }, base[0..]);
        if (!accepted) return false;
        if (sensitive) {
            self.sensitive_omitted +|= 1;
        } else if (self.max_mode) {
            appendBounded(ExactClick, &self.exact_clicks, EXACT_CAP, .{
                .x = x,
                .y = y,
                .t = t,
                .kind = kind,
                .button = button,
                .trusted = trust,
            });
        }
        return true;
    }
    // -------------------------------------------------------------- análisis

    fn pruneList(comptime T: type, list: *std.ArrayList(T), cutoff: f64, comptime field: []const u8) void {
        var write: usize = 0;
        for (list.items) |item| {
            if (@field(item, field) >= cutoff) {
                list.items[write] = item;
                write += 1;
            }
        }
        list.shrinkRetainingCapacity(write);
    }

    fn prune(self: *Detector, cutoff: f64) void {
        pruneList(Point, &self.points, cutoff, "t");
        pruneList(Click, &self.clicks, cutoff, "t");
        pruneList(Key, &self.keys, cutoff, "t");
        pruneList(Scroll, &self.scrolls, cutoff, "t");
        pruneList(Input, &self.inputs, cutoff, "t");
        pruneList(Button, &self.buttons, cutoff, "t");
        pruneList(Axis, &self.axes, cutoff, "t");
        pruneList(Discrete, &self.discretes, cutoff, "t");
        pruneList(Challenge, &self.challenges, cutoff, "t");
    }

    fn computeMetrics(self: *Detector) Allocator.Error!Computed {
        const allocator = self.allocator;

        // Copias ordenadas por tiempo (estables), como en la referencia Python.
        var moves: std.ArrayList(Point) = .empty;
        defer moves.deinit(allocator);
        for (self.points.items) |item| {
            if (item.kind == 0 and item.pointer_type != 3) try moves.append(allocator, item);
        }
        std.mem.sort(Point, moves.items, {}, lessPointT);

        var clicks: std.ArrayList(Click) = .empty;
        defer clicks.deinit(allocator);
        try clicks.appendSlice(allocator, self.clicks.items);
        std.mem.sort(Click, clicks.items, {}, lessClickT);

        var keys: std.ArrayList(Key) = .empty;
        defer keys.deinit(allocator);
        try keys.appendSlice(allocator, self.keys.items);
        std.mem.sort(Key, keys.items, {}, lessKeyT);

        var scrolls: std.ArrayList(Scroll) = .empty;
        defer scrolls.deinit(allocator);
        try scrolls.appendSlice(allocator, self.scrolls.items);
        std.mem.sort(Scroll, scrolls.items, {}, lessScrollT);

        var inputs: std.ArrayList(Input) = .empty;
        defer inputs.deinit(allocator);
        try inputs.appendSlice(allocator, self.inputs.items);
        std.mem.sort(Input, inputs.items, {}, lessInputT);

        var buttons: std.ArrayList(Button) = .empty;
        defer buttons.deinit(allocator);
        try buttons.appendSlice(allocator, self.buttons.items);
        std.mem.sort(Button, buttons.items, {}, lessButtonT);

        var axes: std.ArrayList(Axis) = .empty;
        defer axes.deinit(allocator);
        try axes.appendSlice(allocator, self.axes.items);
        std.mem.sort(Axis, axes.items, {}, lessAxisT);

        var discretes: std.ArrayList(Discrete) = .empty;
        defer discretes.deinit(allocator);
        try discretes.appendSlice(allocator, self.discretes.items);
        std.mem.sort(Discrete, discretes.items, {}, lessDiscreteT);

        var challenges: std.ArrayList(Challenge) = .empty;
        defer challenges.deinit(allocator);
        try challenges.appendSlice(allocator, self.challenges.items);
        std.mem.sort(Challenge, challenges.items, {}, lessChallengeT);

        var downs: std.ArrayList(Click) = .empty;
        defer downs.deinit(allocator);
        for (clicks.items) |item| {
            if (item.kind == 0 and item.button == 0) try downs.append(allocator, item);
        }

        var key_downs: std.ArrayList(Key) = .empty;
        defer key_downs.deinit(allocator);
        for (keys.items) |item| {
            if (item.kind == 0) try key_downs.append(allocator, item);
        }

        // Holds de clic: down seguido inmediatamente de up del mismo botón.
        var click_holds: std.ArrayList(f64) = .empty;
        defer click_holds.deinit(allocator);
        if (clicks.items.len >= 2) {
            var index: usize = 0;
            while (index + 1 < clicks.items.len) : (index += 1) {
                const down = clicks.items[index];
                const up = clicks.items[index + 1];
                if (down.kind != 0 or up.kind != 1 or down.button != up.button) continue;
                const duration = up.t - down.t;
                if (duration >= 0.0 and duration <= MAX_HOLD_MS) {
                    try click_holds.append(allocator, duration);
                }
            }
        }

        // Holds de tecla: down seguido inmediatamente de up.
        var key_holds: std.ArrayList(f64) = .empty;
        defer key_holds.deinit(allocator);
        if (keys.items.len >= 2) {
            var index: usize = 0;
            while (index + 1 < keys.items.len) : (index += 1) {
                const down = keys.items[index];
                const up = keys.items[index + 1];
                if (down.kind != 0 or up.kind != 1) continue;
                const duration = up.t - down.t;
                if (duration >= 0.0 and duration <= MAX_HOLD_MS) {
                    try key_holds.append(allocator, duration);
                }
            }
        }

        // Clics de navegación: primero o a >= 24 px del down anterior.
        var navigation: std.ArrayList(Click) = .empty;
        defer navigation.deinit(allocator);
        for (downs.items, 0..) |click, index| {
            if (index == 0 or
                distance(click.x - downs.items[index - 1].x, click.y - downs.items[index - 1].y) >= 24.0)
            {
                try navigation.append(allocator, click);
            }
        }

        // warp
        var warp: ?f64 = null;
        var pairs: usize = 0;
        var jumps: usize = 0;
        if (moves.items.len >= 2) {
            var index: usize = 1;
            while (index < moves.items.len) : (index += 1) {
                const dt = moves.items[index].t - moves.items[index - 1].t;
                if (!(dt > 0.0 and dt <= 24.0)) continue;
                pairs += 1;
                if (distance(
                    moves.items[index].x - moves.items[index - 1].x,
                    moves.items[index].y - moves.items[index - 1].y,
                ) >= 180.0) jumps += 1;
            }
        }
        if (pairs >= 5) {
            warp = linear(@as(f64, @floatFromInt(jumps)) / @as(f64, @floatFromInt(pairs)), 0.15, 0.6);
        }

        // noApproach
        var no_approach: ?f64 = null;
        if (navigation.items.len >= 4) {
            if (moves.items.len == 0) {
                no_approach = 1.0;
            } else {
                var missing: usize = 0;
                for (navigation.items) |click| {
                    var close: usize = 0;
                    for (moves.items) |move| {
                        const dt = click.t - move.t;
                        if (dt < 0.0) break;
                        if (dt > 200.0) continue;
                        if (distance(move.x - click.x, move.y - click.y) <= 40.0) close += 1;
                    }
                    if (close < 3) missing += 1;
                }
                no_approach = linear(
                    @as(f64, @floatFromInt(missing)) / @as(f64, @floatFromInt(navigation.items.len)),
                    0.3,
                    0.8,
                );
            }
        }

        // hover
        var hover: ?f64 = null;
        if (navigation.items.len >= 4 and moves.items.len > 0) {
            var dwells: std.ArrayList(f64) = .empty;
            defer dwells.deinit(allocator);
            for (navigation.items) |click| {
                for (moves.items) |move| {
                    const dt = click.t - move.t;
                    if (dt < 0.0) break;
                    if (dt > 500.0) continue;
                    if (distance(move.x - click.x, move.y - click.y) <= 16.0) {
                        try dwells.append(allocator, dt);
                        break;
                    }
                }
            }
            if (dwells.items.len >= 3) {
                hover = 1.0 - linear(try median(allocator, dwells.items), 40.0, 140.0);
            }
        }

        // density
        var density: ?f64 = null;
        if (navigation.items.len >= 4 and moves.items.len > 0) {
            density = 1.0 - linear(
                @as(f64, @floatFromInt(moves.items.len)) / @as(f64, @floatFromInt(navigation.items.len)),
                3.0,
                12.0,
            );
        }

        // burst
        var burst: ?f64 = null;
        if (downs.items.len >= 8) {
            var best: usize = 0;
            var end: usize = 0;
            var start: usize = 0;
            while (start < downs.items.len) : (start += 1) {
                if (end < start) end = start;
                while (end < downs.items.len and downs.items[end].t - downs.items[start].t <= 2000.0) {
                    end += 1;
                }
                if (end - start > best) best = end - start;
            }
            burst = linear(@as(f64, @floatFromInt(best)) / 2.0, 2.5, 5.0);
        }

        // intervals de clic y cadencia
        var down_times: std.ArrayList(f64) = .empty;
        defer down_times.deinit(allocator);
        for (downs.items) |item| try down_times.append(allocator, item.t);
        var click_intervals: std.ArrayList(f64) = .empty;
        defer click_intervals.deinit(allocator);
        try collectIntervals(allocator, down_times.items, &click_intervals);

        var cadence: ?f64 = null;
        if (click_intervals.items.len >= 8) {
            const mu = mean(click_intervals.items);
            if (mu > 0.0 and mu <= 600.0) {
                cadence = 1.0 - linear(cv(click_intervals.items), 0.08, 0.35);
            }
        }

        var click_hold: ?f64 = null;
        if (click_holds.items.len >= 5) {
            click_hold = 1.0 - linear(try median(allocator, click_holds.items), 8.0, 45.0);
        }

        const click_rhythm = try formulaRhythm(allocator, click_intervals.items);

        // intervals de tecla y ritmo
        var key_down_times: std.ArrayList(f64) = .empty;
        defer key_down_times.deinit(allocator);
        for (key_downs.items) |item| try key_down_times.append(allocator, item.t);
        var key_intervals: std.ArrayList(f64) = .empty;
        defer key_intervals.deinit(allocator);
        try collectIntervals(allocator, key_down_times.items, &key_intervals);
        const key_rhythm = try formulaRhythm(allocator, key_intervals.items);

        var zero_hold: ?f64 = null;
        if (key_holds.items.len >= 5) {
            var zero_count: usize = 0;
            for (key_holds.items) |hold| {
                if (hold <= 5.0) zero_count += 1;
            }
            zero_hold = linear(
                @as(f64, @floatFromInt(zero_count)) / @as(f64, @floatFromInt(key_holds.items.len)),
                0.3,
                0.85,
            );
        }

        var key_hold: ?f64 = null;
        if (key_holds.items.len >= 5) {
            key_hold = 1.0 - linear(try median(allocator, key_holds.items), 30.0, 70.0);
        }

        // paste
        var paste: ?f64 = null;
        if (inputs.items.len >= 3) {
            var pasted: usize = 0;
            for (inputs.items) |item| {
                if (item.input_type == 1 or item.input_type == 2) pasted += 1;
            }
            paste = linear(
                @as(f64, @floatFromInt(pasted)) / @as(f64, @floatFromInt(inputs.items.len)),
                0.5,
                0.9,
            );
        }

        // orphanText
        var orphan_text: ?f64 = null;
        var insert_count: usize = 0;
        for (inputs.items) |item| {
            if (item.input_type == 0 or item.input_type == 3) insert_count += 1;
        }
        if (insert_count >= 3) {
            var orphan: usize = 0;
            for (inputs.items) |item| {
                if (!(item.input_type == 0 or item.input_type == 3)) continue;
                var preceded = false;
                var k: usize = key_down_times.items.len;
                while (k > 0) {
                    k -= 1;
                    const key_time = key_down_times.items[k];
                    const dt = item.t - key_time;
                    if (dt < 0.0) continue;
                    preceded = dt <= 1000.0;
                    break;
                }
                if (!preceded) orphan += 1;
            }
            orphan_text = linear(
                @as(f64, @floatFromInt(orphan)) / @as(f64, @floatFromInt(insert_count)),
                0.15,
                0.7,
            );
        }

        var input_times: std.ArrayList(f64) = .empty;
        defer input_times.deinit(allocator);
        for (inputs.items) |item| try input_times.append(allocator, item.t);
        var text_intervals: std.ArrayList(f64) = .empty;
        defer text_intervals.deinit(allocator);
        try collectIntervals(allocator, input_times.items, &text_intervals);
        const text_rhythm = try formulaRhythm(allocator, text_intervals.items);

        const exact_rhythm: ?f64 = if (click_rhythm != null) click_rhythm else key_rhythm;

        // scrollUniformity: wheel si hay >= 8; si hay < 8, document (v1.1).
        var deltas: std.ArrayList(f64) = .empty;
        defer deltas.deinit(allocator);
        for (scrolls.items) |item| {
            if (item.source == 0) try deltas.append(allocator, @abs(item.dy));
        }
        var uniformity_deltas: std.ArrayList(f64) = .empty;
        defer uniformity_deltas.deinit(allocator);
        try uniformity_deltas.appendSlice(allocator, deltas.items);
        if (uniformity_deltas.items.len < 8) {
            uniformity_deltas.clearRetainingCapacity();
            for (scrolls.items) |item| {
                if (item.source == 1) try uniformity_deltas.append(allocator, @abs(item.dy));
            }
        }
        var scroll_uniformity: ?f64 = null;
        if (uniformity_deltas.items.len >= 8 and mean(uniformity_deltas.items) > 0.0) {
            scroll_uniformity = 1.0 - linear(cv(uniformity_deltas.items), 0.08, 0.50);
        }

        // Canales v1.1: botones, discretos y ejes.
        var button_down_times: std.ArrayList(f64) = .empty;
        defer button_down_times.deinit(allocator);
        for (buttons.items) |item| {
            if (item.kind == 0) try button_down_times.append(allocator, item.t);
        }
        var button_intervals: std.ArrayList(f64) = .empty;
        defer button_intervals.deinit(allocator);
        try collectIntervals(allocator, button_down_times.items, &button_intervals);
        const button_rhythm = try formulaRhythm(allocator, button_intervals.items);

        var button_holds: std.ArrayList(f64) = .empty;
        defer button_holds.deinit(allocator);
        if (buttons.items.len >= 2) {
            var index: usize = 0;
            while (index + 1 < buttons.items.len) : (index += 1) {
                const down = buttons.items[index];
                const up = buttons.items[index + 1];
                if (down.kind != 0 or up.kind != 1) continue;
                const duration = up.t - down.t;
                if (duration >= 0.0 and duration <= MAX_HOLD_MS) {
                    try button_holds.append(allocator, duration);
                }
            }
        }
        var button_hold: ?f64 = null;
        if (button_holds.items.len >= 5) {
            button_hold = 1.0 - linear(try median(allocator, button_holds.items), 8.0, 45.0);
        }
        var zero_button_hold: ?f64 = null;
        if (button_holds.items.len >= 5) {
            var zero_count: usize = 0;
            for (button_holds.items) |hold| {
                if (hold <= 5.0) zero_count += 1;
            }
            zero_button_hold = linear(
                @as(f64, @floatFromInt(zero_count)) / @as(f64, @floatFromInt(button_holds.items.len)),
                0.3,
                0.85,
            );
        }

        var discrete_times: std.ArrayList(f64) = .empty;
        defer discrete_times.deinit(allocator);
        for (discretes.items) |item| try discrete_times.append(allocator, item.t);
        var discrete_intervals: std.ArrayList(f64) = .empty;
        defer discrete_intervals.deinit(allocator);
        try collectIntervals(allocator, discrete_times.items, &discrete_intervals);
        const discrete_rhythm = try formulaRhythm(allocator, discrete_intervals.items);

        var discrete_burst: ?f64 = null;
        if (discrete_times.items.len >= 8) {
            var best: usize = 0;
            var end: usize = 0;
            var start: usize = 0;
            while (start < discrete_times.items.len) : (start += 1) {
                if (end < start) end = start;
                while (end < discrete_times.items.len and discrete_times.items[end] - discrete_times.items[start] <= 2000.0) {
                    end += 1;
                }
                if (end - start > best) best = end - start;
            }
            discrete_burst = linear(@as(f64, @floatFromInt(best)) / 2.0, 2.5, 5.0);
        }

        var axis_diffs: std.ArrayList(f64) = .empty;
        defer axis_diffs.deinit(allocator);
        {
            var axis_id: i32 = 0;
            while (axis_id < 4) : (axis_id += 1) {
                var prev: ?f64 = null;
                for (axes.items) |item| {
                    if (item.axis != axis_id) continue;
                    if (prev) |p| try axis_diffs.append(allocator, @abs(item.value - p));
                    prev = item.value;
                }
            }
        }
        var axis_uniformity: ?f64 = null;
        if (axis_diffs.items.len >= 8 and mean(axis_diffs.items) > 0.0) {
            axis_uniformity = 1.0 - linear(cv(axis_diffs.items), 0.08, 0.50);
        }

        // Desafio-respuesta v1.2: siguiente down (boton/clic/tecla) en [t, t+2000].
        var response_times: std.ArrayList(f64) = .empty;
        defer response_times.deinit(allocator);
        try response_times.appendSlice(allocator, button_down_times.items);
        for (downs.items) |item| try response_times.append(allocator, item.t);
        try response_times.appendSlice(allocator, key_down_times.items);
        std.mem.sort(f64, response_times.items, {}, std.sort.asc(f64));
        var answered_rts: std.ArrayList(f64) = .empty;
        defer answered_rts.deinit(allocator);
        {
            var resp_index: usize = 0;
            for (challenges.items) |challenge| {
                const start_t = challenge.t;
                while (resp_index < response_times.items.len and response_times.items[resp_index] < start_t) {
                    resp_index += 1;
                }
                if (resp_index < response_times.items.len and response_times.items[resp_index] <= start_t + 2000.0) {
                    try answered_rts.append(allocator, response_times.items[resp_index] - start_t);
                    resp_index += 1;
                }
            }
        }
        var challenge_risk: ?f64 = null;
        if (challenges.items.len >= 4) {
            const unanswered = 1.0 - @as(f64, @floatFromInt(answered_rts.items.len)) / @as(f64, @floatFromInt(challenges.items.len));
            var too_fast: f64 = 0.0;
            if (answered_rts.items.len > 0) {
                var fast_count: usize = 0;
                for (answered_rts.items) |rt| {
                    if (rt < 80.0) fast_count += 1;
                }
                too_fast = @as(f64, @floatFromInt(fast_count)) / @as(f64, @floatFromInt(answered_rts.items.len));
            }
            const cv_component: f64 = if (answered_rts.items.len >= 4)
                1.0 - linear(cv(answered_rts.items), 0.08, 0.35)
            else
                0.0;
            challenge_risk = clamp(
                0.5 * linear(unanswered, 0.1, 0.6) + 0.3 * linear(too_fast, 0.05, 0.5) + 0.2 * cv_component,
                0.0,
                1.0,
            );
        }

        // Eventos globales y trustedShare (v1.2 suma tambien desafios; ejes no)
        const global_events = moves.items.len + clicks.items.len + keys.items.len + inputs.items.len + buttons.items.len + discretes.items.len + challenges.items.len;
        var untrusted: ?f64 = null;
        var trusted_share: ?f64 = null;
        if (global_events >= 8) {
            var trusted_sum: u64 = 0;
            for (moves.items) |item| trusted_sum += @intCast(item.trusted);
            for (clicks.items) |item| trusted_sum += @intCast(item.trusted);
            for (keys.items) |item| trusted_sum += @intCast(item.trusted);
            for (inputs.items) |item| trusted_sum += @intCast(item.trusted);
            for (buttons.items) |item| trusted_sum += @intCast(item.trusted);
            for (discretes.items) |item| trusted_sum += @intCast(item.trusted);
            for (challenges.items) |item| trusted_sum += @intCast(item.trusted);
            trusted_share = @as(f64, @floatFromInt(trusted_sum)) / @as(f64, @floatFromInt(global_events));
            untrusted = linear(1.0 - trusted_share.?, 0.15, 0.7);
        }

        const metrics = Metrics{
            .burst = burst,
            .cadence = cadence,
            .click_hold = click_hold,
            .warp = warp,
            .no_approach = no_approach,
            .hover = hover,
            .density = density,
            .untrusted = untrusted,
            .click_rhythm = click_rhythm,
            .key_rhythm = key_rhythm,
            .zero_hold = zero_hold,
            .key_hold = key_hold,
            .paste = paste,
            .orphan_text = orphan_text,
            .text_rhythm = text_rhythm,
            .exact_rhythm = exact_rhythm,
            .scroll_uniformity = scroll_uniformity,
            .button_rhythm = button_rhythm,
            .button_hold = button_hold,
            .zero_button_hold = zero_button_hold,
            .discrete_rhythm = discrete_rhythm,
            .discrete_burst = discrete_burst,
            .axis_uniformity = axis_uniformity,
            .challenge_risk = challenge_risk,
        };
        const volume = Volume{
            .moves = @floatFromInt(moves.items.len),
            .downs = @floatFromInt(downs.items.len),
            .key_downs = @floatFromInt(key_downs.items.len),
            .inputs = @floatFromInt(inputs.items.len),
            .wheel_scrolls = @floatFromInt(deltas.items.len),
            .clicks = @floatFromInt(clicks.items.len),
            .keys = @floatFromInt(keys.items.len),
            .global_events = @floatFromInt(global_events),
            .click_intervals = @floatFromInt(click_intervals.items.len),
            .button_downs = @floatFromInt(button_down_times.items.len),
            .discrete_events = @floatFromInt(discretes.items.len),
            .axis_samples = @floatFromInt(axes.items.len),
            .challenges = @floatFromInt(challenges.items.len),
            .answered = @floatFromInt(answered_rts.items.len),
            .navigation = @floatFromInt(navigation.items.len),
            .trusted_share = if (trusted_share) |value| value else -1.0,
        };
        return .{ .metrics = metrics, .volume = volume };
    }

    fn computeSignatures(
        self: *Detector,
        metrics: Metrics,
        volume: Volume,
        out: *[MAX_SIGNATURES]Signature,
    ) usize {
        _ = self;
        var found: [MAX_SIGNATURES]FoundSignature = undefined;
        var found_len: usize = 0;

        const units = volume.downs + volume.key_downs + volume.inputs +
            @floor(volume.moves / 4.0) + volume.button_downs + volume.discrete_events;
        const sig_confidence = clamp(units / 30.0, 0.0, 1.0);
        const trusted = volume.trusted_share;
        const downs = volume.downs;
        const navigation = volume.navigation;

        // 1. openai-skydive
        if (trusted >= 0.0 and trusted >= 0.8 and downs >= 10.0 and navigation >= 4.0 and
            metrics.warp != null)
        {
            const risk = combine(metrics, &.{
                .{ .metric = .burst, .weight = 0.20 },
                .{ .metric = .cadence, .weight = 0.14 },
                .{ .metric = .warp, .weight = 0.18 },
                .{ .metric = .no_approach, .weight = 0.14 },
                .{ .metric = .hover, .weight = 0.14 },
                .{ .metric = .click_hold, .weight = 0.10 },
                .{ .metric = .density, .weight = 0.10 },
            }, 3.0);
            if (risk > 0.0) {
                found[found_len] = .{
                    .id = SIGNATURE_IDS[0],
                    .risk = risk,
                    .confidence = sig_confidence,
                    .order = 0,
                };
                found_len += 1;
            }
        }

        // 2. os-computer-use
        if (trusted >= 0.0 and trusted >= 0.8) {
            const pointer = combine(metrics, &.{
                .{ .metric = .warp, .weight = 0.30 },
                .{ .metric = .no_approach, .weight = 0.20 },
                .{ .metric = .hover, .weight = 0.20 },
                .{ .metric = .click_hold, .weight = 0.15 },
                .{ .metric = .density, .weight = 0.15 },
            }, 2.0);
            const keyboard = combine(metrics, &.{
                .{ .metric = .zero_hold, .weight = 0.50 },
                .{ .metric = .exact_rhythm, .weight = 0.30 },
                .{ .metric = .orphan_text, .weight = 0.20 },
            }, 2.0);
            const risk = @max(pointer, keyboard);
            if (risk > 0.0) {
                found[found_len] = .{
                    .id = SIGNATURE_IDS[1],
                    .risk = risk,
                    .confidence = sig_confidence,
                    .order = 1,
                };
                found_len += 1;
            }
        }

        // 3. cdp-automation
        if (trusted >= 0.0 and trusted <= 0.6 and volume.global_events >= 10.0) {
            const risk = combine(metrics, &.{
                .{ .metric = .untrusted, .weight = 0.35 },
                .{ .metric = .exact_rhythm, .weight = 0.30 },
                .{ .metric = .no_approach, .weight = 0.20 },
                .{ .metric = .click_hold, .weight = 0.10 },
                .{ .metric = .zero_hold, .weight = 0.05 },
            }, 2.0);
            if (risk > 0.0) {
                found[found_len] = .{
                    .id = SIGNATURE_IDS[2],
                    .risk = risk,
                    .confidence = sig_confidence,
                    .order = 2,
                };
                found_len += 1;
            }
        }

        // 4. cloud-browser-agent
        if (trusted >= 0.0 and trusted <= 0.7 and (volume.inputs >= 3.0 or navigation >= 4.0)) {
            const risk = combine(metrics, &.{
                .{ .metric = .untrusted, .weight = 0.25 },
                .{ .metric = .paste, .weight = 0.30 },
                .{ .metric = .orphan_text, .weight = 0.20 },
                .{ .metric = .no_approach, .weight = 0.15 },
                .{ .metric = .exact_rhythm, .weight = 0.10 },
            }, 2.0);
            if (risk > 0.0) {
                found[found_len] = .{
                    .id = SIGNATURE_IDS[3],
                    .risk = risk,
                    .confidence = sig_confidence,
                    .order = 3,
                };
                found_len += 1;
            }
        }

        // 5. llm-text-agent
        if (volume.inputs >= 3.0 and volume.key_downs <= volume.inputs * 0.3) {
            const risk = combine(metrics, &.{
                .{ .metric = .orphan_text, .weight = 0.50 },
                .{ .metric = .paste, .weight = 0.25 },
                .{ .metric = .text_rhythm, .weight = 0.25 },
            }, 2.0);
            if (risk > 0.0) {
                found[found_len] = .{
                    .id = SIGNATURE_IDS[4],
                    .risk = risk,
                    .confidence = sig_confidence,
                    .order = 4,
                };
                found_len += 1;
            }
        }

        // 6. headless-input-agent (v1.1)
        if (volume.button_downs + volume.discrete_events >= 8.0) {
            const risk = combine(metrics, &.{
                .{ .metric = .button_rhythm, .weight = 0.30 },
                .{ .metric = .zero_button_hold, .weight = 0.25 },
                .{ .metric = .discrete_rhythm, .weight = 0.25 },
                .{ .metric = .axis_uniformity, .weight = 0.20 },
            }, 2.0);
            if (risk > 0.0) {
                found[found_len] = .{
                    .id = SIGNATURE_IDS[5],
                    .risk = risk,
                    .confidence = sig_confidence,
                    .order = 5,
                };
                found_len += 1;
            }
        }

        // 7. challenge-evader (v1.2): riesgo directo, sin combine
        if (volume.challenges >= 4.0) {
            if (metrics.challenge_risk) |risk| {
                if (risk > 0.0) {
                    found[found_len] = .{
                        .id = SIGNATURE_IDS[6],
                        .risk = risk,
                        .confidence = sig_confidence,
                        .order = 6,
                    };
                    found_len += 1;
                }
            }
        }

        std.mem.sort(FoundSignature, found[0..found_len], {}, lessFoundSignature);
        var i: usize = 0;
        while (i < found_len) : (i += 1) {
            out[i] = .{
                .id = found[i].id,
                .risk = found[i].risk,
                .confidence = found[i].confidence,
            };
        }
        return found_len;
    }

    fn failClosed(self: *Detector) Verdict {
        self.ai_counter = 0;
        self.human_counter = 0;
        self.state = .measuring;
        return .{ .rejected = self.rejected };
    }

    /// Evalúa el estado actual. `now` no finito o `null` usa `last_time`.
    /// Nunca entra en pánico: si falla una asignación temporal, hace fail closed.
    pub fn evaluate(self: *Detector, now: ?f64) Verdict {
        return self.evaluateFallible(now) catch self.failClosed();
    }

    fn evaluateFallible(self: *Detector, now: ?f64) Allocator.Error!Verdict {
        if (self.integrity_failed) {
            self.ai_counter = 0;
            self.human_counter = 0;
            self.state = .measuring;
            return .{ .rejected = self.rejected };
        }
        const total_seen = self.accepted +| self.rejected;
        if (self.rejected >= 3 and (@as(u128, self.rejected) * 2) > @as(u128, total_seen)) {
            self.integrity_failed = true;
            self.ai_counter = 0;
            self.human_counter = 0;
            self.state = .measuring;
            return .{ .rejected = self.rejected };
        }
        if (total_seen == 0 or
            (self.points.items.len == 0 and self.clicks.items.len == 0 and
                self.keys.items.len == 0 and self.scrolls.items.len == 0 and
                self.inputs.items.len == 0 and self.buttons.items.len == 0 and
                self.axes.items.len == 0 and self.discretes.items.len == 0 and
                self.challenges.items.len == 0))
        {
            return .{ .rejected = self.rejected };
        }
        const now_finite = if (now) |value| std.math.isFinite(value) else false;
        if (now_finite and now.? < self.last_time - 5.0) {
            self.integrity_failed = true;
            self.state = .measuring;
            return .{ .rejected = self.rejected };
        }
        const current: f64 = if (now_finite) now.? else self.last_time;
        const cutoff = @max(current, self.last_time) - self.config.max_age_ms;
        self.prune(cutoff);

        // span sobre lo retenido
        var any = false;
        var first: f64 = 0.0;
        var last: f64 = 0.0;
        for (self.points.items) |item| {
            if (!any) {
                first = item.t;
                last = item.t;
                any = true;
            } else {
                if (item.t < first) first = item.t;
                if (item.t > last) last = item.t;
            }
        }
        for (self.clicks.items) |item| {
            if (!any) {
                first = item.t;
                last = item.t;
                any = true;
            } else {
                if (item.t < first) first = item.t;
                if (item.t > last) last = item.t;
            }
        }
        for (self.keys.items) |item| {
            if (!any) {
                first = item.t;
                last = item.t;
                any = true;
            } else {
                if (item.t < first) first = item.t;
                if (item.t > last) last = item.t;
            }
        }
        for (self.scrolls.items) |item| {
            if (!any) {
                first = item.t;
                last = item.t;
                any = true;
            } else {
                if (item.t < first) first = item.t;
                if (item.t > last) last = item.t;
            }
        }
        for (self.inputs.items) |item| {
            if (!any) {
                first = item.t;
                last = item.t;
                any = true;
            } else {
                if (item.t < first) first = item.t;
                if (item.t > last) last = item.t;
            }
        }
        for (self.buttons.items) |item| {
            if (!any) {
                first = item.t;
                last = item.t;
                any = true;
            } else {
                if (item.t < first) first = item.t;
                if (item.t > last) last = item.t;
            }
        }
        for (self.axes.items) |item| {
            if (!any) {
                first = item.t;
                last = item.t;
                any = true;
            } else {
                if (item.t < first) first = item.t;
                if (item.t > last) last = item.t;
            }
        }
        for (self.discretes.items) |item| {
            if (!any) {
                first = item.t;
                last = item.t;
                any = true;
            } else {
                if (item.t < first) first = item.t;
                if (item.t > last) last = item.t;
            }
        }
        for (self.challenges.items) |item| {
            if (!any) {
                first = item.t;
                last = item.t;
                any = true;
            } else {
                if (item.t < first) first = item.t;
                if (item.t > last) last = item.t;
            }
        }
        if (!any) return .{ .rejected = self.rejected };
        const span = last - first;

        const computed = try self.computeMetrics();
        const metrics = computed.metrics;
        const volume = computed.volume;

        const mouse = weighted(metrics, &.{
            .{ .metric = .warp, .weight = 0.45 },
            .{ .metric = .hover, .weight = 0.30 },
            .{ .metric = .density, .weight = 0.25 },
        });
        const click_signal = weighted(metrics, &.{
            .{ .metric = .burst, .weight = 0.30 },
            .{ .metric = .cadence, .weight = 0.25 },
            .{ .metric = .click_hold, .weight = 0.20 },
            .{ .metric = .no_approach, .weight = 0.25 },
        });
        const keyboard = weighted(metrics, &.{
            .{ .metric = .key_rhythm, .weight = 0.22 },
            .{ .metric = .zero_hold, .weight = 0.18 },
            .{ .metric = .key_hold, .weight = 0.25 },
            .{ .metric = .orphan_text, .weight = 0.15 },
            .{ .metric = .paste, .weight = 0.10 },
            .{ .metric = .text_rhythm, .weight = 0.10 },
        });
        const scroll = weighted(metrics, &.{
            .{ .metric = .scroll_uniformity, .weight = 1.0 },
        });
        const guardrail = weighted(metrics, &.{
            .{ .metric = .untrusted, .weight = 1.0 },
        });
        const discrete_signal = weighted(metrics, &.{
            .{ .metric = .button_rhythm, .weight = 0.35 },
            .{ .metric = .button_hold, .weight = 0.20 },
            .{ .metric = .zero_button_hold, .weight = 0.15 },
            .{ .metric = .discrete_rhythm, .weight = 0.20 },
            .{ .metric = .discrete_burst, .weight = 0.10 },
        });
        const analog = weighted(metrics, &.{
            .{ .metric = .axis_uniformity, .weight = 1.0 },
        });
        const challenge_signal = weighted(metrics, &.{
            .{ .metric = .challenge_risk, .weight = 1.0 },
        });

        const signals = [_]struct { value: ?f64, weight: f64 }{
            .{ .value = mouse, .weight = 0.28 },
            .{ .value = click_signal, .weight = 0.30 },
            .{ .value = keyboard, .weight = 0.24 },
            .{ .value = scroll, .weight = 0.10 },
            .{ .value = guardrail, .weight = 0.08 },
            .{ .value = discrete_signal, .weight = 0.12 },
            .{ .value = analog, .weight = 0.08 },
            .{ .value = challenge_signal, .weight = 0.10 },
        };
        var total_weight: f64 = 0.0;
        var accumulated: f64 = 0.0;
        for (signals) |signal| {
            if (signal.value) |value| {
                total_weight += signal.weight;
                accumulated += signal.weight * value;
            }
        }
        const score = if (total_weight > 0.0) clamp(accumulated / total_weight, 0.0, 1.0) else 0.0;

        const units = 2.0 * volume.downs + volume.click_intervals + volume.key_downs +
            volume.inputs + volume.wheel_scrolls + volume.moves / 5.0 +
            volume.button_downs + volume.discrete_events + volume.axis_samples / 10.0 + volume.answered;
        const confidence = clamp(units / 60.0, 0.0, 1.0);

        var signatures: [MAX_SIGNATURES]Signature = @splat(Signature{});
        var signature_count = self.computeSignatures(metrics, volume, &signatures);
        if (self.replay_suspected) {
            const kept = @min(signature_count, MAX_SIGNATURES - 1);
            var shift: usize = kept;
            while (shift > 0) {
                shift -= 1;
                signatures[shift + 1] = signatures[shift];
            }
            signatures[0] = .{ .id = SIGNATURE_IDS[7], .risk = 1.0, .confidence = 1.0 };
            signature_count = kept + 1;
        }
        const top: ?Signature = if (signature_count > 0) signatures[0] else null;

        const needed_confirmations = confirmationTarget(self.config);
        if (self.replay_suspected) {
            // Fail-closed: measuring forzado; score/confianza quedan como forense.
            self.ai_counter = 0;
            self.human_counter = 0;
            self.state = .measuring;
        } else if (confidence < EVIDENCE_MIN) {
            self.ai_counter = 0;
            self.human_counter = 0;
            self.state = .measuring;
        } else if (self.config.decisive_signatures and top != null and top.?.risk >= DECISIVE) {
            self.state = .ai;
            self.ai_counter = needed_confirmations;
            self.human_counter = 0;
        } else {
            if (score >= AI_MIN) {
                self.ai_counter +|= 1;
                self.human_counter = 0;
            } else if (score <= HUMAN_MAX and confidence >= HUMAN_EVIDENCE_MIN and span >= HUMAN_SPAN_MS) {
                self.human_counter +|= 1;
                self.ai_counter = 0;
            } else {
                self.ai_counter = 0;
                self.human_counter = 0;
            }
            if (self.ai_counter >= needed_confirmations) {
                self.state = .ai;
            } else if (self.human_counter >= needed_confirmations) {
                self.state = .human;
            } else if (self.state != .ai and self.state != .human) {
                self.state = .measuring;
            }
        }

        return .{
            .state = self.state,
            .score = score,
            .confidence = confidence,
            .span_ms = span,
            .signature = if (top) |item| item.id else null,
            .signature_risk = if (top) |item| item.risk else 0.0,
            .signatures = signatures,
            .signature_count = signature_count,
            .rejected = self.rejected,
        };
    }
    /// MAX MODE: informe de diagnostico completo en JSON (solo numeros).
    /// Cada llamada se audita a si misma (report_exported) dentro del informe.
    /// Devuelve bytes propiedad del llamador (liberar con el allocator del detector).
    pub fn debugReport(self: *Detector) Allocator.Error![]u8 {
        const allocator = self.allocator;
        self.auditEvent("report_exported");
        const computed = try self.computeMetrics();
        const metrics = computed.metrics;
        const volume = computed.volume;

        const mouse = weighted(metrics, &.{
            .{ .metric = .warp, .weight = 0.45 },
            .{ .metric = .hover, .weight = 0.30 },
            .{ .metric = .density, .weight = 0.25 },
        });
        const click_signal = weighted(metrics, &.{
            .{ .metric = .burst, .weight = 0.30 },
            .{ .metric = .cadence, .weight = 0.25 },
            .{ .metric = .click_hold, .weight = 0.20 },
            .{ .metric = .no_approach, .weight = 0.25 },
        });
        const keyboard = weighted(metrics, &.{
            .{ .metric = .key_rhythm, .weight = 0.22 },
            .{ .metric = .zero_hold, .weight = 0.18 },
            .{ .metric = .key_hold, .weight = 0.25 },
            .{ .metric = .orphan_text, .weight = 0.15 },
            .{ .metric = .paste, .weight = 0.10 },
            .{ .metric = .text_rhythm, .weight = 0.10 },
        });
        const scroll_sig = weighted(metrics, &.{
            .{ .metric = .scroll_uniformity, .weight = 1.0 },
        });
        const guardrail = weighted(metrics, &.{
            .{ .metric = .untrusted, .weight = 1.0 },
        });
        const discrete_sig = weighted(metrics, &.{
            .{ .metric = .button_rhythm, .weight = 0.35 },
            .{ .metric = .button_hold, .weight = 0.20 },
            .{ .metric = .zero_button_hold, .weight = 0.15 },
            .{ .metric = .discrete_rhythm, .weight = 0.20 },
            .{ .metric = .discrete_burst, .weight = 0.10 },
        });
        const analog_sig = weighted(metrics, &.{
            .{ .metric = .axis_uniformity, .weight = 1.0 },
        });
        const challenge_sig = weighted(metrics, &.{
            .{ .metric = .challenge_risk, .weight = 1.0 },
        });

        var max_run: usize = 0;
        var run: usize = 0;
        var previous_buffer: ?BufferKind = null;
        for (self.feed_log.items) |entry| {
            if (previous_buffer != null and previous_buffer.? == entry.buffer) {
                run += 1;
            } else {
                previous_buffer = entry.buffer;
                run = 1;
            }
            if (run > max_run) max_run = run;
        }

        var quant_total: usize = 0;
        var quant_matched: usize = 0;
        inline for (.{ self.points.items, self.clicks.items, self.keys.items, self.scrolls.items, self.inputs.items, self.buttons.items, self.axes.items, self.discretes.items, self.challenges.items }) |items| {
            const stats = quantStats(@TypeOf(items[0]), items);
            quant_total += stats.total;
            quant_matched += stats.matched;
        }
        const quantized_share: f64 = if (quant_total > 0)
            @as(f64, @floatFromInt(quant_matched)) / @as(f64, @floatFromInt(quant_total))
        else
            0.0;

        var responses: std.ArrayList(f64) = .empty;
        defer responses.deinit(allocator);
        for (self.buttons.items) |item| {
            if (item.kind == 0) try responses.append(allocator, item.t);
        }
        for (self.clicks.items) |item| {
            if (item.kind == 0 and item.button == 0) try responses.append(allocator, item.t);
        }
        for (self.keys.items) |item| {
            if (item.kind == 0) try responses.append(allocator, item.t);
        }
        std.mem.sort(f64, responses.items, {}, std.sort.asc(f64));
        const Pairing = struct { t: f64, rt: ?f64 };
        var pairing: std.ArrayList(Pairing) = .empty;
        defer pairing.deinit(allocator);
        {
            var sorted_challenges: std.ArrayList(Challenge) = .empty;
            defer sorted_challenges.deinit(allocator);
            try sorted_challenges.appendSlice(allocator, self.challenges.items);
            std.mem.sort(Challenge, sorted_challenges.items, {}, lessChallengeT);
            var resp_index: usize = 0;
            for (sorted_challenges.items) |challenge| {
                const start_t = challenge.t;
                while (resp_index < responses.items.len and responses.items[resp_index] < start_t) {
                    resp_index += 1;
                }
                if (resp_index < responses.items.len and responses.items[resp_index] <= start_t + 2000.0) {
                    try pairing.append(allocator, .{ .t = start_t, .rt = responses.items[resp_index] - start_t });
                    resp_index += 1;
                } else {
                    try pairing.append(allocator, .{ .t = start_t, .rt = null });
                }
            }
        }

        var buf: std.ArrayList(u8) = .empty;
        errdefer buf.deinit(allocator);
        try jsonStr(&buf, allocator, "{\"maxMode\":");
        try jsonBool(&buf, allocator, self.max_mode);
        try jsonStr(&buf, allocator, ",\"streamHash\":");
        try jsonInt(&buf, allocator, self.stream_hash);
        try jsonStr(&buf, allocator, ",\"replaySuspected\":");
        try jsonBool(&buf, allocator, self.replay_suspected);
        try jsonStr(&buf, allocator, ",\"fingerprints\":");
        try jsonInt(&buf, allocator, self.fingerprints.items.len);
        try jsonStr(&buf, allocator, ",\"feedLog\":");
        try jsonInt(&buf, allocator, self.feed_log.items.len);
        try jsonStr(&buf, allocator, ",\"maxFeedRun\":");
        try jsonInt(&buf, allocator, max_run);
        try jsonStr(&buf, allocator, ",\"quantizedShare4ms\":");
        try jsonFloat(&buf, allocator, quantized_share);
        try jsonStr(&buf, allocator, ",\"buffers\":{");
        try jsonStr(&buf, allocator, "\"points\":");
        try jsonInt(&buf, allocator, self.points.items.len);
        try jsonStr(&buf, allocator, ",\"clicks\":");
        try jsonInt(&buf, allocator, self.clicks.items.len);
        try jsonStr(&buf, allocator, ",\"keys\":");
        try jsonInt(&buf, allocator, self.keys.items.len);
        try jsonStr(&buf, allocator, ",\"scrolls\":");
        try jsonInt(&buf, allocator, self.scrolls.items.len);
        try jsonStr(&buf, allocator, ",\"inputs\":");
        try jsonInt(&buf, allocator, self.inputs.items.len);
        try jsonStr(&buf, allocator, ",\"buttons\":");
        try jsonInt(&buf, allocator, self.buttons.items.len);
        try jsonStr(&buf, allocator, ",\"axes\":");
        try jsonInt(&buf, allocator, self.axes.items.len);
        try jsonStr(&buf, allocator, ",\"discretes\":");
        try jsonInt(&buf, allocator, self.discretes.items.len);
        try jsonStr(&buf, allocator, ",\"challenges\":");
        try jsonInt(&buf, allocator, self.challenges.items.len);
        try jsonStr(&buf, allocator, "},\"metrics\":{");
        {
            const entries = [_]struct { name: []const u8, value: ?f64 }{
                .{ .name = "burst", .value = metrics.burst },
                .{ .name = "cadence", .value = metrics.cadence },
                .{ .name = "clickHold", .value = metrics.click_hold },
                .{ .name = "warp", .value = metrics.warp },
                .{ .name = "noApproach", .value = metrics.no_approach },
                .{ .name = "hover", .value = metrics.hover },
                .{ .name = "density", .value = metrics.density },
                .{ .name = "untrusted", .value = metrics.untrusted },
                .{ .name = "clickRhythm", .value = metrics.click_rhythm },
                .{ .name = "keyRhythm", .value = metrics.key_rhythm },
                .{ .name = "zeroHold", .value = metrics.zero_hold },
                .{ .name = "keyHold", .value = metrics.key_hold },
                .{ .name = "paste", .value = metrics.paste },
                .{ .name = "orphanText", .value = metrics.orphan_text },
                .{ .name = "textRhythm", .value = metrics.text_rhythm },
                .{ .name = "exactRhythm", .value = metrics.exact_rhythm },
                .{ .name = "scrollUniformity", .value = metrics.scroll_uniformity },
                .{ .name = "buttonRhythm", .value = metrics.button_rhythm },
                .{ .name = "buttonHold", .value = metrics.button_hold },
                .{ .name = "zeroButtonHold", .value = metrics.zero_button_hold },
                .{ .name = "discreteRhythm", .value = metrics.discrete_rhythm },
                .{ .name = "discreteBurst", .value = metrics.discrete_burst },
                .{ .name = "axisUniformity", .value = metrics.axis_uniformity },
                .{ .name = "challengeRisk", .value = metrics.challenge_risk },
            };
            var first_entry = true;
            for (entries) |entry| {
                if (entry.value) |value| {
                    if (!first_entry) try jsonStr(&buf, allocator, ",");
                    first_entry = false;
                    try jsonStr(&buf, allocator, "\"");
                    try jsonStr(&buf, allocator, entry.name);
                    try jsonStr(&buf, allocator, "\":");
                    try jsonFloat(&buf, allocator, value);
                }
            }
        }
        try jsonStr(&buf, allocator, "},\"signals\":{");
        {
            const entries = [_]struct { name: []const u8, value: ?f64 }{
                .{ .name = "mouse", .value = mouse },
                .{ .name = "click", .value = click_signal },
                .{ .name = "keyboard", .value = keyboard },
                .{ .name = "scroll", .value = scroll_sig },
                .{ .name = "guardrail", .value = guardrail },
                .{ .name = "discrete", .value = discrete_sig },
                .{ .name = "analog", .value = analog_sig },
                .{ .name = "challenge", .value = challenge_sig },
            };
            var first_entry = true;
            for (entries) |entry| {
                if (entry.value) |value| {
                    if (!first_entry) try jsonStr(&buf, allocator, ",");
                    first_entry = false;
                    try jsonStr(&buf, allocator, "\"");
                    try jsonStr(&buf, allocator, entry.name);
                    try jsonStr(&buf, allocator, "\":");
                    try jsonFloat(&buf, allocator, value);
                }
            }
        }
        try jsonStr(&buf, allocator, "},\"challenges\":[");
        for (pairing.items, 0..) |pair, pair_index| {
            if (pair_index > 0) try jsonStr(&buf, allocator, ",");
            try jsonStr(&buf, allocator, "{\"t\":");
            try jsonFloat(&buf, allocator, pair.t);
            try jsonStr(&buf, allocator, ",\"rt\":");
            if (pair.rt) |rt| {
                try jsonFloat(&buf, allocator, rt);
            } else {
                try jsonStr(&buf, allocator, "null");
            }
            try jsonStr(&buf, allocator, "}");
        }
        try jsonStr(&buf, allocator, "],\"volume\":{");
        {
            const entries = [_]struct { name: []const u8, value: f64 }{
                .{ .name = "moves", .value = volume.moves },
                .{ .name = "downs", .value = volume.downs },
                .{ .name = "keyDowns", .value = volume.key_downs },
                .{ .name = "inputs", .value = volume.inputs },
                .{ .name = "wheelScrolls", .value = volume.wheel_scrolls },
                .{ .name = "clicks", .value = volume.clicks },
                .{ .name = "keys", .value = volume.keys },
                .{ .name = "globalEvents", .value = volume.global_events },
                .{ .name = "clickIntervals", .value = volume.click_intervals },
                .{ .name = "buttonDowns", .value = volume.button_downs },
                .{ .name = "discreteEvents", .value = volume.discrete_events },
                .{ .name = "axisSamples", .value = volume.axis_samples },
                .{ .name = "challenges", .value = volume.challenges },
                .{ .name = "answered", .value = volume.answered },
                .{ .name = "navigation", .value = volume.navigation },
                .{ .name = "trustedShare", .value = volume.trusted_share },
            };
            for (entries, 0..) |entry, entry_index| {
                if (entry_index > 0) try jsonStr(&buf, allocator, ",");
                try jsonStr(&buf, allocator, "\"");
                try jsonStr(&buf, allocator, entry.name);
                try jsonStr(&buf, allocator, "\":");
                try jsonFloat(&buf, allocator, entry.value);
            }
        }
        try jsonStr(&buf, allocator, "},\"ethicsAck\":");
        try jsonBool(&buf, allocator, self.max_mode);
        try jsonStr(&buf, allocator, ",\"audit\":[");
        for (self.audit.items, 0..) |name, audit_index| {
            if (audit_index > 0) try jsonStr(&buf, allocator, ",");
            try jsonStr(&buf, allocator, "\"");
            try jsonStr(&buf, allocator, name);
            try jsonStr(&buf, allocator, "\"");
        }
        try jsonStr(&buf, allocator, "],\"sensitiveOmitted\":");
        try jsonInt(&buf, allocator, self.sensitive_omitted);
        try jsonStr(&buf, allocator, ",\"exactKeys\":[");
        if (self.max_mode) {
            for (self.exact_keys.items, 0..) |key, key_index| {
                if (key_index > 0) try jsonStr(&buf, allocator, ",");
                try jsonStr(&buf, allocator, "{\"t\":");
                try jsonFloat(&buf, allocator, key.t);
                try jsonStr(&buf, allocator, ",\"kind\":");
                try jsonInt(&buf, allocator, key.kind);
                try jsonStr(&buf, allocator, ",\"key\":");
                try jsonInt(&buf, allocator, key.key);
                try jsonStr(&buf, allocator, "}");
            }
        }
        try jsonStr(&buf, allocator, "],\"exactClicks\":[");
        if (self.max_mode) {
            for (self.exact_clicks.items, 0..) |click, click_index| {
                if (click_index > 0) try jsonStr(&buf, allocator, ",");
                try jsonStr(&buf, allocator, "{\"x\":");
                try jsonFloat(&buf, allocator, click.x);
                try jsonStr(&buf, allocator, ",\"y\":");
                try jsonFloat(&buf, allocator, click.y);
                try jsonStr(&buf, allocator, ",\"t\":");
                try jsonFloat(&buf, allocator, click.t);
                try jsonStr(&buf, allocator, ",\"kind\":");
                try jsonInt(&buf, allocator, click.kind);
                try jsonStr(&buf, allocator, ",\"button\":");
                try jsonInt(&buf, allocator, click.button);
                try jsonStr(&buf, allocator, "}");
            }
        }
        try jsonStr(&buf, allocator, "]}");
        return buf.toOwnedSlice(allocator);
    }
};

// ------------------------------------------------------------------ perfiles de conformidad

const HUMAN_JITTER = [_]f64{ 0, 90, -40, 120, -70, 40, 150, -30, 80, 10, -90, 60 };

fn buildHuman(allocator: Allocator) !Detector {
    var detector = try Detector.init(allocator, .{ .confirmations = 1 });
    errdefer detector.deinit();
    var index: usize = 0;
    while (index < 12) : (index += 1) {
        const x: f64 = 100.0 + @as(f64, @floatFromInt(index % 5)) * 150.0;
        const y: f64 = 120.0 + @as(f64, @floatFromInt(index % 4)) * 140.0;
        const click_t: f64 = 900.0 + @as(f64, @floatFromInt(index)) * 700.0 + HUMAN_JITTER[index];
        var step: usize = 0;
        while (step < 80) : (step += 1) {
            var offset: f64 = undefined;
            var t: f64 = undefined;
            if (step < 50) {
                offset = 500.0 - @as(f64, @floatFromInt(step)) * 9.8;
                t = click_t - 320.0 + @as(f64, @floatFromInt(step)) * 4.0;
            } else {
                offset = 16.0 - @as(f64, @floatFromInt(step - 50)) * 0.55;
                t = click_t - 120.0 + @as(f64, @floatFromInt(step - 50)) * 3.4;
            }
            _ = detector.feedPointer(x + offset, y, t, 0, 0, 1);
        }
        _ = detector.feedClick(x, y, click_t, 0, 0, 1);
        _ = detector.feedClick(
            x,
            y,
            click_t + 70.0 + @as(f64, @floatFromInt(index % 4)) * 15.0,
            1,
            0,
            1,
        );
    }
    var key_t: f64 = 2500.0;
    index = 0;
    while (index < 40) : (index += 1) {
        _ = detector.feedKey(key_t, 0, 0, 1);
        if (index < 20) _ = detector.feedInput(key_t + 10.0, 0, 1);
        _ = detector.feedKey(
            key_t + 70.0 + @as(f64, @floatFromInt(index % 5)) * 12.0,
            1,
            0,
            1,
        );
        key_t += 120.0 + @as(f64, @floatFromInt((index * 23) % 80));
    }
    var scroll_index: usize = 0;
    while (scroll_index < 20) : (scroll_index += 1) {
        const dy: f64 = if (scroll_index % 2 == 0)
            40.0 + @as(f64, @floatFromInt((scroll_index * 31) % 20))
        else
            400.0 + @as(f64, @floatFromInt((scroll_index * 97) % 200));
        _ = detector.feedScroll(
            0.0,
            dy,
            6000.0 + @as(f64, @floatFromInt(scroll_index)) * 300.0,
            1,
            0,
        );
    }
    return detector;
}

fn buildBot(allocator: Allocator, confirmations: i32) !Detector {
    var detector = try Detector.init(allocator, .{ .confirmations = @floatFromInt(confirmations) });
    errdefer detector.deinit();
    var index: usize = 0;
    while (index < 20) : (index += 1) {
        const x: f64 = 100.0 + @as(f64, @floatFromInt(index % 4)) * 200.0;
        const y: f64 = 200.0;
        const click_t: f64 = 200.0 + @as(f64, @floatFromInt(index)) * 200.0;
        var step: usize = 0;
        while (step < 8) : (step += 1) {
            const offset: f64 = 300.0 * (1.0 - @as(f64, @floatFromInt(step)) / 7.0);
            _ = detector.feedPointer(
                x + offset,
                y,
                click_t - 200.0 + @as(f64, @floatFromInt(step)) * 25.0,
                0,
                0,
                1,
            );
        }
        _ = detector.feedClick(x, y, click_t, 0, 0, 1);
        _ = detector.feedClick(x, y, click_t + 15.0, 1, 0, 1);
    }
    var key_t: f64 = 1000.0;
    index = 0;
    while (index < 40) : (index += 1) {
        _ = detector.feedKey(key_t, 0, 0, 1);
        _ = detector.feedInput(key_t + 10.0, 0, 1);
        _ = detector.feedKey(key_t + 15.0, 1, 0, 1);
        key_t += 80.0;
    }
    index = 0;
    while (index < 20) : (index += 1) {
        _ = detector.feedScroll(
            0.0,
            100.0,
            5000.0 + @as(f64, @floatFromInt(index)) * 100.0,
            1,
            0,
        );
    }
    return detector;
}

fn buildSkydive(allocator: Allocator, confirmations: i32, decisive: bool) !Detector {
    var detector = try Detector.init(allocator, .{
        .confirmations = @floatFromInt(confirmations),
        .decisive_signatures = decisive,
    });
    errdefer detector.deinit();
    var index: usize = 0;
    while (index < 14) : (index += 1) {
        const x: f64 = 120.0 + @as(f64, @floatFromInt(index % 5)) * 180.0;
        const y: f64 = 140.0 + @as(f64, @floatFromInt(index % 4)) * 160.0;
        const click_t: f64 = 200.0 + @as(f64, @floatFromInt(index)) * 200.0 +
            @as(f64, @floatFromInt(index % 3)) * 4.0;
        _ = detector.feedPointer(x + 300.0, y, click_t - 24.0, 0, 0, 1);
        _ = detector.feedPointer(x, y, click_t - 10.0, 0, 0, 1);
        _ = detector.feedClick(x, y, click_t, 0, 0, 1);
        _ = detector.feedClick(x, y, click_t + 2.0, 1, 0, 1);
    }
    return detector;
}

fn buildHostile(allocator: Allocator) !Detector {
    var detector = try Detector.init(allocator, .{ .confirmations = 1 });
    errdefer detector.deinit();
    _ = detector.feedPointer(std.math.nan(f64), 0.0, 10.0, 0, 0, 1);
    _ = detector.feedPointer(0.0, std.math.inf(f64), 10.0, 0, 0, 1);
    _ = detector.feedPointer(0.0, 0.0, -5.0, 0, 0, 1);
    _ = detector.feedClick(std.math.nan(f64), 0.0, 10.0, 0, 0, 1);
    _ = detector.feedClick(0.0, 0.0, std.math.inf(f64), 0, 0, 1);
    _ = detector.feedKey(-1.0, 0, 0, 1);
    _ = detector.feedScroll(0.0, 0.0, -3.0, 1, 0);
    var index: i32 = 0;
    while (index < 3) : (index += 1) {
        const fi: f64 = @floatFromInt(index);
        _ = detector.feedKey(1000.0 - fi * 20.0, 0, 0, 1);
        _ = detector.feedKey(2000.0 - fi * 50.0, 1, 0, 1);
    }
    return detector;
}

fn buildTouchHuman(allocator: Allocator) !Detector {
    var detector = try Detector.init(allocator, .{ .confirmations = 1 });
    errdefer detector.deinit();
    var index: usize = 0;
    while (index < 12) : (index += 1) {
        const x: f64 = 100.0 + @as(f64, @floatFromInt(index % 5)) * 150.0;
        const y: f64 = 120.0 + @as(f64, @floatFromInt(index % 4)) * 140.0;
        const click_t: f64 = 900.0 + @as(f64, @floatFromInt(index)) * 700.0 + HUMAN_JITTER[index];
        var step: usize = 0;
        while (step < 80) : (step += 1) {
            var offset: f64 = undefined;
            var t: f64 = undefined;
            if (step < 50) {
                offset = 500.0 - @as(f64, @floatFromInt(step)) * 9.8;
                t = click_t - 320.0 + @as(f64, @floatFromInt(step)) * 4.0;
            } else {
                offset = 16.0 - @as(f64, @floatFromInt(step - 50)) * 0.55;
                t = click_t - 120.0 + @as(f64, @floatFromInt(step - 50)) * 3.4;
            }
            _ = detector.feedPointer(x + offset, y, t, 0, 2, 1);
        }
        _ = detector.feedClick(x, y, click_t, 0, 0, 1);
        _ = detector.feedClick(x, y, click_t + 70.0 + @as(f64, @floatFromInt(index % 4)) * 15.0, 1, 0, 1);
    }
    var key_t: f64 = 2500.0;
    index = 0;
    while (index < 40) : (index += 1) {
        _ = detector.feedKey(key_t, 0, 0, 1);
        if (index < 20) _ = detector.feedInput(key_t + 10.0, 0, 1);
        _ = detector.feedKey(key_t + 70.0 + @as(f64, @floatFromInt(index % 5)) * 12.0, 1, 0, 1);
        key_t += 120.0 + @as(f64, @floatFromInt((index * 23) % 80));
    }
    var scroll_index: usize = 0;
    while (scroll_index < 20) : (scroll_index += 1) {
        const dy: f64 = if (scroll_index % 2 == 0)
            40.0 + @as(f64, @floatFromInt((scroll_index * 31) % 20))
        else
            400.0 + @as(f64, @floatFromInt((scroll_index * 97) % 200));
        _ = detector.feedScroll(0.0, dy, 6000.0 + @as(f64, @floatFromInt(scroll_index)) * 300.0, 1, 0);
    }
    return detector;
}

fn buildTouchBot(allocator: Allocator) !Detector {
    var detector = try Detector.init(allocator, .{ .confirmations = 1 });
    errdefer detector.deinit();
    var index: usize = 0;
    while (index < 20) : (index += 1) {
        const x: f64 = 100.0 + @as(f64, @floatFromInt(index % 4)) * 200.0;
        const y: f64 = 200.0;
        const click_t: f64 = 200.0 + @as(f64, @floatFromInt(index)) * 200.0;
        _ = detector.feedPointer(x + 300.0, y, click_t - 24.0, 0, 2, 1);
        _ = detector.feedPointer(x, y, click_t - 10.0, 0, 2, 1);
        _ = detector.feedClick(x, y, click_t, 0, 0, 1);
        _ = detector.feedClick(x, y, click_t + 15.0, 1, 0, 1);
    }
    return detector;
}

fn buildCliAgent(allocator: Allocator) !Detector {
    var detector = try Detector.init(allocator, .{ .confirmations = 1 });
    errdefer detector.deinit();
    var index: usize = 0;
    while (index < 40) : (index += 1) {
        _ = detector.feedInput(1000.0 + @as(f64, @floatFromInt(index)) * 50.0, 0, 1);
    }
    return detector;
}

fn buildGamepadBot(allocator: Allocator) !Detector {
    var detector = try Detector.init(allocator, .{ .confirmations = 1 });
    errdefer detector.deinit();
    var index: usize = 0;
    while (index < 30) : (index += 1) {
        const down_t: f64 = 1000.0 + @as(f64, @floatFromInt(index)) * 150.0;
        _ = detector.feedButton(down_t, 0, 0, 1);
        _ = detector.feedButton(down_t + 3.0, 1, 0, 1);
    }
    index = 0;
    while (index < 200) : (index += 1) {
        _ = detector.feedAxis(1000.0 + @as(f64, @floatFromInt(index)) * 16.0, 0, @as(f64, @floatFromInt(index)) * 0.01, 1);
    }
    return detector;
}

fn buildSensorHuman(allocator: Allocator) !Detector {
    var detector = try Detector.init(allocator, .{ .confirmations = 1 });
    errdefer detector.deinit();
    var t: f64 = 1000.0;
    var index: usize = 0;
    while (index < 30) : (index += 1) {
        _ = detector.feedDiscrete(t, @intCast(index % 4), 1);
        t += 90.0 + @as(f64, @floatFromInt((index * 37 + 11) % 430));
    }
    t = 1200.0;
    index = 0;
    while (index < 12) : (index += 1) {
        _ = detector.feedButton(t, 0, 0, 1);
        _ = detector.feedButton(t + 70.0 + @as(f64, @floatFromInt((index * 13) % 50)), 1, 0, 1);
        t += 260.0 + @as(f64, @floatFromInt((index * 41) % 300));
    }
    index = 0;
    while (index < 120) : (index += 1) {
        const wobble: f64 = @as(f64, @floatFromInt((index * 7) % 9)) * 0.11 + @as(f64, @floatFromInt((index * 3) % 5)) * 0.17;
        _ = detector.feedAxis(1000.0 + @as(f64, @floatFromInt(index)) * 40.0, 0, wobble, 1);
    }
    return detector;
}

fn buildFastHumanKeys(allocator: Allocator) !Detector {
    var detector = try Detector.init(allocator, .{ .confirmations = 1 });
    errdefer detector.deinit();
    var t: f64 = 1000.0;
    var index: usize = 0;
    while (index < 80) : (index += 1) {
        const gap: f64 = 12.0 + @as(f64, @floatFromInt((index * 29 + 7) % 39));
        const hold: f64 = 35.0 + @as(f64, @floatFromInt((index * 13 + 3) % 31));
        _ = detector.feedKey(t, 0, 0, 1);
        if (index % 2 == 0) _ = detector.feedInput(t + 8.0, 0, 1);
        _ = detector.feedKey(t + hold, 1, 0, 1);
        t += gap + hold;
    }
    return detector;
}

fn buildProGamerButtons(allocator: Allocator) !Detector {
    var detector = try Detector.init(allocator, .{ .confirmations = 1 });
    errdefer detector.deinit();
    var t: f64 = 1000.0;
    var index: usize = 0;
    while (index < 30) : (index += 1) {
        const gap: f64 = 110.0 + @as(f64, @floatFromInt((index * 37 + 5) % 81));
        const hold: f64 = 45.0 + @as(f64, @floatFromInt((index * 17 + 9) % 46));
        _ = detector.feedButton(t, 0, 0, 1);
        _ = detector.feedButton(t + hold, 1, 0, 1);
        t += gap + hold;
    }
    index = 0;
    while (index < 160) : (index += 1) {
        const wobble: f64 = @as(f64, @floatFromInt((index * 11) % 13)) * 0.09 + @as(f64, @floatFromInt((index * 5) % 7)) * 0.13;
        _ = detector.feedAxis(1000.0 + @as(f64, @floatFromInt(index)) * 24.0, 0, wobble, 1);
    }
    return detector;
}

fn buildSlowSwitchHuman(allocator: Allocator) !Detector {
    var detector = try Detector.init(allocator, .{ .confirmations = 1 });
    errdefer detector.deinit();
    var t: f64 = 1000.0;
    var index: usize = 0;
    while (index < 16) : (index += 1) {
        _ = detector.feedDiscrete(t, @intCast(index % 3), 1);
        _ = detector.feedButton(t + 120.0, 0, 0, 1);
        _ = detector.feedButton(t + 120.0 + 150.0 + @as(f64, @floatFromInt((index * 31) % 200)), 1, 0, 1);
        t += 650.0 + @as(f64, @floatFromInt((index * 53 + 17) % 300));
    }
    index = 0;
    while (index < 64) : (index += 1) {
        const drift: f64 = @as(f64, @floatFromInt((index * 3) % 11)) * 0.07 + @as(f64, @floatFromInt((index * 7) % 5)) * 0.19;
        _ = detector.feedAxis(1000.0 + @as(f64, @floatFromInt(index)) * 200.0, 0, drift, 1);
    }
    return detector;
}

fn buildPollBotExtreme(allocator: Allocator) !Detector {
    var detector = try Detector.init(allocator, .{ .confirmations = 1 });
    errdefer detector.deinit();
    var index: usize = 0;
    while (index < 300) : (index += 1) {
        _ = detector.feedAxis(1000.0 + @as(f64, @floatFromInt(index)) * 1.0, 0, @as(f64, @floatFromInt(index)) * 0.001, 1);
    }
    index = 0;
    while (index < 40) : (index += 1) {
        const down_t: f64 = 2000.0 + @as(f64, @floatFromInt(index)) * 8.0;
        _ = detector.feedButton(down_t, 0, 0, 1);
        _ = detector.feedButton(down_t + 1.0, 1, 0, 1);
    }
    index = 0;
    while (index < 40) : (index += 1) {
        _ = detector.feedDiscrete(3000.0 + @as(f64, @floatFromInt(index)) * 16.0, @intCast(index % 4), 1);
    }
    return detector;
}

fn buildChallengeHuman(allocator: Allocator) !Detector {
    var detector = try Detector.init(allocator, .{ .confirmations = 1 });
    errdefer detector.deinit();
    const rts = [_]f64{ 210.0, 260.0, 190.0, 240.0, 205.0, 275.0, 225.0, 195.0 };
    var index: usize = 0;
    while (index < 8) : (index += 1) {
        const start: f64 = 1000.0 + @as(f64, @floatFromInt(index)) * 1800.0;
        _ = detector.feedChallenge(start, @intCast(index % 4), 1);
        _ = detector.feedButton(start + rts[index], 0, 0, 1);
        _ = detector.feedButton(start + rts[index] + 90.0, 1, 0, 1);
    }
    var t: f64 = 1200.0;
    index = 0;
    while (index < 30) : (index += 1) {
        _ = detector.feedDiscrete(t, @intCast(index % 4), 1);
        t += 90.0 + @as(f64, @floatFromInt((index * 37 + 11) % 430));
    }
    index = 0;
    while (index < 120) : (index += 1) {
        const wobble: f64 = @as(f64, @floatFromInt((index * 7) % 9)) * 0.11 + @as(f64, @floatFromInt((index * 3) % 5)) * 0.17;
        _ = detector.feedAxis(1000.0 + @as(f64, @floatFromInt(index)) * 100.0, 0, wobble, 1);
    }
    return detector;
}

fn buildChallengeIgnored(allocator: Allocator) !Detector {
    var detector = try Detector.init(allocator, .{ .confirmations = 1 });
    errdefer detector.deinit();
    var index: usize = 0;
    while (index < 8) : (index += 1) {
        _ = detector.feedChallenge(1000.0 + @as(f64, @floatFromInt(index)) * 1800.0, @intCast(index % 4), 1);
    }
    var t: f64 = 1200.0;
    index = 0;
    while (index < 30) : (index += 1) {
        _ = detector.feedDiscrete(t, @intCast(index % 4), 1);
        t += 90.0 + @as(f64, @floatFromInt((index * 37 + 11) % 430));
    }
    index = 0;
    while (index < 120) : (index += 1) {
        const wobble: f64 = @as(f64, @floatFromInt((index * 7) % 9)) * 0.11 + @as(f64, @floatFromInt((index * 3) % 5)) * 0.17;
        _ = detector.feedAxis(1000.0 + @as(f64, @floatFromInt(index)) * 100.0, 0, wobble, 1);
    }
    return detector;
}

fn feedReplaySequence(detector: *Detector, offset: f64) void {
    var index: usize = 0;
    while (index < 16) : (index += 1) {
        const t: f64 = offset + @as(f64, @floatFromInt(index)) * 300.0;
        const x: f64 = 100.0 + @as(f64, @floatFromInt((index * 10) % 300));
        _ = detector.feedClick(x, 200.0, t, 0, 0, 1);
        _ = detector.feedClick(x, 200.0, t + 12.0, 1, 0, 1);
        _ = detector.feedKey(t + 120.0, 0, @intCast(index % 8), 1);
        _ = detector.feedButton(t + 180.0, 0, @intCast(index % 5), 1);
        _ = detector.feedButton(t + 240.0, 1, @intCast(index % 5), 1);
    }
}

fn buildReplayAttack(allocator: Allocator) !Detector {
    var detector = try Detector.init(allocator, .{ .confirmations = 1, .max_age_ms = 120000.0 });
    errdefer detector.deinit();
    feedReplaySequence(&detector, 1000.0);
    feedReplaySequence(&detector, 11000.0);
    feedReplaySequence(&detector, 21000.0);
    return detector;
}

fn buildMaxExactKeys(allocator: Allocator) !Detector {
    var detector = try Detector.init(allocator, .{
        .confirmations = 1,
        .max_mode = true,
        .max_mode_ethics_ack = true,
    });
    errdefer detector.deinit();
    var t: f64 = 1000.0;
    var index: usize = 0;
    while (index < 40) : (index += 1) {
        const gap: f64 = 120.0 + @as(f64, @floatFromInt((index * 23) % 80));
        const hold: f64 = 70.0 + @as(f64, @floatFromInt(index % 5)) * 12.0;
        const key_id: i32 = @intCast(30 + (index % 40));
        _ = detector.feedKeyExact(t, 0, key_id, 0, 1, false);
        if (index % 2 == 0) _ = detector.feedInput(t + 10.0, 0, 1);
        _ = detector.feedKeyExact(t + hold, 1, key_id, 0, 1, false);
        t += gap;
    }
    var extra: usize = 0;
    while (extra < 4) : (extra += 1) {
        _ = detector.feedKeyExact(t, 0, 999, 7, 1, true);
        _ = detector.feedKeyExact(t + 80.0, 1, 999, 7, 1, true);
        t += 300.0;
    }
    return detector;
}

fn buildMaxModeLong(allocator: Allocator) !Detector {
    var detector = try Detector.init(allocator, .{
        .confirmations = 1,
        .max_mode = true,
        .max_mode_ethics_ack = true,
    });
    errdefer detector.deinit();
    var t: f64 = 1000.0;
    var index: usize = 0;
    while (index < 6000) : (index += 1) {
        _ = detector.feedPointer(100.0 + @as(f64, @floatFromInt((index * 37) % 401)) * 1.0, 200.0, t, 0, 0, 1);
        t += 2.0 + @as(f64, @floatFromInt(index % 3));
    }
    index = 0;
    while (index < 12) : (index += 1) {
        const click_t: f64 = 2000.0 + @as(f64, @floatFromInt(index)) * 900.0 + @as(f64, @floatFromInt((index * 37) % 200));
        _ = detector.feedClick(300.0, 200.0, click_t, 0, 0, 1);
        _ = detector.feedClick(300.0, 200.0, click_t + 85.0, 1, 0, 1);
    }
    return detector;
}

fn feedReplayProbe(detector: *Detector, offset: f64) void {
    var index: usize = 0;
    while (index < 32) : (index += 1) {
        const x: f64 = 100.0 + @as(f64, @floatFromInt(index)) * 10.0;
        _ = detector.feedClick(x, 200.0, offset + @as(f64, @floatFromInt(index)) * 100.0, 0, 0, 1);
    }
}

fn expectClose(expected: f64, actual: f64, tolerance: f64) !void {
    try std.testing.expect(@abs(expected - actual) <= tolerance);
}

// ------------------------------------------------------------------ tests de conformidad

test "vector human" {
    var detector = try buildHuman(std.testing.allocator);
    defer detector.deinit();
    const verdict = detector.evaluate(null);
    try std.testing.expectEqual(State.human, verdict.state);
    try expectClose(0.05024937404049376, verdict.score, 1e-9);
    try expectClose(1.0, verdict.confidence, 1e-9);
    try expectClose(11120.0, verdict.span_ms, 1e-9);
    try std.testing.expect(verdict.signature == null);
    try expectClose(0.0, verdict.signature_risk, 1e-9);
    try std.testing.expectEqual(@as(usize, 0), verdict.signature_count);
    try std.testing.expectEqual(@as(u64, 0), verdict.rejected);
}

test "vector bot" {
    var detector = try buildBot(std.testing.allocator, 1);
    defer detector.deinit();
    const verdict = detector.evaluate(null);
    try std.testing.expectEqual(State.ai, verdict.state);
    try expectClose(0.5820143052143052, verdict.score, 1e-9);
    try expectClose(1.0, verdict.confidence, 1e-9);
    try expectClose(6900.0, verdict.span_ms, 1e-9);
    try std.testing.expect(verdict.signature != null);
    try std.testing.expectEqualStrings("os-computer-use", verdict.signature.?);
    try expectClose(0.5546975546975547, verdict.signature_risk, 1e-9);
    try std.testing.expectEqual(@as(usize, 1), verdict.signature_count);
    try std.testing.expectEqualStrings("os-computer-use", verdict.signatureSlice()[0].id);
    try expectClose(1.0, verdict.signatureSlice()[0].confidence, 1e-9);
    try std.testing.expectEqual(@as(u64, 0), verdict.rejected);
}

test "vector skydive" {
    var detector = try buildSkydive(std.testing.allocator, 1, true);
    defer detector.deinit();
    const verdict = detector.evaluate(null);
    try std.testing.expectEqual(State.ai, verdict.state);
    try expectClose(0.8787878787878789, verdict.score, 1e-9);
    try expectClose(0.7766666666666667, verdict.confidence, 1e-9);
    try expectClose(2630.0, verdict.span_ms, 1e-9);
    try std.testing.expect(verdict.signature != null);
    try std.testing.expectEqualStrings("openai-skydive", verdict.signature.?);
    try expectClose(1.0, verdict.signature_risk, 1e-9);
    try std.testing.expectEqual(@as(usize, 2), verdict.signature_count);
    const signatures = verdict.signatureSlice();
    try std.testing.expectEqualStrings("openai-skydive", signatures[0].id);
    try std.testing.expectEqualStrings("os-computer-use", signatures[1].id);
    try expectClose(1.0, signatures[0].risk, 1e-9);
    try expectClose(1.0, signatures[1].risk, 1e-9);
    try expectClose(0.7, signatures[0].confidence, 1e-9);
    try expectClose(0.7, signatures[1].confidence, 1e-9);
    try std.testing.expectEqual(@as(u64, 0), verdict.rejected);
}

test "vector hostile falla cerrado" {
    var detector = try buildHostile(std.testing.allocator);
    defer detector.deinit();
    const verdict = detector.evaluate(null);
    try std.testing.expectEqual(State.measuring, verdict.state);
    try std.testing.expectEqual(@as(f64, 0.0), verdict.score);
    try std.testing.expectEqual(@as(f64, 0.0), verdict.confidence);
    try expectClose(0.0, verdict.span_ms, 1e-9);
    try std.testing.expect(verdict.signature == null);
    try std.testing.expectEqual(@as(usize, 0), verdict.signature_count);
    try std.testing.expectEqual(@as(u64, 11), verdict.rejected);
}

test "evidencia insuficiente es measuring" {
    var detector = try Detector.init(std.testing.allocator, .{ .confirmations = 1 });
    defer detector.deinit();
    const verdict = detector.evaluate(null);
    try std.testing.expectEqual(State.measuring, verdict.state);
    try std.testing.expectEqual(@as(f64, 0.0), verdict.score);
    try std.testing.expectEqual(@as(f64, 0.0), verdict.confidence);
    try std.testing.expectEqual(@as(usize, 0), verdict.signature_count);
}

test "confirmaciones evitan veredicto con una muestra" {
    var detector = try buildBot(std.testing.allocator, 3);
    defer detector.deinit();
    try std.testing.expectEqual(State.measuring, detector.evaluate(null).state);
    try std.testing.expectEqual(State.measuring, detector.evaluate(null).state);
    try std.testing.expectEqual(State.ai, detector.evaluate(null).state);
}

test "rollback de reloj bloquea measuring hasta reset" {
    var detector = try buildHuman(std.testing.allocator);
    defer detector.deinit();
    try std.testing.expectEqual(State.human, detector.evaluate(null).state);
    const locked = detector.evaluate(0.0);
    try std.testing.expectEqual(State.measuring, locked.state);
    try std.testing.expectEqual(@as(f64, 0.0), locked.score);
    try std.testing.expectEqual(@as(f64, 0.0), locked.confidence);
    try std.testing.expectEqual(State.measuring, detector.evaluate(20000.0).state);
    detector.reset();
    const after_reset = detector.evaluate(null);
    try std.testing.expectEqual(State.measuring, after_reset.state);
    try std.testing.expectEqual(@as(u64, 0), after_reset.rejected);
    try std.testing.expect(!detector.integrity_failed);
}

test "buffers acotados" {
    var detector = try Detector.init(std.testing.allocator, .{ .confirmations = 1 });
    defer detector.deinit();
    var index: usize = 0;
    while (index < 6000) : (index += 1) {
        const accepted = detector.feedPointer(0.0, 0.0, @floatFromInt(index), 0, 0, 1);
        try std.testing.expect(accepted);
    }
    try std.testing.expectEqual(@as(usize, 4096), detector.recentPointCount());
    try expectClose(1904.0, detector.points.items[0].t, 1e-9);
    const verdict = detector.evaluate(null);
    try std.testing.expectEqual(@as(u64, 0), verdict.rejected);
    try std.testing.expect(detector.recentPointCount() >= 1);

    var other = try Detector.init(std.testing.allocator, .{ .confirmations = 1 });
    defer other.deinit();
    index = 0;
    while (index < 3000) : (index += 1) {
        _ = other.feedKey(@floatFromInt(index), 0, 0, 1);
    }
    try std.testing.expectEqual(@as(usize, 2048), other.keys.items.len);
    try expectClose(952.0, other.keys.items[0].t, 1e-9);
}

test "config se acota" {
    var defaults = try Detector.init(std.testing.allocator, .{});
    defer defaults.deinit();
    try expectClose(15000.0, defaults.config.max_age_ms, 0.0);
    try expectClose(3.0, defaults.config.confirmations, 0.0);
    try std.testing.expect(!defaults.config.decisive_signatures);

    var detector = try Detector.init(std.testing.allocator, .{
        .max_age_ms = -100.0,
        .confirmations = 999,
    });
    defer detector.deinit();
    try expectClose(1000.0, detector.config.max_age_ms, 0.0);
    try expectClose(10.0, detector.config.confirmations, 0.0);

    var other = try Detector.init(std.testing.allocator, .{
        .max_age_ms = std.math.nan(f64),
        .confirmations = 0,
    });
    defer other.deinit();
    try expectClose(15000.0, other.config.max_age_ms, 0.0);
    try expectClose(1.0, other.config.confirmations, 0.0);

    var third = try Detector.init(std.testing.allocator, .{
        .max_age_ms = 1.0e9,
        .confirmations = -5,
    });
    defer third.deinit();
    try expectClose(120000.0, third.config.max_age_ms, 0.0);
    try expectClose(1.0, third.config.confirmations, 0.0);

    var non_finite = try Detector.init(std.testing.allocator, .{
        .confirmations = std.math.nan(f64),
    });
    defer non_finite.deinit();
    try expectClose(3.0, non_finite.config.confirmations, 0.0);
}

test "monotonia por buffer y 3 rollbacks pegajosos" {
    var detector = try Detector.init(std.testing.allocator, .{ .confirmations = 1 });
    defer detector.deinit();

    // Los buffers son independientes: un t antiguo en otro buffer no es rollback.
    try std.testing.expect(detector.feedPointer(0.0, 0.0, 1000.0, 0, 0, 1));
    try std.testing.expect(detector.feedKey(10.0, 0, 0, 1));
    try std.testing.expect(detector.feedClick(0.0, 0.0, 5.0, 0, 0, 1));
    try std.testing.expect(detector.feedScroll(0.0, 1.0, 0.0, 1, 0));
    try std.testing.expect(detector.feedInput(0.0, 0, 1));
    try std.testing.expectEqual(@as(u64, 0), detector.rejectedCount());

    // t < last - 5 se rechaza; t == last - 5 se acepta.
    try std.testing.expect(!detector.feedPointer(0.0, 0.0, 994.0, 0, 0, 1));
    try std.testing.expect(detector.feedPointer(0.0, 0.0, 995.0, 0, 0, 1));
    try std.testing.expectEqual(@as(u64, 1), detector.rejectedCount());

    var locked = try Detector.init(std.testing.allocator, .{ .confirmations = 1 });
    defer locked.deinit();
    try std.testing.expect(locked.feedPointer(0.0, 0.0, 100.0, 0, 0, 1));
    try std.testing.expect(!locked.feedPointer(0.0, 0.0, 94.0, 0, 0, 1));
    try std.testing.expect(!locked.integrity_failed);
    try std.testing.expect(!locked.feedPointer(0.0, 0.0, 94.0, 0, 0, 1));
    try std.testing.expect(!locked.integrity_failed);
    try std.testing.expect(!locked.feedPointer(0.0, 0.0, 94.0, 0, 0, 1));
    try std.testing.expect(locked.integrity_failed);
    try std.testing.expectEqual(@as(u64, 3), locked.rejectedCount());

    // integrityFailed es pegajoso hasta reset(); evaluate devuelve fail closed.
    const verdict = locked.evaluate(null);
    try std.testing.expectEqual(State.measuring, verdict.state);
    try std.testing.expectEqual(@as(f64, 0.0), verdict.score);
    try std.testing.expectEqual(@as(f64, 0.0), verdict.confidence);
    try std.testing.expectEqual(@as(usize, 0), verdict.signature_count);
    try std.testing.expectEqual(@as(u64, 3), verdict.rejected);
    locked.reset();
    try std.testing.expect(!locked.integrity_failed);
    try std.testing.expectEqual(@as(u64, 0), locked.rejectedCount());
    try std.testing.expect(locked.feedPointer(0.0, 0.0, 0.0, 0, 0, 1));
    try std.testing.expect(!locked.integrity_failed);
}

test "entradas invalidas se rechazan y trusted se normaliza" {
    var detector = try Detector.init(std.testing.allocator, .{ .confirmations = 1 });
    defer detector.deinit();
    const nan = std.math.nan(f64);
    const inf = std.math.inf(f64);

    var expected: u64 = 0;
    const checks = [_]bool{
        detector.feedPointer(nan, 0.0, 10.0, 0, 0, 1),
        detector.feedPointer(0.0, inf, 10.0, 0, 0, 1),
        detector.feedPointer(0.0, 0.0, -5.0, 0, 0, 1),
        detector.feedPointer(0.0, 0.0, 10.0, 3, 0, 1),
        detector.feedPointer(0.0, 0.0, 10.0, 0, 4, 1),
        detector.feedClick(nan, 0.0, 10.0, 0, 0, 1),
        detector.feedClick(0.0, inf, 10.0, 0, 0, 1),
        detector.feedClick(0.0, 0.0, inf, 0, 0, 1),
        detector.feedClick(0.0, 0.0, 10.0, 2, 0, 1),
        detector.feedKey(inf, 0, 0, 1),
        detector.feedKey(-1.0, 0, 0, 1),
        detector.feedKey(10.0, 2, 0, 1),
        detector.feedKey(10.0, 0, 8, 1),
        detector.feedKey(10.0, 0, -1, 1),
        detector.feedScroll(nan, 0.0, 10.0, 1, 0),
        detector.feedScroll(0.0, inf, 10.0, 1, 0),
        detector.feedScroll(0.0, 0.0, -1.0, 1, 0),
        detector.feedScroll(0.0, 0.0, 10.0, 1, 2),
        detector.feedInput(nan, 0, 1),
        detector.feedInput(-1.0, 0, 1),
        detector.feedInput(10.0, 6, 1),
    };
    for (checks) |accepted| {
        try std.testing.expect(!accepted);
        expected += 1;
    }
    try std.testing.expectEqual(expected, detector.rejectedCount());
    try std.testing.expectEqual(@as(usize, 0), detector.points.items.len);
    try std.testing.expectEqual(@as(usize, 0), detector.clicks.items.len);

    // trusted se normaliza a 0/1 (cualquier valor distinto de 0 es confiable).
    var normalized = try Detector.init(std.testing.allocator, .{ .confirmations = 1 });
    defer normalized.deinit();
    const trusted_values = [_]i32{ 0, 1, -3, 7, 255 };
    for (trusted_values, 0..) |value, index| {
        try std.testing.expect(normalized.feedPointer(
            0.0,
            0.0,
            @floatFromInt(index),
            0,
            0,
            value,
        ));
    }
    for (trusted_values, 0..) |value, index| {
        const expected_trust: i32 = if (value != 0) 1 else 0;
        try std.testing.expectEqual(expected_trust, normalized.points.items[index].trusted);
    }
}

test "integrityFailed por proporcion de rechazos" {
    var detector = try Detector.init(std.testing.allocator, .{ .confirmations = 1 });
    defer detector.deinit();
    var i: usize = 0;
    while (i < 3) : (i += 1) {
        _ = detector.feedPointer(std.math.nan(f64), 0.0, 1.0, 0, 0, 1);
    }
    try std.testing.expect(detector.feedKey(1.0, 0, 0, 1));
    try std.testing.expect(detector.feedKey(2.0, 0, 0, 1));
    const verdict = detector.evaluate(null);
    try std.testing.expect(detector.integrity_failed);
    try std.testing.expectEqual(State.measuring, verdict.state);
    try std.testing.expectEqual(@as(f64, 0.0), verdict.score);
    try std.testing.expectEqual(@as(f64, 0.0), verdict.confidence);
    try std.testing.expectEqual(@as(u64, 3), verdict.rejected);

    var balanced = try Detector.init(std.testing.allocator, .{ .confirmations = 1 });
    defer balanced.deinit();
    i = 0;
    while (i < 3) : (i += 1) {
        _ = balanced.feedPointer(std.math.nan(f64), 0.0, 1.0, 0, 0, 1);
        try std.testing.expect(balanced.feedKey(@floatFromInt(i + 1), 0, 0, 1));
    }
    const balanced_verdict = balanced.evaluate(null);
    try std.testing.expect(!balanced.integrity_failed);
    try std.testing.expectEqual(@as(u64, 3), balanced_verdict.rejected);
}

test "evaluate con now atrasado marca integrityFailed" {
    var detector = try Detector.init(std.testing.allocator, .{ .confirmations = 1 });
    defer detector.deinit();
    try std.testing.expect(detector.feedKey(1000.0, 0, 0, 1));
    try std.testing.expect(detector.feedKey(1050.0, 1, 0, 1));
    const locked = detector.evaluate(0.0);
    try std.testing.expect(detector.integrity_failed);
    try std.testing.expectEqual(State.measuring, locked.state);
    try std.testing.expectEqual(@as(f64, 0.0), locked.score);
    try std.testing.expectEqual(@as(f64, 0.0), locked.confidence);
    try std.testing.expectEqual(State.measuring, detector.evaluate(5000.0).state);
    detector.reset();
    try std.testing.expect(!detector.integrity_failed);
    const empty = detector.evaluate(0.0);
    try std.testing.expectEqual(State.measuring, empty.state);
    try std.testing.expect(!detector.integrity_failed);
}

test "modo decisivo es opt-in y confirmaciones de 3 por defecto" {
    var safe = try buildSkydive(std.testing.allocator, 3, false);
    defer safe.deinit();
    const first_safe = safe.evaluate(null);
    try std.testing.expectEqual(State.measuring, first_safe.state);
    try std.testing.expect(first_safe.signature != null);
    try std.testing.expectEqualStrings("openai-skydive", first_safe.signature.?);
    try std.testing.expectEqual(@as(i32, 1), safe.ai_counter);

    var decisive = try buildSkydive(std.testing.allocator, 3, true);
    defer decisive.deinit();
    const first_decisive = decisive.evaluate(null);
    try std.testing.expectEqual(State.ai, first_decisive.state);
    try std.testing.expectEqual(@as(i32, 3), decisive.ai_counter);
    try std.testing.expectEqual(@as(i32, 0), decisive.human_counter);
}

test "fail closed con baja confianza" {
    var detector = try Detector.init(std.testing.allocator, .{ .confirmations = 1 });
    defer detector.deinit();
    var index: usize = 0;
    while (index < 7) : (index += 1) {
        const x: f64 = 100.0 + @as(f64, @floatFromInt(index)) * 30.0;
        const t: f64 = 200.0 + @as(f64, @floatFromInt(index)) * 200.0;
        try std.testing.expect(detector.feedClick(x, 100.0, t, 0, 0, 1));
        try std.testing.expect(detector.feedClick(x, 100.0, t + 2.0, 1, 0, 1));
    }
    const verdict = detector.evaluate(null);
    try std.testing.expect(verdict.score >= AI_MIN);
    try std.testing.expect(verdict.confidence < EVIDENCE_MIN);
    try std.testing.expectEqual(State.measuring, verdict.state);
    try std.testing.expectEqual(@as(i32, 0), detector.ai_counter);
    try std.testing.expectEqual(@as(i32, 0), detector.human_counter);
}

test "instancias independientes y reset limpio" {
    var first = try buildBot(std.testing.allocator, 1);
    defer first.deinit();
    var second = try buildBot(std.testing.allocator, 1);
    defer second.deinit();
    // Perturbar una instancia no debe afectar a la otra.
    _ = second.feedKey(std.math.nan(f64), 0, 0, 1);
    _ = first.evaluate(null);
    const second_verdict = second.evaluate(null);
    first.reset();
    const after_reset = first.evaluate(null);
    try std.testing.expectEqual(State.measuring, after_reset.state);
    try std.testing.expectEqual(@as(u64, 0), after_reset.rejected);
    // La segunda instancia conserva el rechazo inyectado y sigue siendo válida.
    try std.testing.expectEqual(@as(u64, 1), second_verdict.rejected);
    try std.testing.expectEqual(State.ai, second_verdict.state);
    try expectClose(0.5820143052143052, second_verdict.score, 1e-9);
    try std.testing.expectEqualStrings("os-computer-use", second_verdict.signature.?);
}

test "vector v1.1 touchHuman" {
    var detector = try buildTouchHuman(std.testing.allocator);
    defer detector.deinit();
    const verdict = detector.evaluate(null);
    try std.testing.expectEqual(State.human, verdict.state);
    try expectClose(0.05024937404049376, verdict.score, 1e-9);
    try expectClose(1.0, verdict.confidence, 1e-9);
    try expectClose(11120.0, verdict.span_ms, 1e-9);
    try std.testing.expect(verdict.signature == null);
    try expectClose(0.0, verdict.signature_risk, 1e-9);
    try std.testing.expectEqual(@as(usize, 0), verdict.signature_count);
    try std.testing.expectEqual(@as(u64, 0), verdict.rejected);
}

test "vector v1.1 touchBot" {
    var detector = try buildTouchBot(std.testing.allocator);
    defer detector.deinit();
    const verdict = detector.evaluate(null);
    try std.testing.expectEqual(State.ai, verdict.state);
    try expectClose(0.8615888615888615, verdict.score, 1e-9);
    try expectClose(1.0, verdict.confidence, 1e-9);
    try expectClose(3839.0, verdict.span_ms, 1e-9);
    try std.testing.expect(verdict.signature != null);
    try std.testing.expectEqualStrings("openai-skydive", verdict.signature.?);
    try expectClose(0.9810810810810812, verdict.signature_risk, 1e-9);
    try std.testing.expectEqual(@as(usize, 2), verdict.signature_count);
    const signatures = verdict.signatureSlice();
    try std.testing.expectEqualStrings("openai-skydive", signatures[0].id);
    try std.testing.expectEqualStrings("os-computer-use", signatures[1].id);
    try expectClose(0.9810810810810812, signatures[0].risk, 1e-9);
    try expectClose(0.9716216216216216, signatures[1].risk, 1e-9);
    try expectClose(1.0, signatures[0].confidence, 1e-9);
    try expectClose(1.0, signatures[1].confidence, 1e-9);
    try std.testing.expectEqual(@as(u64, 0), verdict.rejected);
}

test "vector v1.1 cliAgent" {
    var detector = try buildCliAgent(std.testing.allocator);
    defer detector.deinit();
    const verdict = detector.evaluate(null);
    try std.testing.expectEqual(State.ai, verdict.state);
    try expectClose(0.5357142857142857, verdict.score, 1e-9);
    try expectClose(0.6666666666666666, verdict.confidence, 1e-9);
    try expectClose(1950.0, verdict.span_ms, 1e-9);
    try std.testing.expect(verdict.signature != null);
    try std.testing.expectEqualStrings("llm-text-agent", verdict.signature.?);
    try expectClose(0.75, verdict.signature_risk, 1e-9);
    try std.testing.expectEqual(@as(usize, 1), verdict.signature_count);
    try std.testing.expectEqualStrings("llm-text-agent", verdict.signatureSlice()[0].id);
    try expectClose(1.0, verdict.signatureSlice()[0].confidence, 1e-9);
    try std.testing.expectEqual(@as(u64, 0), verdict.rejected);
}

test "vector v1.1 gamepadBot" {
    var detector = try buildGamepadBot(std.testing.allocator);
    defer detector.deinit();
    const verdict = detector.evaluate(null);
    try std.testing.expectEqual(State.ai, verdict.state);
    try expectClose(0.7142857142857143, verdict.score, 1e-9);
    try expectClose(0.8333333333333334, verdict.confidence, 1e-9);
    try expectClose(4353.0, verdict.span_ms, 1e-9);
    try std.testing.expect(verdict.signature != null);
    try std.testing.expectEqualStrings("headless-input-agent", verdict.signature.?);
    try expectClose(1.0, verdict.signature_risk, 1e-9);
    try std.testing.expectEqual(@as(usize, 1), verdict.signature_count);
    try std.testing.expectEqualStrings("headless-input-agent", verdict.signatureSlice()[0].id);
    try expectClose(1.0, verdict.signatureSlice()[0].risk, 1e-9);
    try expectClose(1.0, verdict.signatureSlice()[0].confidence, 1e-9);
    try std.testing.expectEqual(@as(u64, 0), verdict.rejected);
}

test "vector v1.1 sensorHuman" {
    var detector = try buildSensorHuman(std.testing.allocator);
    defer detector.deinit();
    const verdict = detector.evaluate(null);
    try std.testing.expectEqual(State.human, verdict.state);
    try expectClose(0.04677347183584429, verdict.score, 1e-9);
    try expectClose(0.9, verdict.confidence, 1e-9);
    try expectClose(8061.0, verdict.span_ms, 1e-9);
    try std.testing.expect(verdict.signature == null);
    try expectClose(0.0, verdict.signature_risk, 1e-9);
    try std.testing.expectEqual(@as(usize, 0), verdict.signature_count);
    try std.testing.expectEqual(@as(u64, 0), verdict.rejected);
}

test "v1.1 canales invalidos, monotonía por buffer y buffers acotados" {
    var detector = try Detector.init(std.testing.allocator, .{ .confirmations = 1 });
    defer detector.deinit();
    const nan = std.math.nan(f64);
    const inf = std.math.inf(f64);
    var expected: u64 = 0;
    const checks = [_]bool{
        detector.feedButton(nan, 0, 0, 1),
        detector.feedButton(-1.0, 0, 0, 1),
        detector.feedButton(10.0, 2, 0, 1),
        detector.feedButton(10.0, -1, 0, 1),
        detector.feedButton(10.0, 0, -1, 1),
        detector.feedButton(10.0, 0, 256, 1),
        detector.feedAxis(nan, 0, 0.0, 1),
        detector.feedAxis(-1.0, 0, 0.0, 1),
        detector.feedAxis(10.0, -1, 0.0, 1),
        detector.feedAxis(10.0, 4, 0.0, 1),
        detector.feedAxis(10.0, 0, nan, 1),
        detector.feedAxis(10.0, 0, inf, 1),
        detector.feedAxis(10.0, 0, -inf, 1),
        detector.feedDiscrete(nan, 0, 1),
        detector.feedDiscrete(-1.0, 0, 1),
        detector.feedDiscrete(10.0, -1, 1),
        detector.feedDiscrete(10.0, 16, 1),
    };
    for (checks) |accepted| {
        try std.testing.expect(!accepted);
        expected += 1;
    }
    try std.testing.expectEqual(expected, detector.rejectedCount());
    try std.testing.expectEqual(@as(usize, 0), detector.buttons.items.len);
    try std.testing.expectEqual(@as(usize, 0), detector.axes.items.len);
    try std.testing.expectEqual(@as(usize, 0), detector.discretes.items.len);

    // Limites validos y trusted normalizado en los canales nuevos.
    var ok = try Detector.init(std.testing.allocator, .{ .confirmations = 1 });
    defer ok.deinit();
    try std.testing.expect(ok.feedButton(0.0, 0, 255, -3));
    try std.testing.expect(ok.feedButton(1.0, 1, 0, 0));
    try std.testing.expect(ok.feedAxis(0.0, 3, -2.5, 7));
    try std.testing.expect(ok.feedDiscrete(0.0, 15, 0));
    try std.testing.expectEqual(@as(i32, 1), ok.buttons.items[0].trusted);
    try std.testing.expectEqual(@as(i32, 0), ok.buttons.items[1].trusted);
    try std.testing.expectEqual(@as(i32, 1), ok.axes.items[0].trusted);
    try std.testing.expectEqual(@as(i32, 0), ok.discretes.items[0].trusted);

    // Monotonia independiente por buffer: t antiguo en otro canal no es rollback.
    try std.testing.expect(ok.feedPointer(0.0, 0.0, 1000.0, 0, 0, 1));
    try std.testing.expect(ok.feedButton(10.0, 0, 0, 1));
    try std.testing.expect(ok.feedAxis(5.0, 0, 0.0, 1));
    try std.testing.expect(ok.feedDiscrete(0.0, 0, 1));
    try std.testing.expect(!ok.feedButton(4.0, 0, 0, 1));
    try std.testing.expect(ok.feedButton(5.0, 0, 0, 1));
    try std.testing.expectEqual(@as(u64, 1), ok.rejectedCount());
    try std.testing.expect(!ok.integrity_failed);

    // El puntero tipo 3 (other) se acepta pero no cuenta como move.
    var other = try Detector.init(std.testing.allocator, .{ .confirmations = 1 });
    defer other.deinit();
    try std.testing.expect(other.feedPointer(0.0, 0.0, 0.0, 0, 3, 1));
    // Buffers v1.1 acotados a 2048 (descarta el mas antiguo).
    var bounded = try Detector.init(std.testing.allocator, .{ .confirmations = 1 });
    defer bounded.deinit();
    var index: usize = 0;
    while (index < 3000) : (index += 1) {
        _ = bounded.feedButton(@floatFromInt(index), 0, 0, 1);
        _ = bounded.feedAxis(@floatFromInt(index), 0, @floatFromInt(index), 1);
        _ = bounded.feedDiscrete(@floatFromInt(index), 0, 1);
    }
    try std.testing.expectEqual(@as(usize, 2048), bounded.buttons.items.len);
    try std.testing.expectEqual(@as(usize, 2048), bounded.axes.items.len);
    try std.testing.expectEqual(@as(usize, 2048), bounded.discretes.items.len);
    try expectClose(952.0, bounded.buttons.items[0].t, 1e-9);
    try expectClose(952.0, bounded.axes.items[0].t, 1e-9);
    try expectClose(952.0, bounded.discretes.items[0].t, 1e-9);
    bounded.reset();
    try std.testing.expectEqual(@as(usize, 0), bounded.buttons.items.len);
    try std.testing.expectEqual(@as(usize, 0), bounded.axes.items.len);
    try std.testing.expectEqual(@as(usize, 0), bounded.discretes.items.len);
    try std.testing.expectEqual(@as(u64, 0), bounded.rejectedCount());
}

test "vector calibracion fastHumanKeys" {
    var detector = try buildFastHumanKeys(std.testing.allocator);
    defer detector.deinit();
    const verdict = detector.evaluate(null);
    try std.testing.expectEqual(State.human, verdict.state);
    try expectClose(0.17768425567191762, verdict.score, 1e-9);
    try expectClose(1.0, verdict.confidence, 1e-9);
    try expectClose(6443.0, verdict.span_ms, 1e-9);
    try std.testing.expect(verdict.signature == null);
    try expectClose(0.0, verdict.signature_risk, 1e-9);
    try std.testing.expectEqual(@as(usize, 0), verdict.signature_count);
    try std.testing.expectEqual(@as(u64, 0), verdict.rejected);
}

test "vector calibracion proGamerButtons" {
    var detector = try buildProGamerButtons(std.testing.allocator);
    defer detector.deinit();
    const verdict = detector.evaluate(null);
    try std.testing.expectEqual(State.human, verdict.state);
    try expectClose(0.10836247192900547, verdict.score, 1e-9);
    try expectClose(0.7666666666666667, verdict.confidence, 1e-9);
    try expectClose(6367.0, verdict.span_ms, 1e-9);
    try std.testing.expect(verdict.signature == null);
    try expectClose(0.0, verdict.signature_risk, 1e-9);
    try std.testing.expectEqual(@as(usize, 0), verdict.signature_count);
    try std.testing.expectEqual(@as(u64, 0), verdict.rejected);
}

test "vector calibracion slowSwitchHuman" {
    var detector = try buildSlowSwitchHuman(std.testing.allocator);
    defer detector.deinit();
    const verdict = detector.evaluate(null);
    try std.testing.expectEqual(State.human, verdict.state);
    try expectClose(0.0, verdict.score, 1e-9);
    try expectClose(0.64, verdict.confidence, 1e-9);
    try expectClose(12600.0, verdict.span_ms, 1e-9);
    try std.testing.expect(verdict.signature == null);
    try expectClose(0.0, verdict.signature_risk, 1e-9);
    try std.testing.expectEqual(@as(usize, 0), verdict.signature_count);
    try std.testing.expectEqual(@as(u64, 0), verdict.rejected);
}

test "vector calibracion pollBotExtreme" {
    var detector = try buildPollBotExtreme(std.testing.allocator);
    defer detector.deinit();
    const verdict = detector.evaluate(null);
    try std.testing.expectEqual(State.ai, verdict.state);
    try expectClose(0.7142857142857143, verdict.score, 1e-9);
    try expectClose(1.0, verdict.confidence, 1e-9);
    try expectClose(2624.0, verdict.span_ms, 1e-9);
    try std.testing.expect(verdict.signature != null);
    try std.testing.expectEqualStrings("headless-input-agent", verdict.signature.?);
    try expectClose(1.0, verdict.signature_risk, 1e-9);
    try std.testing.expectEqual(@as(usize, 1), verdict.signature_count);
    try std.testing.expectEqualStrings("headless-input-agent", verdict.signatureSlice()[0].id);
    try expectClose(1.0, verdict.signatureSlice()[0].risk, 1e-9);
    try expectClose(1.0, verdict.signatureSlice()[0].confidence, 1e-9);
    try std.testing.expectEqual(@as(u64, 0), verdict.rejected);
}

test "vector v1.2 challengeHuman" {
    var detector = try buildChallengeHuman(std.testing.allocator);
    defer detector.deinit();
    const verdict = detector.evaluate(null);
    try std.testing.expectEqual(State.human, verdict.state);
    try expectClose(0.08202031293442746, verdict.score, 1e-9);
    try expectClose(0.9666666666666667, verdict.confidence, 1e-9);
    try expectClose(12885.0, verdict.span_ms, 1e-9);
    try std.testing.expect(verdict.signature != null);
    try std.testing.expectEqualStrings("challenge-evader", verdict.signature.?);
    try expectClose(0.16398488145851667, verdict.signature_risk, 1e-9);
    try std.testing.expectEqual(@as(usize, 1), verdict.signature_count);
    try std.testing.expectEqualStrings("challenge-evader", verdict.signatureSlice()[0].id);
    try expectClose(0.16398488145851667, verdict.signatureSlice()[0].risk, 1e-9);
    try expectClose(1.0, verdict.signatureSlice()[0].confidence, 1e-9);
    try std.testing.expectEqual(@as(u64, 0), verdict.rejected);
}

test "vector v1.2 challengeIgnored" {
    var detector = try buildChallengeIgnored(std.testing.allocator);
    defer detector.deinit();
    const verdict = detector.evaluate(null);
    try std.testing.expectEqual(State.human, verdict.state);
    try expectClose(0.21578947368421053, verdict.score, 1e-9);
    try expectClose(0.7, verdict.confidence, 1e-9);
    try expectClose(12600.0, verdict.span_ms, 1e-9);
    try std.testing.expect(verdict.signature != null);
    try std.testing.expectEqualStrings("challenge-evader", verdict.signature.?);
    try expectClose(0.5, verdict.signature_risk, 1e-9);
    try std.testing.expectEqual(@as(usize, 1), verdict.signature_count);
    try std.testing.expectEqualStrings("challenge-evader", verdict.signatureSlice()[0].id);
    try expectClose(0.5, verdict.signatureSlice()[0].risk, 1e-9);
    try expectClose(1.0, verdict.signatureSlice()[0].confidence, 1e-9);
    try std.testing.expectEqual(@as(u64, 0), verdict.rejected);
}

test "vector v1.2 replayAttack" {
    var detector = try buildReplayAttack(std.testing.allocator);
    defer detector.deinit();
    try std.testing.expect(detector.replay_suspected);
    try std.testing.expect(detector.streamHash() != FNV_OFFSET);
    const verdict = detector.evaluate(null);
    try std.testing.expectEqual(State.measuring, verdict.state);
    try expectClose(0.5666910153396639, verdict.score, 1e-9);
    try expectClose(1.0, verdict.confidence, 1e-9);
    try expectClose(24740.0, verdict.span_ms, 1e-9);
    try std.testing.expect(verdict.signature != null);
    try std.testing.expectEqualStrings("replay-attack", verdict.signature.?);
    try expectClose(1.0, verdict.signature_risk, 1e-9);
    try std.testing.expectEqual(@as(usize, 1), verdict.signature_count);
    try std.testing.expectEqualStrings("replay-attack", verdict.signatureSlice()[0].id);
    try expectClose(1.0, verdict.signatureSlice()[0].risk, 1e-9);
    try expectClose(1.0, verdict.signatureSlice()[0].confidence, 1e-9);
    try std.testing.expectEqual(@as(u64, 0), verdict.rejected);
    try std.testing.expectEqual(@as(i32, 0), detector.ai_counter);
    try std.testing.expectEqual(@as(i32, 0), detector.human_counter);
}

test "vector v1.2 maxExactKeys" {
    var detector = try buildMaxExactKeys(std.testing.allocator);
    defer detector.deinit();
    const verdict = detector.evaluate(null);
    try std.testing.expectEqual(State.human, verdict.state);
    try expectClose(0.05114177093410451, verdict.score, 1e-9);
    try expectClose(1.0, verdict.confidence, 1e-9);
    try expectClose(7240.0, verdict.span_ms, 1e-9);
    try std.testing.expect(verdict.signature == null);
    try std.testing.expectEqual(@as(usize, 0), verdict.signature_count);
    try std.testing.expectEqual(@as(u64, 0), verdict.rejected);
    try std.testing.expect(detector.max_mode);
    try std.testing.expectEqual(@as(usize, 80), detector.exact_keys.items.len);
    try std.testing.expectEqual(@as(u64, 8), detector.sensitive_omitted);
    const report = try detector.debugReport();
    defer std.testing.allocator.free(report);
    try std.testing.expect(std.mem.indexOf(u8, report, "\"key\":999") == null);
    try std.testing.expect(std.mem.indexOf(u8, report, "\"sensitiveOmitted\":8") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "\"maxMode\":true") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "max_mode_enabled") != null);
}

test "vector v1.2 maxModeLong" {
    var detector = try buildMaxModeLong(std.testing.allocator);
    defer detector.deinit();
    const verdict = detector.evaluate(null);
    try std.testing.expectEqual(State.human, verdict.state);
    try expectClose(0.0, verdict.score, 1e-9);
    try expectClose(1.0, verdict.confidence, 1e-9);
    try expectClose(14999.0, verdict.span_ms, 1e-9);
    try std.testing.expect(verdict.signature == null);
    try std.testing.expectEqual(@as(usize, 0), verdict.signature_count);
    try std.testing.expectEqual(@as(u64, 0), verdict.rejected);
    try std.testing.expect(detector.points.items.len > 4096);
}

test "v1.2 MAX MODE sin ack se deniega y audita" {
    var denied = try Detector.init(std.testing.allocator, .{ .confirmations = 1, .max_mode = true });
    defer denied.deinit();
    try std.testing.expect(!denied.max_mode);
    try std.testing.expect(!denied.setMaxMode(true, false));
    try std.testing.expect(!denied.max_mode);
    try std.testing.expect(denied.setMaxMode(true, true));
    try std.testing.expect(denied.max_mode);
    try std.testing.expect(denied.setMaxMode(false, false));
    try std.testing.expect(!denied.max_mode);
    const report = try denied.debugReport();
    defer std.testing.allocator.free(report);
    try std.testing.expect(std.mem.indexOf(u8, report, "max_mode_denied") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "max_mode_enabled") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "max_mode_disabled") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "report_exported") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "\"ethicsAck\":false") != null);
    denied.clearMaxTrace();
    try std.testing.expectEqual(@as(usize, 0), denied.exact_keys.items.len);
    try std.testing.expectEqual(@as(usize, 0), denied.feed_log.items.len);

    var ack_only = try Detector.init(std.testing.allocator, .{ .max_mode_ethics_ack = true });
    defer ack_only.deinit();
    try std.testing.expect(!ack_only.max_mode);
    try std.testing.expectEqual(@as(usize, 0), ack_only.audit.items.len);
}

test "v1.2 replay sobrevive a reset y streamHash se reinicia" {
    var detector = try Detector.init(std.testing.allocator, .{ .confirmations = 1 });
    defer detector.deinit();
    try std.testing.expectEqual(FNV_OFFSET, detector.streamHash());
    feedReplayProbe(&detector, 1000.0);
    try std.testing.expect(detector.streamHash() != FNV_OFFSET);
    try std.testing.expect(!detector.replay_suspected);
    try std.testing.expectEqual(@as(usize, 1), detector.fingerprints.items.len);
    detector.reset();
    try std.testing.expectEqual(FNV_OFFSET, detector.streamHash());
    try std.testing.expectEqual(@as(usize, 1), detector.fingerprints.items.len);
    try std.testing.expect(!detector.replay_suspected);
    feedReplayProbe(&detector, 11000.0);
    try std.testing.expect(detector.replay_suspected);
    const verdict = detector.evaluate(null);
    try std.testing.expectEqual(State.measuring, verdict.state);
    try std.testing.expect(verdict.signature != null);
    try std.testing.expectEqualStrings("replay-attack", verdict.signature.?);
    try std.testing.expectEqual(@as(i32, 0), detector.ai_counter);
    try std.testing.expectEqual(@as(i32, 0), detector.human_counter);
}
