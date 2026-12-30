//! ABI C estable (v1) — frontera común de spec/include/isthatanai.h.
//!
//! - Handle opaco: cada instancia envuelve su propio Detector (sin estado global).
//! - Sin memoria que el llamador deba liberar: los buffers de salida son suyos
//!   y los ids/versión apuntan a cadenas estáticas de solo lectura.
//! - Las entradas inválidas se rechazan con códigos; nunca se entra en pánico.

#![allow(non_camel_case_types)]

use std::ffi::CStr;
use std::os::raw::c_char;

use crate::{Config, Detector, Signature};

const IST_OK: i32 = 0;
const IST_REJECTED: i32 = 1;
const IST_INVALID_HANDLE: i32 = 2;
const IST_STATE_MEASURING: i32 = 0;
const IST_STATE_HUMAN: i32 = 1;
const IST_STATE_AI: i32 = 2;

static VERSION: &CStr = c"0.1.0";
static ID_SKYDIVE: &CStr = c"openai-skydive";
static ID_OS: &CStr = c"os-computer-use";
static ID_CDP: &CStr = c"cdp-automation";
static ID_CLOUD: &CStr = c"cloud-browser-agent";
static ID_LLM: &CStr = c"llm-text-agent";
static ID_HEADLESS: &CStr = c"headless-input-agent";
static ID_CHALLENGE: &CStr = c"challenge-evader";
static ID_REPLAY: &CStr = c"replay-attack";
static EMPTY_CSTR: &CStr = c"";

/// Configuración opcional de la ABI; espejo de ist_config.
#[repr(C)]
#[derive(Debug, Clone, Copy)]
pub struct ist_config {
    pub max_age_ms: f64,
    pub confirmations: i32,
    pub decisive_signatures: i32,
}

/// Firma de agente expuesta por la ABI; espejo de ist_signature.
#[repr(C)]
#[derive(Debug, Clone, Copy)]
pub struct ist_signature {
    pub id: *const c_char,
    pub risk: f64,
    pub confidence: f64,
}

/// Resultado de una evaluación; espejo de ist_verdict.
#[repr(C)]
#[derive(Debug, Clone, Copy)]
pub struct ist_verdict {
    pub state: i32,
    pub score: f64,
    pub confidence: f64,
    pub span_ms: f64,
    pub signature: *const c_char,
    pub signature_risk: f64,
    pub signature_count: i32,
    pub rejected: u64,
}

/// Handle opaco: Detector + firmas de la última evaluación.
#[repr(C)]
pub struct ist_handle {
    detector: Detector,
    last_signatures: Vec<Signature>,
    debug_buffer: Vec<u8>,
}

fn signature_id_ptr(id: &str) -> *const c_char {
    let value: &'static CStr = match id {
        "openai-skydive" => ID_SKYDIVE,
        "os-computer-use" => ID_OS,
        "cdp-automation" => ID_CDP,
        "cloud-browser-agent" => ID_CLOUD,
        "llm-text-agent" => ID_LLM,
        "headless-input-agent" => ID_HEADLESS,
        "challenge-evader" => ID_CHALLENGE,
        "replay-attack" => ID_REPLAY,
        _ => EMPTY_CSTR,
    };
    value.as_ptr()
}

fn state_code(state: &str) -> i32 {
    match state {
        "human" => IST_STATE_HUMAN,
        "ai" => IST_STATE_AI,
        _ => IST_STATE_MEASURING,
    }
}

fn empty_verdict() -> ist_verdict {
    ist_verdict {
        state: IST_STATE_MEASURING,
        score: 0.0,
        confidence: 0.0,
        span_ms: 0.0,
        signature: std::ptr::null(),
        signature_risk: 0.0,
        signature_count: 0,
        rejected: 0,
    }
}

/// Crea un handle nuevo; NULL usa la configuración por defecto.
#[no_mangle]
pub extern "C" fn ist_create(config: *const ist_config) -> *mut ist_handle {
    let config_rust = if config.is_null() {
        Config::default()
    } else {
        // SAFETY: el llamador garantiza un puntero válido o NULL; solo leemos.
        let raw = unsafe { *config };
        let confirmations = if raw.confirmations == 0 {
            3.0
        } else {
            raw.confirmations as f64
        };
        Config {
            max_age_ms: raw.max_age_ms,
            confirmations,
            decisive_signatures: raw.decisive_signatures != 0,
            max_mode: false,
            max_mode_ethics_ack: false,
        }
    };
    let handle = Box::new(ist_handle {
        detector: Detector::new(config_rust),
        last_signatures: Vec::new(),
        debug_buffer: Vec::new(),
    });
    Box::into_raw(handle)
}

/// Libera un handle creado por ist_create; NULL es seguro.
#[no_mangle]
pub extern "C" fn ist_destroy(handle: *mut ist_handle) {
    if handle.is_null() {
        return;
    }
    // SAFETY: handle proviene de Box::into_raw en ist_create y no se usará después.
    let _ = unsafe { Box::from_raw(handle) };
}

/// Reinicia el estado y las firmas del handle; NULL es seguro.
#[no_mangle]
pub extern "C" fn ist_reset(handle: *mut ist_handle) {
    if handle.is_null() {
        return;
    }
    // SAFETY: handle no nulo creado por ist_create.
    let handle = unsafe { &mut *handle };
    handle.detector.reset();
    handle.last_signatures.clear();
}

/// Ingesta de puntero. Devuelve IST_OK, IST_REJECTED o IST_INVALID_HANDLE.
#[no_mangle]
pub extern "C" fn ist_feed_pointer(
    handle: *mut ist_handle,
    x: f64,
    y: f64,
    t: f64,
    kind: i32,
    pointer_type: i32,
    trusted: i32,
) -> i32 {
    if handle.is_null() {
        return IST_INVALID_HANDLE;
    }
    // SAFETY: handle no nulo creado por ist_create.
    let handle = unsafe { &mut *handle };
    let before = handle.detector.rejected_count();
    handle.detector.feed_pointer(x, y, t, kind, pointer_type, trusted);
    if handle.detector.rejected_count() > before {
        IST_REJECTED
    } else {
        IST_OK
    }
}

/// Ingesta de clic. Devuelve IST_OK, IST_REJECTED o IST_INVALID_HANDLE.
#[no_mangle]
pub extern "C" fn ist_feed_click(
    handle: *mut ist_handle,
    x: f64,
    y: f64,
    t: f64,
    kind: i32,
    button: i32,
    trusted: i32,
) -> i32 {
    if handle.is_null() {
        return IST_INVALID_HANDLE;
    }
    // SAFETY: handle no nulo creado por ist_create.
    let handle = unsafe { &mut *handle };
    let before = handle.detector.rejected_count();
    handle.detector.feed_click(x, y, t, kind, button, trusted);
    if handle.detector.rejected_count() > before {
        IST_REJECTED
    } else {
        IST_OK
    }
}

/// Ingesta de tecla. Devuelve IST_OK, IST_REJECTED o IST_INVALID_HANDLE.
#[no_mangle]
pub extern "C" fn ist_feed_key(
    handle: *mut ist_handle,
    t: f64,
    kind: i32,
    category: i32,
    trusted: i32,
) -> i32 {
    if handle.is_null() {
        return IST_INVALID_HANDLE;
    }
    // SAFETY: handle no nulo creado por ist_create.
    let handle = unsafe { &mut *handle };
    let before = handle.detector.rejected_count();
    handle.detector.feed_key(t, kind, category, trusted);
    if handle.detector.rejected_count() > before {
        IST_REJECTED
    } else {
        IST_OK
    }
}

/// Ingesta de scroll. Devuelve IST_OK, IST_REJECTED o IST_INVALID_HANDLE.
#[no_mangle]
pub extern "C" fn ist_feed_scroll(
    handle: *mut ist_handle,
    dx: f64,
    dy: f64,
    t: f64,
    trusted: i32,
    source: i32,
) -> i32 {
    if handle.is_null() {
        return IST_INVALID_HANDLE;
    }
    // SAFETY: handle no nulo creado por ist_create.
    let handle = unsafe { &mut *handle };
    let before = handle.detector.rejected_count();
    handle.detector.feed_scroll(dx, dy, t, trusted, source);
    if handle.detector.rejected_count() > before {
        IST_REJECTED
    } else {
        IST_OK
    }
}

/// Ingesta de input. Devuelve IST_OK, IST_REJECTED o IST_INVALID_HANDLE.
#[no_mangle]
pub extern "C" fn ist_feed_input(
    handle: *mut ist_handle,
    t: f64,
    input_type: i32,
    trusted: i32,
) -> i32 {
    if handle.is_null() {
        return IST_INVALID_HANDLE;
    }
    // SAFETY: handle no nulo creado por ist_create.
    let handle = unsafe { &mut *handle };
    let before = handle.detector.rejected_count();
    handle.detector.feed_input(t, input_type, trusted);
    if handle.detector.rejected_count() > before {
        IST_REJECTED
    } else {
        IST_OK
    }
}

/// v1.1: ingesta de botón. Devuelve IST_OK, IST_REJECTED o IST_INVALID_HANDLE.
#[no_mangle]
pub extern "C" fn ist_feed_button(
    handle: *mut ist_handle,
    t: f64,
    kind: i32,
    button: i32,
    trusted: i32,
) -> i32 {
    if handle.is_null() {
        return IST_INVALID_HANDLE;
    }
    // SAFETY: handle no nulo creado por ist_create.
    let handle = unsafe { &mut *handle };
    let before = handle.detector.rejected_count();
    handle.detector.feed_button(t, kind, button, trusted);
    if handle.detector.rejected_count() > before {
        IST_REJECTED
    } else {
        IST_OK
    }
}

/// v1.1: ingesta de eje. Devuelve IST_OK, IST_REJECTED o IST_INVALID_HANDLE.
#[no_mangle]
pub extern "C" fn ist_feed_axis(
    handle: *mut ist_handle,
    t: f64,
    axis: i32,
    value: f64,
    trusted: i32,
) -> i32 {
    if handle.is_null() {
        return IST_INVALID_HANDLE;
    }
    // SAFETY: handle no nulo creado por ist_create.
    let handle = unsafe { &mut *handle };
    let before = handle.detector.rejected_count();
    handle.detector.feed_axis(t, axis, value, trusted);
    if handle.detector.rejected_count() > before {
        IST_REJECTED
    } else {
        IST_OK
    }
}

/// v1.1: ingesta de discreto. Devuelve IST_OK, IST_REJECTED o IST_INVALID_HANDLE.
#[no_mangle]
pub extern "C" fn ist_feed_discrete(
    handle: *mut ist_handle,
    t: f64,
    category: i32,
    trusted: i32,
) -> i32 {
    if handle.is_null() {
        return IST_INVALID_HANDLE;
    }
    // SAFETY: handle no nulo creado por ist_create.
    let handle = unsafe { &mut *handle };
    let before = handle.detector.rejected_count();
    handle.detector.feed_discrete(t, category, trusted);
    if handle.detector.rejected_count() > before {
        IST_REJECTED
    } else {
        IST_OK
    }
}
/// v1.2: ingesta de desafío. Devuelve IST_OK, IST_REJECTED o IST_INVALID_HANDLE.
#[no_mangle]
pub extern "C" fn ist_feed_challenge(
    handle: *mut ist_handle,
    t: f64,
    category: i32,
    trusted: i32,
) -> i32 {
    if handle.is_null() {
        return IST_INVALID_HANDLE;
    }
    // SAFETY: handle no nulo creado por ist_create.
    let handle = unsafe { &mut *handle };
    let before = handle.detector.rejected_count();
    handle.detector.feed_challenge(t, category, trusted);
    if handle.detector.rejected_count() > before {
        IST_REJECTED
    } else {
        IST_OK
    }
}

/// MAX MODE: tecla exacta (id opaco). sensitive!=0 descarta la identidad.
#[no_mangle]
pub extern "C" fn ist_feed_key_exact(
    handle: *mut ist_handle,
    t: f64,
    kind: i32,
    key_id: i32,
    category: i32,
    trusted: i32,
    sensitive: i32,
) -> i32 {
    if handle.is_null() {
        return IST_INVALID_HANDLE;
    }
    // SAFETY: handle no nulo creado por ist_create.
    let handle = unsafe { &mut *handle };
    let before = handle.detector.rejected_count();
    handle
        .detector
        .feed_key_exact(t, kind, key_id, category, trusted, sensitive != 0);
    if handle.detector.rejected_count() > before {
        IST_REJECTED
    } else {
        IST_OK
    }
}

/// MAX MODE: clic exacto salvo muestra sensible.
#[no_mangle]
pub extern "C" fn ist_feed_click_exact(
    handle: *mut ist_handle,
    x: f64,
    y: f64,
    t: f64,
    kind: i32,
    button: i32,
    trusted: i32,
    sensitive: i32,
) -> i32 {
    if handle.is_null() {
        return IST_INVALID_HANDLE;
    }
    // SAFETY: handle no nulo creado por ist_create.
    let handle = unsafe { &mut *handle };
    let before = handle.detector.rejected_count();
    handle
        .detector
        .feed_click_exact(x, y, t, kind, button, trusted, sensitive != 0);
    if handle.detector.rejected_count() > before {
        IST_REJECTED
    } else {
        IST_OK
    }
}

/// v1.2: hash de cadena del stream (0 si handle NULL).
#[no_mangle]
pub extern "C" fn ist_stream_hash(handle: *const ist_handle) -> u64 {
    if handle.is_null() {
        return 0;
    }
    // SAFETY: handle no nulo creado por ist_create.
    let handle = unsafe { &*handle };
    handle.detector.stream_hash()
}

/// MAX MODE: activa solo con acknowledge != 0. Devuelve 1 si se aplicó.
#[no_mangle]
pub extern "C" fn ist_set_max_mode(handle: *mut ist_handle, enabled: i32, acknowledge: i32) -> i32 {
    if handle.is_null() {
        return 0;
    }
    // SAFETY: handle no nulo creado por ist_create.
    let handle = unsafe { &mut *handle };
    if handle.detector.set_max_mode(enabled != 0, acknowledge != 0) {
        1
    } else {
        0
    }
}

/// MAX MODE: informe JSON en el buffer del llamador (válido hasta la
/// siguiente llamada sobre este handle). Devuelve la longitud necesaria
/// sin el terminador, o -1 si el handle es NULL.
#[no_mangle]
pub extern "C" fn ist_debug_report(handle: *mut ist_handle, out: *mut c_char, capacity: i32) -> i32 {
    if handle.is_null() {
        return -1;
    }
    // SAFETY: handle no nulo creado por ist_create.
    let handle = unsafe { &mut *handle };
    let report = handle.detector.debug_report();
    handle.debug_buffer = report.into_bytes();
    let needed = handle.debug_buffer.len() as i32;
    if !out.is_null() && capacity > 0 {
        let copied = std::cmp::min(needed, capacity - 1) as usize;
        // SAFETY: out/capacity los garantiza el llamador.
        unsafe {
            std::ptr::copy_nonoverlapping(handle.debug_buffer.as_ptr(), out as *mut u8, copied);
            *out.add(copied) = 0;
        }
    }
    needed
}
/// Evalúa el handle. now no finito usa el último timestamp conocido.
/// Un handle NULL devuelve un veredicto fail-closed (measuring).
#[no_mangle]
pub extern "C" fn ist_evaluate(handle: *mut ist_handle, now: f64) -> ist_verdict {
    if handle.is_null() {
        return empty_verdict();
    }
    // SAFETY: handle no nulo creado por ist_create.
    let handle = unsafe { &mut *handle };
    let verdict = handle.detector.evaluate(Some(now));
    handle.last_signatures = verdict.signatures.clone();
    let signature = match verdict.signature {
        Some(id) => signature_id_ptr(id),
        None => std::ptr::null(),
    };
    ist_verdict {
        state: state_code(verdict.state),
        score: verdict.score,
        confidence: verdict.confidence,
        span_ms: verdict.span_ms,
        signature,
        signature_risk: verdict.signature_risk,
        signature_count: verdict.signatures.len() as i32,
        rejected: verdict.rejected,
    }
}

/// Copia hasta capacity firmas de la última evaluación, ordenadas por riesgo.
/// Devuelve el total disponible o -1 si el handle es NULL.
#[no_mangle]
pub extern "C" fn ist_signatures(
    handle: *mut ist_handle,
    out: *mut ist_signature,
    capacity: i32,
) -> i32 {
    if handle.is_null() {
        return -1;
    }
    // SAFETY: handle no nulo creado por ist_create.
    let handle = unsafe { &*handle };
    let total = handle.last_signatures.len() as i32;
    if out.is_null() || capacity <= 0 {
        return total;
    }
    let count = std::cmp::min(capacity as usize, handle.last_signatures.len());
    for (index, signature) in handle.last_signatures.iter().take(count).enumerate() {
        let item = ist_signature {
            id: signature_id_ptr(signature.id),
            risk: signature.risk,
            confidence: signature.confidence,
        };
        // SAFETY: el llamador reserva al menos capacity entradas en out.
        unsafe {
            std::ptr::write(out.add(index), item);
        }
    }
    total
}

/// Versión de la ABI C; debe coincidir con ISTHATANAI_ABI_VERSION.
#[no_mangle]
pub extern "C" fn ist_abi_version() -> u32 {
    1
}

/// Versión de la librería en memoria estática de solo lectura.
#[no_mangle]
pub extern "C" fn ist_version() -> *const c_char {
    VERSION.as_ptr()
}
