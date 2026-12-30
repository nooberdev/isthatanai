//! Benchmark de `evaluate` con buffers saturados: 4096 moves + 2048 clics.
//! Escenario idéntico al de C++ y Zig; no forma parte de la librería.

use std::time::Instant;

use isthatanai::{Config, Detector};

fn build() -> Detector {
    let config = Config {
        max_age_ms: 120_000.0,
        confirmations: 3.0,
        decisive_signatures: false,
        max_mode: false,
        max_mode_ethics_ack: false,
    };
    let mut detector = Detector::new(config);
    for index in 0..4096_i64 {
        let x = ((index % 5) as f64) * 180.0;
        let y = ((index % 4) as f64) * 160.0;
        detector.feed_pointer(x, y, (index as f64) * 3.0, 0, 0, 1);
    }
    for index in 0..1024_i64 {
        let x = ((index % 5) as f64) * 180.0;
        let y = ((index % 4) as f64) * 160.0;
        let t = 13_000.0 + (index as f64) * 100.0;
        detector.feed_click(x, y, t, 0, 0, 1);
        detector.feed_click(x, y, t + 40.0, 1, 0, 1);
    }
    detector
}

fn main() {
    let mut detector = build();
    let warm = detector.evaluate(Some(120_000.0));
    assert_eq!(warm.rejected, 0, "no debe haber rechazos");
    assert_eq!(detector.get_recent_points().len(), 4096);
    assert_eq!(detector.get_recent_clicks().len(), 2048);

    let iterations = 100;
    let mut samples = Vec::with_capacity(iterations);
    for _ in 0..iterations {
        let start = Instant::now();
        let verdict = detector.evaluate(Some(120_000.0));
        std::hint::black_box(verdict.score);
        samples.push(start.elapsed().as_secs_f64() * 1_000.0);
    }
    samples.sort_by(|a, b| a.partial_cmp(b).unwrap());
    let mean = samples.iter().sum::<f64>() / iterations as f64;
    let median = samples[iterations / 2];
    let p95 = samples[(iterations * 95) / 100];
    println!(
        "rust  moves=4096 clicks=2048 n={iterations} mean={mean:.3}ms median={median:.3}ms p95={p95:.3}ms"
    );
}