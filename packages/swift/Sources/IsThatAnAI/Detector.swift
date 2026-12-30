// Detector.swift — núcleo de is-that-an-ai native v1 para Swift.
//
// Reproduce exactamente la referencia de spec/SPEC.md y
// packages/python/isthatanai/detector.py. Solo números: nunca texto, teclas,
// ventanas, red, disco, reloj del sistema ni aleatoriedad. Memoria acotada y
// estado por instancia (sin variables globales mutables ni singletons).

// Constantes canónicas (SPEC.md).
private let maxAgeDefault = 15000.0
private let confirmationsDefault = 3.0
private let humanMax = 0.22
private let aiMin = 0.45
private let evidenceMin = 0.35
private let humanEvidenceMin = 0.50
private let humanSpanMs = 1500.0
private let decisiveThreshold = 0.80
private let strongThreshold = 0.60
private let capPointer = 4096
private let capEvent = 2048
private let capPointerMax = 16384
private let capEventMax = 8192
private let fnvOffset: UInt64 = 14695981039346656037
private let fnvPrime: UInt64 = 1099511628211
private let replayWindow = 32
private let fingerprintCap = 1024
private let feedLogCap = 8192
private let exactCap = 8192
private let auditCap = 1024
private let primaryButton = 0
private let maxHoldMs = 10000.0

/// Identificadores de firma en orden de catálogo (para desempates).
public let signatureCatalog: [String] = [
    "openai-skydive",
    "os-computer-use",
    "cdp-automation",
    "cloud-browser-agent",
    "llm-text-agent",
    "headless-input-agent",
    "challenge-evader",
    "replay-attack",
]

/// Configuración del detector. Los valores se acotan en la inicialización:
/// una configuración hostil no puede desactivar el fail-closed.
public struct Config: Sendable, Equatable {
    /// Vida máxima de las muestras en milisegundos (1000..120000; NaN/Inf -> 15000).
    public let maxAgeMs: Double
    /// Confirmaciones consecutivas necesarias para decidir (1..10; NaN/Inf -> 3).
    public let confirmations: Double
    /// Opt-in explícito para decidir de inmediato por firma con riesgo >= 0.80.
    public let decisiveSignatures: Bool
    /// MAX MODE (v1.2): retención x4, log de orden y trazas exactas.
    /// Solo se activa si también maxModeEthicsAck es true.
    public let maxMode: Bool
    /// Reconocimiento ético explícito del desarrollador para MAX MODE.
    public let maxModeEthicsAck: Bool

    public init(
        maxAgeMs: Double = 15000.0,
        confirmations: Double = 3.0,
        decisiveSignatures: Bool = false,
        maxMode: Bool = false,
        maxModeEthicsAck: Bool = false
    ) {
        self.maxAgeMs = Config.sanitizeMaxAge(maxAgeMs)
        self.confirmations = Config.sanitizeConfirmations(confirmations)
        self.decisiveSignatures = decisiveSignatures
        self.maxMode = maxMode
        self.maxModeEthicsAck = maxModeEthicsAck
    }

    /// Mismo criterio que la referencia Python: no finito -> por defecto;
    /// si es finito se acota y se trunca hacia cero.
    private static func sanitizeMaxAge(_ raw: Double) -> Double {
        guard raw.isFinite else { return maxAgeDefault }
        let clamped = Swift.min(Swift.max(raw, 1000.0), 120000.0)
        return clamped.rounded(.towardZero)
    }

    /// Mismo criterio que la referencia Python: no finito -> por defecto;
    /// si es finito se acota a 1..10 y se trunca hacia cero.
    private static func sanitizeConfirmations(_ raw: Double) -> Double {
        guard raw.isFinite else { return confirmationsDefault }
        let clamped = Swift.min(Swift.max(raw, 1.0), 10.0)
        return clamped.rounded(.towardZero)
    }
}

/// Estado del veredicto. Los valores en la ABI C son 0/1/2.
public enum VerdictState: String, Sendable, Equatable, CaseIterable {
    case measuring
    case human
    case ai
}

/// Firma de agente detectada.
public struct Signature: Sendable, Equatable {
    public let id: String
    public let risk: Double
    public let confidence: Double

    public init(id: String, risk: Double, confidence: Double) {
        self.id = id
        self.risk = risk
        self.confidence = confidence
    }
}

/// Resultado de una evaluación del detector.
public struct Verdict: Sendable, Equatable {
    public let state: VerdictState
    public let score: Double
    public let confidence: Double
    public let spanMs: Double
    public let signature: String?
    public let signatureRisk: Double
    public let signatures: [Signature]
    public let rejected: UInt64

    public init(
        state: VerdictState = .measuring,
        score: Double = 0.0,
        confidence: Double = 0.0,
        spanMs: Double = 0.0,
        signature: String? = nil,
        signatureRisk: Double = 0.0,
        signatures: [Signature] = [],
        rejected: UInt64 = 0
    ) {
        self.state = state
        self.score = score
        self.confidence = confidence
        self.spanMs = spanMs
        self.signature = signature
        self.signatureRisk = signatureRisk
        self.signatures = signatures
        self.rejected = rejected
    }
}

// MARK: - Utilidades numéricas (idénticas a la referencia)

private func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
    if value.isNaN { return low }
    if value < low { return low }
    if value > high { return high }
    return value
}

private func linear(_ value: Double, _ low: Double, _ high: Double) -> Double {
    if high <= low { return 0.0 }
    return clamp((value - low) / (high - low), 0.0, 1.0)
}

private func mean(_ values: [Double]) -> Double {
    if values.isEmpty { return 0.0 }
    var total = 0.0
    for value in values { total += value }
    return total / Double(values.count)
}

private func median(_ values: [Double]) -> Double {
    if values.isEmpty { return 0.0 }
    let ordered = values.sorted()
    let middle = ordered.count / 2
    if ordered.count % 2 == 1 {
        return ordered[middle]
    }
    return (ordered[middle - 1] + ordered[middle]) / 2.0
}

private func stddev(_ values: [Double]) -> Double {
    if values.isEmpty { return 0.0 }
    let mu = mean(values)
    var total = 0.0
    for value in values {
        let delta = value - mu
        total += delta * delta
    }
    return (total / Double(values.count)).squareRoot()
}

private func cv(_ values: [Double]) -> Double {
    let mu = mean(values)
    if mu <= 0.0 { return 0.0 }
    return stddev(values) / mu
}

private func distance(_ dx: Double, _ dy: Double) -> Double {
    return (dx * dx + dy * dy).squareRoot()
}

private func intervals(_ times: [Double]) -> [Double] {
    let ordered = times.filter { $0.isFinite }.sorted()
    var out: [Double] = []
    if ordered.count > 1 {
        for index in 1..<ordered.count {
            let gap = ordered[index] - ordered[index - 1]
            if gap > 0.0 { out.append(gap) }
        }
    }
    return out
}

private func formulaRhythm(_ values: [Double]) -> Double? {
    if values.count < 8 { return nil }
    let mu = mean(values)
    let deviation = stddev(values)
    let variation = mu > 0.0 ? deviation / mu : 1.0
    let center = median(values)
    var exactCount = 0
    for value in values where abs(value - center) <= 0.5 {
        exactCount += 1
    }
    let exact = Double(exactCount) / Double(values.count)
    // Guarda de calibración: a ritmo lento (>600 ms de media, p. ej. escaneo
    // por interruptor a ~1 s/ítem) la regularidad por CV no es sospechosa —
    // el ritmo lo marca la máquina de asistencia, no un bot. El término
    // exacto sí sigue penalizando metrónomos lentos perfectamente exactos.
    let cvTerm = mu > 600.0 ? 0.0 : 1.0 - linear(variation, 0.02, 0.25)
    return Swift.max(
        cvTerm,
        linear(exact, 0.5, 0.9)
    )
}

/// Cuantización canónica v1.2: floor(scaled + 0.5) con saturación a i64.
private func quantizeFloor(_ scaled: Double) -> Int64 {
    let floored = (scaled + 0.5).rounded(.down)
    if floored >= Double(Int64.max) { return Int64.max }
    if floored <= Double(Int64.min) { return Int64.min }
    return Int64(floored)
}

/// FNV-1a 64 sobre cada Int64 en little-endian (8 bytes), como la referencia.
private func fnvUpdate(_ current: UInt64, _ ints: [Int64]) -> UInt64 {
    var value = current
    for number in ints {
        var bits = UInt64(bitPattern: number)
        for _ in 0..<8 {
            value ^= bits & 0xff
            value &*= fnvPrime
            bits >>= 8
        }
    }
    return value
}

/// Emparejamiento desafío-respuesta: cada desafío consume la siguiente
/// respuesta en [t, t+2000], sin reutilizar respuestas.
private func challengePairing(
    _ challengeTimes: [Double], _ responses: [Double]
) -> [(Double, Double?)] {
    var out: [(Double, Double?)] = []
    var index = 0
    for start in challengeTimes {
        while index < responses.count && responses[index] < start {
            index += 1
        }
        if index < responses.count && responses[index] <= start + 2000.0 {
            out.append((start, responses[index] - start))
            index += 1
        } else {
            out.append((start, nil))
        }
    }
    return out
}

private func weighted(_ metrics: [String: Double], _ weights: [(String, Double)]) -> Double? {
    var total = 0.0
    var accumulated = 0.0
    for (name, weight) in weights {
        guard let value = metrics[name] else { continue }
        total += weight
        accumulated += weight * value
    }
    if total <= 0.0 { return nil }
    return clamp(accumulated / total, 0.0, 1.0)
}

// MARK: - Muestras internas (solo números)

struct PointerEvent {
    let x: Double
    let y: Double
    let t: Double
    let kind: Int
    let pointerType: Int
    let trusted: Int
}

struct ClickEvent {
    let x: Double
    let y: Double
    let t: Double
    let kind: Int
    let button: Int
    let trusted: Int
}

struct KeyEvent {
    let t: Double
    let kind: Int
    let category: Int
    let trusted: Int
}

struct ScrollEvent {
    let dx: Double
    let dy: Double
    let t: Double
    let trusted: Int
    let source: Int
}

struct InputEvent {
    let t: Double
    let inputType: Int
    let trusted: Int
}

struct ButtonEvent {
    let t: Double
    let kind: Int
    let button: Int
    let trusted: Int
}

struct AxisEvent {
    let t: Double
    let axis: Int
    let value: Double
    let trusted: Int
}

struct DiscreteEvent {
    let t: Double
    let category: Int
    let trusted: Int
}

struct ChallengeEvent {
    let t: Double
    let category: Int
    let trusted: Int
}

struct ExactKeyEvent {
    let t: Double
    let kind: Int
    let keyId: Int
    let trusted: Int
}

struct ExactClickEvent {
    let x: Double
    let y: Double
    let t: Double
    let kind: Int
    let button: Int
    let trusted: Int
}

struct FeedLogEntry {
    let seq: Int
    let buffer: String
    let t: Double
}

private enum BufferSlot {
    case points
    case clicks
    case keys
    case scrolls
    case inputs
    case buttons
    case axes
    case discretes
    case challenges
}

private struct Volume {
    let moves: Int
    let downs: Int
    let keyDowns: Int
    let inputs: Int
    let wheelScrolls: Int
    let clicks: Int
    let keys: Int
    let globalEvents: Int
    let clickIntervals: Int
    let buttonDowns: Int
    let discreteEvents: Int
    let axisSamples: Int
    let challenges: Int
    let answered: Int
    let navigation: Int
    /// -1 cuando no hay al menos 8 eventos globales (igual que la referencia).
    let trustedShare: Double
}

/// Detector nativo con buffers acotados y validación fail-closed.
public final class Detector {
    public let config: Config
    public var maxAgeMs: Double { config.maxAgeMs }
    public var confirmations: Int { Int(config.confirmations) }
    public var decisiveSignatures: Bool { config.decisiveSignatures }
    /// MAX MODE efectivo (solo true con doble opt-in); ver setMaxMode.
    public var maxMode: Bool { maxModeEnabled }
    /// En el informe, ethicsAck refleja el MAX MODE efectivo (como la referencia).
    public var maxModeEthicsAck: Bool { maxModeEnabled }

    // Buffers internos (visibles para pruebas con @testable import).
    var points: [PointerEvent] = []
    var clicks: [ClickEvent] = []
    var keys: [KeyEvent] = []
    var scrolls: [ScrollEvent] = []
    var inputs: [InputEvent] = []
    var buttons: [ButtonEvent] = []
    var axes: [AxisEvent] = []
    var discretes: [DiscreteEvent] = []
    var challenges: [ChallengeEvent] = []
    var exactKeys: [ExactKeyEvent] = []
    var exactClicks: [ExactClickEvent] = []
    var auditLog: [String] = []
    var feedLog: [FeedLogEntry] = []
    var feedSeq: Int = 0
    var sensitiveOmitted: Int = 0
    var fingerprints: Set<UInt64> = []
    var fingerprintOrder: [UInt64] = []
    var replaySuspected: Bool = false
    var streamHashState: UInt64 = fnvOffset
    var windowHash: UInt64 = fnvOffset
    var windowCount: Int = 0
    var windowFirst: [Int64]? = nil
    var windowVaried: Bool = false
    var seenBuffers: Set<String> = []
    var maxModeEnabled: Bool = false

    var lastTimeGlobal: Double = 0.0
    var lastPoints: Double = 0.0
    var lastClicks: Double = 0.0
    var lastKeys: Double = 0.0
    var lastScrolls: Double = 0.0
    var lastInputs: Double = 0.0
    var lastButtons: Double = 0.0
    var lastAxes: Double = 0.0
    var lastDiscretes: Double = 0.0
    var lastChallenges: Double = 0.0
    var accepted: Int = 0
    var rejected: Int = 0
    var rollbacks: Int = 0
    var integrityFailed: Bool = false
    var aiCounter: Int = 0
    var humanCounter: Int = 0
    var state: VerdictState = .measuring

    public init(config: Config = Config()) {
        self.config = config
        self.maxModeEnabled = config.maxMode && config.maxModeEthicsAck
        if config.maxMode && config.maxModeEthicsAck {
            auditEvent("max_mode_enabled")
        } else if config.maxMode {
            auditEvent("max_mode_denied")
        }
    }

    /// Capacidades según modo: MAX MODE retiene x4 (como la referencia).
    var pointerCap: Int { maxModeEnabled ? capPointerMax : capPointer }
    var eventCap: Int { maxModeEnabled ? capEventMax : capEvent }

    func auditEvent(_ name: String) {
        auditLog.append(name)
        if auditLog.count > auditCap {
            auditLog.removeFirst(auditLog.count - auditCap)
        }
    }

    public convenience init(_ config: Config) {
        self.init(config: config)
    }

    // MARK: - Ingesta

    private func reject() {
        rejected += 1
    }

    private func lastTime(for slot: BufferSlot) -> Double {
        switch slot {
        case .points: return lastPoints
        case .clicks: return lastClicks
        case .keys: return lastKeys
        case .scrolls: return lastScrolls
        case .inputs: return lastInputs
        case .buttons: return lastButtons
        case .axes: return lastAxes
        case .discretes: return lastDiscretes
        case .challenges: return lastChallenges
        }
    }

    private func setLastTime(_ value: Double, for slot: BufferSlot) {
        switch slot {
        case .points: lastPoints = value
        case .clicks: lastClicks = value
        case .keys: lastKeys = value
        case .scrolls: lastScrolls = value
        case .inputs: lastInputs = value
        case .buttons: lastButtons = value
        case .axes: lastAxes = value
        case .discretes: lastDiscretes = value
        case .challenges: lastChallenges = value
        }
    }

    /// Validación común de tiempo/orden por buffer. Devuelve false si la
    /// muestra se rechaza (incluido rollback que puede marcar integrityFailed).
    private func registerAccepted(
        t: Double, slot: BufferSlot, quantized: [Int64], bufferName: String
    ) -> Bool {
        let last = lastTime(for: slot)
        if t < last - 5.0 {
            rollbacks += 1
            reject()
            if rollbacks >= 3 {
                integrityFailed = true
            }
            return false
        }
        let firstInBuffer = !seenBuffers.contains(bufferName)
        let dtMs: Int64 = firstInBuffer ? 0 : quantizeFloor(t - last)
        seenBuffers.insert(bufferName)
        setLastTime(Swift.max(last, t), for: slot)
        lastTimeGlobal = Swift.max(lastTimeGlobal, t)
        accepted += 1
        // Integridad v1.2: hash de cadena (marca absoluta), ventana de
        // replay (dt por buffer) y log de orden solo en MAX MODE.
        streamHashState = fnvUpdate(streamHashState, quantized + [quantizeFloor(t)])
        let windowTuple = quantized + [dtMs]
        windowHash = fnvUpdate(windowHash, windowTuple)
        if let first = windowFirst {
            if windowTuple != first { windowVaried = true }
        } else {
            windowFirst = windowTuple
        }
        windowCount += 1
        if windowCount == replayWindow {
            if windowVaried {
                let fingerprint = windowHash
                if fingerprints.contains(fingerprint) {
                    replaySuspected = true
                } else {
                    fingerprints.insert(fingerprint)
                    fingerprintOrder.append(fingerprint)
                    while fingerprintOrder.count > fingerprintCap {
                        let oldest = fingerprintOrder.removeFirst()
                        fingerprints.remove(oldest)
                    }
                }
            }
            windowHash = fnvOffset
            windowCount = 0
            windowFirst = nil
            windowVaried = false
        }
        if maxModeEnabled {
            feedLog.append(FeedLogEntry(seq: feedSeq, buffer: bufferName, t: t))
            feedSeq += 1
            if feedLog.count > feedLogCap {
                feedLog.removeFirst(feedLog.count - feedLogCap)
            }
        }
        return true
    }

    @discardableResult
    public func feedPointer(
        x: Double, y: Double, t: Double,
        kind: Int, pointerType: Int, trusted: Int
    ) -> Bool {
        guard x.isFinite, y.isFinite, t.isFinite, t >= 0.0 else {
            reject()
            return false
        }
        guard kind == 0 || kind == 1 || kind == 2 else {
            reject()
            return false
        }
        guard pointerType >= 0 && pointerType <= 3 else {
            reject()
            return false
        }
        guard registerAccepted(
            t: t, slot: .points,
            quantized: [0, quantizeFloor(x * 100.0), quantizeFloor(y * 100.0), Int64(kind), Int64(pointerType)],
            bufferName: "points"
        ) else { return false }
        points.append(PointerEvent(
            x: x, y: y, t: t, kind: kind, pointerType: pointerType,
            trusted: trusted == 0 ? 0 : 1
        ))
        if points.count > pointerCap {
            points.removeFirst(points.count - pointerCap)
        }
        return true
    }

    @discardableResult
    public func feedClick(
        x: Double, y: Double, t: Double,
        kind: Int, button: Int, trusted: Int
    ) -> Bool {
        guard x.isFinite, y.isFinite, t.isFinite, t >= 0.0 else {
            reject()
            return false
        }
        guard kind == 0 || kind == 1 else {
            reject()
            return false
        }
        guard registerAccepted(
            t: t, slot: .clicks,
            quantized: [1, quantizeFloor(x * 100.0), quantizeFloor(y * 100.0), Int64(kind), Int64(button)],
            bufferName: "clicks"
        ) else { return false }
        clicks.append(ClickEvent(
            x: x, y: y, t: t, kind: kind, button: button,
            trusted: trusted == 0 ? 0 : 1
        ))
        if clicks.count > eventCap {
            clicks.removeFirst(clicks.count - eventCap)
        }
        return true
    }

    @discardableResult
    public func feedKey(
        t: Double, kind: Int, category: Int, trusted: Int
    ) -> Bool {
        guard t.isFinite, t >= 0.0 else {
            reject()
            return false
        }
        guard kind == 0 || kind == 1 else {
            reject()
            return false
        }
        guard category >= 0 && category <= 7 else {
            reject()
            return false
        }
        guard registerAccepted(
            t: t, slot: .keys,
            quantized: [2, Int64(kind), Int64(category)],
            bufferName: "keys"
        ) else { return false }
        keys.append(KeyEvent(
            t: t, kind: kind, category: category,
            trusted: trusted == 0 ? 0 : 1
        ))
        if keys.count > eventCap {
            keys.removeFirst(keys.count - eventCap)
        }
        return true
    }

    @discardableResult
    public func feedScroll(
        dx: Double, dy: Double, t: Double, trusted: Int, source: Int
    ) -> Bool {
        guard dx.isFinite, dy.isFinite, t.isFinite, t >= 0.0 else {
            reject()
            return false
        }
        guard source == 0 || source == 1 else {
            reject()
            return false
        }
        guard registerAccepted(
            t: t, slot: .scrolls,
            quantized: [3, quantizeFloor(dx * 100.0), quantizeFloor(dy * 100.0), Int64(source)],
            bufferName: "scrolls"
        ) else { return false }
        scrolls.append(ScrollEvent(
            dx: dx, dy: dy, t: t,
            trusted: trusted == 0 ? 0 : 1, source: source
        ))
        if scrolls.count > eventCap {
            scrolls.removeFirst(scrolls.count - eventCap)
        }
        return true
    }

    @discardableResult
    public func feedInput(
        t: Double, inputType: Int, trusted: Int
    ) -> Bool {
        guard t.isFinite, t >= 0.0 else {
            reject()
            return false
        }
        guard inputType >= 0 && inputType <= 5 else {
            reject()
            return false
        }
        guard registerAccepted(
            t: t, slot: .inputs,
            quantized: [4, Int64(inputType)],
            bufferName: "inputs"
        ) else { return false }
        inputs.append(InputEvent(
            t: t, inputType: inputType, trusted: trusted == 0 ? 0 : 1
        ))
        if inputs.count > eventCap {
            inputs.removeFirst(inputs.count - eventCap)
        }
        return true
    }

    // MARK: - Canales v1.1 (sin interfaz)

    @discardableResult
    public func feedButton(
        t: Double, kind: Int, button: Int, trusted: Int
    ) -> Bool {
        guard t.isFinite, t >= 0.0 else {
            reject()
            return false
        }
        guard kind == 0 || kind == 1 else {
            reject()
            return false
        }
        guard button >= 0 && button <= 255 else {
            reject()
            return false
        }
        guard registerAccepted(
            t: t, slot: .buttons,
            quantized: [5, Int64(kind), Int64(button)],
            bufferName: "buttons"
        ) else { return false }
        buttons.append(ButtonEvent(
            t: t, kind: kind, button: button,
            trusted: trusted == 0 ? 0 : 1
        ))
        if buttons.count > eventCap {
            buttons.removeFirst(buttons.count - eventCap)
        }
        return true
    }

    @discardableResult
    public func feedAxis(
        t: Double, axis: Int, value: Double, trusted: Int
    ) -> Bool {
        guard t.isFinite, value.isFinite, t >= 0.0 else {
            reject()
            return false
        }
        guard axis >= 0 && axis <= 3 else {
            reject()
            return false
        }
        guard registerAccepted(
            t: t, slot: .axes,
            quantized: [6, Int64(axis), quantizeFloor(value * 1000.0)],
            bufferName: "axes"
        ) else { return false }
        axes.append(AxisEvent(
            t: t, axis: axis, value: value,
            trusted: trusted == 0 ? 0 : 1
        ))
        if axes.count > eventCap {
            axes.removeFirst(axes.count - eventCap)
        }
        return true
    }

    @discardableResult
    public func feedDiscrete(
        t: Double, category: Int, trusted: Int
    ) -> Bool {
        guard t.isFinite, t >= 0.0 else {
            reject()
            return false
        }
        guard category >= 0 && category <= 15 else {
            reject()
            return false
        }
        guard registerAccepted(
            t: t, slot: .discretes,
            quantized: [7, Int64(category)],
            bufferName: "discretes"
        ) else { return false }
        discretes.append(DiscreteEvent(
            t: t, category: category,
            trusted: trusted == 0 ? 0 : 1
        ))
        if discretes.count > eventCap {
            discretes.removeFirst(discretes.count - eventCap)
        }
        return true
    }

    // MARK: - Canales v1.2 (antimanipulación) y MAX MODE

    @discardableResult
    public func feedChallenge(
        t: Double, category: Int, trusted: Int
    ) -> Bool {
        guard t.isFinite, t >= 0.0 else {
            reject()
            return false
        }
        guard category >= 0 && category <= 15 else {
            reject()
            return false
        }
        guard registerAccepted(
            t: t, slot: .challenges,
            quantized: [8, Int64(category)],
            bufferName: "challenges"
        ) else { return false }
        challenges.append(ChallengeEvent(
            t: t, category: category,
            trusted: trusted == 0 ? 0 : 1
        ))
        if challenges.count > eventCap {
            challenges.removeFirst(challenges.count - eventCap)
        }
        return true
    }

    /// Hash de cadena FNV-1a del stream (offset FNV si no hay muestras).
    public func streamHash() -> UInt64 {
        return streamHashState
    }

    /// MAX MODE exige reconocimiento explícito (ack). Sin ack no se activa
    /// y el intento queda auditado como max_mode_denied.
    @discardableResult
    public func setMaxMode(enabled: Bool, ack: Bool = false) -> Bool {
        if enabled && !ack {
            auditEvent("max_mode_denied")
            return false
        }
        maxModeEnabled = enabled
        auditEvent(enabled ? "max_mode_enabled" : "max_mode_disabled")
        return true
    }

    /// Vacía trazas exactas y registro de orden (la auditoría queda).
    public func clearMaxTrace() {
        exactKeys.removeAll(keepingCapacity: false)
        exactClicks.removeAll(keepingCapacity: false)
        feedLog.removeAll(keepingCapacity: false)
        auditEvent("trace_cleared")
    }

    /// MAX MODE: identidad exacta de tecla (id opaco 0..1023, nunca el
    /// carácter). Alimenta el buffer numérico normal; la identidad exacta
    /// solo se guarda si MAX MODE está activo y la muestra no es sensible.
    @discardableResult
    public func feedKeyExact(
        t: Double, kind: Int, keyId: Int, category: Int, trusted: Int,
        sensitive: Bool = false
    ) -> Bool {
        guard t.isFinite, t >= 0.0 else {
            reject()
            return false
        }
        guard kind == 0 || kind == 1 else {
            reject()
            return false
        }
        guard keyId >= 0 && keyId <= 1023 else {
            reject()
            return false
        }
        guard category >= 0 && category <= 7 else {
            reject()
            return false
        }
        guard feedKey(t: t, kind: kind, category: category, trusted: trusted) else {
            return false
        }
        if sensitive {
            sensitiveOmitted += 1
        } else if maxModeEnabled {
            exactKeys.append(ExactKeyEvent(
                t: t, kind: kind, keyId: keyId,
                trusted: trusted == 0 ? 0 : 1
            ))
            if exactKeys.count > exactCap {
                exactKeys.removeFirst(exactKeys.count - exactCap)
            }
        }
        return true
    }

    /// MAX MODE: clic exacto (posición completa) salvo muestra sensible,
    /// en cuyo caso solo queda timing y categoría numérica.
    @discardableResult
    public func feedClickExact(
        x: Double, y: Double, t: Double, kind: Int, button: Int, trusted: Int,
        sensitive: Bool = false
    ) -> Bool {
        guard x.isFinite, y.isFinite, t.isFinite, t >= 0.0 else {
            reject()
            return false
        }
        guard kind == 0 || kind == 1 else {
            reject()
            return false
        }
        guard feedClick(
            x: x, y: y, t: t, kind: kind, button: button, trusted: trusted
        ) else {
            return false
        }
        if sensitive {
            sensitiveOmitted += 1
        } else if maxModeEnabled {
            exactClicks.append(ExactClickEvent(
                x: x, y: y, t: t, kind: kind, button: button,
                trusted: trusted == 0 ? 0 : 1
            ))
            if exactClicks.count > exactCap {
                exactClicks.removeFirst(exactClicks.count - exactCap)
            }
        }
        return true
    }

    // MARK: - Reinicio y contadores

    /// Número acumulado de muestras rechazadas.
    public func rejectedCount() -> UInt64 {
        return UInt64(rejected)
    }

    public func reset() {
        points.removeAll(keepingCapacity: false)
        clicks.removeAll(keepingCapacity: false)
        keys.removeAll(keepingCapacity: false)
        scrolls.removeAll(keepingCapacity: false)
        inputs.removeAll(keepingCapacity: false)
        buttons.removeAll(keepingCapacity: false)
        axes.removeAll(keepingCapacity: false)
        discretes.removeAll(keepingCapacity: false)
        challenges.removeAll(keepingCapacity: false)
        exactKeys.removeAll(keepingCapacity: false)
        exactClicks.removeAll(keepingCapacity: false)
        feedLog.removeAll(keepingCapacity: false)
        feedSeq = 0
        streamHashState = fnvOffset
        windowHash = fnvOffset
        windowCount = 0
        windowFirst = nil
        windowVaried = false
        replaySuspected = false
        seenBuffers.removeAll(keepingCapacity: false)
        // Las huellas de replay SOBREVIVEN al reset (anti-replay), igual que
        // la auditoría y sensitiveOmitted; maxMode tampoco cambia.
        lastTimeGlobal = 0.0
        lastPoints = 0.0
        lastClicks = 0.0
        lastKeys = 0.0
        lastScrolls = 0.0
        lastInputs = 0.0
        lastButtons = 0.0
        lastAxes = 0.0
        lastDiscretes = 0.0
        lastChallenges = 0.0
        accepted = 0
        rejected = 0
        rollbacks = 0
        integrityFailed = false
        aiCounter = 0
        humanCounter = 0
        state = .measuring
    }

    // MARK: - Evaluación

    private func emptyVerdict() -> Verdict {
        return Verdict(rejected: UInt64(rejected))
    }

    private func prune(cutoff: Double) {
        points = points.filter { $0.t >= cutoff }
        clicks = clicks.filter { $0.t >= cutoff }
        keys = keys.filter { $0.t >= cutoff }
        scrolls = scrolls.filter { $0.t >= cutoff }
        inputs = inputs.filter { $0.t >= cutoff }
        buttons = buttons.filter { $0.t >= cutoff }
        axes = axes.filter { $0.t >= cutoff }
        discretes = discretes.filter { $0.t >= cutoff }
        challenges = challenges.filter { $0.t >= cutoff }
    }

    /// Orden estable por tiempo (empates conservan el orden de inserción),
    /// equivalente al sorted() estable de Python.
    private func stableSorted<T>(_ items: [T], time: (T) -> Double) -> [T] {
        return items.enumerated().sorted { lhs, rhs in
            let lt = time(lhs.element)
            let rt = time(rhs.element)
            if lt != rt { return lt < rt }
            return lhs.offset < rhs.offset
        }.map { $0.element }
    }

    public func evaluate(now: Double? = nil) -> Verdict {
        if integrityFailed {
            aiCounter = 0
            humanCounter = 0
            state = .measuring
            return emptyVerdict()
        }
        let totalSeen = accepted + rejected
        if rejected >= 3 && rejected * 2 > totalSeen {
            integrityFailed = true
            aiCounter = 0
            humanCounter = 0
            state = .measuring
            return emptyVerdict()
        }
        if totalSeen == 0 || (
            points.isEmpty && clicks.isEmpty && keys.isEmpty &&
            scrolls.isEmpty && inputs.isEmpty && buttons.isEmpty &&
            axes.isEmpty && discretes.isEmpty && challenges.isEmpty
        ) {
            return Verdict(rejected: UInt64(rejected))
        }
        let hasFiniteNow: Bool
        let nowValue: Double
        if let now, now.isFinite {
            hasFiniteNow = true
            nowValue = now
        } else {
            hasFiniteNow = false
            nowValue = lastTimeGlobal
        }
        if hasFiniteNow && nowValue < lastTimeGlobal - 5.0 {
            integrityFailed = true
            state = .measuring
            return emptyVerdict()
        }
        let current = hasFiniteNow ? nowValue : lastTimeGlobal
        let cutoff = Swift.max(current, lastTimeGlobal) - maxAgeMs
        prune(cutoff: cutoff)

        var allTimes: [Double] = []
        allTimes.reserveCapacity(points.count + clicks.count + keys.count + scrolls.count + inputs.count + buttons.count + axes.count + discretes.count + challenges.count)
        allTimes.append(contentsOf: points.map { $0.t })
        allTimes.append(contentsOf: clicks.map { $0.t })
        allTimes.append(contentsOf: keys.map { $0.t })
        allTimes.append(contentsOf: scrolls.map { $0.t })
        allTimes.append(contentsOf: inputs.map { $0.t })
        allTimes.append(contentsOf: buttons.map { $0.t })
        allTimes.append(contentsOf: axes.map { $0.t })
        allTimes.append(contentsOf: discretes.map { $0.t })
        allTimes.append(contentsOf: challenges.map { $0.t })
        if allTimes.isEmpty {
            return Verdict(rejected: UInt64(rejected))
        }
        let span = allTimes.max()! - allTimes.min()!

        let (metrics, volume) = computeMetrics()
        let signals: [(Double?, Double)] = [
            (weighted(metrics, [("warp", 0.45), ("hover", 0.30), ("density", 0.25)]), 0.28),
            (weighted(metrics, [("burst", 0.30), ("cadence", 0.25), ("clickHold", 0.20), ("noApproach", 0.25)]), 0.30),
            (weighted(metrics, [
                ("keyRhythm", 0.22), ("zeroHold", 0.18), ("keyHold", 0.25),
                ("orphanText", 0.15), ("paste", 0.10), ("textRhythm", 0.10),
            ]), 0.24),
            (weighted(metrics, [("scrollUniformity", 1.0)]), 0.10),
            (weighted(metrics, [("untrusted", 1.0)]), 0.08),
            (weighted(metrics, [
                ("buttonRhythm", 0.35), ("buttonHold", 0.20),
                ("zeroButtonHold", 0.15), ("discreteRhythm", 0.20),
                ("discreteBurst", 0.10),
            ]), 0.12),
            (weighted(metrics, [("axisUniformity", 1.0)]), 0.08),
            (weighted(metrics, [("challengeRisk", 1.0)]), 0.10),
        ]
        var totalWeight = 0.0
        var accumulated = 0.0
        for (value, weight) in signals {
            guard let value else { continue }
            totalWeight += weight
            accumulated += weight * value
        }
        let score = totalWeight > 0.0 ? clamp(accumulated / totalWeight, 0.0, 1.0) : 0.0

        let units =
            2.0 * Double(volume.downs)
            + Double(volume.clickIntervals)
            + Double(volume.keyDowns)
            + Double(volume.inputs)
            + Double(volume.wheelScrolls)
            + Double(volume.moves) / 5.0
            + Double(volume.buttonDowns)
            + Double(volume.discreteEvents)
            + Double(volume.axisSamples) / 10.0
            + Double(volume.answered)
        let confidence = clamp(units / 60.0, 0.0, 1.0)

        var signatures = computeSignatures(metrics: metrics, volume: volume)
        if replaySuspected {
            signatures.insert(
                Signature(id: "replay-attack", risk: 1.0, confidence: 1.0), at: 0
            )
        }
        let top = signatures.first

        if replaySuspected {
            // Fail-closed: estado measuring forzado; score/confianza quedan
            // solo como forense y la firma replay-attack va primera.
            aiCounter = 0
            humanCounter = 0
            state = .measuring
        } else if confidence < evidenceMin {
            aiCounter = 0
            humanCounter = 0
            state = .measuring
        } else if decisiveSignatures, let top, top.risk >= decisiveThreshold {
            state = .ai
            aiCounter = confirmations
            humanCounter = 0
        } else {
            if score >= aiMin {
                aiCounter += 1
                humanCounter = 0
            } else if score <= humanMax && confidence >= humanEvidenceMin && span >= humanSpanMs {
                humanCounter += 1
                aiCounter = 0
            } else {
                aiCounter = 0
                humanCounter = 0
            }
            if aiCounter >= confirmations {
                state = .ai
            } else if humanCounter >= confirmations {
                state = .human
            } else if state != .ai && state != .human {
                state = .measuring
            }
        }

        return Verdict(
            state: state,
            score: score,
            confidence: confidence,
            spanMs: span,
            signature: top?.id,
            signatureRisk: top?.risk ?? 0.0,
            signatures: signatures,
            rejected: UInt64(rejected)
        )
    }

    // MARK: - Informe MAX MODE (debugReport)

    /// Informe de diagnóstico completo en JSON (mismas claves que la
    /// referencia). Cada llamada queda auditada (report_exported) dentro
    /// del propio informe. Fuera de MAX MODE las listas exactas van vacías.
    public func debugReport() -> String {
        auditEvent("report_exported")
        let (metrics, _) = computeMetrics()
        func jsonBool(_ value: Bool) -> String { value ? "true" : "false" }
        func jsonDouble(_ value: Double) -> String {
            value.isFinite ? "\(value)" : "0"
        }
        let metricOrder = [
            "burst", "cadence", "clickHold", "warp", "noApproach", "hover",
            "density", "untrusted", "clickRhythm", "keyRhythm", "zeroHold",
            "keyHold", "paste", "orphanText", "textRhythm", "exactRhythm",
            "scrollUniformity", "buttonRhythm", "buttonHold",
            "zeroButtonHold", "discreteRhythm", "discreteBurst",
            "axisUniformity", "challengeRisk",
        ]
        var metricParts: [String] = []
        for name in metricOrder {
            if let value = metrics[name] {
                metricParts.append("\"\(name)\":\(jsonDouble(value))")
            }
        }
        let signalSets: [(String, [(String, Double)])] = [
            ("mouse", [("warp", 0.45), ("hover", 0.30), ("density", 0.25)]),
            ("click", [("burst", 0.30), ("cadence", 0.25), ("clickHold", 0.20), ("noApproach", 0.25)]),
            ("keyboard", [("keyRhythm", 0.22), ("zeroHold", 0.18), ("keyHold", 0.25), ("orphanText", 0.15), ("paste", 0.10), ("textRhythm", 0.10)]),
            ("scroll", [("scrollUniformity", 1.0)]),
            ("guardrail", [("untrusted", 1.0)]),
            ("discrete", [("buttonRhythm", 0.35), ("buttonHold", 0.20), ("zeroButtonHold", 0.15), ("discreteRhythm", 0.20), ("discreteBurst", 0.10)]),
            ("analog", [("axisUniformity", 1.0)]),
            ("challenge", [("challengeRisk", 1.0)]),
        ]
        var signalParts: [String] = []
        for (name, weights) in signalSets {
            if let value = weighted(metrics, weights) {
                signalParts.append("\"\(name)\":\(jsonDouble(value))")
            }
        }
        var maxRun = 0
        var run = 0
        var previousBuffer: String? = nil
        for entry in feedLog {
            if entry.buffer == previousBuffer {
                run += 1
            } else {
                previousBuffer = entry.buffer
                run = 1
            }
            if run > maxRun { maxRun = run }
        }
        var allTimes: [Double] = []
        allTimes.append(contentsOf: points.map { $0.t })
        allTimes.append(contentsOf: clicks.map { $0.t })
        allTimes.append(contentsOf: keys.map { $0.t })
        allTimes.append(contentsOf: scrolls.map { $0.t })
        allTimes.append(contentsOf: inputs.map { $0.t })
        allTimes.append(contentsOf: buttons.map { $0.t })
        allTimes.append(contentsOf: axes.map { $0.t })
        allTimes.append(contentsOf: discretes.map { $0.t })
        allTimes.append(contentsOf: challenges.map { $0.t })
        var quantizedCount = 0
        for t in allTimes where quantizeFloor(t) % 4 == 0 {
            quantizedCount += 1
        }
        let quantizedShare = allTimes.isEmpty
            ? 0.0
            : Double(quantizedCount) / Double(allTimes.count)
        let reportResponses = (
            buttons.filter { $0.kind == 0 }.map { $0.t }
            + clicks.filter { $0.kind == 0 && $0.button == primaryButton }.map { $0.t }
            + keys.filter { $0.kind == 0 }.map { $0.t }
        ).sorted()
        let sortedChallenges = stableSorted(challenges, time: { $0.t })
        let reportPairing = challengePairing(
            sortedChallenges.map { $0.t }, reportResponses
        )
        var challengeParts: [String] = []
        for (t, rt) in reportPairing {
            if let rt {
                challengeParts.append("{\"t\":\(jsonDouble(t)),\"rt\":\(jsonDouble(rt))}")
            } else {
                challengeParts.append("{\"t\":\(jsonDouble(t)),\"rt\":null}")
            }
        }
        let auditJson = auditLog.map { "\"\($0)\"" }.joined(separator: ",")
        var exactKeysJson = ""
        var exactClicksJson = ""
        if maxModeEnabled {
            exactKeysJson = exactKeys.map {
                "{\"t\":\(jsonDouble($0.t)),\"kind\":\($0.kind),\"key\":\($0.keyId)}"
            }.joined(separator: ",")
            exactClicksJson = exactClicks.map {
                "{\"x\":\(jsonDouble($0.x)),\"y\":\(jsonDouble($0.y)),\"t\":\(jsonDouble($0.t)),\"kind\":\($0.kind),\"button\":\($0.button)}"
            }.joined(separator: ",")
        }
        return "{\"maxMode\":\(jsonBool(maxModeEnabled)),\"ethicsAck\":\(jsonBool(maxModeEnabled)),\"streamHash\":\(streamHashState),\"replaySuspected\":\(jsonBool(replaySuspected)),\"fingerprints\":\(fingerprints.count),\"feedLog\":\(feedLog.count),\"maxFeedRun\":\(maxRun),\"quantizedShare4ms\":\(jsonDouble(quantizedShare)),\"sensitiveOmitted\":\(sensitiveOmitted),\"buffers\":{\"points\":\(points.count),\"clicks\":\(clicks.count),\"keys\":\(keys.count),\"scrolls\":\(scrolls.count),\"inputs\":\(inputs.count),\"buttons\":\(buttons.count),\"axes\":\(axes.count),\"discretes\":\(discretes.count),\"challenges\":\(challenges.count)},\"metrics\":{\(metricParts.joined(separator: ","))},\"signals\":{\(signalParts.joined(separator: ","))},\"challenges\":[\(challengeParts.joined(separator: ","))],\"audit\":[\(auditJson)],\"exactKeys\":[\(exactKeysJson)],\"exactClicks\":[\(exactClicksJson)]}"
    }

    // MARK: - Métricas, señales y firmas

private func computeMetrics() -> ([String: Double], Volume) {
        // v1.1: moves incluye ratón (0), pluma (1) y táctil (2); "other" (3) no.
        let moves = stableSorted(
            points.filter { $0.kind == 0 && $0.pointerType != 3 },
            time: { $0.t }
        )
        let sortedClicks = stableSorted(clicks, time: { $0.t })
        let sortedKeys = stableSorted(keys, time: { $0.t })
        let sortedScrolls = stableSorted(scrolls, time: { $0.t })
        let sortedInputs = stableSorted(inputs, time: { $0.t })
        let sortedButtons = stableSorted(buttons, time: { $0.t })
        let sortedAxes = stableSorted(axes, time: { $0.t })
        let sortedDiscretes = stableSorted(discretes, time: { $0.t })
        let sortedChallenges = stableSorted(challenges, time: { $0.t })

        let downs = sortedClicks.filter { $0.kind == 0 && $0.button == primaryButton }
        let keyDowns = sortedKeys.filter { $0.kind == 0 }

        // Holds de clic: down seguido inmediatamente por up del mismo botón.
        var clickHolds: [Double] = []
        if sortedClicks.count > 1 {
            for index in 0..<(sortedClicks.count - 1) {
                let down = sortedClicks[index]
                let up = sortedClicks[index + 1]
                if down.kind != 0 || up.kind != 1 || down.button != up.button {
                    continue
                }
                let duration = up.t - down.t
                if duration >= 0.0 && duration <= maxHoldMs {
                    clickHolds.append(duration)
                }
            }
        }

        // Holds de tecla: down seguido inmediatamente por up.
        var keyHolds: [Double] = []
        if sortedKeys.count > 1 {
            for index in 0..<(sortedKeys.count - 1) {
                let down = sortedKeys[index]
                let up = sortedKeys[index + 1]
                if down.kind != 0 || up.kind != 1 {
                    continue
                }
                let duration = up.t - down.t
                if duration >= 0.0 && duration <= maxHoldMs {
                    keyHolds.append(duration)
                }
            }
        }

        // Clics de navegación: primero o a >= 24 px del down anterior.
        var navigation: [ClickEvent] = []
        for (index, click) in downs.enumerated() {
            if index == 0 {
                navigation.append(click)
            } else {
                let previous = downs[index - 1]
                if distance(click.x - previous.x, click.y - previous.y) >= 24.0 {
                    navigation.append(click)
                }
            }
        }

        // warp: saltos grandes entre moves consecutivos con 0 < dt <= 24 ms.
        var warp: Double?
        var pairs = 0
        var jumps = 0
        if moves.count > 1 {
            for index in 1..<moves.count {
                let dt = moves[index].t - moves[index - 1].t
                if !(dt > 0.0 && dt <= 24.0) { continue }
                pairs += 1
                if distance(
                    moves[index].x - moves[index - 1].x,
                    moves[index].y - moves[index - 1].y
                ) >= 180.0 {
                    jumps += 1
                }
            }
        }
        if pairs >= 5 {
            warp = linear(Double(jumps) / Double(pairs), 0.15, 0.6)
        }

        // noApproach: clics de navegación sin al menos 3 moves cercanos en 200 ms.
        var noApproach: Double?
        if navigation.count >= 4 {
            if moves.isEmpty {
                noApproach = 1.0
            } else {
                var missing = 0
                for click in navigation {
                    var close = 0
                    for move in moves {
                        let dt = click.t - move.t
                        if dt < 0.0 { break }
                        if dt > 200.0 { continue }
                        if distance(move.x - click.x, move.y - click.y) <= 40.0 {
                            close += 1
                        }
                    }
                    if close < 3 { missing += 1 }
                }
                noApproach = linear(
                    Double(missing) / Double(navigation.count),
                    0.3, 0.8
                )
            }
        }

        // hover: dwell hasta la primera muestra a <= 16 px en los 500 ms previos.
        var hover: Double?
        if navigation.count >= 4 && !moves.isEmpty {
            var dwells: [Double] = []
            for click in navigation {
                for move in moves {
                    let dt = click.t - move.t
                    if dt < 0.0 { break }
                    if dt > 500.0 { continue }
                    if distance(move.x - click.x, move.y - click.y) <= 16.0 {
                        dwells.append(dt)
                        break
                    }
                }
            }
            if dwells.count >= 3 {
                hover = 1.0 - linear(median(dwells), 40.0, 140.0)
            }
        }

        // density: moves por clic de navegación.
        var density: Double?
        if navigation.count >= 4 && !moves.isEmpty {
            density = 1.0 - linear(
                Double(moves.count) / Double(navigation.count),
                3.0, 12.0
            )
        }

        // burst: máximo de downs en una ventana deslizante de 2000 ms.
        var burst: Double?
        if downs.count >= 8 {
            var best = 0
            var end = 0
            for start in 0..<downs.count {
                if end < start { end = start }
                while end < downs.count && downs[end].t - downs[start].t <= 2000.0 {
                    end += 1
                }
                let width = end - start
                if width > best { best = width }
            }
            burst = linear(Double(best) / 2.0, 2.5, 5.0)
        }

        // cadence: regularidad de intervalos down->down.
        let clickIntervals = intervals(downs.map { $0.t })
        var cadence: Double?
        if clickIntervals.count >= 8 {
            let mu = mean(clickIntervals)
            if mu > 0.0 && mu <= 600.0 {
                cadence = 1.0 - linear(cv(clickIntervals), 0.08, 0.35)
            }
        }

        var clickHold: Double?
        if clickHolds.count >= 5 {
            clickHold = 1.0 - linear(median(clickHolds), 8.0, 45.0)
        }

        let clickRhythm = formulaRhythm(clickIntervals)
        let keyIntervals = intervals(keyDowns.map { $0.t })
        let keyRhythm = formulaRhythm(keyIntervals)

        var zeroHold: Double?
        if keyHolds.count >= 5 {
            let zeros = keyHolds.filter { $0 <= 5.0 }.count
            zeroHold = linear(Double(zeros) / Double(keyHolds.count), 0.3, 0.85)
        }

        var keyHold: Double?
        if keyHolds.count >= 5 {
            keyHold = 1.0 - linear(median(keyHolds), 30.0, 70.0)
        }

        var paste: Double?
        if sortedInputs.count >= 3 {
            let pasted = sortedInputs.filter { $0.inputType == 1 || $0.inputType == 2 }.count
            paste = linear(
                Double(pasted) / Double(sortedInputs.count),
                0.5, 0.9
            )
        }

        // orphanText: inserts (tipo 0 o 3) sin keydown en los 1000 ms previos.
        let inserts = sortedInputs.filter { $0.inputType == 0 || $0.inputType == 3 }
        var orphanText: Double?
        if inserts.count >= 3 {
            let keyTimes = keyDowns.map { $0.t }
            var orphan = 0
            for item in inserts {
                var preceded = false
                for keyTime in keyTimes.reversed() {
                    let dt = item.t - keyTime
                    if dt < 0.0 { continue }
                    preceded = dt <= 1000.0
                    break
                }
                if !preceded { orphan += 1 }
            }
            orphanText = linear(
                Double(orphan) / Double(inserts.count),
                0.15, 0.7
            )
        }

        let inputTimes = sortedInputs.map { $0.t }
        let textRhythm = formulaRhythm(intervals(inputTimes))
        let exactRhythm = clickRhythm ?? keyRhythm

        // scrollUniformity: rueda (source 0) sobre |dy|; si hay < 8, document.
        let deltas = sortedScrolls.filter { $0.source == 0 }.map { abs($0.dy) }
        var uniformityDeltas = deltas
        if uniformityDeltas.count < 8 {
            uniformityDeltas = sortedScrolls.filter { $0.source == 1 }.map { abs($0.dy) }
        }
        var scrollUniformity: Double?
        if uniformityDeltas.count >= 8 && mean(uniformityDeltas) > 0.0 {
            scrollUniformity = 1.0 - linear(cv(uniformityDeltas), 0.08, 0.50)
        }

        // Canales v1.1: botones, discretos y ejes.
        let buttonDownsList = sortedButtons.filter { $0.kind == 0 }
        let buttonIntervals = intervals(buttonDownsList.map { $0.t })
        let buttonRhythm = formulaRhythm(buttonIntervals)

        var buttonHolds: [Double] = []
        if sortedButtons.count > 1 {
            for index in 0..<(sortedButtons.count - 1) {
                let down = sortedButtons[index]
                let up = sortedButtons[index + 1]
                if down.kind != 0 || up.kind != 1 {
                    continue
                }
                let duration = up.t - down.t
                if duration >= 0.0 && duration <= maxHoldMs {
                    buttonHolds.append(duration)
                }
            }
        }

        var buttonHold: Double?
        if buttonHolds.count >= 5 {
            buttonHold = 1.0 - linear(median(buttonHolds), 8.0, 45.0)
        }

        var zeroButtonHold: Double?
        if buttonHolds.count >= 5 {
            let zeros = buttonHolds.filter { $0 <= 5.0 }.count
            zeroButtonHold = linear(
                Double(zeros) / Double(buttonHolds.count), 0.3, 0.85
            )
        }

        let discreteTimes = sortedDiscretes.map { $0.t }
        let discreteRhythm = formulaRhythm(intervals(discreteTimes))

        var discreteBurst: Double?
        if discreteTimes.count >= 8 {
            var best = 0
            var end = 0
            for start in 0..<discreteTimes.count {
                if end < start { end = start }
                while end < discreteTimes.count
                    && discreteTimes[end] - discreteTimes[start] <= 2000.0 {
                    end += 1
                }
                let width = end - start
                if width > best { best = width }
            }
            discreteBurst = linear(Double(best) / 2.0, 2.5, 5.0)
        }

        var axisDiffs: [Double] = []
        for axisId in 0..<4 {
            let series = sortedAxes.filter { $0.axis == axisId }
            if series.count > 1 {
                for index in 1..<series.count {
                    axisDiffs.append(abs(series[index].value - series[index - 1].value))
                }
            }
        }

        var axisUniformity: Double?
        if axisDiffs.count >= 8 && mean(axisDiffs) > 0.0 {
            axisUniformity = 1.0 - linear(cv(axisDiffs), 0.08, 0.50)
        }

        // Desafío-respuesta v1.2: siguiente pulsación (botón/clic/tecla
        // down) en [t, t+2000] sin reutilizar respuestas.
        let responseTimes = (
            buttonDownsList.map { $0.t }
            + downs.map { $0.t }
            + keyDowns.map { $0.t }
        ).sorted()
        let pairing = challengePairing(sortedChallenges.map { $0.t }, responseTimes)
        let answeredRts = pairing.compactMap { $0.1 }
        var challengeRisk: Double?
        if sortedChallenges.count >= 4 {
            let unanswered =
                1.0 - Double(answeredRts.count) / Double(sortedChallenges.count)
            let tooFast = answeredRts.isEmpty
                ? 0.0
                : Double(answeredRts.filter { $0 < 80.0 }.count)
                    / Double(answeredRts.count)
            let cvComponent = answeredRts.count >= 4
                ? 1.0 - linear(cv(answeredRts), 0.08, 0.35)
                : 0.0
            challengeRisk = clamp(
                0.5 * linear(unanswered, 0.1, 0.6)
                + 0.3 * linear(tooFast, 0.05, 0.5)
                + 0.2 * cvComponent,
                0.0, 1.0
            )
        }

        // Eventos globales: moves + clicks + keys + inputs + botones + discretos.
        let globalEvents =
            moves.count + sortedClicks.count + sortedKeys.count + sortedInputs.count
            + sortedButtons.count + sortedDiscretes.count + sortedChallenges.count
        var untrusted: Double?
        var trustedShare: Double?
        if globalEvents >= 8 {
            var trusted = 0
            for item in moves { trusted += item.trusted }
            for item in sortedClicks { trusted += item.trusted }
            for item in sortedKeys { trusted += item.trusted }
            for item in sortedInputs { trusted += item.trusted }
            for item in sortedButtons { trusted += item.trusted }
            for item in sortedDiscretes { trusted += item.trusted }
            for item in sortedChallenges { trusted += item.trusted }
            let share = Double(trusted) / Double(globalEvents)
            trustedShare = share
            untrusted = linear(1.0 - share, 0.15, 0.7)
        }

        var metrics: [String: Double] = [:]
        if let burst { metrics["burst"] = burst }
        if let cadence { metrics["cadence"] = cadence }
        if let clickHold { metrics["clickHold"] = clickHold }
        if let warp { metrics["warp"] = warp }
        if let noApproach { metrics["noApproach"] = noApproach }
        if let hover { metrics["hover"] = hover }
        if let density { metrics["density"] = density }
        if let untrusted { metrics["untrusted"] = untrusted }
        if let clickRhythm { metrics["clickRhythm"] = clickRhythm }
        if let keyRhythm { metrics["keyRhythm"] = keyRhythm }
        if let zeroHold { metrics["zeroHold"] = zeroHold }
        if let keyHold { metrics["keyHold"] = keyHold }
        if let paste { metrics["paste"] = paste }
        if let orphanText { metrics["orphanText"] = orphanText }
        if let textRhythm { metrics["textRhythm"] = textRhythm }
        if let exactRhythm { metrics["exactRhythm"] = exactRhythm }
        if let scrollUniformity { metrics["scrollUniformity"] = scrollUniformity }
        if let buttonRhythm { metrics["buttonRhythm"] = buttonRhythm }
        if let buttonHold { metrics["buttonHold"] = buttonHold }
        if let zeroButtonHold { metrics["zeroButtonHold"] = zeroButtonHold }
        if let discreteRhythm { metrics["discreteRhythm"] = discreteRhythm }
        if let discreteBurst { metrics["discreteBurst"] = discreteBurst }
        if let axisUniformity { metrics["axisUniformity"] = axisUniformity }
        if let challengeRisk { metrics["challengeRisk"] = challengeRisk }

        let volume = Volume(
            moves: moves.count,
            downs: downs.count,
            keyDowns: keyDowns.count,
            inputs: sortedInputs.count,
            wheelScrolls: deltas.count,
            clicks: sortedClicks.count,
            keys: sortedKeys.count,
            globalEvents: globalEvents,
            clickIntervals: clickIntervals.count,
            buttonDowns: buttonDownsList.count,
            discreteEvents: sortedDiscretes.count,
            axisSamples: sortedAxes.count,
            challenges: sortedChallenges.count,
            answered: answeredRts.count,
            navigation: navigation.count,
            trustedShare: trustedShare ?? -1.0
        )
        return (metrics, volume)
    }

    private func computeSignatures(metrics: [String: Double], volume: Volume) -> [Signature] {
        func combine(_ weights: [(String, Double)], _ minStrong: Int) -> Double {
            var total = 0.0
            var accumulated = 0.0
            var strong = 0
            for (name, weight) in weights {
                guard let value = metrics[name] else { continue }
                total += weight
                accumulated += weight * value
                if value >= strongThreshold { strong += 1 }
            }
            if total <= 0.0 { return 0.0 }
            let base = accumulated / total
            let factor = linear(Double(strong), 1.0, Double(Swift.max(2, minStrong)))
            return clamp(base * factor, 0.0, 1.0)
        }

        let trusted = volume.trustedShare
        let downs = Double(volume.downs)
        let navigation = Double(volume.navigation)
        let units =
            downs + Double(volume.keyDowns) + Double(volume.inputs)
            + Double(volume.moves / 4)
            + Double(volume.buttonDowns) + Double(volume.discreteEvents)
        let confidence = clamp(units / 30.0, 0.0, 1.0)
        var found: [Signature] = []

        // openai-skydive
        if trusted >= 0.0 && trusted >= 0.8 && downs >= 10.0
            && navigation >= 4.0 && metrics["warp"] != nil {
            let risk = combine([
                ("burst", 0.20), ("cadence", 0.14), ("warp", 0.18),
                ("noApproach", 0.14), ("hover", 0.14),
                ("clickHold", 0.10), ("density", 0.10),
            ], 3)
            if risk > 0.0 {
                found.append(Signature(
                    id: "openai-skydive", risk: risk, confidence: confidence
                ))
            }
        }

        // os-computer-use: máximo entre bloque de puntero y bloque de teclado.
        if trusted >= 0.0 && trusted >= 0.8 {
            let pointer = combine([
                ("warp", 0.30), ("noApproach", 0.20), ("hover", 0.20),
                ("clickHold", 0.15), ("density", 0.15),
            ], 2)
            let keyboard = combine([
                ("zeroHold", 0.50), ("exactRhythm", 0.30), ("orphanText", 0.20),
            ], 2)
            let risk = Swift.max(pointer, keyboard)
            if risk > 0.0 {
                found.append(Signature(
                    id: "os-computer-use", risk: risk, confidence: confidence
                ))
            }
        }

        // cdp-automation
        if trusted >= 0.0 && trusted <= 0.6 && volume.globalEvents >= 10 {
            let risk = combine([
                ("untrusted", 0.35), ("exactRhythm", 0.30),
                ("noApproach", 0.20), ("clickHold", 0.10), ("zeroHold", 0.05),
            ], 2)
            if risk > 0.0 {
                found.append(Signature(
                    id: "cdp-automation", risk: risk, confidence: confidence
                ))
            }
        }

        // cloud-browser-agent
        if trusted >= 0.0 && trusted <= 0.7
            && (volume.inputs >= 3 || volume.navigation >= 4) {
            let risk = combine([
                ("untrusted", 0.25), ("paste", 0.30),
                ("orphanText", 0.20), ("noApproach", 0.15),
                ("exactRhythm", 0.10),
            ], 2)
            if risk > 0.0 {
                found.append(Signature(
                    id: "cloud-browser-agent", risk: risk, confidence: confidence
                ))
            }
        }

        // llm-text-agent
        if volume.inputs >= 3
            && Double(volume.keyDowns) <= Double(volume.inputs) * 0.3 {
            let risk = combine([
                ("orphanText", 0.50), ("paste", 0.25), ("textRhythm", 0.25),
            ], 2)
            if risk > 0.0 {
                found.append(Signature(
                    id: "llm-text-agent", risk: risk, confidence: confidence
                ))
            }
        }

        // headless-input-agent (v1.1)
        if volume.buttonDowns + volume.discreteEvents >= 8 {
            let risk = combine([
                ("buttonRhythm", 0.30), ("zeroButtonHold", 0.25),
                ("discreteRhythm", 0.25), ("axisUniformity", 0.20),
            ], 2)
            if risk > 0.0 {
                found.append(Signature(
                    id: "headless-input-agent", risk: risk, confidence: confidence
                ))
            }
        }

        // challenge-evader (v1.2): riesgo directo, sin combine.
        if volume.challenges >= 4, let risk = metrics["challengeRisk"] {
            if risk > 0.0 {
                found.append(Signature(
                    id: "challenge-evader", risk: risk, confidence: confidence
                ))
            }
        }

        // Orden: riesgo descendente; empate por orden de catálogo.
        let order: [String: Int] = [
            "openai-skydive": 0,
            "os-computer-use": 1,
            "cdp-automation": 2,
            "cloud-browser-agent": 3,
            "llm-text-agent": 4,
            "headless-input-agent": 5,
            "challenge-evader": 6,
            "replay-attack": 7,
        ]
        found.sort { lhs, rhs in
            if lhs.risk != rhs.risk { return lhs.risk > rhs.risk }
            return (order[lhs.id] ?? Int.max) < (order[rhs.id] ?? Int.max)
        }
        return found
    }
}
