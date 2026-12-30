//! is-that-an-ai native â€” nÃºcleo de detecciÃ³n en Rust (solo std).
//!
//! Reproduce exactamente spec/SPEC.md y la implementaciÃ³n de referencia
//! packages/python/isthatanai/detector.py.
//!
//! Privacidad y seguridad:
//! - Solo se ingieren nÃºmeros (coordenadas, tiempos y categorÃ­as numÃ©ricas).
//! - Nunca se lee texto, teclas concretas, tÃ­tulos de ventana ni rutas.
//! - Sin red, sin disco, sin aleatoriedad y sin reloj del sistema.
//! - Los buffers estÃ¡n acotados y descartan la muestra mÃ¡s antigua.
//! - Fail closed: sin evidencia suficiente el estado es siempre measuring.

use std::cmp::Ordering;
use std::collections::VecDeque;

pub mod abi;

const MAX_AGE_MS: f64 = 15000.0;
const DEFAULT_CONFIRMATIONS: f64 = 3.0;
const HUMAN_MAX: f64 = 0.22;
const AI_MIN: f64 = 0.45;
const EVIDENCE_MIN: f64 = 0.35;
const HUMAN_EVIDENCE_MIN: f64 = 0.50;
const HUMAN_SPAN_MS: f64 = 1500.0;
const DECISIVE: f64 = 0.80;
const STRONG: f64 = 0.60;
const CAP_POINTER: usize = 4096;
const CAP_EVENT: usize = 2048;
const PRIMARY: i32 = 0;
const MAX_HOLD_MS: f64 = 10000.0;

const MEASURING: &str = "measuring";
const HUMAN: &str = "human";
const AI: &str = "ai";

const BUF_POINTS: usize = 0;
const BUF_CLICKS: usize = 1;
const BUF_KEYS: usize = 2;
const BUF_SCROLLS: usize = 3;
const BUF_INPUTS: usize = 4;
const BUF_BUTTONS: usize = 5;
const BUF_AXES: usize = 6;
const BUF_DISCRETES: usize = 7;
const BUF_CHALLENGES: usize = 8;
const CAP_POINTER_MAX: usize = 16384;
const CAP_EVENT_MAX: usize = 8192;
const FNV_OFFSET: u64 = 14695981039346656037;
const FNV_PRIME: u64 = 1099511628211;
const REPLAY_WINDOW: usize = 32;
const FINGERPRINT_CAP: usize = 1024;
const FEEDLOG_CAP: usize = 8192;

/// ConfiguraciÃ³n del detector. Los valores se acotan en Detector::new:
/// max_age_ms a 1000..120000 (no finito -> 15000) y confirmations a 1..10
/// (no finito -> 3). decisive_signatures es opt-in explÃ­cito.
#[derive(Debug, Clone, Copy)]
pub struct Config {
    pub max_age_ms: f64,
    pub confirmations: f64,
    pub decisive_signatures: bool,
    /// MAX MODE (diagnÃ³stico extremo). Requiere max_mode_ethics_ack.
    pub max_mode: bool,
    /// Reconocimiento Ã©tico para MAX MODE (doble opt-in).
    pub max_mode_ethics_ack: bool,
}

impl Default for Config {
    fn default() -> Self {
        Self {
            max_age_ms: MAX_AGE_MS,
            confirmations: DEFAULT_CONFIRMATIONS,
            decisive_signatures: false,
            max_mode: false,
            max_mode_ethics_ack: false,
        }
    }
}

impl Config {
    pub fn new() -> Self {
        Self::default()
    }
}

/// Muestra de puntero almacenada (solo nÃºmeros, nunca contenido).
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Pointer {
    pub x: f64,
    pub y: f64,
    pub t: f64,
    pub kind: i32,
    pub pointer_type: i32,
    pub trusted: i32,
}

/// Muestra de clic almacenada (solo nÃºmeros, nunca contenido).
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Click {
    pub x: f64,
    pub y: f64,
    pub t: f64,
    pub kind: i32,
    pub button: i32,
    pub trusted: i32,
}

#[derive(Debug, Clone, Copy, PartialEq)]
struct Key {
    t: f64,
    kind: i32,
    category: i32,
    trusted: i32,
}

#[derive(Debug, Clone, Copy, PartialEq)]
struct Scroll {
    dx: f64,
    dy: f64,
    t: f64,
    trusted: i32,
    source: i32,
}

#[derive(Debug, Clone, Copy, PartialEq)]
struct Input {
    t: f64,
    input_type: i32,
    trusted: i32,
}

/// Muestra de botÃ³n discreto (v1.1): mando, interruptor, pedal, sensor.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Button {
    pub t: f64,
    pub kind: i32,
    pub button: i32,
    pub trusted: i32,
}

/// Muestra analÃ³gica (v1.1): stick, dial, mirada, sensor continuo.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Axis {
    pub t: f64,
    pub axis: i32,
    pub value: f64,
    pub trusted: i32,
}

/// Suceso categÃ³rico sin posiciÃ³n (v1.1): CLI, sesiÃ³n, sensor.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Discrete {
    pub t: f64,
    pub category: i32,
    pub trusted: i32,
}

/// EstÃ­mulo de desafÃ­o (v1.2): categorÃ­a sin contenido.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Challenge {
    pub t: f64,
    pub category: i32,
    pub trusted: i32,
}

/// MAX MODE: identidad exacta de tecla (id opaco, nunca el carÃ¡cter).
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct ExactKey {
    pub t: f64,
    pub kind: i32,
    pub key_id: i32,
    pub trusted: i32,
}

/// MAX MODE: clic exacto con coordenadas completas.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct ExactClick {
    pub x: f64,
    pub y: f64,
    pub t: f64,
    pub kind: i32,
    pub button: i32,
    pub trusted: i32,
}

/// Firma de agente detectada; id en memoria estÃ¡tica.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Signature {
    pub id: &'static str,
    pub risk: f64,
    pub confidence: f64,
}

/// Resultado de una evaluaciÃ³n.
#[derive(Debug, Clone)]
pub struct Verdict {
    pub state: &'static str,
    pub score: f64,
    pub confidence: f64,
    pub span_ms: f64,
    pub signature: Option<&'static str>,
    pub signature_risk: f64,
    pub signatures: Vec<Signature>,
    pub rejected: u64,
}

/// Detector nativo con buffers acotados y validaciÃ³n fail-closed.
pub struct Detector {
    max_age_ms: i64,
    confirmations: i64,
    decisive_signatures: bool,
    points: VecDeque<Pointer>,
    clicks: VecDeque<Click>,
    keys: VecDeque<Key>,
    scrolls: VecDeque<Scroll>,
    inputs: VecDeque<Input>,
    buttons: VecDeque<Button>,
    axes: VecDeque<Axis>,
    discretes: VecDeque<Discrete>,
    challenges: VecDeque<Challenge>,
    exact_keys: VecDeque<ExactKey>,
    exact_clicks: VecDeque<ExactClick>,
    feed_log: VecDeque<(u64, usize, f64)>,
    audit: Vec<&'static str>,
    fingerprints: std::collections::HashSet<u64>,
    fp_order: VecDeque<u64>,
    window_hash: u64,
    window_count: usize,
    window_first: Option<Vec<i64>>,
    window_varied: bool,
    replay_suspected: bool,
    seen_buffers: [bool; 9],
    pending_dt_ms: i64,
    seq: u64,
    sensitive_omitted: u64,
    stream_hash: u64,
    max_mode: bool,
    last_time: f64,
    last_by_buffer: [f64; 9],
    accepted: u64,
    rejected: u64,
    rollbacks: u64,
    integrity_failed: bool,
    ai_counter: i64,
    human_counter: i64,
    state: &'static str,
}

fn fnv_update(mut hash: u64, ints: &[i64]) -> u64 {
    for number in ints {
        let bits = *number as u64;
        for shift in 0..8 {
            hash ^= (bits >> (8 * shift)) & 0xff;
            hash = hash.wrapping_mul(FNV_PRIME);
        }
    }
    hash
}

fn round100(value: f64) -> i64 {
    (value * 100.0 + 0.5).floor() as i64
}

fn round1000(value: f64) -> i64 {
    (value * 1000.0 + 0.5).floor() as i64
}

fn quantized_pointer(item: &Pointer) -> Vec<i64> {
    vec![0, round100(item.x), round100(item.y), i64::from(item.kind), i64::from(item.pointer_type)]
}

fn quantized_click(item: &Click) -> Vec<i64> {
    vec![1, round100(item.x), round100(item.y), i64::from(item.kind), i64::from(item.button)]
}

fn quantized_key(item: &Key) -> Vec<i64> {
    vec![2, i64::from(item.kind), i64::from(item.category)]
}

fn quantized_scroll(item: &Scroll) -> Vec<i64> {
    vec![3, round100(item.dx), round100(item.dy), i64::from(item.source)]
}

fn quantized_input(item: &Input) -> Vec<i64> {
    vec![4, i64::from(item.input_type)]
}

fn quantized_button(item: &Button) -> Vec<i64> {
    vec![5, i64::from(item.kind), i64::from(item.button)]
}

fn quantized_axis(item: &Axis) -> Vec<i64> {
    vec![6, i64::from(item.axis), round1000(item.value)]
}

fn quantized_discrete(item: &Discrete) -> Vec<i64> {
    vec![7, i64::from(item.category)]
}

fn quantized_challenge(item: &Challenge) -> Vec<i64> {
    vec![8, i64::from(item.category)]
}
fn normalize_trusted(value: i32) -> i32 {
    if value != 0 {
        1
    } else {
        0
    }
}

impl Default for Detector {
    fn default() -> Self {
        Self::new(Config::default())
    }
}

impl Detector {
    /// Crea un detector nuevo aplicando los acotes de configuraciÃ³n.
    pub fn new(config: Config) -> Self {
        let max_age_ms = if config.max_age_ms.is_finite() {
            clamp(config.max_age_ms, 1000.0, 120000.0) as i64
        } else {
            MAX_AGE_MS as i64
        };
        let confirmations = if config.confirmations.is_finite() {
            clamp(config.confirmations, 1.0, 10.0) as i64
        } else {
            DEFAULT_CONFIRMATIONS as i64
        };
        let mut detector = Self {
            max_age_ms,
            confirmations,
            decisive_signatures: config.decisive_signatures,
            points: VecDeque::new(),
            clicks: VecDeque::new(),
            keys: VecDeque::new(),
            scrolls: VecDeque::new(),
            inputs: VecDeque::new(),
            buttons: VecDeque::new(),
            axes: VecDeque::new(),
            discretes: VecDeque::new(),
            challenges: VecDeque::new(),
            exact_keys: VecDeque::new(),
            exact_clicks: VecDeque::new(),
            feed_log: VecDeque::new(),
            audit: Vec::new(),
            fingerprints: std::collections::HashSet::new(),
            fp_order: VecDeque::new(),
            window_hash: FNV_OFFSET,
            window_count: 0,
            window_first: None,
            window_varied: false,
            replay_suspected: false,
            seen_buffers: [false; 9],
            pending_dt_ms: 0,
            seq: 0,
            sensitive_omitted: 0,
            stream_hash: FNV_OFFSET,
            max_mode: config.max_mode && config.max_mode_ethics_ack,
            last_time: 0.0,
            last_by_buffer: [0.0; 9],
            accepted: 0,
            rejected: 0,
            rollbacks: 0,
            integrity_failed: false,
            ai_counter: 0,
            human_counter: 0,
            state: MEASURING,
        };
        if config.max_mode && config.max_mode_ethics_ack {
            detector.audit_event("max_mode_enabled");
        } else if config.max_mode {
            detector.audit_event("max_mode_denied");
        }
        detector
    }

    fn audit_event(&mut self, name: &'static str) {
        self.audit.push(name);
        if self.audit.len() > 1024 {
            self.audit.remove(0);
        }
    }

    /// MAX MODE exige reconocimiento explÃ­cito (seguridad Ã©tica mÃ­nima).
    pub fn set_max_mode(&mut self, enabled: bool, ack: bool) -> bool {
        if enabled && !ack {
            self.audit_event("max_mode_denied");
            return false;
        }
        self.max_mode = enabled;
        self.audit_event(if enabled {
            "max_mode_enabled"
        } else {
            "max_mode_disabled"
        });
        true
    }

    pub fn max_mode(&self) -> bool {
        self.max_mode
    }

    pub fn replay_suspected(&self) -> bool {
        self.replay_suspected
    }

    /// Hash de cadena FNV-1a del stream aceptado (v1.2).
    pub fn stream_hash(&self) -> u64 {
        self.stream_hash
    }    /// MAX MODE: informe de diagnÃ³stico JSON (solo nÃºmeros e ids opacos).
    /// Cada llamada queda auditada. Sin MAX MODE, exactKeys/exactClicks van
    /// vacÃ­os y no hay registro de orden.
    pub fn debug_report(&mut self) -> String {
        self.audit_event("report_exported");
        let (metrics, _volume) = self.metrics();
        let signal_sets: [(&str, &[(&str, f64)]); 8] = [
            ("mouse", &[("warp", 0.45), ("hover", 0.30), ("density", 0.25)]),
            (
                "click",
                &[("burst", 0.30), ("cadence", 0.25), ("clickHold", 0.20), ("noApproach", 0.25)],
            ),
            (
                "keyboard",
                &[
                    ("keyRhythm", 0.22),
                    ("zeroHold", 0.18),
                    ("keyHold", 0.25),
                    ("orphanText", 0.15),
                    ("paste", 0.10),
                    ("textRhythm", 0.10),
                ],
            ),
            ("scroll", &[("scrollUniformity", 1.0)]),
            ("guardrail", &[("untrusted", 1.0)]),
            (
                "discrete",
                &[
                    ("buttonRhythm", 0.35),
                    ("buttonHold", 0.20),
                    ("zeroButtonHold", 0.15),
                    ("discreteRhythm", 0.20),
                    ("discreteBurst", 0.10),
                ],
            ),
            ("analog", &[("axisUniformity", 1.0)]),
            ("challenge", &[("challengeRisk", 1.0)]),
        ];
        let mut signals_json = String::new();
        for (name, weights) in signal_sets {
            if let Some(value) = weighted(&metrics, weights) {
                if !signals_json.is_empty() {
                    signals_json.push(',');
                }
                signals_json.push_str(&format!("\"{name}\":{value}"));
            }
        }

        let mut max_run = 0usize;
        let mut run = 0usize;
        let mut previous: Option<usize> = None;
        for (_, buffer, _) in self.feed_log.iter() {
            if previous == Some(*buffer) {
                run += 1;
            } else {
                previous = Some(*buffer);
                run = 1;
            }
            max_run = max_run.max(run);
        }

        let mut times: Vec<f64> = Vec::new();
        times.extend(self.points.iter().map(|i| i.t));
        times.extend(self.clicks.iter().map(|i| i.t));
        times.extend(self.keys.iter().map(|i| i.t));
        times.extend(self.scrolls.iter().map(|i| i.t));
        times.extend(self.inputs.iter().map(|i| i.t));
        times.extend(self.buttons.iter().map(|i| i.t));
        times.extend(self.axes.iter().map(|i| i.t));
        times.extend(self.discretes.iter().map(|i| i.t));
        times.extend(self.challenges.iter().map(|i| i.t));
        let quantized_share = if times.is_empty() {
            0.0
        } else {
            times
                .iter()
                .filter(|t| ((**t + 0.5).floor() as i64) % 4 == 0)
                .count() as f64
                / times.len() as f64
        };

        let mut responses: Vec<f64> = Vec::new();
        responses.extend(self.buttons.iter().filter(|i| i.kind == 0).map(|i| i.t));
        responses.extend(
            self.clicks
                .iter()
                .filter(|i| i.kind == 0 && i.button == PRIMARY)
                .map(|i| i.t),
        );
        responses.extend(self.keys.iter().filter(|i| i.kind == 0).map(|i| i.t));
        responses.sort_by(|x, y| cmp_num(*x, *y));
        let mut sorted_challenges: Vec<Challenge> = self.challenges.iter().copied().collect();
        sorted_challenges.sort_by(|x, y| cmp_num(x.t, y.t));
        let pairing = challenge_pairing(&sorted_challenges, &responses);
        let mut challenges_json = String::new();
        for (start, rt) in &pairing {
            if !challenges_json.is_empty() {
                challenges_json.push(',');
            }
            match rt {
                Some(value) => challenges_json.push_str(&format!("{{\"t\":{start},\"rt\":{value}}}")),
                None => challenges_json.push_str(&format!("{{\"t\":{start},\"rt\":null}}")),
            }
        }

        let mut audit_json = String::new();
        for name in &self.audit {
            if !audit_json.is_empty() {
                audit_json.push(',');
            }
            audit_json.push_str(&format!("\"{name}\""));
        }

        let (mut exact_keys_json, mut exact_clicks_json) = (String::new(), String::new());
        if self.max_mode {
            for item in self.exact_keys.iter() {
                if !exact_keys_json.is_empty() {
                    exact_keys_json.push(',');
                }
                exact_keys_json.push_str(&format!(
                    "{{\"t\":{},\"kind\":{},\"key\":{}}}",
                    item.t, item.kind, item.key_id
                ));
            }
            for item in self.exact_clicks.iter() {
                if !exact_clicks_json.is_empty() {
                    exact_clicks_json.push(',');
                }
                exact_clicks_json.push_str(&format!(
                    "{{\"x\":{},\"y\":{},\"t\":{},\"kind\":{},\"button\":{}}}",
                    item.x, item.y, item.t, item.kind, item.button
                ));
            }
        }

        let bool_text = |value: bool| if value { "true" } else { "false" };
        format!(
            "{{\"maxMode\":{},\"ethicsAck\":{},\"streamHash\":{},\"replaySuspected\":{},\"fingerprints\":{},\"feedLog\":{},\"maxFeedRun\":{},\"quantizedShare4ms\":{},\"sensitiveOmitted\":{},\"buffers\":{{\"points\":{},\"clicks\":{},\"keys\":{},\"scrolls\":{},\"inputs\":{},\"buttons\":{},\"axes\":{},\"discretes\":{},\"challenges\":{}}},\"metrics\":{},\"signals\":{{{}}},\"challenges\":[{}],\"audit\":[{}],\"exactKeys\":[{}],\"exactClicks\":[{}]}}",
            bool_text(self.max_mode),
            bool_text(self.max_mode),
            self.stream_hash,
            bool_text(self.replay_suspected),
            self.fingerprints.len(),
            self.feed_log.len(),
            max_run,
            quantized_share,
            self.sensitive_omitted,
            self.points.len(),
            self.clicks.len(),
            self.keys.len(),
            self.scrolls.len(),
            self.inputs.len(),
            self.buttons.len(),
            self.axes.len(),
            self.discretes.len(),
            self.challenges.len(),
            metrics_json(&metrics),
            signals_json,
            challenges_json,
            audit_json,
            exact_keys_json,
            exact_clicks_json,
        )
    }

    /// VacÃ­a trazas exactas y registro de orden (la auditorÃ­a queda).
    pub fn clear_max_trace(&mut self) {
        self.exact_keys.clear();
        self.exact_clicks.clear();
        self.feed_log.clear();
        self.audit_event("trace_cleared");
    }

    fn cap_for(&self, buffer: usize) -> usize {
        if self.max_mode {
            if buffer == BUF_POINTS {
                CAP_POINTER_MAX
            } else {
                CAP_EVENT_MAX
            }
        } else if buffer == BUF_POINTS {
            CAP_POINTER
        } else {
            CAP_EVENT
        }
    }

    fn after_accept(&mut self, buffer: usize, base: Vec<i64>, t: f64) {
        let mut stream_tuple = base.clone();
        stream_tuple.push((t + 0.5).floor() as i64);
        self.stream_hash = fnv_update(self.stream_hash, &stream_tuple);
        let mut window_tuple = base;
        window_tuple.push(self.pending_dt_ms);
        self.window_hash = fnv_update(self.window_hash, &window_tuple);
        match &self.window_first {
            None => self.window_first = Some(window_tuple),
            Some(first) => {
                if *first != window_tuple {
                    self.window_varied = true;
                }
            }
        }
        self.window_count += 1;
        if self.window_count == REPLAY_WINDOW {
            if self.window_varied {
                let fingerprint = self.window_hash;
                if self.fingerprints.contains(&fingerprint) {
                    self.replay_suspected = true;
                } else {
                    self.fingerprints.insert(fingerprint);
                    self.fp_order.push_back(fingerprint);
                    while self.fp_order.len() > FINGERPRINT_CAP {
                        if let Some(old) = self.fp_order.pop_front() {
                            self.fingerprints.remove(&old);
                        }
                    }
                }
            }
            self.window_hash = FNV_OFFSET;
            self.window_count = 0;
            self.window_first = None;
            self.window_varied = false;
        }
        self.seen_buffers[buffer] = true;
        if self.max_mode {
            self.feed_log.push_back((self.seq, buffer, t));
            self.seq += 1;
            while self.feed_log.len() > FEEDLOG_CAP {
                self.feed_log.pop_front();
            }
        }
    }

    pub fn max_age_ms(&self) -> i64 {
        self.max_age_ms
    }

    pub fn confirmations(&self) -> i64 {
        self.confirmations
    }

    pub fn decisive_signatures(&self) -> bool {
        self.decisive_signatures
    }

    pub fn rejected_count(&self) -> u64 {
        self.rejected
    }

    fn reject(&mut self) {
        self.rejected += 1;
    }

    /// Valida el tiempo contra el Ãºltimo del buffer y actualiza contadores.
    /// Devuelve false si la muestra se rechaza por rollback.
    fn accept_time(&mut self, buffer: usize, time: f64) -> bool {
        if time < self.last_by_buffer[buffer] - 5.0 {
            self.rollbacks += 1;
            self.reject();
            if self.rollbacks >= 3 {
                self.integrity_failed = true;
            }
            return false;
        }
        self.pending_dt_ms = if self.seen_buffers[buffer] {
            (time - self.last_by_buffer[buffer] + 0.5).floor() as i64
        } else {
            0
        };
        if time > self.last_by_buffer[buffer] {
            self.last_by_buffer[buffer] = time;
        }
        if time > self.last_time {
            self.last_time = time;
        }
        self.accepted += 1;
        true
    }

    pub fn feed_pointer(
        &mut self,
        x: f64,
        y: f64,
        t: f64,
        kind: i32,
        pointer_type: i32,
        trusted: i32,
    ) {
        if !(x.is_finite() && y.is_finite() && t.is_finite()) || t < 0.0 {
            self.reject();
            return;
        }
        if !(0..=2).contains(&kind) || !(0..=3).contains(&pointer_type) {
            self.reject();
            return;
        }
        if !self.accept_time(BUF_POINTS, t) {
            return;
        }
        self.points.push_back(Pointer {
            x,
            y,
            t,
            kind,
            pointer_type,
            trusted: normalize_trusted(trusted),
        });
        while self.points.len() > self.cap_for(BUF_POINTS) {
            self.points.pop_front();
        }
        if let Some(item) = self.points.back().copied() {
            self.after_accept(BUF_POINTS, quantized_pointer(&item), t);
        }
    }

    pub fn feed_click(
        &mut self,
        x: f64,
        y: f64,
        t: f64,
        kind: i32,
        button: i32,
        trusted: i32,
    ) {
        if !(x.is_finite() && y.is_finite() && t.is_finite()) || t < 0.0 {
            self.reject();
            return;
        }
        if !(0..=1).contains(&kind) {
            self.reject();
            return;
        }
        if !self.accept_time(BUF_CLICKS, t) {
            return;
        }
        self.clicks.push_back(Click {
            x,
            y,
            t,
            kind,
            button,
            trusted: normalize_trusted(trusted),
        });
        while self.clicks.len() > self.cap_for(BUF_CLICKS) {
            self.clicks.pop_front();
        }
        if let Some(item) = self.clicks.back().copied() {
            self.after_accept(BUF_CLICKS, quantized_click(&item), t);
        }
    }

    pub fn feed_key(&mut self, t: f64, kind: i32, category: i32, trusted: i32) {
        if !t.is_finite() || t < 0.0 || !(0..=1).contains(&kind) || !(0..=7).contains(&category) {
            self.reject();
            return;
        }
        if !self.accept_time(BUF_KEYS, t) {
            return;
        }
        self.keys.push_back(Key {
            t,
            kind,
            category,
            trusted: normalize_trusted(trusted),
        });
        while self.keys.len() > self.cap_for(BUF_KEYS) {
            self.keys.pop_front();
        }
        if let Some(item) = self.keys.back().copied() {
            self.after_accept(BUF_KEYS, quantized_key(&item), t);
        }
    }

    pub fn feed_scroll(&mut self, dx: f64, dy: f64, t: f64, trusted: i32, source: i32) {
        if !(dx.is_finite() && dy.is_finite() && t.is_finite()) || t < 0.0 || !(0..=1).contains(&source) {
            self.reject();
            return;
        }
        if !self.accept_time(BUF_SCROLLS, t) {
            return;
        }
        self.scrolls.push_back(Scroll {
            dx,
            dy,
            t,
            trusted: normalize_trusted(trusted),
            source,
        });
        while self.scrolls.len() > self.cap_for(BUF_SCROLLS) {
            self.scrolls.pop_front();
        }
        if let Some(item) = self.scrolls.back().copied() {
            self.after_accept(BUF_SCROLLS, quantized_scroll(&item), t);
        }
    }

    pub fn feed_input(&mut self, t: f64, input_type: i32, trusted: i32) {
        if !t.is_finite() || t < 0.0 || !(0..=5).contains(&input_type) {
            self.reject();
            return;
        }
        if !self.accept_time(BUF_INPUTS, t) {
            return;
        }
        self.inputs.push_back(Input {
            t,
            input_type,
            trusted: normalize_trusted(trusted),
        });
        while self.inputs.len() > self.cap_for(BUF_INPUTS) {
            self.inputs.pop_front();
        }
        if let Some(item) = self.inputs.back().copied() {
            self.after_accept(BUF_INPUTS, quantized_input(&item), t);
        }
    }
    /// v1.1: pulsaciÃ³n discreta sin ratÃ³n (mando, interruptor, pedal, sensor).
    pub fn feed_button(&mut self, t: f64, kind: i32, button: i32, trusted: i32) {
        if !t.is_finite() || t < 0.0 || !(0..=1).contains(&kind) || !(0..=255).contains(&button) {
            self.reject();
            return;
        }
        if !self.accept_time(BUF_BUTTONS, t) {
            return;
        }
        self.buttons.push_back(Button {
            t,
            kind,
            button,
            trusted: normalize_trusted(trusted),
        });
        while self.buttons.len() > self.cap_for(BUF_BUTTONS) {
            self.buttons.pop_front();
        }
        if let Some(item) = self.buttons.back().copied() {
            self.after_accept(BUF_BUTTONS, quantized_button(&item), t);
        }
    }

    /// v1.1: muestra analÃ³gica (stick, dial, mirada, sensor continuo).
    pub fn feed_axis(&mut self, t: f64, axis: i32, value: f64, trusted: i32) {
        if !t.is_finite() || !value.is_finite() || t < 0.0 || !(0..=3).contains(&axis) {
            self.reject();
            return;
        }
        if !self.accept_time(BUF_AXES, t) {
            return;
        }
        self.axes.push_back(Axis {
            t,
            axis,
            value,
            trusted: normalize_trusted(trusted),
        });
        while self.axes.len() > self.cap_for(BUF_AXES) {
            self.axes.pop_front();
        }
        if let Some(item) = self.axes.back().copied() {
            self.after_accept(BUF_AXES, quantized_axis(&item), t);
        }
    }

    /// v1.1: suceso categÃ³rico sin posiciÃ³n (CLI, sesiÃ³n, sensor).
    pub fn feed_discrete(&mut self, t: f64, category: i32, trusted: i32) {
        if !t.is_finite() || t < 0.0 || !(0..=15).contains(&category) {
            self.reject();
            return;
        }
        if !self.accept_time(BUF_DISCRETES, t) {
            return;
        }
        self.discretes.push_back(Discrete {
            t,
            category,
            trusted: normalize_trusted(trusted),
        });
        while self.discretes.len() > self.cap_for(BUF_DISCRETES) {
            self.discretes.pop_front();
        }
        if let Some(item) = self.discretes.back().copied() {
            self.after_accept(BUF_DISCRETES, quantized_discrete(&item), t);
        }
    }

/// v1.2: estÃ­mulo de desafÃ­o impredecible (categorÃ­a, sin contenido).
    pub fn feed_challenge(&mut self, t: f64, category: i32, trusted: i32) {
        if !t.is_finite() || t < 0.0 || !(0..=15).contains(&category) {
            self.reject();
            return;
        }
        if !self.accept_time(BUF_CHALLENGES, t) {
            return;
        }
        self.challenges.push_back(Challenge {
            t,
            category,
            trusted: normalize_trusted(trusted),
        });
        while self.challenges.len() > self.cap_for(BUF_CHALLENGES) {
            self.challenges.pop_front();
        }
        if let Some(item) = self.challenges.back().copied() {
            self.after_accept(BUF_CHALLENGES, quantized_challenge(&item), t);
        }
    }

    /// MAX MODE: identidad exacta de tecla (id opaco, nunca el carÃ¡cter).
    /// Alimenta el buffer numÃ©rico normal; si `sensitive`, la identidad exacta
    /// se descarta siempre (Ã©tica mÃ­nima).
    pub fn feed_key_exact(
        &mut self,
        t: f64,
        kind: i32,
        key_id: i32,
        category: i32,
        trusted: i32,
        sensitive: bool,
    ) {
        if !t.is_finite()
            || t < 0.0
            || !(0..=1).contains(&kind)
            || !(0..=1023).contains(&key_id)
            || !(0..=7).contains(&category)
        {
            self.reject();
            return;
        }
        let before = self.accepted;
        if !self.accept_time(BUF_KEYS, t) {
            return;
        }
        let sample = Key {
            t,
            kind,
            category,
            trusted: normalize_trusted(trusted),
        };
        self.keys.push_back(sample);
        while self.keys.len() > self.cap_for(BUF_KEYS) {
            self.keys.pop_front();
        }
        self.after_accept(BUF_KEYS, quantized_key(&sample), t);
        if self.accepted == before {
            return;
        }
        if sensitive {
            self.sensitive_omitted += 1;
        } else if self.max_mode {
            self.exact_keys.push_back(ExactKey {
                t,
                kind,
                key_id,
                trusted: normalize_trusted(trusted),
            });
            while self.exact_keys.len() > 8192 {
                self.exact_keys.pop_front();
            }
        }
    }

    /// MAX MODE: clic exacto (coordenadas completas) salvo muestra sensible.
    pub fn feed_click_exact(
        &mut self,
        x: f64,
        y: f64,
        t: f64,
        kind: i32,
        button: i32,
        trusted: i32,
        sensitive: bool,
    ) {
        if !x.is_finite() || !y.is_finite() || !t.is_finite() || t < 0.0 || !(0..=1).contains(&kind) {
            self.reject();
            return;
        }
        let before = self.accepted;
        if !self.accept_time(BUF_CLICKS, t) {
            return;
        }
        let sample = Click {
            x,
            y,
            t,
            kind,
            button,
            trusted: normalize_trusted(trusted),
        };
        self.clicks.push_back(sample);
        while self.clicks.len() > self.cap_for(BUF_CLICKS) {
            self.clicks.pop_front();
        }
        self.after_accept(BUF_CLICKS, quantized_click(&sample), t);
        if self.accepted == before {
            return;
        }
        if sensitive {
            self.sensitive_omitted += 1;
        } else if self.max_mode {
            self.exact_clicks.push_back(ExactClick {
                x,
                y,
                t,
                kind,
                button,
                trusted: normalize_trusted(trusted),
            });
            while self.exact_clicks.len() > 8192 {
                self.exact_clicks.pop_front();
            }
        }
    }
    pub fn reset(&mut self) {
        self.points.clear();
        self.clicks.clear();
        self.keys.clear();
        self.scrolls.clear();
        self.inputs.clear();
        self.buttons.clear();
        self.axes.clear();
        self.discretes.clear();
        self.challenges.clear();
        self.exact_keys.clear();
        self.exact_clicks.clear();
        self.feed_log.clear();
        self.stream_hash = FNV_OFFSET;
        self.window_hash = FNV_OFFSET;
        self.window_count = 0;
        self.window_first = None;
        self.window_varied = false;
        self.replay_suspected = false;
        self.seen_buffers = [false; 9];
        self.pending_dt_ms = 0;
        self.seq = 0;
        self.sensitive_omitted = 0;
        // Las huellas de replay SOBREVIVEN al reset (anti-replay).
        self.last_time = 0.0;
        self.last_by_buffer = [0.0; 9];
        self.accepted = 0;
        self.rejected = 0;
        self.rollbacks = 0;
        self.integrity_failed = false;
        self.ai_counter = 0;
        self.human_counter = 0;
        self.state = MEASURING;
    }

    pub fn get_recent_points(&self) -> Vec<Pointer> {
        self.points.iter().copied().collect()
    }

    pub fn get_recent_clicks(&self) -> Vec<Click> {
        self.clicks.iter().copied().collect()
    }

    pub fn get_recent_buttons(&self) -> Vec<Button> {
        self.buttons.iter().copied().collect()
    }

    pub fn get_recent_axes(&self) -> Vec<Axis> {
        self.axes.iter().copied().collect()
    }

    pub fn get_recent_discretes(&self) -> Vec<Discrete> {
        self.discretes.iter().copied().collect()
    }

    pub fn get_recent_challenges(&self) -> Vec<Challenge> {
        self.challenges.iter().copied().collect()
    }

    fn prune(&mut self, cutoff: f64) {
        self.points.retain(|item| item.t >= cutoff);
        self.clicks.retain(|item| item.t >= cutoff);
        self.keys.retain(|item| item.t >= cutoff);
        self.scrolls.retain(|item| item.t >= cutoff);
        self.inputs.retain(|item| item.t >= cutoff);
        self.buttons.retain(|item| item.t >= cutoff);
        self.axes.retain(|item| item.t >= cutoff);
        self.discretes.retain(|item| item.t >= cutoff);
        self.challenges.retain(|item| item.t >= cutoff);
    }

    fn metrics(&self) -> (Metrics, Volume) {
        let mut moves: Vec<Pointer> = self
            .points
            .iter()
            .filter(|item| item.kind == 0 && item.pointer_type != 3)
            .copied()
            .collect();
        moves.sort_by(|a, b| cmp_num(a.t, b.t));
        let mut clicks: Vec<Click> = self.clicks.iter().copied().collect();
        clicks.sort_by(|a, b| cmp_num(a.t, b.t));
        let mut keys: Vec<Key> = self.keys.iter().copied().collect();
        keys.sort_by(|a, b| cmp_num(a.t, b.t));
        let mut scrolls: Vec<Scroll> = self.scrolls.iter().copied().collect();
        scrolls.sort_by(|a, b| cmp_num(a.t, b.t));
        let mut inputs: Vec<Input> = self.inputs.iter().copied().collect();
        let mut buttons: Vec<Button> = self.buttons.iter().copied().collect();
        let mut axes: Vec<Axis> = self.axes.iter().copied().collect();
        let mut discretes: Vec<Discrete> = self.discretes.iter().copied().collect();
        inputs.sort_by(|a, b| cmp_num(a.t, b.t));
        buttons.sort_by(|a, b| cmp_num(a.t, b.t));
        axes.sort_by(|a, b| cmp_num(a.t, b.t));
        discretes.sort_by(|a, b| cmp_num(a.t, b.t));
        let mut challenges: Vec<Challenge> = self.challenges.iter().copied().collect();
        challenges.sort_by(|a, b| cmp_num(a.t, b.t));

        let downs: Vec<Click> = clicks
            .iter()
            .filter(|item| item.kind == 0 && item.button == PRIMARY)
            .copied()
            .collect();
        let key_downs: Vec<Key> = keys.iter().filter(|item| item.kind == 0).copied().collect();

        let mut click_holds: Vec<f64> = Vec::new();
        for index in 0..clicks.len().saturating_sub(1) {
            let down = clicks[index];
            let up = clicks[index + 1];
            if down.kind != 0 || up.kind != 1 || down.button != up.button {
                continue;
            }
            let duration = up.t - down.t;
            if (0.0..=MAX_HOLD_MS).contains(&duration) {
                click_holds.push(duration);
            }
        }

        let mut key_holds: Vec<f64> = Vec::new();
        for index in 0..keys.len().saturating_sub(1) {
            let down = keys[index];
            let up = keys[index + 1];
            if down.kind != 0 || up.kind != 1 {
                continue;
            }
            let duration = up.t - down.t;
            if (0.0..=MAX_HOLD_MS).contains(&duration) {
                key_holds.push(duration);
            }
        }

        let mut navigation: Vec<Click> = Vec::new();
        for (index, click) in downs.iter().enumerate() {
            if index == 0 {
                navigation.push(*click);
            } else {
                let previous = downs[index - 1];
                if distance(click.x - previous.x, click.y - previous.y) >= 24.0 {
                    navigation.push(*click);
                }
            }
        }

        // warp
        let mut warp: Option<f64> = None;
        let mut pairs: u64 = 0;
        let mut jumps: u64 = 0;
        for index in 1..moves.len() {
            let dt = moves[index].t - moves[index - 1].t;
            if !(dt > 0.0 && dt <= 24.0) {
                continue;
            }
            pairs += 1;
            let previous = moves[index - 1];
            let current = moves[index];
            if distance(current.x - previous.x, current.y - previous.y) >= 180.0 {
                jumps += 1;
            }
        }
        if pairs >= 5 {
            warp = Some(linear(jumps as f64 / pairs as f64, 0.15, 0.6));
        }

        // noApproach
        let mut no_approach: Option<f64> = None;
        if navigation.len() >= 4 {
            if moves.is_empty() {
                no_approach = Some(1.0);
            } else {
                let mut missing: u64 = 0;
                for click in &navigation {
                    let mut close: u64 = 0;
                    for item in &moves {
                        let dt = click.t - item.t;
                        if dt < 0.0 {
                            break;
                        }
                        if dt > 200.0 {
                            continue;
                        }
                        if distance(item.x - click.x, item.y - click.y) <= 40.0 {
                            close += 1;
                        }
                    }
                    if close < 3 {
                        missing += 1;
                    }
                }
                no_approach = Some(linear(
                    missing as f64 / navigation.len() as f64,
                    0.3,
                    0.8,
                ));
            }
        }

        // hover
        let mut hover: Option<f64> = None;
        if navigation.len() >= 4 && !moves.is_empty() {
            let mut dwells: Vec<f64> = Vec::new();
            for click in &navigation {
                for item in &moves {
                    let dt = click.t - item.t;
                    if dt < 0.0 {
                        break;
                    }
                    if dt > 500.0 {
                        continue;
                    }
                    if distance(item.x - click.x, item.y - click.y) <= 16.0 {
                        dwells.push(dt);
                        break;
                    }
                }
            }
            if dwells.len() >= 3 {
                hover = Some(1.0 - linear(median(&dwells), 40.0, 140.0));
            }
        }

        // density
        let mut density: Option<f64> = None;
        if navigation.len() >= 4 && !moves.is_empty() {
            density = Some(1.0 - linear(moves.len() as f64 / navigation.len() as f64, 3.0, 12.0));
        }

        // burst
        let mut burst: Option<f64> = None;
        if downs.len() >= 8 {
            let mut best: usize = 0;
            let mut end: usize = 0;
            for start in 0..downs.len() {
                if end < start {
                    end = start;
                }
                while end < downs.len() && downs[end].t - downs[start].t <= 2000.0 {
                    end += 1;
                }
                best = best.max(end - start);
            }
            burst = Some(linear(best as f64 / 2.0, 2.5, 5.0));
        }

        // cadence
        let click_intervals = intervals(downs.iter().map(|item| item.t));
        let mut cadence: Option<f64> = None;
        if click_intervals.len() >= 8 {
            let mu = mean(&click_intervals);
            if mu > 0.0 && mu <= 600.0 {
                cadence = Some(1.0 - linear(cv(&click_intervals), 0.08, 0.35));
            }
        }

        let click_hold = if click_holds.len() >= 5 {
            Some(1.0 - linear(median(&click_holds), 8.0, 45.0))
        } else {
            None
        };
        let click_rhythm = formula_rhythm(&click_intervals);

        let key_intervals = intervals(key_downs.iter().map(|item| item.t));
        let key_rhythm = formula_rhythm(&key_intervals);

        let zero_hold = if key_holds.len() >= 5 {
            let zeros = key_holds.iter().filter(|hold| **hold <= 5.0).count();
            Some(linear(zeros as f64 / key_holds.len() as f64, 0.3, 0.85))
        } else {
            None
        };
        let key_hold = if key_holds.len() >= 5 {
            Some(1.0 - linear(median(&key_holds), 30.0, 70.0))
        } else {
            None
        };

        let mut paste: Option<f64> = None;
        if inputs.len() >= 3 {
            let pasted = inputs
                .iter()
                .filter(|item| item.input_type == 1 || item.input_type == 2)
                .count();
            paste = Some(linear(pasted as f64 / inputs.len() as f64, 0.5, 0.9));
        }

        let inserts: Vec<Input> = inputs
            .iter()
            .filter(|item| item.input_type == 0 || item.input_type == 3)
            .copied()
            .collect();
        let mut orphan_text: Option<f64> = None;
        if inserts.len() >= 3 {
            let key_times: Vec<f64> = key_downs.iter().map(|item| item.t).collect();
            let mut orphan: u64 = 0;
            for item in &inserts {
                let mut preceded = false;
                for key_time in key_times.iter().rev() {
                    let dt = item.t - *key_time;
                    if dt < 0.0 {
                        continue;
                    }
                    preceded = dt <= 1000.0;
                    break;
                }
                if !preceded {
                    orphan += 1;
                }
            }
            orphan_text = Some(linear(orphan as f64 / inserts.len() as f64, 0.15, 0.7));
        }

        let input_times: Vec<f64> = inputs.iter().map(|item| item.t).collect();
        let text_rhythm = formula_rhythm(&intervals(input_times.into_iter()));
        let exact_rhythm = click_rhythm.or(key_rhythm);

        let deltas: Vec<f64> = scrolls
            .iter()
            .filter(|item| item.source == 0)
            .map(|item| item.dy.abs())
            .collect();
        let mut scroll_uniformity: Option<f64> = None;
        let uniformity_deltas: Vec<f64> = if deltas.len() >= 8 {
            deltas.clone()
        } else {
            // v1.1: sin wheel suficiente (arrastre tÃ¡ctil) manda document.
            scrolls
                .iter()
                .filter(|item| item.source == 1)
                .map(|item| item.dy.abs())
                .collect()
        };
        if uniformity_deltas.len() >= 8 && mean(&uniformity_deltas) > 0.0 {
            scroll_uniformity = Some(1.0 - linear(cv(&uniformity_deltas), 0.08, 0.50));
        }

// --- canales v1.1: botones, discretos y ejes ---
        let button_down_times: Vec<f64> = buttons
            .iter()
            .filter(|item| item.kind == 0)
            .map(|item| item.t)
            .collect();
        let button_rhythm = formula_rhythm(&intervals(button_down_times.clone().into_iter()));

        let mut button_holds: Vec<f64> = Vec::new();
        for pair in buttons.windows(2) {
            let (down, up) = (&pair[0], &pair[1]);
            if down.kind != 0 || up.kind != 1 {
                continue;
            }
            let duration = up.t - down.t;
            if (0.0..=MAX_HOLD_MS).contains(&duration) {
                button_holds.push(duration);
            }
        }
        let button_hold = if button_holds.len() >= 5 {
            Some(1.0 - linear(median(&button_holds), 8.0, 45.0))
        } else {
            None
        };
        let zero_button_hold = if button_holds.len() >= 5 {
            let zero = button_holds.iter().filter(|hold| **hold <= 5.0).count();
            Some(linear(zero as f64 / button_holds.len() as f64, 0.3, 0.85))
        } else {
            None
        };

        let discrete_times: Vec<f64> = discretes.iter().map(|item| item.t).collect();
        let discrete_rhythm = formula_rhythm(&intervals(discrete_times.clone().into_iter()));
        let discrete_burst = if discrete_times.len() >= 8 {
            let mut best = 0usize;
            let mut end = 0usize;
            for start in 0..discrete_times.len() {
                if end < start {
                    end = start;
                }
                while end < discrete_times.len()
                    && discrete_times[end] - discrete_times[start] <= 2000.0
                {
                    end += 1;
                }
                best = best.max(end - start);
            }
            Some(linear(best as f64 / 2.0, 2.5, 5.0))
        } else {
            None
        };

        let mut axis_diffs: Vec<f64> = Vec::new();
        for axis_id in 0..4 {
            let mut previous: Option<f64> = None;
            for item in axes.iter().filter(|item| item.axis == axis_id) {
                if let Some(prev) = previous {
                    axis_diffs.push((item.value - prev).abs());
                }
                previous = Some(item.value);
            }
        }
        let axis_uniformity = if axis_diffs.len() >= 8 && mean(&axis_diffs) > 0.0 {
            Some(1.0 - linear(cv(&axis_diffs), 0.08, 0.50))
        } else {
            None
        };
        // --- desafÃ­o-respuesta v1.2 ---
        let mut response_times: Vec<f64> = Vec::new();
        response_times.extend(button_down_times.iter().copied());
        response_times.extend(downs.iter().map(|item| item.t));
        response_times.extend(key_downs.iter().map(|item| item.t));
        response_times.sort_by(|a, b| cmp_num(*a, *b));
        let pairing = challenge_pairing(&challenges, &response_times);
        let answered_rts: Vec<f64> = pairing.iter().filter_map(|(_, rt)| *rt).collect();
        let challenge_risk = if challenges.len() >= 4 {
            let unanswered = 1.0 - answered_rts.len() as f64 / challenges.len() as f64;
            let too_fast = if answered_rts.is_empty() {
                0.0
            } else {
                answered_rts.iter().filter(|rt| **rt < 80.0).count() as f64
                    / answered_rts.len() as f64
            };
            let cv_component = if answered_rts.len() >= 4 {
                1.0 - linear(cv(&answered_rts), 0.08, 0.35)
            } else {
                0.0
            };
            Some(clamp(
                0.5 * linear(unanswered, 0.1, 0.6)
                    + 0.3 * linear(too_fast, 0.05, 0.5)
                    + 0.2 * cv_component,
                0.0,
                1.0,
            ))
        } else {
            None
        };

        let global_events = moves.len()
            + clicks.len()
            + keys.len()
            + inputs.len()
            + buttons.len()
            + discretes.len()
            + challenges.len();
        let mut untrusted: Option<f64> = None;
        let mut trusted_share: Option<f64> = None;
        if global_events >= 8 {
            let mut trusted: u64 = 0;
            for item in &moves {
                trusted += item.trusted as u64;
            }
            for item in &clicks {
                trusted += item.trusted as u64;
            }
            for item in &keys {
                trusted += item.trusted as u64;
            }
            for item in &inputs {
                trusted += item.trusted as u64;
            }
            for item in &buttons {
                trusted += item.trusted as u64;
            }
            for item in &discretes {
                trusted += item.trusted as u64;
            }
            for item in &challenges {
                trusted += item.trusted as u64;
            }
            let share = trusted as f64 / global_events as f64;
            trusted_share = Some(share);
            untrusted = Some(linear(1.0 - share, 0.15, 0.7));
        }

        let metrics = Metrics {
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
        let volume = Volume {
            moves: moves.len() as f64,
            downs: downs.len() as f64,
            key_downs: key_downs.len() as f64,
            inputs: inputs.len() as f64,
            wheel_scrolls: deltas.len() as f64,
            click_intervals: click_intervals.len() as f64,
            navigation: navigation.len() as f64,
            global_events: global_events as f64,
            trusted_share: trusted_share.unwrap_or(-1.0),
            button_downs: button_down_times.len() as f64,
            discrete_events: discretes.len() as f64,
            axis_samples: axes.len() as f64,
            challenges: challenges.len() as f64,
            answered: answered_rts.len() as f64,
        };
        (metrics, volume)
    }

    /// EvalÃºa las muestras retenidas y devuelve el veredicto actual.
    pub fn evaluate(&mut self, now: Option<f64>) -> Verdict {
        if self.integrity_failed {
            self.ai_counter = 0;
            self.human_counter = 0;
            self.state = MEASURING;
            return zero_verdict(self.rejected);
        }
        let total_seen = self.accepted + self.rejected;
        if self.rejected >= 3 && self.rejected * 2 > total_seen {
            self.integrity_failed = true;
            self.ai_counter = 0;
            self.human_counter = 0;
            self.state = MEASURING;
            return zero_verdict(self.rejected);
        }
        if total_seen == 0
            || (self.points.is_empty()
                && self.clicks.is_empty()
                && self.keys.is_empty()
                && self.scrolls.is_empty()
                && self.inputs.is_empty()
                && self.buttons.is_empty()
                && self.axes.is_empty()
                && self.discretes.is_empty()
                && self.challenges.is_empty())
        {
            return zero_verdict(self.rejected);
        }
        let finite_now = now.filter(|value| value.is_finite());
        if let Some(value) = finite_now {
            if value < self.last_time - 5.0 {
                self.integrity_failed = true;
                self.state = MEASURING;
                return zero_verdict(self.rejected);
            }
        }
        let current = finite_now.unwrap_or(self.last_time);
        let cutoff = current.max(self.last_time) - self.max_age_ms as f64;
        self.prune(cutoff);

        let mut all_times: Vec<f64> = Vec::new();
        all_times.extend(self.points.iter().map(|item| item.t));
        all_times.extend(self.clicks.iter().map(|item| item.t));
        all_times.extend(self.keys.iter().map(|item| item.t));
        all_times.extend(self.scrolls.iter().map(|item| item.t));
        all_times.extend(self.inputs.iter().map(|item| item.t));
        all_times.extend(self.buttons.iter().map(|item| item.t));
        all_times.extend(self.axes.iter().map(|item| item.t));
        all_times.extend(self.discretes.iter().map(|item| item.t));
        all_times.extend(self.challenges.iter().map(|item| item.t));
        if all_times.is_empty() {
            return zero_verdict(self.rejected);
        }
        let mut min_time = all_times[0];
        let mut max_time = all_times[0];
        for value in all_times.iter().skip(1) {
            if *value < min_time {
                min_time = *value;
            }
            if *value > max_time {
                max_time = *value;
            }
        }
        let span = max_time - min_time;

        let (metrics, volume) = self.metrics();
        let signals: [Option<f64>; 8] = [
            weighted(
                &metrics,
                &[("warp", 0.45), ("hover", 0.30), ("density", 0.25)],
            ),
            weighted(
                &metrics,
                &[
                    ("burst", 0.30),
                    ("cadence", 0.25),
                    ("clickHold", 0.20),
                    ("noApproach", 0.25),
                ],
            ),
            weighted(
                &metrics,
                &[
                    ("keyRhythm", 0.22),
                    ("zeroHold", 0.18),
                    ("keyHold", 0.25),
                    ("orphanText", 0.15),
                    ("paste", 0.10),
                    ("textRhythm", 0.10),
                ],
            ),
            weighted(&metrics, &[("scrollUniformity", 1.0)]),
            weighted(&metrics, &[("untrusted", 1.0)]),
            weighted(
                &metrics,
                &[
                    ("buttonRhythm", 0.35),
                    ("buttonHold", 0.20),
                    ("zeroButtonHold", 0.15),
                    ("discreteRhythm", 0.20),
                    ("discreteBurst", 0.10),
                ],
            ),
            weighted(&metrics, &[("axisUniformity", 1.0)]),
            weighted(&metrics, &[("challengeRisk", 1.0)]),
        ];
        let signal_weights: [f64; 8] = [0.28, 0.30, 0.24, 0.10, 0.08, 0.12, 0.08, 0.10];
        let mut total_weight = 0.0;
        let mut accumulated = 0.0;
        for index in 0..signals.len() {
            if let Some(value) = signals[index] {
                let weight = signal_weights[index];
                total_weight += weight;
                accumulated += weight * value;
            }
        }
        let score = if total_weight > 0.0 {
            clamp(accumulated / total_weight, 0.0, 1.0)
        } else {
            0.0
        };

        let units = 2.0 * volume.downs
            + volume.click_intervals
            + volume.key_downs
            + volume.inputs
            + volume.wheel_scrolls
            + volume.moves / 5.0
            + volume.button_downs
            + volume.discrete_events
            + volume.axis_samples / 10.0
            + volume.answered;
        let confidence = clamp(units / 60.0, 0.0, 1.0);
        let mut signatures = compute_signatures(&metrics, &volume);
        if self.replay_suspected {
            signatures.insert(
                0,
                Signature {
                    id: "replay-attack",
                    risk: 1.0,
                    confidence: 1.0,
                },
            );
        }
        let top = signatures.first().copied();

        if self.replay_suspected {
            self.ai_counter = 0;
            self.human_counter = 0;
            self.state = MEASURING;
        } else if confidence < EVIDENCE_MIN {
            self.ai_counter = 0;
            self.human_counter = 0;
            self.state = MEASURING;
        } else if self.decisive_signatures && top.is_some_and(|item| item.risk >= DECISIVE) {
            self.state = AI;
            self.ai_counter = self.confirmations;
            self.human_counter = 0;
        } else {
            if score >= AI_MIN {
                self.ai_counter += 1;
                self.human_counter = 0;
            } else if score <= HUMAN_MAX && confidence >= HUMAN_EVIDENCE_MIN && span >= HUMAN_SPAN_MS {
                self.human_counter += 1;
                self.ai_counter = 0;
            } else {
                self.ai_counter = 0;
                self.human_counter = 0;
            }
            if self.ai_counter >= self.confirmations {
                self.state = AI;
            } else if self.human_counter >= self.confirmations {
                self.state = HUMAN;
            } else if self.state != AI && self.state != HUMAN {
                self.state = MEASURING;
            }
        }

        let (signature, signature_risk) = match top {
            Some(item) => (Some(item.id), item.risk),
            None => (None, 0.0),
        };
        Verdict {
            state: self.state,
            score,
            confidence,
            span_ms: span,
            signature,
            signature_risk,
            signatures,
            rejected: self.rejected,
        }
    }
}

struct Metrics {
    burst: Option<f64>,
    cadence: Option<f64>,
    click_hold: Option<f64>,
    warp: Option<f64>,
    no_approach: Option<f64>,
    hover: Option<f64>,
    density: Option<f64>,
    untrusted: Option<f64>,
    click_rhythm: Option<f64>,
    key_rhythm: Option<f64>,
    zero_hold: Option<f64>,
    key_hold: Option<f64>,
    paste: Option<f64>,
    orphan_text: Option<f64>,
    text_rhythm: Option<f64>,
    exact_rhythm: Option<f64>,
    scroll_uniformity: Option<f64>,
    button_rhythm: Option<f64>,
    button_hold: Option<f64>,
    zero_button_hold: Option<f64>,
    discrete_rhythm: Option<f64>,
    discrete_burst: Option<f64>,
    axis_uniformity: Option<f64>,
    challenge_risk: Option<f64>,
}

impl Metrics {
    fn get(&self, name: &str) -> Option<f64> {
        match name {
            "burst" => self.burst,
            "cadence" => self.cadence,
            "clickHold" => self.click_hold,
            "warp" => self.warp,
            "noApproach" => self.no_approach,
            "hover" => self.hover,
            "density" => self.density,
            "untrusted" => self.untrusted,
            "clickRhythm" => self.click_rhythm,
            "keyRhythm" => self.key_rhythm,
            "zeroHold" => self.zero_hold,
            "keyHold" => self.key_hold,
            "paste" => self.paste,
            "orphanText" => self.orphan_text,
            "textRhythm" => self.text_rhythm,
            "exactRhythm" => self.exact_rhythm,
            "scrollUniformity" => self.scroll_uniformity,
            "buttonRhythm" => self.button_rhythm,
            "buttonHold" => self.button_hold,
            "zeroButtonHold" => self.zero_button_hold,
            "discreteRhythm" => self.discrete_rhythm,
            "discreteBurst" => self.discrete_burst,
            "axisUniformity" => self.axis_uniformity,
            "challengeRisk" => self.challenge_risk,
            _ => None,
        }
    }
}

struct Volume {
    moves: f64,
    downs: f64,
    key_downs: f64,
    inputs: f64,
    wheel_scrolls: f64,
    click_intervals: f64,
    navigation: f64,
    global_events: f64,
    trusted_share: f64,
    button_downs: f64,
    discrete_events: f64,
    axis_samples: f64,
    challenges: f64,
    answered: f64,
}

fn challenge_pairing(
    challenges: &[Challenge],
    responses: &[f64],
) -> Vec<(f64, Option<f64>)> {
    let mut out: Vec<(f64, Option<f64>)> = Vec::new();
    let mut index = 0usize;
    for item in challenges {
        let start = item.t;
        while index < responses.len() && responses[index] < start {
            index += 1;
        }
        if index < responses.len() && responses[index] <= start + 2000.0 {
            out.push((start, Some(responses[index] - start)));
            index += 1;
        } else {
            out.push((start, None));
        }
    }
    out
}

fn metrics_json(metrics: &Metrics) -> String {
    let names: [(&str, Option<f64>); 23] = [
        ("burst", metrics.burst),
        ("cadence", metrics.cadence),
        ("clickHold", metrics.click_hold),
        ("warp", metrics.warp),
        ("noApproach", metrics.no_approach),
        ("hover", metrics.hover),
        ("density", metrics.density),
        ("untrusted", metrics.untrusted),
        ("clickRhythm", metrics.click_rhythm),
        ("keyRhythm", metrics.key_rhythm),
        ("zeroHold", metrics.zero_hold),
        ("keyHold", metrics.key_hold),
        ("paste", metrics.paste),
        ("orphanText", metrics.orphan_text),
        ("textRhythm", metrics.text_rhythm),
        ("exactRhythm", metrics.exact_rhythm),
        ("scrollUniformity", metrics.scroll_uniformity),
        ("buttonRhythm", metrics.button_rhythm),
        ("buttonHold", metrics.button_hold),
        ("zeroButtonHold", metrics.zero_button_hold),
        ("discreteRhythm", metrics.discrete_rhythm),
        ("discreteBurst", metrics.discrete_burst),
        ("axisUniformity", metrics.axis_uniformity),
    ];
    let mut out = String::from("{");
    let mut first = true;
    for (name, value) in names {
        if let Some(v) = value {
            if !first {
                out.push(',');
            }
            first = false;
            out.push_str(&format!("\"{name}\":{v}"));
        }
    }
    if let Some(v) = metrics.challenge_risk {
        if !first {
            out.push(',');
        }
        out.push_str(&format!("\"challengeRisk\":{v}"));
    }
    out.push('}');
    out
}

fn weighted(metrics: &Metrics, weights: &[(&str, f64)]) -> Option<f64> {
    let mut total = 0.0;
    let mut accumulated = 0.0;
    for (name, weight) in weights {
        if let Some(value) = metrics.get(name) {
            total += *weight;
            accumulated += *weight * value;
        }
    }
    if total <= 0.0 {
        None
    } else {
        Some(clamp(accumulated / total, 0.0, 1.0))
    }
}

fn combine(metrics: &Metrics, weights: &[(&str, f64)], min_strong: usize) -> f64 {
    let mut total = 0.0;
    let mut accumulated = 0.0;
    let mut strong: usize = 0;
    for (name, weight) in weights {
        if let Some(value) = metrics.get(name) {
            total += *weight;
            accumulated += *weight * value;
            if value >= STRONG {
                strong += 1;
            }
        }
    }
    if total <= 0.0 {
        return 0.0;
    }
    let base = accumulated / total;
    let high = std::cmp::max(2, min_strong) as f64;
    let factor = linear(strong as f64, 1.0, high);
    clamp(base * factor, 0.0, 1.0)
}

fn signature_order(id: &str) -> usize {
    match id {
        "openai-skydive" => 0,
        "os-computer-use" => 1,
        "cdp-automation" => 2,
        "cloud-browser-agent" => 3,
        "llm-text-agent" => 4,
        "headless-input-agent" => 5,
        "challenge-evader" => 6,
        "replay-attack" => 7,
        _ => usize::MAX,
    }
}

fn compute_signatures(metrics: &Metrics, volume: &Volume) -> Vec<Signature> {
    let trusted = volume.trusted_share;
    let downs = volume.downs;
    let navigation = volume.navigation;

    let mut found: Vec<Signature> = Vec::new();
    let units = downs
        + volume.key_downs
        + volume.inputs
        + (volume.moves / 4.0).floor()
        + volume.button_downs
        + volume.discrete_events;
    let confidence = clamp(units / 30.0, 0.0, 1.0);

    if trusted >= 0.0 && trusted >= 0.8 && downs >= 10.0 && navigation >= 4.0 && metrics.warp.is_some() {
        let risk = combine(
            metrics,
            &[
                ("burst", 0.20),
                ("cadence", 0.14),
                ("warp", 0.18),
                ("noApproach", 0.14),
                ("hover", 0.14),
                ("clickHold", 0.10),
                ("density", 0.10),
            ],
            3,
        );
        if risk > 0.0 {
            found.push(Signature {
                id: "openai-skydive",
                risk,
                confidence,
            });
        }
    }

    if trusted >= 0.0 && trusted >= 0.8 {
        let pointer = combine(
            metrics,
            &[
                ("warp", 0.30),
                ("noApproach", 0.20),
                ("hover", 0.20),
                ("clickHold", 0.15),
                ("density", 0.15),
            ],
            2,
        );
        let keyboard = combine(
            metrics,
            &[("zeroHold", 0.50), ("exactRhythm", 0.30), ("orphanText", 0.20)],
            2,
        );
        let risk = pointer.max(keyboard);
        if risk > 0.0 {
            found.push(Signature {
                id: "os-computer-use",
                risk,
                confidence,
            });
        }
    }

    if trusted >= 0.0 && trusted <= 0.6 && volume.global_events >= 10.0 {
        let risk = combine(
            metrics,
            &[
                ("untrusted", 0.35),
                ("exactRhythm", 0.30),
                ("noApproach", 0.20),
                ("clickHold", 0.10),
                ("zeroHold", 0.05),
            ],
            2,
        );
        if risk > 0.0 {
            found.push(Signature {
                id: "cdp-automation",
                risk,
                confidence,
            });
        }
    }

    if trusted >= 0.0 && trusted <= 0.7 && (volume.inputs >= 3.0 || navigation >= 4.0) {
        let risk = combine(
            metrics,
            &[
                ("untrusted", 0.25),
                ("paste", 0.30),
                ("orphanText", 0.20),
                ("noApproach", 0.15),
                ("exactRhythm", 0.10),
            ],
            2,
        );
        if risk > 0.0 {
            found.push(Signature {
                id: "cloud-browser-agent",
                risk,
                confidence,
            });
        }
    }

    if volume.inputs >= 3.0 && volume.key_downs <= volume.inputs * 0.3 {
        let risk = combine(
            metrics,
            &[("orphanText", 0.50), ("paste", 0.25), ("textRhythm", 0.25)],
            2,
        );
        if risk > 0.0 {
            found.push(Signature {
                id: "llm-text-agent",
                risk,
                confidence,
            });
        }
    }

    if volume.button_downs + volume.discrete_events >= 8.0 {
        let risk = combine(
            metrics,
            &[
                ("buttonRhythm", 0.30),
                ("zeroButtonHold", 0.25),
                ("discreteRhythm", 0.25),
                ("axisUniformity", 0.20),
            ],
            2,
        );
        if risk > 0.0 {
            found.push(Signature {
                id: "headless-input-agent",
                risk,
                confidence,
            });
        }
    }

    if volume.challenges >= 4.0 {
        if let Some(risk) = metrics.challenge_risk {
            if risk > 0.0 {
                found.push(Signature {
                    id: "challenge-evader",
                    risk,
                    confidence,
                });
            }
        }
    }

    found.sort_by(|a, b| match b.risk.partial_cmp(&a.risk).unwrap_or(Ordering::Equal) {
        Ordering::Equal => signature_order(a.id).cmp(&signature_order(b.id)),
        ordering => ordering,
    });
    found
}

fn zero_verdict(rejected: u64) -> Verdict {
    Verdict {
        state: MEASURING,
        score: 0.0,
        confidence: 0.0,
        span_ms: 0.0,
        signature: None,
        signature_risk: 0.0,
        signatures: Vec::new(),
        rejected,
    }
}

fn cmp_num(a: f64, b: f64) -> Ordering {
    a.partial_cmp(&b).unwrap_or(Ordering::Equal)
}

fn clamp(value: f64, low: f64, high: f64) -> f64 {
    if value.is_nan() {
        return low;
    }
    if value < low {
        return low;
    }
    if value > high {
        return high;
    }
    value
}

fn linear(value: f64, low: f64, high: f64) -> f64 {
    if high <= low {
        return 0.0;
    }
    clamp((value - low) / (high - low), 0.0, 1.0)
}

fn mean(values: &[f64]) -> f64 {
    if values.is_empty() {
        return 0.0;
    }
    let mut total = 0.0;
    for value in values {
        total += *value;
    }
    total / values.len() as f64
}

fn median(values: &[f64]) -> f64 {
    if values.is_empty() {
        return 0.0;
    }
    let mut ordered = values.to_vec();
    ordered.sort_by(|a, b| cmp_num(*a, *b));
    let middle = ordered.len() / 2;
    if ordered.len() % 2 == 1 {
        ordered[middle]
    } else {
        (ordered[middle - 1] + ordered[middle]) / 2.0
    }
}

fn stddev(values: &[f64]) -> f64 {
    if values.is_empty() {
        return 0.0;
    }
    let mu = mean(values);
    let mut total = 0.0;
    for value in values {
        let delta = *value - mu;
        total += delta * delta;
    }
    (total / values.len() as f64).sqrt()
}

fn cv(values: &[f64]) -> f64 {
    let mu = mean(values);
    if mu <= 0.0 {
        return 0.0;
    }
    stddev(values) / mu
}

fn distance(dx: f64, dy: f64) -> f64 {
    (dx * dx + dy * dy).sqrt()
}

fn intervals<I>(times: I) -> Vec<f64>
where
    I: IntoIterator<Item = f64>,
{
    let mut ordered: Vec<f64> = times.into_iter().filter(|value| value.is_finite()).collect();
    ordered.sort_by(|a, b| cmp_num(*a, *b));
    let mut out: Vec<f64> = Vec::new();
    for index in 1..ordered.len() {
        let gap = ordered[index] - ordered[index - 1];
        if gap > 0.0 {
            out.push(gap);
        }
    }
    out
}

fn formula_rhythm(values: &[f64]) -> Option<f64> {
    if values.len() < 8 {
        return None;
    }
    let mu = mean(values);
    let deviation = stddev(values);
    let variation = if mu > 0.0 { deviation / mu } else { 1.0 };
    let center = median(values);
    let exact_count = values
        .iter()
        .filter(|value| (**value - center).abs() <= 0.5)
        .count();
    let exact = exact_count as f64 / values.len() as f64;
    // Guarda de calibraciÃ³n: ritmo lento regular (escaneo ~1 s) no puntÃºa por CV.
    let cv_term = if mu > 600.0 {
        0.0
    } else {
        1.0 - linear(variation, 0.02, 0.25)
    };
    Some(cv_term.max(linear(exact, 0.5, 0.9)))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn test_config() -> Config {
        Config {
            confirmations: 1.0,
            ..Config::default()
        }
    }

    #[test]
    fn all_event_buffers_are_bounded_and_drop_oldest() {
        let mut detector = Detector::new(test_config());
        for index in 0..3000 {
            let t = index as f64;
            detector.feed_key(t, 0, 0, 1);
            detector.feed_scroll(0.0, 1.0, t, 1, 0);
            detector.feed_input(t, 0, 1);
        }
        assert_eq!(detector.keys.len(), CAP_EVENT);
        assert_eq!(detector.scrolls.len(), CAP_EVENT);
        assert_eq!(detector.inputs.len(), CAP_EVENT);
        assert_eq!(detector.keys.front().map(|item| item.t), Some(952.0));
        assert_eq!(detector.scrolls.front().map(|item| item.t), Some(952.0));
        assert_eq!(detector.inputs.front().map(|item| item.t), Some(952.0));
        assert_eq!(detector.keys.back().map(|item| item.t), Some(2999.0));
    }

    #[test]
    fn reset_clears_counters_and_integrity() {
        let mut detector = Detector::new(test_config());
        for _ in 0..3 {
            detector.feed_key(f64::NAN, 0, 0, 1);
        }
        let locked = detector.evaluate(None);
        assert_eq!(locked.state, "measuring");
        assert_eq!(locked.rejected, 3);
        detector.feed_pointer(0.0, 0.0, 10.0, 0, 0, 1);
        assert_eq!(detector.evaluate(None).rejected, 3);
        detector.reset();
        assert_eq!(detector.rejected_count(), 0);
        assert_eq!(detector.get_recent_points().len(), 0);
        assert_eq!(detector.get_recent_clicks().len(), 0);
        let fresh = detector.evaluate(None);
        assert_eq!(fresh.rejected, 0);
        assert_eq!(fresh.state, "measuring");
    }
}
