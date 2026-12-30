//! Frontera C estable (ABI v1) de is-that-an-ai native para el port Zig.
//!
//! Implementa exactamente `spec/include/isthatanai.h`: handle opaco, solo
//! tipos primitivos, sin callbacks, sin memoria que el llamador deba liberar,
//! ids y versión en memoria estática, sin estado global mutable. Ninguna
//! función entra en pánico ni lanza excepciones: las entradas inválidas se
//! rechazan con códigos numéricos y un handle NULL se trata sin desreferenciar.

const std = @import("std");
const core = @import("isthatanai.zig");

pub const ISTHATANAI_ABI_VERSION: u32 = 1;

pub const IST_STATE_MEASURING: i32 = 0;
pub const IST_STATE_HUMAN: i32 = 1;
pub const IST_STATE_AI: i32 = 2;

pub const IST_OK: i32 = 0;
pub const IST_REJECTED: i32 = 1;
pub const IST_INVALID_HANDLE: i32 = 2;
pub const IST_BUFFER_TOO_SMALL: i32 = 3;

const VERSION: [:0]const u8 = "0.1.0";

/// Configuración opcional; los campos siguen el layout C de `ist_config`.
pub const ist_config = extern struct {
    max_age_ms: f64,
    confirmations: i32,
    decisive_signatures: i32,
};

/// Firma de agente detectada, layout C de `ist_signature`.
pub const ist_signature = extern struct {
    id: ?[*:0]const u8,
    risk: f64,
    confidence: f64,
};

/// Resultado de una evaluación, layout C de `ist_verdict`.
pub const ist_verdict = extern struct {
    state: i32,
    score: f64,
    confidence: f64,
    span_ms: f64,
    signature: ?[*:0]const u8,
    signature_risk: f64,
    signature_count: i32,
    rejected: u64,
};

comptime {
    // Verificación de layout contra spec/include/isthatanai.h (x86_64 Windows).
    if (@offsetOf(ist_config, "max_age_ms") != 0) @compileError("layout ist_config.max_age_ms");
    if (@offsetOf(ist_config, "confirmations") != 8) @compileError("layout ist_config.confirmations");
    if (@offsetOf(ist_config, "decisive_signatures") != 12) @compileError("layout ist_config.decisive_signatures");
    if (@sizeOf(ist_config) != 16) @compileError("layout ist_config size");
    if (@sizeOf(usize) == 8) {
        if (@sizeOf(ist_signature) != 24) @compileError("layout ist_signature size");
        if (@offsetOf(ist_signature, "risk") != 8) @compileError("layout ist_signature.risk");
        if (@offsetOf(ist_signature, "confidence") != 16) @compileError("layout ist_signature.confidence");
        if (@sizeOf(ist_verdict) != 64) @compileError("layout ist_verdict size");
        if (@offsetOf(ist_verdict, "score") != 8) @compileError("layout ist_verdict.score");
        if (@offsetOf(ist_verdict, "confidence") != 16) @compileError("layout ist_verdict.confidence");
        if (@offsetOf(ist_verdict, "span_ms") != 24) @compileError("layout ist_verdict.span_ms");
        if (@offsetOf(ist_verdict, "signature") != 32) @compileError("layout ist_verdict.signature");
        if (@offsetOf(ist_verdict, "signature_risk") != 40) @compileError("layout ist_verdict.signature_risk");
        if (@offsetOf(ist_verdict, "signature_count") != 48) @compileError("layout ist_verdict.signature_count");
        if (@offsetOf(ist_verdict, "rejected") != 56) @compileError("layout ist_verdict.rejected");
    }
}

/// Handle opaco: cada instancia tiene su propio detector y su última evaluación.
const Handle = struct {
    detector: core.Detector,
    last_signatures: [core.MAX_SIGNATURES]core.Signature = @splat(.{}),
    last_signature_count: usize = 0,
    report_buf: ?[]u8 = null,
};

fn stateToC(state: core.State) i32 {
    return switch (state) {
        .measuring => IST_STATE_MEASURING,
        .human => IST_STATE_HUMAN,
        .ai => IST_STATE_AI,
    };
}

fn emptyVerdict() ist_verdict {
    return .{
        .state = IST_STATE_MEASURING,
        .score = 0.0,
        .confidence = 0.0,
        .span_ms = 0.0,
        .signature = null,
        .signature_risk = 0.0,
        .signature_count = 0,
        .rejected = 0,
    };
}

export fn ist_create(config: ?*const ist_config) callconv(.c) ?*Handle {
    const allocator = std.heap.page_allocator;
    var cfg: core.Config = .{};
    if (config) |c| {
        cfg.max_age_ms = c.max_age_ms;
        // El header fija 0 -> 3; el resto se acota a 1..10 en el núcleo.
        cfg.confirmations = if (c.confirmations == 0)
            @floatFromInt(core.DEFAULT_CONFIRMATIONS)
        else
            @floatFromInt(c.confirmations);
        cfg.decisive_signatures = c.decisive_signatures != 0;
    }
    var detector = core.Detector.init(allocator, cfg) catch return null;
    const handle = allocator.create(Handle) catch {
        detector.deinit();
        return null;
    };
    handle.* = .{
        .detector = detector,
        .last_signature_count = 0,
    };
    return handle;
}

export fn ist_destroy(handle: ?*Handle) callconv(.c) void {
    const h = handle orelse return;
    if (h.report_buf) |owned| std.heap.page_allocator.free(owned);
    h.detector.deinit();
    std.heap.page_allocator.destroy(h);
}

export fn ist_reset(handle: ?*Handle) callconv(.c) void {
    const h = handle orelse return;
    h.detector.reset();
    h.last_signature_count = 0;
}

export fn ist_feed_pointer(
    handle: ?*Handle,
    x: f64,
    y: f64,
    t: f64,
    kind: i32,
    pointer_type: i32,
    trusted: i32,
) callconv(.c) i32 {
    const h = handle orelse return IST_INVALID_HANDLE;
    return if (h.detector.feedPointer(x, y, t, kind, pointer_type, trusted)) IST_OK else IST_REJECTED;
}

export fn ist_feed_click(
    handle: ?*Handle,
    x: f64,
    y: f64,
    t: f64,
    kind: i32,
    button: i32,
    trusted: i32,
) callconv(.c) i32 {
    const h = handle orelse return IST_INVALID_HANDLE;
    return if (h.detector.feedClick(x, y, t, kind, button, trusted)) IST_OK else IST_REJECTED;
}

export fn ist_feed_key(
    handle: ?*Handle,
    t: f64,
    kind: i32,
    category: i32,
    trusted: i32,
) callconv(.c) i32 {
    const h = handle orelse return IST_INVALID_HANDLE;
    return if (h.detector.feedKey(t, kind, category, trusted)) IST_OK else IST_REJECTED;
}

export fn ist_feed_scroll(
    handle: ?*Handle,
    dx: f64,
    dy: f64,
    t: f64,
    trusted: i32,
    source: i32,
) callconv(.c) i32 {
    const h = handle orelse return IST_INVALID_HANDLE;
    return if (h.detector.feedScroll(dx, dy, t, trusted, source)) IST_OK else IST_REJECTED;
}

export fn ist_feed_input(
    handle: ?*Handle,
    t: f64,
    input_type: i32,
    trusted: i32,
) callconv(.c) i32 {
    const h = handle orelse return IST_INVALID_HANDLE;
    return if (h.detector.feedInput(t, input_type, trusted)) IST_OK else IST_REJECTED;
}

export fn ist_feed_button(
    handle: ?*Handle,
    t: f64,
    kind: i32,
    button: i32,
    trusted: i32,
) callconv(.c) i32 {
    const h = handle orelse return IST_INVALID_HANDLE;
    return if (h.detector.feedButton(t, kind, button, trusted)) IST_OK else IST_REJECTED;
}

export fn ist_feed_axis(
    handle: ?*Handle,
    t: f64,
    axis: i32,
    value: f64,
    trusted: i32,
) callconv(.c) i32 {
    const h = handle orelse return IST_INVALID_HANDLE;
    return if (h.detector.feedAxis(t, axis, value, trusted)) IST_OK else IST_REJECTED;
}

export fn ist_feed_discrete(
    handle: ?*Handle,
    t: f64,
    category: i32,
    trusted: i32,
) callconv(.c) i32 {
    const h = handle orelse return IST_INVALID_HANDLE;
    return if (h.detector.feedDiscrete(t, category, trusted)) IST_OK else IST_REJECTED;
}

export fn ist_feed_challenge(
    handle: ?*Handle,
    t: f64,
    category: i32,
    trusted: i32,
) callconv(.c) i32 {
    const h = handle orelse return IST_INVALID_HANDLE;
    return if (h.detector.feedChallenge(t, category, trusted)) IST_OK else IST_REJECTED;
}

export fn ist_feed_key_exact(
    handle: ?*Handle,
    t: f64,
    kind: i32,
    key_id: i32,
    category: i32,
    trusted: i32,
    sensitive: i32,
) callconv(.c) i32 {
    const h = handle orelse return IST_INVALID_HANDLE;
    const accepted = h.detector.feedKeyExact(t, kind, key_id, category, trusted, sensitive != 0);
    return if (accepted) IST_OK else IST_REJECTED;
}

export fn ist_feed_click_exact(
    handle: ?*Handle,
    x: f64,
    y: f64,
    t: f64,
    kind: i32,
    button: i32,
    trusted: i32,
    sensitive: i32,
) callconv(.c) i32 {
    const h = handle orelse return IST_INVALID_HANDLE;
    const accepted = h.detector.feedClickExact(x, y, t, kind, button, trusted, sensitive != 0);
    return if (accepted) IST_OK else IST_REJECTED;
}

export fn ist_stream_hash(handle: ?*Handle) callconv(.c) u64 {
    const h = handle orelse return 0;
    return h.detector.streamHash();
}

export fn ist_set_max_mode(handle: ?*Handle, enabled: i32, acknowledge: i32) callconv(.c) i32 {
    const h = handle orelse return 0;
    return if (h.detector.setMaxMode(enabled != 0, acknowledge != 0)) 1 else 0;
}

export fn ist_debug_report(handle: ?*Handle, out: ?[*]u8, capacity: i32) callconv(.c) i32 {
    const h = handle orelse return -1;
    const json = h.detector.debugReport() catch return -1;
    if (h.report_buf) |previous| std.heap.page_allocator.free(previous);
    h.report_buf = json;
    const needed = std.math.cast(i32, json.len) orelse return -1;
    if (out) |buffer| {
        if (capacity > 0) {
            const cap: usize = @intCast(capacity);
            const copied = @min(json.len, cap - 1);
            @memcpy(buffer[0..copied], json[0..copied]);
            buffer[copied] = 0;
        }
    }
    return needed;
}

export fn ist_evaluate(handle: ?*Handle, now: f64) callconv(.c) ist_verdict {
    const h = handle orelse return emptyVerdict();
    const verdict = h.detector.evaluate(now);
    h.last_signature_count = verdict.signature_count;
    var i: usize = 0;
    while (i < verdict.signature_count) : (i += 1) {
        h.last_signatures[i] = verdict.signatures[i];
    }
    return .{
        .state = stateToC(verdict.state),
        .score = verdict.score,
        .confidence = verdict.confidence,
        .span_ms = verdict.span_ms,
        .signature = if (verdict.signature) |id| id.ptr else null,
        .signature_risk = verdict.signature_risk,
        .signature_count = @intCast(verdict.signature_count),
        .rejected = verdict.rejected,
    };
}

export fn ist_signatures(
    handle: ?*Handle,
    out: ?[*]ist_signature,
    capacity: i32,
) callconv(.c) i32 {
    const h = handle orelse return -1;
    const total: i32 = @intCast(h.last_signature_count);
    if (out) |buffer| {
        if (capacity > 0) {
            const cap: usize = @intCast(capacity);
            const count = @min(h.last_signature_count, cap);
            var i: usize = 0;
            while (i < count) : (i += 1) {
                const sig = h.last_signatures[i];
                buffer[i] = .{
                    .id = sig.id.ptr,
                    .risk = sig.risk,
                    .confidence = sig.confidence,
                };
            }
        }
    }
    return total;
}

export fn ist_abi_version() callconv(.c) u32 {
    return ISTHATANAI_ABI_VERSION;
}

export fn ist_version() callconv(.c) [*:0]const u8 {
    return VERSION.ptr;
}
