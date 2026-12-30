// CABI.swift — ABI C estable v1 de spec/include/isthatanai.h mediante @_cdecl.
//
// - Handle opaco: cada instancia envuelve su propio Detector y las firmas de la
//   última evaluación. Sin estado global mutable.
// - Nunca se asigna memoria que el llamador deba liberar: los buffers de salida
//   son del llamador; los ids y la versión apuntan a memoria estática de solo
//   lectura con duración de proceso.
// - Las funciones Swift tienen nombres distintos de las declaraciones C
//   importadas para evitar colisiones; el símbolo exportado es el de la ABI.

import CIsThatAnAI

// Cadenas estáticas (globales inmutables, inicializadas una sola vez).
// Se construyen como [CChar] con terminador NUL explícito para no depender de
// Foundation ni de APIs de bridging.
private func makeStaticCString(_ value: String) -> [CChar] {
    var bytes = Array(value.utf8)
    bytes.append(0)
    return bytes.map { CChar(bitPattern: $0) }
}

private let skydiveCString: [CChar] = makeStaticCString("openai-skydive")
private let osComputerUseCString: [CChar] = makeStaticCString("os-computer-use")
private let cdpAutomationCString: [CChar] = makeStaticCString("cdp-automation")
private let cloudBrowserAgentCString: [CChar] = makeStaticCString("cloud-browser-agent")
private let llmTextAgentCString: [CChar] = makeStaticCString("llm-text-agent")
private let headlessInputAgentCString: [CChar] = makeStaticCString("headless-input-agent")
private let challengeEvaderCString: [CChar] = makeStaticCString("challenge-evader")
private let replayAttackCString: [CChar] = makeStaticCString("replay-attack")
private let unknownSignatureCString: [CChar] = makeStaticCString("unknown")
private let versionCString: [CChar] = makeStaticCString("0.1.0")

private func staticPointer(_ chars: [CChar]) -> UnsafePointer<CChar> {
    // El array es un global inmutable que vive hasta el final del proceso, por
    // lo que su buffer permanece válido tras el cierre del closure.
    return chars.withUnsafeBufferPointer { $0.baseAddress! }
}

private func signaturePointer(for id: String) -> UnsafePointer<CChar> {
    switch id {
    case "openai-skydive": return staticPointer(skydiveCString)
    case "os-computer-use": return staticPointer(osComputerUseCString)
    case "cdp-automation": return staticPointer(cdpAutomationCString)
    case "cloud-browser-agent": return staticPointer(cloudBrowserAgentCString)
    case "llm-text-agent": return staticPointer(llmTextAgentCString)
    case "headless-input-agent": return staticPointer(headlessInputAgentCString)
    case "challenge-evader": return staticPointer(challengeEvaderCString)
    case "replay-attack": return staticPointer(replayAttackCString)
    default: return staticPointer(unknownSignatureCString)
    }
}

// Códigos de la ABI (spec/include/isthatanai.h).
private let istOK: Int32 = 0
private let istRejected: Int32 = 1
private let istInvalidHandle: Int32 = 2

private final class ABIHandle {
    let detector: Detector
    var lastSignatures: [Signature] = []
    /// Bytes del último informe de diagnóstico (propiedad del handle).
    var debugBuffer: [UInt8] = []

    init(detector: Detector) {
        self.detector = detector
    }
}

private func stateCode(_ state: VerdictState) -> Int32 {
    switch state {
    case .measuring: return 0
    case .human: return 1
    case .ai: return 2
    }
}

private func zeroVerdict() -> ist_verdict {
    var out = ist_verdict()
    out.state = 0
    out.score = 0.0
    out.confidence = 0.0
    out.span_ms = 0.0
    out.signature = nil
    out.signature_risk = 0.0
    out.signature_count = 0
    out.rejected = 0
    return out
}

private func box(from handle: UnsafeMutableRawPointer?) -> ABIHandle? {
    guard let handle else { return nil }
    return Unmanaged<ABIHandle>.fromOpaque(UnsafeRawPointer(handle)).takeUnretainedValue()
}

// MARK: - Ciclo de vida

@_cdecl("ist_create")
public func istCreate(_ config: UnsafePointer<ist_config>?) -> UnsafeMutableRawPointer? {
    let detector: Detector
    if let config {
        let raw = config.pointee
        // En la ABI C, confirmations == 0 significa usar el valor por defecto (3).
        let confirmations: Double = raw.confirmations == 0
            ? 3.0
            : Double(raw.confirmations)
        let cfg = Config(
            maxAgeMs: raw.max_age_ms,
            confirmations: confirmations,
            decisiveSignatures: raw.decisive_signatures != 0
        )
        detector = Detector(config: cfg)
    } else {
        detector = Detector()
    }
    let handle = ABIHandle(detector: detector)
    return Unmanaged.passRetained(handle).toOpaque()
}

@_cdecl("ist_destroy")
public func istDestroy(_ handle: UnsafeMutableRawPointer?) {
    guard let handle else { return }
    Unmanaged<ABIHandle>.fromOpaque(UnsafeRawPointer(handle)).release()
}

@_cdecl("ist_reset")
public func istReset(_ handle: UnsafeMutableRawPointer?) {
    guard let handle = box(from: handle) else { return }
    handle.detector.reset()
    handle.lastSignatures.removeAll(keepingCapacity: false)
}

// MARK: - Ingesta

@_cdecl("ist_feed_pointer")
public func istFeedPointer(
    _ handle: UnsafeMutableRawPointer?,
    _ x: Double,
    _ y: Double,
    _ t: Double,
    _ kind: Int32,
    _ pointerType: Int32,
    _ trusted: Int32
) -> Int32 {
    guard let handle = box(from: handle) else { return istInvalidHandle }
    let accepted = handle.detector.feedPointer(
        x: x, y: y, t: t,
        kind: Int(kind), pointerType: Int(pointerType), trusted: Int(trusted)
    )
    return accepted ? istOK : istRejected
}

@_cdecl("ist_feed_click")
public func istFeedClick(
    _ handle: UnsafeMutableRawPointer?,
    _ x: Double,
    _ y: Double,
    _ t: Double,
    _ kind: Int32,
    _ button: Int32,
    _ trusted: Int32
) -> Int32 {
    guard let handle = box(from: handle) else { return istInvalidHandle }
    let accepted = handle.detector.feedClick(
        x: x, y: y, t: t,
        kind: Int(kind), button: Int(button), trusted: Int(trusted)
    )
    return accepted ? istOK : istRejected
}

@_cdecl("ist_feed_key")
public func istFeedKey(
    _ handle: UnsafeMutableRawPointer?,
    _ t: Double,
    _ kind: Int32,
    _ category: Int32,
    _ trusted: Int32
) -> Int32 {
    guard let handle = box(from: handle) else { return istInvalidHandle }
    let accepted = handle.detector.feedKey(
        t: t, kind: Int(kind), category: Int(category), trusted: Int(trusted)
    )
    return accepted ? istOK : istRejected
}

@_cdecl("ist_feed_scroll")
public func istFeedScroll(
    _ handle: UnsafeMutableRawPointer?,
    _ dx: Double,
    _ dy: Double,
    _ t: Double,
    _ trusted: Int32,
    _ source: Int32
) -> Int32 {
    guard let handle = box(from: handle) else { return istInvalidHandle }
    let accepted = handle.detector.feedScroll(
        dx: dx, dy: dy, t: t,
        trusted: Int(trusted), source: Int(source)
    )
    return accepted ? istOK : istRejected
}

@_cdecl("ist_feed_input")
public func istFeedInput(
    _ handle: UnsafeMutableRawPointer?,
    _ t: Double,
    _ inputType: Int32,
    _ trusted: Int32
) -> Int32 {
    guard let handle = box(from: handle) else { return istInvalidHandle }
    let accepted = handle.detector.feedInput(
        t: t, inputType: Int(inputType), trusted: Int(trusted)
    )
    return accepted ? istOK : istRejected
}

@_cdecl("ist_feed_button")
public func istFeedButton(
    _ handle: UnsafeMutableRawPointer?,
    _ t: Double,
    _ kind: Int32,
    _ button: Int32,
    _ trusted: Int32
) -> Int32 {
    guard let handle = box(from: handle) else { return istInvalidHandle }
    let accepted = handle.detector.feedButton(
        t: t, kind: Int(kind), button: Int(button), trusted: Int(trusted)
    )
    return accepted ? istOK : istRejected
}

@_cdecl("ist_feed_axis")
public func istFeedAxis(
    _ handle: UnsafeMutableRawPointer?,
    _ t: Double,
    _ axis: Int32,
    _ value: Double,
    _ trusted: Int32
) -> Int32 {
    guard let handle = box(from: handle) else { return istInvalidHandle }
    let accepted = handle.detector.feedAxis(
        t: t, axis: Int(axis), value: value, trusted: Int(trusted)
    )
    return accepted ? istOK : istRejected
}

@_cdecl("ist_feed_discrete")
public func istFeedDiscrete(
    _ handle: UnsafeMutableRawPointer?,
    _ t: Double,
    _ category: Int32,
    _ trusted: Int32
) -> Int32 {
    guard let handle = box(from: handle) else { return istInvalidHandle }
    let accepted = handle.detector.feedDiscrete(
        t: t, category: Int(category), trusted: Int(trusted)
    )
    return accepted ? istOK : istRejected
}

@_cdecl("ist_feed_challenge")
public func istFeedChallenge(
    _ handle: UnsafeMutableRawPointer?,
    _ t: Double,
    _ category: Int32,
    _ trusted: Int32
) -> Int32 {
    guard let handle = box(from: handle) else { return istInvalidHandle }
    let accepted = handle.detector.feedChallenge(
        t: t, category: Int(category), trusted: Int(trusted)
    )
    return accepted ? istOK : istRejected
}

@_cdecl("ist_stream_hash")
public func istStreamHash(_ handle: UnsafeMutableRawPointer?) -> UInt64 {
    guard let handle = box(from: handle) else { return 0 }
    return handle.detector.streamHash()
}

@_cdecl("ist_set_max_mode")
public func istSetMaxMode(
    _ handle: UnsafeMutableRawPointer?,
    _ enabled: Int32,
    _ acknowledge: Int32
) -> Int32 {
    guard let handle = box(from: handle) else { return 0 }
    let applied = handle.detector.setMaxMode(
        enabled: enabled != 0, ack: acknowledge != 0
    )
    return applied ? 1 : 0
}

@_cdecl("ist_feed_key_exact")
public func istFeedKeyExact(
    _ handle: UnsafeMutableRawPointer?,
    _ t: Double,
    _ kind: Int32,
    _ keyId: Int32,
    _ category: Int32,
    _ trusted: Int32,
    _ sensitive: Int32
) -> Int32 {
    guard let handle = box(from: handle) else { return istInvalidHandle }
    let accepted = handle.detector.feedKeyExact(
        t: t, kind: Int(kind), keyId: Int(keyId), category: Int(category),
        trusted: Int(trusted), sensitive: sensitive != 0
    )
    return accepted ? istOK : istRejected
}

@_cdecl("ist_feed_click_exact")
public func istFeedClickExact(
    _ handle: UnsafeMutableRawPointer?,
    _ x: Double,
    _ y: Double,
    _ t: Double,
    _ kind: Int32,
    _ button: Int32,
    _ trusted: Int32,
    _ sensitive: Int32
) -> Int32 {
    guard let handle = box(from: handle) else { return istInvalidHandle }
    let accepted = handle.detector.feedClickExact(
        x: x, y: y, t: t, kind: Int(kind), button: Int(button),
        trusted: Int(trusted), sensitive: sensitive != 0
    )
    return accepted ? istOK : istRejected
}

@_cdecl("ist_debug_report")
public func istDebugReport(
    _ handle: UnsafeMutableRawPointer?,
    _ out: UnsafeMutablePointer<CChar>?,
    _ capacity: Int32
) -> Int32 {
    guard let handle = box(from: handle) else { return -1 }
    let report = handle.detector.debugReport()
    handle.debugBuffer = Array(report.utf8)
    let needed = Int32(handle.debugBuffer.count)
    if let out, capacity > 0 {
        let copied = Swift.min(handle.debugBuffer.count, Int(capacity) - 1)
        if copied > 0 {
            for index in 0..<copied {
                out[index] = CChar(bitPattern: handle.debugBuffer[index])
            }
        }
        out[copied] = 0
    }
    return needed
}

// MARK: - Evaluación y firmas

@_cdecl("ist_evaluate")
public func istEvaluate(_ handle: UnsafeMutableRawPointer?, _ now: Double) -> ist_verdict {
    guard let handle = box(from: handle) else { return zeroVerdict() }
    let verdict = handle.detector.evaluate(now: now)
    handle.lastSignatures = verdict.signatures

    var out = ist_verdict()
    out.state = stateCode(verdict.state)
    out.score = verdict.score
    out.confidence = verdict.confidence
    out.span_ms = verdict.spanMs
    if let id = verdict.signature {
        out.signature = signaturePointer(for: id)
    } else {
        out.signature = nil
    }
    out.signature_risk = verdict.signatureRisk
    out.signature_count = Int32(verdict.signatures.count)
    out.rejected = verdict.rejected
    return out
}

@_cdecl("ist_signatures")
public func istSignatures(
    _ handle: UnsafeMutableRawPointer?,
    _ out: UnsafeMutablePointer<ist_signature>?,
    _ capacity: Int32
) -> Int32 {
    guard let handle = box(from: handle) else { return -1 }
    let total = handle.lastSignatures.count
    if out == nil || capacity <= 0 {
        return Int32(total)
    }
    let count = Swift.min(Int(capacity), total)
    if let out {
        for index in 0..<count {
            let item = handle.lastSignatures[index]
            var signature = ist_signature()
            signature.id = signaturePointer(for: item.id)
            signature.risk = item.risk
            signature.confidence = item.confidence
            out[index] = signature
        }
    }
    return Int32(total)
}

// MARK: - Metadatos

@_cdecl("ist_abi_version")
public func istAbiVersion() -> UInt32 {
    return 1
}

@_cdecl("ist_version")
public func istVersion() -> UnsafePointer<CChar> {
    return staticPointer(versionCString)
}
