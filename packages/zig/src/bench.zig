// Benchmark de evaluate() con buffers saturados: 4096 moves + 2048 clics.
// Mismo escenario que Rust y C++.

const std = @import("std");
const lib = @import("isthatanai.zig");

// Zig 0.17 movió los relojes a std.Io; para un benchmark local en Windows se
// usa directamente QueryPerformanceCounter (resolución de sub-microsegundo).
extern "kernel32" fn QueryPerformanceCounter(counter: *i64) callconv(.winapi) i32;
extern "kernel32" fn QueryPerformanceFrequency(frequency: *i64) callconv(.winapi) i32;

fn nowSeconds() f64 {
    var counter: i64 = 0;
    var frequency: i64 = 1;
    _ = QueryPerformanceCounter(&counter);
    _ = QueryPerformanceFrequency(&frequency);
    return @as(f64, @floatFromInt(counter)) / @as(f64, @floatFromInt(frequency));
}

pub fn main() !void {
    const allocator = std.heap.page_allocator;
    var detector = try lib.Detector.init(allocator, .{ .max_age_ms = 120000.0 });
    defer detector.deinit();

    var index: i64 = 0;
    while (index < 4096) : (index += 1) {
        const x = @as(f64, @floatFromInt(@mod(index, 5))) * 180.0;
        const y = @as(f64, @floatFromInt(@mod(index, 4))) * 160.0;
        _ = detector.feedPointer(x, y, @as(f64, @floatFromInt(index)) * 3.0, 0, 0, 1);
    }
    index = 0;
    while (index < 1024) : (index += 1) {
        const x = @as(f64, @floatFromInt(@mod(index, 5))) * 180.0;
        const y = @as(f64, @floatFromInt(@mod(index, 4))) * 160.0;
        const t = 13000.0 + @as(f64, @floatFromInt(index)) * 100.0;
        _ = detector.feedClick(x, y, t, 0, 0, 1);
        _ = detector.feedClick(x, y, t + 40.0, 1, 0, 1);
    }

    const warm = detector.evaluate(120000.0);
    if (warm.rejected != 0 or detector.recentPointCount() != 4096) {
        std.debug.print("estado inesperado\n", .{});
        return error.UnexpectedState;
    }

    const iterations = 100;
    var samples: [iterations]f64 = undefined;
    var i: usize = 0;
    while (i < iterations) : (i += 1) {
        const start = nowSeconds();
        const verdict = detector.evaluate(120000.0);
        const end = nowSeconds();
        std.mem.doNotOptimizeAway(verdict.score);
        samples[i] = (end - start) * 1000.0;
    }

    // Inserción simple (100 elementos).
    var sorted = samples;
    var a: usize = 1;
    while (a < iterations) : (a += 1) {
        const value = sorted[a];
        var b = a;
        while (b > 0 and sorted[b - 1] > value) : (b -= 1) {
            sorted[b] = sorted[b - 1];
        }
        sorted[b] = value;
    }
    var total: f64 = 0.0;
    for (samples) |value| total += value;
    std.debug.print(
        "zig   moves=4096 clicks=2048 n={d} mean={d:.3}ms median={d:.3}ms p95={d:.3}ms\n",
        .{ iterations, total / @as(f64, @floatFromInt(iterations)), sorted[iterations / 2], sorted[(iterations * 95) / 100] },
    );
}