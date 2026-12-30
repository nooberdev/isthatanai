use isthatanai::{Config, Detector};

const TOLERANCE: f64 = 1e-9;

fn assert_close(actual: f64, expected: f64) {
    assert!(
        (actual - expected).abs() <= TOLERANCE,
        "actual {actual:?} != expected {expected:?}"
    );
}

fn config(confirmations: f64, decisive_signatures: bool) -> Config {
    Config {
        max_age_ms: 15000.0,
        confirmations,
        decisive_signatures,
        max_mode: false,
        max_mode_ethics_ack: false,
    }
}

fn feed_human(detector: &mut Detector) {
    feed_human_kind(detector, 0);
}

fn feed_human_kind(detector: &mut Detector, pointer_type: i32) {
    const HUMAN_JITTER: [f64; 12] = [
        0.0, 90.0, -40.0, 120.0, -70.0, 40.0, 150.0, -30.0, 80.0, 10.0, -90.0, 60.0,
    ];
    for index in 0..12 {
        let x = 100.0 + (index % 5) as f64 * 150.0;
        let y = 120.0 + (index % 4) as f64 * 140.0;
        let click_t = 900.0 + index as f64 * 700.0 + HUMAN_JITTER[index];
        for step in 0..80 {
            let (offset, t) = if step < 50 {
                (
                    500.0 - step as f64 * 9.8,
                    click_t - 320.0 + step as f64 * 4.0,
                )
            } else {
                (
                    16.0 - (step - 50) as f64 * 0.55,
                    click_t - 120.0 + (step - 50) as f64 * 3.4,
                )
            };
            detector.feed_pointer(x + offset, y, t, 0, pointer_type, 1);
        }
        detector.feed_click(x, y, click_t, 0, 0, 1);
        detector.feed_click(
            x,
            y,
            click_t + 70.0 + (index % 4) as f64 * 15.0,
            1,
            0,
            1,
        );
    }

    let mut key_t = 2500.0;
    for index in 0..40 {
        detector.feed_key(key_t, 0, 0, 1);
        if index < 20 {
            detector.feed_input(key_t + 10.0, 0, 1);
        }
        detector.feed_key(key_t + 70.0 + (index % 5) as f64 * 12.0, 1, 0, 1);
        key_t += 120.0 + ((index * 23) % 80) as f64;
    }

    let scroll_t = 6000.0;
    for index in 0..20 {
        let dy = if index % 2 == 0 {
            40.0 + ((index * 31) % 20) as f64
        } else {
            400.0 + ((index * 97) % 200) as f64
        };
        detector.feed_scroll(0.0, dy, scroll_t + index as f64 * 300.0, 1, 0);
    }
}

fn feed_bot(detector: &mut Detector) {
    for index in 0..20 {
        let x = 100.0 + (index % 4) as f64 * 200.0;
        let y = 200.0;
        let click_t = 200.0 + index as f64 * 200.0;
        for step in 0..8 {
            let offset = 300.0 * (1.0 - step as f64 / 7.0);
            detector.feed_pointer(
                x + offset,
                y,
                click_t - 200.0 + step as f64 * 25.0,
                0,
                0,
                1,
            );
        }
        detector.feed_click(x, y, click_t, 0, 0, 1);
        detector.feed_click(x, y, click_t + 15.0, 1, 0, 1);
    }

    let mut key_t = 1000.0;
    for _ in 0..40 {
        detector.feed_key(key_t, 0, 0, 1);
        detector.feed_input(key_t + 10.0, 0, 1);
        detector.feed_key(key_t + 15.0, 1, 0, 1);
        key_t += 80.0;
    }

    for index in 0..20 {
        detector.feed_scroll(0.0, 100.0, 5000.0 + index as f64 * 100.0, 1, 0);
    }
}

fn feed_skydive(detector: &mut Detector) {
    for index in 0..14 {
        let x = 120.0 + (index % 5) as f64 * 180.0;
        let y = 140.0 + (index % 4) as f64 * 160.0;
        let click_t = 200.0 + index as f64 * 200.0 + (index % 3) as f64 * 4.0;
        detector.feed_pointer(x + 300.0, y, click_t - 24.0, 0, 0, 1);
        detector.feed_pointer(x, y, click_t - 10.0, 0, 0, 1);
        detector.feed_click(x, y, click_t, 0, 0, 1);
        detector.feed_click(x, y, click_t + 2.0, 1, 0, 1);
    }
}

fn touch_human() -> Detector {
    let mut detector = Detector::new(config(1.0, false));
    feed_human_kind(&mut detector, 2);
    detector
}

fn human() -> Detector {
    let mut detector = Detector::new(config(1.0, false));
    feed_human(&mut detector);
    detector
}

fn bot(confirmations: f64) -> Detector {
    let mut detector = Detector::new(config(confirmations, false));
    feed_bot(&mut detector);
    detector
}

fn skydive() -> Detector {
    let mut detector = Detector::new(config(1.0, true));
    feed_skydive(&mut detector);
    detector
}

fn hostile() -> Detector {
    let mut detector = Detector::new(config(1.0, false));
    detector.feed_pointer(f64::NAN, 0.0, 10.0, 0, 0, 1);
    detector.feed_pointer(0.0, f64::INFINITY, 10.0, 0, 0, 1);
    detector.feed_pointer(0.0, 0.0, -5.0, 0, 0, 1);
    detector.feed_click(f64::NAN, 0.0, 10.0, 0, 0, 1);
    detector.feed_click(0.0, 0.0, f64::INFINITY, 0, 0, 1);
    detector.feed_key(-1.0, 0, 0, 1);
    detector.feed_scroll(0.0, 0.0, -3.0, 1, 0);
    for index in 0..3 {
        detector.feed_key(1000.0 - index as f64 * 20.0, 0, 0, 1);
        detector.feed_key(2000.0 - index as f64 * 50.0, 1, 0, 1);
    }
    detector
}

#[test]
fn vectors_file_matches_pinned_values() {
    let path = concat!(env!("CARGO_MANIFEST_DIR"), "/../../spec/vectors.json");
    let text = std::fs::read_to_string(path).expect("leer vectors.json");
    assert!(text.contains("\"spec\": \"is-that-an-ai native v1\""));
    for name in ["human", "bot", "skydive", "hostile", "insufficient"] {
        assert!(text.contains(&format!("\"name\": \"{name}\"")));
    }
    assert!(text.contains("0.05024937404049376"));
    assert!(text.contains("0.5820143052143052"));
    assert!(text.contains("0.8787878787878789"));
}

#[test]
fn human_profile() {
    let verdict = human().evaluate(None);
    assert_eq!(verdict.state, "human");
    assert_close(verdict.score, 0.05024937404049376);
    assert_close(verdict.confidence, 1.0);
    assert_close(verdict.span_ms, 11120.0);
    assert_eq!(verdict.signature, None);
    assert_close(verdict.signature_risk, 0.0);
    assert!(verdict.signatures.is_empty());
    assert_eq!(verdict.rejected, 0);
}

#[test]
fn bot_profile() {
    let verdict = bot(1.0).evaluate(None);
    assert_eq!(verdict.state, "ai");
    assert_close(verdict.score, 0.5820143052143052);
    assert_close(verdict.confidence, 1.0);
    assert_close(verdict.span_ms, 6900.0);
    assert_eq!(verdict.signature, Some("os-computer-use"));
    assert_close(verdict.signature_risk, 0.5546975546975547);
    assert_eq!(verdict.signatures.len(), 1);
    assert_eq!(verdict.signatures[0].id, "os-computer-use");
    assert_close(verdict.signatures[0].risk, 0.5546975546975547);
    assert_close(verdict.signatures[0].confidence, 1.0);
    assert_eq!(verdict.rejected, 0);
}

#[test]
fn skydive_profile() {
    let verdict = skydive().evaluate(None);
    assert_eq!(verdict.state, "ai");
    assert_close(verdict.score, 0.8787878787878789);
    assert_close(verdict.confidence, 0.7766666666666667);
    assert_close(verdict.span_ms, 2630.0);
    assert_eq!(verdict.signature, Some("openai-skydive"));
    assert_close(verdict.signature_risk, 1.0);
    let names: Vec<(&str, f64, f64)> = verdict
        .signatures
        .iter()
        .map(|item| (item.id, item.risk, item.confidence))
        .collect();
    assert_eq!(names.len(), 2);
    assert_eq!(names[0].0, "openai-skydive");
    assert_close(names[0].1, 1.0);
    assert_close(names[0].2, 0.7);
    assert_eq!(names[1].0, "os-computer-use");
    assert_close(names[1].1, 1.0);
    assert_close(names[1].2, 0.7);
    assert_eq!(verdict.rejected, 0);
}

#[test]
fn hostile_profile_fails_closed() {
    let verdict = hostile().evaluate(None);
    assert_eq!(verdict.state, "measuring");
    assert_eq!(verdict.score, 0.0);
    assert_eq!(verdict.confidence, 0.0);
    assert_eq!(verdict.span_ms, 0.0);
    assert_eq!(verdict.signature, None);
    assert_eq!(verdict.signature_risk, 0.0);
    assert!(verdict.signatures.is_empty());
    assert_eq!(verdict.rejected, 11);
}

#[test]
fn insufficient_evidence_is_measuring() {
    let verdict = Detector::new(config(1.0, false)).evaluate(None);
    assert_eq!(verdict.state, "measuring");
    assert_eq!(verdict.score, 0.0);
    assert_eq!(verdict.confidence, 0.0);
    assert_eq!(verdict.span_ms, 0.0);
    assert_eq!(verdict.signature, None);
    assert_eq!(verdict.signature_risk, 0.0);
    assert!(verdict.signatures.is_empty());
    assert_eq!(verdict.rejected, 0);
}

#[test]
fn confirmations_prevent_single_sample_verdict() {
    let mut detector = bot(3.0);
    assert_eq!(detector.evaluate(None).state, "measuring");
    assert_eq!(detector.evaluate(None).state, "measuring");
    assert_eq!(detector.evaluate(None).state, "ai");
}

#[test]
fn clock_rollback_locks_measuring_until_reset() {
    let mut detector = human();
    assert_eq!(detector.evaluate(None).state, "human");
    let locked = detector.evaluate(Some(0.0));
    assert_eq!(locked.state, "measuring");
    assert_eq!(locked.score, 0.0);
    assert_eq!(locked.confidence, 0.0);
    assert_eq!(locked.signatures.len(), 0);
    assert_eq!(detector.evaluate(Some(20000.0)).state, "measuring");
    detector.reset();
    assert_eq!(detector.evaluate(None).state, "measuring");
}

#[test]
fn bounded_buffers() {
    let mut detector = Detector::new(config(1.0, false));
    for index in 0..6000 {
        detector.feed_pointer(0.0, 0.0, index as f64, 0, 0, 1);
    }
    let points = detector.get_recent_points();
    assert_eq!(points.len(), 4096);
    assert_eq!(points.first().map(|item| item.t), Some(1904.0));
    assert_eq!(points.last().map(|item| item.t), Some(5999.0));
    let verdict = detector.evaluate(None);
    assert_eq!(verdict.rejected, 0);

    let mut clicks = Detector::new(config(1.0, false));
    for index in 0..3000 {
        clicks.feed_click(0.0, 0.0, index as f64, 0, 0, 1);
    }
    let recent = clicks.get_recent_clicks();
    assert_eq!(recent.len(), 2048);
    assert_eq!(recent.first().map(|item| item.t), Some(952.0));
    assert_eq!(recent.last().map(|item| item.t), Some(2999.0));
}

#[test]
fn config_is_clamped() {
    let detector = Detector::new(Config {
        max_age_ms: -100.0,
        confirmations: 999.0,
        decisive_signatures: false,
        max_mode: false,
        max_mode_ethics_ack: false,
    });
    assert_eq!(detector.max_age_ms(), 1000);
    assert_eq!(detector.confirmations(), 10);
    assert!(!detector.decisive_signatures());

    let other = Detector::new(Config {
        max_age_ms: f64::NAN,
        confirmations: f64::INFINITY,
        decisive_signatures: true,
        max_mode: false,
        max_mode_ethics_ack: false,
    });
    assert_eq!(other.max_age_ms(), 15000);
    assert_eq!(other.confirmations(), 3);
    assert!(other.decisive_signatures());

    let high = Detector::new(Config {
        max_age_ms: 999999.0,
        confirmations: 0.0,
        ..Config::default()
    });
    assert_eq!(high.max_age_ms(), 120000);
    assert_eq!(high.confirmations(), 1);
    assert_eq!(Detector::default().max_age_ms(), 15000);
    assert_eq!(Detector::default().confirmations(), 3);
}

#[test]
fn rejects_invalid_numeric_events_without_storing_them() {
    let mut detector = Detector::new(config(1.0, false));
    detector.feed_pointer(f64::NAN, 0.0, 10.0, 0, 0, 1);
    detector.feed_pointer(0.0, f64::INFINITY, 10.0, 0, 0, 1);
    detector.feed_pointer(0.0, 0.0, f64::NEG_INFINITY, 0, 0, 1);
    detector.feed_pointer(1.0, 2.0, -0.5, 0, 0, 1);
    detector.feed_pointer(1.0, 2.0, 10.0, 3, 0, 1);
    detector.feed_pointer(1.0, 2.0, 10.0, 0, 4, 1);
    detector.feed_click(f64::NAN, 0.0, 10.0, 0, 0, 1);
    detector.feed_click(0.0, 0.0, -1.0, 0, 0, 1);
    detector.feed_click(0.0, 0.0, 10.0, 2, 0, 1);
    detector.feed_key(f64::INFINITY, 0, 0, 1);
    detector.feed_key(10.0, 2, 0, 1);
    detector.feed_key(10.0, 0, 8, 1);
    detector.feed_scroll(0.0, f64::NAN, 10.0, 1, 0);
    detector.feed_scroll(0.0, 0.0, 10.0, 1, 2);
    detector.feed_input(f64::NAN, 0, 1);
    detector.feed_input(10.0, 6, 1);
    detector.feed_input(10.0, -1, 1);
    assert_eq!(detector.rejected_count(), 17);
    assert!(detector.get_recent_points().is_empty());
    assert!(detector.get_recent_clicks().is_empty());
    let verdict = detector.evaluate(None);
    assert_eq!(verdict.state, "measuring");
    assert_eq!(verdict.score, 0.0);
    assert_eq!(verdict.confidence, 0.0);
    assert_eq!(verdict.rejected, 17);
}

#[test]
fn normalizes_trusted_and_accepts_valid_samples() {
    let mut detector = Detector::new(config(1.0, false));
    detector.feed_pointer(1.0, 2.0, 10.0, 0, 0, 0);
    detector.feed_pointer(3.0, 4.0, 20.0, 1, 1, 7);
    detector.feed_pointer(5.0, 6.0, 30.0, 2, 2, -3);
    let points = detector.get_recent_points();
    assert_eq!(points.len(), 3);
    assert_eq!(points[0].trusted, 0);
    assert_eq!(points[1].trusted, 1);
    assert_eq!(points[2].trusted, 1);
    assert_eq!(points[1].kind, 1);
    assert_eq!(points[1].pointer_type, 1);

    detector.feed_click(1.0, 2.0, 40.0, 0, 5, -2);
    detector.feed_click(1.0, 2.0, 50.0, 1, 5, 0);
    let clicks = detector.get_recent_clicks();
    assert_eq!(clicks.len(), 2);
    assert_eq!(clicks[0].button, 5);
    assert_eq!(clicks[0].trusted, 1);
    assert_eq!(clicks[1].trusted, 0);

    detector.feed_key(60.0, 0, 7, 4);
    detector.feed_key(70.0, 1, 0, 0);
    detector.feed_scroll(0.0, 100.0, 80.0, 0, 1);
    detector.feed_input(90.0, 5, 9);
    assert_eq!(detector.rejected_count(), 0);
    let verdict = detector.evaluate(None);
    assert_eq!(verdict.rejected, 0);
    assert_close(verdict.span_ms, 80.0);
}

#[test]
fn per_buffer_rollbacks_reject_and_lock_until_reset() {
    let mut detector = Detector::new(config(1.0, false));
    detector.feed_pointer(0.0, 0.0, 50.0, 0, 0, 1);
    detector.feed_key(1000.0, 0, 0, 1);
    detector.feed_scroll(0.0, 1.0, 100.0, 1, 0);
    detector.feed_click(0.0, 0.0, 200.0, 0, 0, 1);
    detector.feed_input(300.0, 0, 1);
    assert_eq!(detector.rejected_count(), 0);

    // exactamente last - 5 se acepta; por debajo cuenta como rollback
    detector.feed_key(995.0, 0, 0, 1);
    assert_eq!(detector.rejected_count(), 0);
    detector.feed_key(994.0, 0, 0, 1);
    assert_eq!(detector.rejected_count(), 1);
    detector.feed_key(993.0, 0, 0, 1);
    assert_eq!(detector.rejected_count(), 2);
    let partial = detector.evaluate(None);
    assert_eq!(partial.rejected, 2);
    assert_ne!(partial.confidence, 0.0);

    detector.feed_key(992.0, 0, 0, 1);
    assert_eq!(detector.rejected_count(), 3);
    let locked = detector.evaluate(None);
    assert_eq!(locked.state, "measuring");
    assert_eq!(locked.score, 0.0);
    assert_eq!(locked.confidence, 0.0);
    assert_eq!(locked.rejected, 3);

    // sticky: nuevas muestras válidas no lo curan
    detector.feed_key(2000.0, 0, 0, 1);
    assert_eq!(detector.rejected_count(), 3);
    assert_eq!(detector.evaluate(None).score, 0.0);

    detector.reset();
    assert_eq!(detector.rejected_count(), 0);
    detector.feed_key(10.0, 0, 0, 1);
    assert_eq!(detector.evaluate(None).rejected, 0);
}

#[test]
fn majority_of_rejections_marks_integrity_failed() {
    let mut detector = Detector::new(config(1.0, false));
    detector.feed_pointer(0.0, 0.0, 10.0, 0, 0, 1);
    detector.feed_pointer(0.0, 0.0, 20.0, 0, 0, 1);
    detector.feed_pointer(f64::NAN, 0.0, 30.0, 0, 0, 1);
    detector.feed_pointer(0.0, 0.0, 40.0, 9, 0, 1);
    detector.feed_pointer(0.0, 0.0, 50.0, 0, 9, 1);
    let verdict = detector.evaluate(None);
    assert_eq!(verdict.state, "measuring");
    assert_eq!(verdict.score, 0.0);
    assert_eq!(verdict.confidence, 0.0);
    assert_eq!(verdict.rejected, 3);
    detector.feed_pointer(1.0, 1.0, 60.0, 0, 0, 1);
    assert_eq!(detector.evaluate(None).confidence, 0.0);

    // la condición de mayoría es estricta: rejected*2 > accepted+rejected
    let mut boundary = Detector::new(config(1.0, false));
    for index in 0..3 {
        boundary.feed_pointer(0.0, 0.0, index as f64 * 10.0, 0, 0, 1);
    }
    for _ in 0..3 {
        boundary.feed_pointer(f64::NAN, 0.0, 0.0, 0, 0, 1);
    }
    let verdict = boundary.evaluate(None);
    assert_eq!(verdict.rejected, 3);
    assert_ne!(verdict.confidence, 0.0);
}

#[test]
fn evaluate_clock_rollback_and_non_finite_now() {
    let mut detector = Detector::new(config(1.0, false));
    detector.feed_pointer(0.0, 0.0, 1000.0, 0, 0, 1);
    let ok = detector.evaluate(Some(995.0));
    assert_eq!(ok.rejected, 0);
    assert_ne!(ok.confidence, 0.0);

    let locked = detector.evaluate(Some(994.999));
    assert_eq!(locked.state, "measuring");
    assert_eq!(locked.score, 0.0);
    assert_eq!(locked.confidence, 0.0);
    assert!(locked.signatures.is_empty());

    detector.reset();
    detector.feed_pointer(0.0, 0.0, 1000.0, 0, 0, 1);
    let nan = detector.evaluate(Some(f64::NAN));
    assert_eq!(nan.rejected, 0);
    assert_ne!(nan.confidence, 0.0);
    assert_eq!(nan.span_ms, 0.0);
    let neg_inf = detector.evaluate(Some(f64::NEG_INFINITY));
    assert_eq!(neg_inf.rejected, 0);
    assert_ne!(neg_inf.confidence, 0.0);
}

#[test]
fn fail_closed_low_confidence_is_never_human() {
    let mut detector = Detector::new(config(1.0, false));
    detector.feed_pointer(0.0, 0.0, 0.0, 0, 0, 1);
    detector.feed_pointer(1000.0, 0.0, 2000.0, 0, 0, 1);
    let verdict = detector.evaluate(None);
    assert_eq!(verdict.state, "measuring");
    assert_close(verdict.score, 0.0);
    assert!(verdict.confidence < 0.35);
    assert_close(verdict.span_ms, 2000.0);
}

#[test]
fn decisive_signature_requires_opt_in() {
    let mut opt_in = Detector::new(config(3.0, true));
    feed_skydive(&mut opt_in);
    let first = opt_in.evaluate(None);
    assert_eq!(first.state, "ai");
    assert_close(first.signature_risk, 1.0);

    let mut no_opt_in = Detector::new(config(3.0, false));
    feed_skydive(&mut no_opt_in);
    assert_eq!(no_opt_in.evaluate(None).state, "measuring");
    assert_eq!(no_opt_in.evaluate(None).state, "measuring");
    assert_eq!(no_opt_in.evaluate(None).state, "ai");

    let mut bot_opt_in = Detector::new(config(3.0, true));
    feed_bot(&mut bot_opt_in);
    assert_eq!(bot_opt_in.evaluate(None).state, "measuring");
    assert_eq!(bot_opt_in.evaluate(None).state, "measuring");
    assert_eq!(bot_opt_in.evaluate(None).state, "ai");
}

#[test]
fn two_instances_are_independent_and_identical() {
    let mut first = bot(1.0);
    let mut second = bot(1.0);
    let first_verdict = first.evaluate(None);
    let second_verdict = second.evaluate(None);
    assert_eq!(first_verdict.state, second_verdict.state);
    assert_eq!(first_verdict.signature, second_verdict.signature);
    assert_close(first_verdict.score, second_verdict.score);
    assert_close(first_verdict.confidence, second_verdict.confidence);
    assert_close(first_verdict.signature_risk, second_verdict.signature_risk);
    assert_eq!(first_verdict.signatures.len(), second_verdict.signatures.len());

    first.reset();
    let after_reset = first.evaluate(None);
    assert_eq!(after_reset.state, "measuring");
    assert_eq!(after_reset.confidence, 0.0);
    let second_again = second.evaluate(None);
    assert_eq!(second_again.state, "ai");
    assert_close(second_again.score, second_verdict.score);

    let mut left = skydive();
    let mut right = skydive();
    let left_verdict = left.evaluate(None);
    let right_verdict = right.evaluate(None);
    assert_eq!(left_verdict.state, right_verdict.state);
    assert_eq!(left_verdict.signature, right_verdict.signature);
    assert_close(left_verdict.score, right_verdict.score);
    assert_close(left_verdict.confidence, right_verdict.confidence);
    assert_eq!(left_verdict.signatures.len(), 2);
    assert_eq!(right_verdict.signatures.len(), 2);
    assert_eq!(left_verdict.signatures[0].id, right_verdict.signatures[0].id);
    assert_eq!(left_verdict.signatures[1].id, right_verdict.signatures[1].id);
}
fn touch_bot() -> Detector {
    let mut detector = Detector::new(config(1.0, false));
    for index in 0..20 {
        let x = 100.0 + (index % 4) as f64 * 200.0;
        let click_t = 200.0 + index as f64 * 200.0;
        detector.feed_pointer(x + 300.0, 200.0, click_t - 24.0, 0, 2, 1);
        detector.feed_pointer(x, 200.0, click_t - 10.0, 0, 2, 1);
        detector.feed_click(x, 200.0, click_t, 0, 0, 1);
        detector.feed_click(x, 200.0, click_t + 15.0, 1, 0, 1);
    }
    detector
}

fn cli_agent() -> Detector {
    let mut detector = Detector::new(config(1.0, false));
    for index in 0..40 {
        detector.feed_input(1000.0 + index as f64 * 50.0, 0, 1);
    }
    detector
}

fn gamepad_bot() -> Detector {
    let mut detector = Detector::new(config(1.0, false));
    for index in 0..30 {
        let down_t = 1000.0 + index as f64 * 150.0;
        detector.feed_button(down_t, 0, 0, 1);
        detector.feed_button(down_t + 3.0, 1, 0, 1);
    }
    for index in 0..200 {
        detector.feed_axis(1000.0 + index as f64 * 16.0, 0, index as f64 * 0.01, 1);
    }
    detector
}

fn sensor_human() -> Detector {
    let mut detector = Detector::new(config(1.0, false));
    let mut t = 1000.0;
    for index in 0..30 {
        detector.feed_discrete(t, (index % 4) as i32, 1);
        t += 90.0 + ((index * 37 + 11) % 430) as f64;
    }
    let mut t = 1200.0;
    for index in 0..12 {
        detector.feed_button(t, 0, 0, 1);
        detector.feed_button(t + 70.0 + ((index * 13) % 50) as f64, 1, 0, 1);
        t += 260.0 + ((index * 41) % 300) as f64;
    }
    for index in 0..120 {
        let wobble = ((index * 7) % 9) as f64 * 0.11 + ((index * 3) % 5) as f64 * 0.17;
        detector.feed_axis(1000.0 + index as f64 * 40.0, 0, wobble, 1);
    }
    detector
}

fn fast_human_keys() -> Detector {
    let mut detector = Detector::new(config(1.0, false));
    let mut t = 1000.0;
    for index in 0..80 {
        let gap = 12.0 + ((index * 29 + 7) % 39) as f64;
        let hold = 35.0 + ((index * 13 + 3) % 31) as f64;
        detector.feed_key(t, 0, 0, 1);
        if index % 2 == 0 {
            detector.feed_input(t + 8.0, 0, 1);
        }
        detector.feed_key(t + hold, 1, 0, 1);
        t += gap + hold;
    }
    detector
}

fn pro_gamer_buttons() -> Detector {
    let mut detector = Detector::new(config(1.0, false));
    let mut t = 1000.0;
    for index in 0..30 {
        let gap = 110.0 + ((index * 37 + 5) % 81) as f64;
        let hold = 45.0 + ((index * 17 + 9) % 46) as f64;
        detector.feed_button(t, 0, 0, 1);
        detector.feed_button(t + hold, 1, 0, 1);
        t += gap + hold;
    }
    for index in 0..160 {
        let wobble = ((index * 11) % 13) as f64 * 0.09 + ((index * 5) % 7) as f64 * 0.13;
        detector.feed_axis(1000.0 + index as f64 * 24.0, 0, wobble, 1);
    }
    detector
}

fn slow_switch_human() -> Detector {
    let mut detector = Detector::new(config(1.0, false));
    let mut t = 1000.0;
    for index in 0..16 {
        detector.feed_discrete(t, (index % 3) as i32, 1);
        detector.feed_button(t + 120.0, 0, 0, 1);
        detector.feed_button(t + 120.0 + 150.0 + ((index * 31) % 200) as f64, 1, 0, 1);
        t += 650.0 + ((index * 53 + 17) % 300) as f64;
    }
    for index in 0..64 {
        let drift = ((index * 3) % 11) as f64 * 0.07 + ((index * 7) % 5) as f64 * 0.19;
        detector.feed_axis(1000.0 + index as f64 * 200.0, 0, drift, 1);
    }
    detector
}

fn poll_bot_extreme() -> Detector {
    let mut detector = Detector::new(config(1.0, false));
    for index in 0..300 {
        detector.feed_axis(1000.0 + index as f64, 0, index as f64 * 0.001, 1);
    }
    for index in 0..40 {
        let down_t = 2000.0 + index as f64 * 8.0;
        detector.feed_button(down_t, 0, 0, 1);
        detector.feed_button(down_t + 1.0, 1, 0, 1);
    }
    for index in 0..40 {
        detector.feed_discrete(3000.0 + index as f64 * 16.0, (index % 4) as i32, 1);
    }
    detector
}

#[test]
fn touch_human_profile() {
    let verdict = touch_human().evaluate(None);
    assert_eq!(verdict.state, "human");
    assert_close(verdict.score, 0.05024937404049376);
    assert_close(verdict.confidence, 1.0);
    assert!(verdict.signatures.is_empty());
}

#[test]
fn touch_bot_profile() {
    let verdict = touch_bot().evaluate(None);
    assert_eq!(verdict.state, "ai");
    assert_close(verdict.score, 0.8615888615888615);
    assert_eq!(verdict.signature, Some("openai-skydive"));
    assert_close(verdict.signature_risk, 0.9810810810810812);
}

#[test]
fn cli_agent_profile() {
    let verdict = cli_agent().evaluate(None);
    assert_eq!(verdict.state, "ai");
    assert_close(verdict.score, 0.5357142857142857);
    assert_close(verdict.confidence, 0.6666666666666666);
    assert_eq!(verdict.signature, Some("llm-text-agent"));
    assert_close(verdict.signature_risk, 0.75);
}

#[test]
fn gamepad_bot_profile() {
    let verdict = gamepad_bot().evaluate(None);
    assert_eq!(verdict.state, "ai");
    assert_close(verdict.score, 0.7142857142857143);
    assert_close(verdict.confidence, 0.8333333333333334);
    assert_eq!(verdict.signature, Some("headless-input-agent"));
    assert_close(verdict.signature_risk, 1.0);
}

#[test]
fn sensor_human_profile() {
    let verdict = sensor_human().evaluate(None);
    assert_eq!(verdict.state, "human");
    assert_close(verdict.score, 0.04677347183584429);
    assert_close(verdict.confidence, 0.9);
    assert!(verdict.signatures.is_empty());
}

#[test]
fn fast_human_keys_profile() {
    let verdict = fast_human_keys().evaluate(None);
    assert_eq!(verdict.state, "human");
    assert_close(verdict.score, 0.17768425567191762);
    assert_close(verdict.confidence, 1.0);
}

#[test]
fn pro_gamer_buttons_profile() {
    let verdict = pro_gamer_buttons().evaluate(None);
    assert_eq!(verdict.state, "human");
    assert_close(verdict.score, 0.10836247192900547);
    assert_close(verdict.confidence, 0.7666666666666667);
}

#[test]
fn slow_switch_human_profile() {
    let verdict = slow_switch_human().evaluate(None);
    assert_eq!(verdict.state, "human");
    assert_close(verdict.score, 0.0);
    assert_close(verdict.confidence, 0.64);
    assert!(verdict.signatures.is_empty());
}

#[test]
fn poll_bot_extreme_profile() {
    let verdict = poll_bot_extreme().evaluate(None);
    assert_eq!(verdict.state, "ai");
    assert_close(verdict.score, 0.7142857142857143);
    assert_eq!(verdict.signature, Some("headless-input-agent"));
    assert_close(verdict.signature_risk, 1.0);
}

#[test]
fn v11_channels_reject_invalid_and_bounded() {
    let mut detector = Detector::new(config(1.0, false));
    detector.feed_button(10.0, 0, 0, 1);
    detector.feed_button(20.0, 0, 256, 1);
    detector.feed_axis(30.0, 9, 0.5, 1);
    detector.feed_axis(40.0, 0, f64::NAN, 1);
    detector.feed_discrete(50.0, 16, 1);
    detector.feed_discrete(60.0, 3, 1);
    assert_eq!(detector.rejected_count(), 4);
    for index in 0..3000 {
        detector.feed_discrete(100.0 + index as f64 * 80.0, 0, 1);
    }
    assert_eq!(detector.get_recent_discretes().len(), 2048);
}
fn config_max() -> Config {
    Config {
        max_age_ms: 15000.0,
        confirmations: 1.0,
        decisive_signatures: false,
        max_mode: true,
        max_mode_ethics_ack: true,
    }
}

fn challenge_human() -> Detector {
    let mut detector = Detector::new(config(1.0, false));
    let rts = [210.0, 260.0, 190.0, 240.0, 205.0, 275.0, 225.0, 195.0];
    for index in 0..8 {
        let start = 1000.0 + index as f64 * 1800.0;
        detector.feed_challenge(start, (index % 4) as i32, 1);
        detector.feed_button(start + rts[index], 0, 0, 1);
        detector.feed_button(start + rts[index] + 90.0, 1, 0, 1);
    }
    let mut t = 1200.0;
    for index in 0..30 {
        detector.feed_discrete(t, (index % 4) as i32, 1);
        t += 90.0 + ((index * 37 + 11) % 430) as f64;
    }
    for index in 0..120 {
        let wobble = ((index * 7) % 9) as f64 * 0.11 + ((index * 3) % 5) as f64 * 0.17;
        detector.feed_axis(1000.0 + index as f64 * 100.0, 0, wobble, 1);
    }
    detector
}

fn challenge_ignored() -> Detector {
    let mut detector = Detector::new(config(1.0, false));
    for index in 0..8 {
        detector.feed_challenge(1000.0 + index as f64 * 1800.0, (index % 4) as i32, 1);
    }
    let mut t = 1200.0;
    for index in 0..30 {
        detector.feed_discrete(t, (index % 4) as i32, 1);
        t += 90.0 + ((index * 37 + 11) % 430) as f64;
    }
    for index in 0..120 {
        let wobble = ((index * 7) % 9) as f64 * 0.11 + ((index * 3) % 5) as f64 * 0.17;
        detector.feed_axis(1000.0 + index as f64 * 100.0, 0, wobble, 1);
    }
    detector
}

fn replay_attack() -> Detector {
    let mut detector = Detector::new(Config {
        max_age_ms: 120000.0,
        ..
        config(1.0, false)
    });
    for offset in [1000.0, 11000.0, 21000.0] {
        for index in 0..16 {
            let t = offset + index as f64 * 300.0;
            let x = 100.0 + ((index * 10) % 300) as f64;
            detector.feed_click(x, 200.0, t, 0, 0, 1);
            detector.feed_click(x, 200.0, t + 12.0, 1, 0, 1);
            detector.feed_key(t + 120.0, 0, (index % 8) as i32, 1);
            detector.feed_button(t + 180.0, 0, (index % 5) as i32, 1);
            detector.feed_button(t + 240.0, 1, (index % 5) as i32, 1);
        }
    }
    detector
}

fn max_exact_keys() -> Detector {
    let mut detector = Detector::new(config_max());
    let mut t = 1000.0;
    for index in 0..40 {
        let gap = 120.0 + ((index * 23) % 80) as f64;
        let hold = 70.0 + (index % 5) as f64 * 12.0;
        detector.feed_key_exact(t, 0, 30 + (index % 40) as i32, 0, 1, false);
        if index % 2 == 0 {
            detector.feed_input(t + 10.0, 0, 1);
        }
        detector.feed_key_exact(t + hold, 1, 30 + (index % 40) as i32, 0, 1, false);
        t += gap;
    }
    for _ in 0..4 {
        detector.feed_key_exact(t, 0, 999, 7, 1, true);
        detector.feed_key_exact(t + 80.0, 1, 999, 7, 1, true);
        t += 300.0;
    }
    detector
}

fn max_mode_long() -> Detector {
    let mut detector = Detector::new(config_max());
    let mut t = 1000.0;
    for index in 0..6000 {
        detector.feed_pointer(100.0 + ((index * 37) % 401) as f64, 200.0, t, 0, 0, 1);
        t += 2.0 + (index % 3) as f64;
    }
    for index in 0..12 {
        let click_t = 2000.0 + index as f64 * 900.0 + ((index * 37) % 200) as f64;
        detector.feed_click(300.0, 200.0, click_t, 0, 0, 1);
        detector.feed_click(300.0, 200.0, click_t + 85.0, 1, 0, 1);
    }
    detector
}

#[test]
fn challenge_human_profile() {
    let verdict = challenge_human().evaluate(None);
    assert_eq!(verdict.state, "human");
    assert_close(verdict.score, 0.08202031293442746);
    assert_eq!(verdict.signature, Some("challenge-evader"));
    assert_close(verdict.signature_risk, 0.16398488145851667);
}

#[test]
fn challenge_ignored_profile() {
    let verdict = challenge_ignored().evaluate(None);
    assert_eq!(verdict.signature, Some("challenge-evader"));
    assert_close(verdict.signature_risk, 0.5);
}

#[test]
fn replay_attack_profile() {
    let verdict = replay_attack().evaluate(None);
    assert_eq!(verdict.state, "measuring");
    assert_eq!(verdict.signature, Some("replay-attack"));
    assert_close(verdict.signature_risk, 1.0);
    assert_close(verdict.score, 0.5666910153396639);
}

#[test]
fn max_exact_keys_profile() {
    let mut detector = max_exact_keys();
    let verdict = detector.evaluate(None);
    assert_eq!(verdict.state, "human");
    assert_close(verdict.score, 0.05114177093410451);
    let report = detector.debug_report();
    assert!(report.contains("\"maxMode\":true"));
    assert!(!report.contains("\"key\":999"));
    assert!(report.contains("\"sensitiveOmitted\":8"));
    assert!(report.contains("max_mode_enabled"));
    assert!(report.contains("report_exported"));
    detector.clear_max_trace();
    assert!(detector.debug_report().contains("\"exactKeys\":[]"));
}

#[test]
fn max_mode_long_profile() {
    let mut detector = max_mode_long();
    let verdict = detector.evaluate(None);
    assert_eq!(verdict.state, "human");
    assert_close(verdict.score, 0.0);
    assert!(detector.get_recent_points().len() > 4096);
}

#[test]
fn max_mode_requires_ethics_ack() {
    let mut denied = Detector::new(Config {
        max_mode: true,
        ..config(1.0, false)
    });
    assert!(!denied.max_mode());
    assert!(!denied.set_max_mode(true, false));
    denied.feed_key_exact(1000.0, 0, 42, 0, 1, false);
    let report = denied.debug_report();
    assert!(report.contains("\"maxMode\":false"));
    assert!(report.contains("\"exactKeys\":[]"));
    assert!(report.contains("max_mode_denied"));
    assert!(denied.set_max_mode(true, true));
    denied.feed_key_exact(1100.0, 0, 42, 0, 1, false);
    assert!(denied.debug_report().contains("\"key\":42"));
}

#[test]
fn stream_hash_stable_and_changes() {
    let first = challenge_human();
    let second = challenge_human();
    assert_eq!(first.stream_hash(), second.stream_hash());
    assert_ne!(first.stream_hash(), FNV_OFFSET_TEST);
}

const FNV_OFFSET_TEST: u64 = 14695981039346656037;
