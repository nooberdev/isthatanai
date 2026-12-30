use std::ffi::CStr;
use std::mem::MaybeUninit;
use std::os::raw::c_char;
use std::ptr;

use isthatanai::abi::{
    ist_abi_version, ist_config, ist_create, ist_destroy, ist_evaluate, ist_feed_axis, ist_feed_button,
    ist_feed_click, ist_feed_discrete, ist_feed_input, ist_feed_key, ist_feed_pointer, ist_feed_scroll,
    ist_debug_report, ist_feed_challenge, ist_feed_click_exact, ist_feed_key_exact, ist_handle,
    ist_reset, ist_set_max_mode, ist_signature, ist_stream_hash,
    ist_signatures, ist_version, ist_verdict,
};

const TOLERANCE: f64 = 1e-9;

fn assert_close(actual: f64, expected: f64) {
    assert!(
        (actual - expected).abs() <= TOLERANCE,
        "actual {actual:?} != expected {expected:?}"
    );
}

fn c_str(pointer: *const c_char) -> &'static str {
    assert!(!pointer.is_null());
    unsafe { CStr::from_ptr(pointer) }.to_str().expect("utf-8")
}

fn skydive_config() -> ist_config {
    ist_config {
        max_age_ms: 15000.0,
        confirmations: 1,
        decisive_signatures: 1,
    }
}

unsafe fn feed_skydive_abi(handle: *mut ist_handle) {
    for index in 0..14 {
        let x = 120.0 + (index % 5) as f64 * 180.0;
        let y = 140.0 + (index % 4) as f64 * 160.0;
        let click_t = 200.0 + index as f64 * 200.0 + (index % 3) as f64 * 4.0;
        assert_eq!(ist_feed_pointer(handle, x + 300.0, y, click_t - 24.0, 0, 0, 1), 0);
        assert_eq!(ist_feed_pointer(handle, x, y, click_t - 10.0, 0, 0, 1), 0);
        assert_eq!(ist_feed_click(handle, x, y, click_t, 0, 0, 1), 0);
        assert_eq!(ist_feed_click(handle, x, y, click_t + 2.0, 1, 0, 1), 0);
    }
}

#[test]
fn metadata_matches_header() {
    assert_eq!(ist_abi_version(), 1);
    assert_eq!(c_str(ist_version()), "0.1.0");
}

#[test]
fn null_handles_are_safe_and_fail_closed() {
    assert_eq!(ist_feed_pointer(ptr::null_mut(), 0.0, 0.0, 0.0, 0, 0, 1), 2);
    assert_eq!(ist_feed_click(ptr::null_mut(), 0.0, 0.0, 0.0, 0, 0, 1), 2);
    assert_eq!(ist_feed_key(ptr::null_mut(), 0.0, 0, 0, 1), 2);
    assert_eq!(ist_feed_scroll(ptr::null_mut(), 0.0, 0.0, 0.0, 1, 0), 2);
    assert_eq!(ist_feed_input(ptr::null_mut(), 0.0, 0, 1), 2);
    assert_eq!(ist_signatures(ptr::null_mut(), ptr::null_mut(), 0), -1);
    let verdict = ist_evaluate(ptr::null_mut(), f64::NAN);
    assert_eq!(verdict.state, 0);
    assert_eq!(verdict.score, 0.0);
    assert_eq!(verdict.confidence, 0.0);
    assert!(verdict.signature.is_null());
    assert_eq!(verdict.signature_count, 0);
    assert_eq!(verdict.rejected, 0);
    ist_reset(ptr::null_mut());
    ist_destroy(ptr::null_mut());
}

#[test]
fn skydive_conformance_through_c_abi() {
    let config = skydive_config();
    let handle = ist_create(&config);
    assert!(!handle.is_null());
    unsafe { feed_skydive_abi(handle) };
    let verdict: ist_verdict = ist_evaluate(handle, f64::NAN);
    assert_eq!(verdict.state, 2);
    assert_close(verdict.score, 0.8787878787878789);
    assert_close(verdict.confidence, 0.7766666666666667);
    assert_close(verdict.span_ms, 2630.0);
    assert_eq!(c_str(verdict.signature), "openai-skydive");
    assert_close(verdict.signature_risk, 1.0);
    assert_eq!(verdict.signature_count, 2);
    assert_eq!(verdict.rejected, 0);

    assert_eq!(ist_signatures(handle, ptr::null_mut(), 0), 2);
    assert_eq!(ist_signatures(handle, ptr::null_mut(), 99), 2);
    let mut signatures: [MaybeUninit<ist_signature>; 4] =
        std::array::from_fn(|_| MaybeUninit::uninit());
    let total = ist_signatures(handle, signatures.as_mut_ptr() as *mut ist_signature, 4);
    assert_eq!(total, 2);
    let first = unsafe { signatures[0].assume_init() };
    let second = unsafe { signatures[1].assume_init() };
    assert_eq!(c_str(first.id), "openai-skydive");
    assert_close(first.risk, 1.0);
    assert_close(first.confidence, 0.7);
    assert_eq!(c_str(second.id), "os-computer-use");
    assert_close(second.risk, 1.0);
    assert_close(second.confidence, 0.7);

    // capacity limitado: solo escribe la primera y devuelve el total disponible
    let mut one: [MaybeUninit<ist_signature>; 1] = std::array::from_fn(|_| MaybeUninit::uninit());
    assert_eq!(ist_signatures(handle, one.as_mut_ptr() as *mut ist_signature, 1), 2);
    assert_eq!(c_str(unsafe { one[0].assume_init() }.id), "openai-skydive");

    ist_reset(handle);
    assert_eq!(ist_signatures(handle, ptr::null_mut(), 0), 0);
    let empty = ist_evaluate(handle, f64::NAN);
    assert_eq!(empty.state, 0);
    assert_eq!(empty.confidence, 0.0);
    assert_eq!(empty.rejected, 0);
    ist_destroy(handle);
}

#[test]
fn feed_return_codes_and_null_config_defaults() {
    let handle = ist_create(ptr::null());
    assert!(!handle.is_null());
    assert_eq!(ist_feed_pointer(handle, f64::NAN, 0.0, 10.0, 0, 0, 1), 1);
    assert_eq!(ist_feed_click(handle, 0.0, 0.0, 10.0, 2, 0, 1), 1);
    assert_eq!(ist_feed_key(handle, 10.0, 0, 8, 1), 1);
    assert_eq!(ist_feed_scroll(handle, 0.0, 0.0, 10.0, 1, 2), 1);
    assert_eq!(ist_feed_input(handle, 10.0, 6, 1), 1);
    let verdict = ist_evaluate(handle, f64::NAN);
    assert_eq!(verdict.state, 0);
    assert_eq!(verdict.rejected, 5);
    ist_destroy(handle);

    // confirmations == 0 usa el valor por defecto 3 según la cabecera
    let defaults = ist_config {
        max_age_ms: f64::NAN,
        confirmations: 0,
        decisive_signatures: 0,
    };
    let handle = ist_create(&defaults);
    assert!(!handle.is_null());
    for index in 0..20 {
        let x = 100.0 + (index % 4) as f64 * 200.0;
        let y = 200.0;
        let click_t = 200.0 + index as f64 * 200.0;
        for step in 0..8 {
            let offset = 300.0 * (1.0 - step as f64 / 7.0);
            assert_eq!(
                ist_feed_pointer(handle, x + offset, y, click_t - 200.0 + step as f64 * 25.0, 0, 0, 1),
                0
            );
        }
        assert_eq!(ist_feed_click(handle, x, y, click_t, 0, 0, 1), 0);
        assert_eq!(ist_feed_click(handle, x, y, click_t + 15.0, 1, 0, 1), 0);
    }
    let mut key_t = 1000.0;
    for _ in 0..40 {
        assert_eq!(ist_feed_key(handle, key_t, 0, 0, 1), 0);
        assert_eq!(ist_feed_input(handle, key_t + 10.0, 0, 1), 0);
        assert_eq!(ist_feed_key(handle, key_t + 15.0, 1, 0, 1), 0);
        key_t += 80.0;
    }
    for index in 0..20 {
        assert_eq!(ist_feed_scroll(handle, 0.0, 100.0, 5000.0 + index as f64 * 100.0, 1, 0), 0);
    }
    assert_eq!(ist_evaluate(handle, f64::NAN).state, 0);
    assert_eq!(ist_evaluate(handle, f64::NAN).state, 0);
    assert_eq!(ist_evaluate(handle, f64::NAN).state, 2);
    ist_destroy(handle);
}

#[test]
fn two_abi_handles_are_independent() {
    let config = skydive_config();
    let left = ist_create(&config);
    let right = ist_create(&config);
    assert!(!left.is_null() && !right.is_null());
    unsafe {
        feed_skydive_abi(left);
        feed_skydive_abi(right);
    }
    let left_verdict = ist_evaluate(left, f64::NAN);
    let right_verdict = ist_evaluate(right, f64::NAN);
    assert_eq!(left_verdict.state, 2);
    assert_eq!(right_verdict.state, 2);
    assert_close(left_verdict.score, right_verdict.score);
    assert_close(left_verdict.confidence, right_verdict.confidence);
    assert_eq!(c_str(left_verdict.signature), c_str(right_verdict.signature));
    ist_reset(left);
    assert_eq!(ist_signatures(left, ptr::null_mut(), 0), 0);
    assert_eq!(ist_signatures(right, ptr::null_mut(), 0), 2);
    let right_again = ist_evaluate(right, f64::NAN);
    assert_eq!(right_again.state, 2);
    assert_close(right_again.score, right_verdict.score);
    ist_destroy(left);
    ist_destroy(right);
}
#[test]
fn v11_feeds_reject_invalid_and_detect_gamepad_bot() {
    assert_eq!(ist_feed_button(ptr::null_mut(), 0.0, 0, 0, 1), 2);
    assert_eq!(ist_feed_axis(ptr::null_mut(), 0.0, 0, 0.0, 1), 2);
    assert_eq!(ist_feed_discrete(ptr::null_mut(), 0.0, 0, 1), 2);
    let config = ist_config {
        max_age_ms: 15000.0,
        confirmations: 1,
        decisive_signatures: 0,
    };
    let handle = ist_create(&config);
    assert!(!handle.is_null());
    assert_eq!(ist_feed_button(handle, 10.0, 0, 256, 1), 1);
    assert_eq!(ist_feed_axis(handle, 20.0, 9, 0.5, 1), 1);
    assert_eq!(ist_feed_axis(handle, 30.0, 0, f64::NAN, 1), 1);
    assert_eq!(ist_feed_discrete(handle, 40.0, 16, 1), 1);
    for index in 0..30 {
        let down_t = 1000.0 + index as f64 * 150.0;
        assert_eq!(ist_feed_button(handle, down_t, 0, 0, 1), 0);
        assert_eq!(ist_feed_button(handle, down_t + 3.0, 1, 0, 1), 0);
    }
    for index in 0..200 {
        assert_eq!(
            ist_feed_axis(handle, 1000.0 + index as f64 * 16.0, 0, index as f64 * 0.01, 1),
            0
        );
    }
    let verdict = ist_evaluate(handle, 6000.0);
    assert_eq!(verdict.state, 2);
    assert_close(verdict.score, 0.7142857142857143);
    let signature = c_str(verdict.signature);
    assert_eq!(signature, "headless-input-agent");
    ist_destroy(handle);
}
#[test]
fn v12_antitamper_and_max_mode() {
    assert_eq!(ist_feed_challenge(ptr::null_mut(), 0.0, 0, 1), 2);
    assert_eq!(ist_stream_hash(ptr::null_mut()), 0);
    assert_eq!(ist_set_max_mode(ptr::null_mut(), 1, 1), 0);
    assert_eq!(ist_debug_report(ptr::null_mut(), ptr::null_mut(), 0), -1);
    let config = ist_config {
        max_age_ms: 15000.0,
        confirmations: 1,
        decisive_signatures: 0,
    };
    let handle = ist_create(&config);
    assert!(!handle.is_null());
    assert_eq!(ist_set_max_mode(handle, 1, 0), 0);
    assert_eq!(ist_set_max_mode(handle, 1, 1), 1);
    assert_eq!(ist_feed_challenge(handle, 5000.0, 16, 1), 1);
    assert_eq!(ist_feed_challenge(handle, 1000.0, 0, 1), 0);
    assert_eq!(ist_feed_key_exact(handle, 1100.0, 0, 42, 0, 1, 0), 0);
    assert_eq!(ist_feed_key_exact(handle, 1200.0, 0, 999, 7, 1, 1), 0);
    let hash_a = ist_stream_hash(handle);
    assert_ne!(hash_a, 0);
    let mut buffer = vec![0u8; 65536];
    let needed = ist_debug_report(handle, buffer.as_mut_ptr() as *mut c_char, buffer.len() as i32);
    assert!(needed > 0);
    let text = std::str::from_utf8(&buffer[..needed as usize]).expect("utf8");
    assert!(text.contains("\"maxMode\":true"));
    assert!(text.contains("\"key\":42"));
    assert!(!text.contains("\"key\":999"));
    assert_eq!(ist_stream_hash(handle), hash_a);
    ist_destroy(handle);
}
