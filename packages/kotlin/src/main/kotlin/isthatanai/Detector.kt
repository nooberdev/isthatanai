package isthatanai

import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.sqrt

/*
 * is-that-an-ai native v1 — port Kotlin puro (JVM).
 *
 * Reglas de diseño:
 *  - Solo números: nunca texto, teclas, rutas ni ventanas.
 *  - Sin red, disco, entorno, reloj del sistema ni aleatoriedad.
 *  - Sin estado global mutable: cada Detector es independiente.
 *  - Sin excepciones en la API pública: lo inválido se rechaza y se cuenta.
 *  - Memoria acotada: puntero 4096, resto 2048; se descarta lo más antiguo.
 *  - Fail closed: sin evidencia el estado es "measuring", nunca "human".
 */

// Índices de buffer (validación de monotonía independiente por categoría).
private const val BUFFER_POINTS = 0
private const val BUFFER_CLICKS = 1
private const val BUFFER_KEYS = 2
private const val BUFFER_SCROLLS = 3
private const val BUFFER_INPUTS = 4
private const val BUFFER_BUTTONS = 5
private const val BUFFER_AXES = 6
private const val BUFFER_DISCRETES = 7
private const val BUFFER_CHALLENGES = 8
private const val BUFFER_COUNT = 9

// Nombres de buffer para el feed log de MAX MODE (ids 0..8 en orden).
private val BUFFER_NAMES = listOf(
    "points", "clicks", "keys", "scrolls", "inputs",
    "buttons", "axes", "discretes", "challenges",
)

// FNV-1a 64 (integridad v1.2): offset y primo canónicos.
private val FNV_OFFSET: ULong = 14695981039346656037uL
private val FNV_PRIME: ULong = 1099511628211uL
private const val REPLAY_WINDOW = 32
private const val FINGERPRINT_CAP = 1024
private const val FEEDLOG_CAP = 8192
private const val AUDIT_CAP = 1024

// Enums canónicos.
private const val MOUSE_POINTER = 0
private const val PRIMARY_BUTTON = 0

// Nombres internos de métricas (no se exponen como texto libre).
private const val METRIC_BURST = "burst"
private const val METRIC_CADENCE = "cadence"
private const val METRIC_CLICK_HOLD = "clickHold"
private const val METRIC_WARP = "warp"
private const val METRIC_NO_APPROACH = "noApproach"
private const val METRIC_HOVER = "hover"
private const val METRIC_DENSITY = "density"
private const val METRIC_UNTRUSTED = "untrusted"
private const val METRIC_CLICK_RHYTHM = "clickRhythm"
private const val METRIC_KEY_RHYTHM = "keyRhythm"
private const val METRIC_ZERO_HOLD = "zeroHold"
private const val METRIC_KEY_HOLD = "keyHold"
private const val METRIC_PASTE = "paste"
private const val METRIC_ORPHAN_TEXT = "orphanText"
private const val METRIC_TEXT_RHYTHM = "textRhythm"
private const val METRIC_EXACT_RHYTHM = "exactRhythm"
private const val METRIC_SCROLL_UNIFORMITY = "scrollUniformity"
private const val METRIC_BUTTON_RHYTHM = "buttonRhythm"
private const val METRIC_BUTTON_HOLD = "buttonHold"
private const val METRIC_ZERO_BUTTON_HOLD = "zeroButtonHold"
private const val METRIC_DISCRETE_RHYTHM = "discreteRhythm"
private const val METRIC_DISCRETE_BURST = "discreteBurst"
private const val METRIC_AXIS_UNIFORMITY = "axisUniformity"
private const val METRIC_CHALLENGE_RISK = "challengeRisk"

// Catálogo de firmas en orden canónico (desempate estable).
private const val SIG_SKYDIVE = "openai-skydive"
private const val SIG_OS_COMPUTER_USE = "os-computer-use"
private const val SIG_CDP = "cdp-automation"
private const val SIG_CLOUD = "cloud-browser-agent"
private const val SIG_TEXT = "llm-text-agent"
private const val SIG_HEADLESS = "headless-input-agent"
private const val SIG_CHALLENGE = "challenge-evader"
private const val SIG_REPLAY = "replay-attack"

private val SIGNATURE_ORDER =
    listOf(
        SIG_SKYDIVE, SIG_OS_COMPUTER_USE, SIG_CDP, SIG_CLOUD, SIG_TEXT,
        SIG_HEADLESS, SIG_CHALLENGE, SIG_REPLAY,
    )

/**
 * Configuración opcional del detector.
 *
 * Los valores se acotan dentro de [Detector] (una config hostil no puede
 * desactivar el fail-closed):
 *  - [maxAgeMs]: 1000..120000; NaN/Infinito -> 15000.
 *  - [confirmations]: 1..10; NaN/Infinito -> 3.
 *  - [decisiveSignatures]: opt-in explícito para decidir por firma >= 0.80.
 *  - [maxMode] + [maxModeEthicsAck]: MAX MODE exige ambos true (doble opt-in);
 *    sin ack no se activa y la denegación queda auditada.
 *
 * Es inmutable y seguro de compartir entre instancias.
 */
class Config @JvmOverloads constructor(
    val maxAgeMs: Double = 15000.0,
    val confirmations: Double = 3.0,
    val decisiveSignatures: Boolean = false,
    val maxMode: Boolean = false,
    val maxModeEthicsAck: Boolean = false,
) {
    companion object {
        /** Configuración por defecto (15000 ms, 3 confirmaciones, sin modo decisivo). */
        @JvmField
        val DEFAULT: Config = Config()
    }
}

/** Firma de agente detectada. Inmutable. */
data class Signature(
    val id: String,
    val risk: Double,
    val confidence: Double,
)

/**
 * Resultado inmutable de una evaluación.
 *
 * [state] es siempre "measuring", "human" o "ai". [signatures] está ordenada
 * por riesgo descendente y, en caso de empate, por orden de catálogo
 * (openai-skydive, os-computer-use, cdp-automation, cloud-browser-agent,
 * llm-text-agent, headless-input-agent, challenge-evader, replay-attack).
 */
class Verdict(
    val state: String = Detector.STATE_MEASURING,
    val score: Double = 0.0,
    val confidence: Double = 0.0,
    val spanMs: Double = 0.0,
    val signature: String? = null,
    val signatureRisk: Double = 0.0,
    signatureList: List<Signature> = emptyList(),
    val rejected: Int = 0,
) {
    /** Copia defensiva: la lista no puede modificarse desde fuera. */
    val signatures: List<Signature> = signatureList.toList()

    /** Firma principal (mayor riesgo) o null si no hay ninguna. */
    val topSignature: Signature? get() = signatures.firstOrNull()

    override fun toString(): String =
        "Verdict(state=" + state +
            ", score=" + score +
            ", confidence=" + confidence +
            ", spanMs=" + spanMs +
            ", signature=" + signature +
            ", signatureRisk=" + signatureRisk +
            ", signatures=" + signatures +
            ", rejected=" + rejected + ")"
}

// ---------------------------------------------------------------------------
// Muestras internas: solo números. Nunca se guarda la tecla ni el texto.
// ---------------------------------------------------------------------------

private class PointerSample(
    val x: Double,
    val y: Double,
    val t: Double,
    val kind: Int,
    val pointerType: Int,
    val trusted: Int,
)

private class ClickSample(
    val x: Double,
    val y: Double,
    val t: Double,
    val kind: Int,
    val button: Int,
    val trusted: Int,
)

private class KeySample(
    val t: Double,
    val kind: Int,
    val category: Int,
    val trusted: Int,
)

private class ScrollSample(
    val dx: Double,
    val dy: Double,
    val t: Double,
    val trusted: Int,
    val source: Int,
)

private class InputSample(
    val t: Double,
    val inputType: Int,
    val trusted: Int,
)

private class ButtonSample(
    val t: Double,
    val kind: Int,
    val button: Int,
    val trusted: Int,
)

private class AxisSample(
    val t: Double,
    val axis: Int,
    val value: Double,
    val trusted: Int,
)

private class DiscreteSample(
    val t: Double,
    val category: Int,
    val trusted: Int,
)

private class ChallengeSample(
    val t: Double,
    val category: Int,
    val trusted: Int,
)

private class ExactKeySample(
    val t: Double,
    val kind: Int,
    val keyId: Int,
    val trusted: Int,
)

private class ExactClickSample(
    val x: Double,
    val y: Double,
    val t: Double,
    val kind: Int,
    val button: Int,
    val trusted: Int,
)

private class FeedLogEntry(
    val seq: Int,
    val buffer: String,
    val t: Double,
)

private class MetricData(
    val metrics: Map<String, Double>,
    val volume: Volume,
)

private class Volume(
    val moves: Int,
    val downs: Int,
    val keyDowns: Int,
    val inputs: Int,
    val wheelScrolls: Int,
    val clicks: Int,
    val keys: Int,
    val globalEvents: Int,
    val clickIntervals: Int,
    val navigation: Int,
    val trustedShare: Double,
    val buttonDowns: Int,
    val discreteEvents: Int,
    val axisSamples: Int,
    val challenges: Int,
    val answered: Int,
)

// ---------------------------------------------------------------------------
// Utilidades numéricas (idénticas a la referencia Python).
// ---------------------------------------------------------------------------

private fun clamp(value: Double, low: Double, high: Double): Double {
    if (value.isNaN()) return low
    if (value < low) return low
    if (value > high) return high
    return value
}

private fun linear(value: Double, low: Double, high: Double): Double {
    if (high <= low) return 0.0
    return clamp((value - low) / (high - low), 0.0, 1.0)
}

private fun mean(values: List<Double>): Double {
    if (values.isEmpty()) return 0.0
    var total = 0.0
    for (value in values) total += value
    return total / values.size
}

private fun median(values: List<Double>): Double {
    if (values.isEmpty()) return 0.0
    val ordered = values.sorted()
    val middle = ordered.size / 2
    return if (ordered.size % 2 == 1) {
        ordered[middle]
    } else {
        (ordered[middle - 1] + ordered[middle]) / 2.0
    }
}

private fun stddev(values: List<Double>): Double {
    if (values.isEmpty()) return 0.0
    val mu = mean(values)
    var total = 0.0
    for (value in values) {
        val delta = value - mu
        total += delta * delta
    }
    return sqrt(total / values.size)
}

private fun cv(values: List<Double>): Double {
    val mu = mean(values)
    if (mu <= 0.0) return 0.0
    return stddev(values) / mu
}

private fun distance(dx: Double, dy: Double): Double = sqrt(dx * dx + dy * dy)

/** Intervalos positivos entre tiempos ordenados (descarta empates). */
private fun intervals(times: List<Double>): List<Double> {
    val ordered = times.sorted()
    val out = ArrayList<Double>(ordered.size)
    for (index in 1 until ordered.size) {
        val gap = ordered[index] - ordered[index - 1]
        if (gap > 0.0) out.add(gap)
    }
    return out
}

private fun formulaRhythm(values: List<Double>): Double? {
    if (values.size < 8) return null
    val mu = mean(values)
    val deviation = stddev(values)
    val variation = if (mu > 0.0) deviation / mu else 1.0
    val center = median(values)
    var exactCount = 0
    for (value in values) {
        if (abs(value - center) <= 0.5) exactCount++
    }
    val exact = exactCount.toDouble() / values.size
    // Guarda de calibración (v1.1): a ritmo lento (>600 ms de media, p. ej.
    // escaneo por interruptor a ~1 s/item) la regularidad por CV no es
    // sospechosa — el ritmo lo marca la máquina de asistencia, no un bot.
    // El término exacto sí sigue penalizando metrónomos lentos exactos.
    val cvTerm = if (mu > 600.0) 0.0 else 1.0 - linear(variation, 0.02, 0.25)
    return max(cvTerm, linear(exact, 0.5, 0.9))
}

/** Inserta al final y descarta las muestras más antiguas al superar la capacidad. */
private fun <T> push(buffer: ArrayDeque<T>, item: T, capacity: Int) {
    buffer.addLast(item)
    while (buffer.size > capacity) buffer.removeFirst()
}

/** Elimina todas las muestras anteriores al corte, conservando el orden. */
private fun <T> pruneBuffer(buffer: ArrayDeque<T>, cutoff: Double, timeOf: (T) -> Double) {
    if (buffer.isEmpty()) return
    var stale = false
    for (item in buffer) {
        if (timeOf(item) < cutoff) {
            stale = true
            break
        }
    }
    if (!stale) return
    val kept = ArrayList<T>(buffer.size)
    for (item in buffer) {
        if (timeOf(item) >= cutoff) kept.add(item)
    }
    buffer.clear()
    for (item in kept) buffer.addLast(item)
}

// ---------------------------------------------------------------------------
// Integridad v1.2: cuantización canónica, FNV-1a 64 y pairing de desafíos
// ---------------------------------------------------------------------------

private fun round100(value: Double): Long = floor(value * 100.0 + 0.5).toLong()

private fun round1000(value: Double): Long = floor(value * 1000.0 + 0.5).toLong()

/** FNV-1a 64 sobre enteros i64 en little-endian (idéntico a la referencia). */
private fun fnvUpdate(current: ULong, ints: List<Long>): ULong {
    var value = current
    for (number in ints) {
        var shift = 0
        while (shift < 64) {
            val byte = ((number ushr shift) and 0xFFL).toInt()
            value = (value xor byte.toULong()) * FNV_PRIME
            shift += 8
        }
    }
    return value
}

/**
 * Empareja desafíos (tiempos ordenados) con respuestas (tiempos ordenados):
 * la primera respuesta en [t, t+2000] sin reutilizar; null si no hay.
 */
private fun challengePairing(
    challengeTimes: List<Double>,
    responseTimes: List<Double>,
): List<Pair<Double, Double?>> {
    val out = ArrayList<Pair<Double, Double?>>(challengeTimes.size)
    var index = 0
    for (start in challengeTimes) {
        while (index < responseTimes.size && responseTimes[index] < start) index++
        if (index < responseTimes.size && responseTimes[index] <= start + 2000.0) {
            out.add(start to (responseTimes[index] - start))
            index++
        } else {
            out.add(start to null)
        }
    }
    return out
}

// ---------------------------------------------------------------------------
// Detector
// ---------------------------------------------------------------------------

/**
 * Detector nativo "is-that-an-ai native v1".
 *
 * Una instancia es independiente de cualquier otra y no comparte estado. No es
 * seguro usarla simultáneamente desde varios hilos sin sincronización externa.
 *
 * Desde Java se usa directamente:
 * ```java
 * Detector detector = new Detector(new Config(15000.0, 1.0, false));
 * detector.feedPointer(10.0, 20.0, 0.0, 0, 0, 1);
 * Verdict verdict = detector.evaluate();
 * List<Signature> firmas = detector.getSignatures();
 * ```
 */
class Detector @JvmOverloads constructor(config: Config? = null) {

    /** Ventana máxima de retención en ms, ya acotada a 1000..120000. */
    val maxAgeMs: Int

    /** Evaluaciones consecutivas necesarias para cambiar de estado, 1..10. */
    val confirmations: Int

    /** Si una firma con riesgo >= 0.80 decide de inmediato (opt-in). */
    val decisiveSignatures: Boolean

    // Buffers acotados, en orden de ingesta. ArrayDeque descarta por delante.
    private val points = ArrayDeque<PointerSample>()
    private val clicks = ArrayDeque<ClickSample>()
    private val keys = ArrayDeque<KeySample>()
    private val scrolls = ArrayDeque<ScrollSample>()
    private val inputs = ArrayDeque<InputSample>()
    private val buttons = ArrayDeque<ButtonSample>()
    private val axes = ArrayDeque<AxisSample>()
    private val discretes = ArrayDeque<DiscreteSample>()
    private val challenges = ArrayDeque<ChallengeSample>()

    // Huellas de replay y hash de cadena (v1.2). Las huellas sobreviven a reset().
    private var streamHashState: ULong = FNV_OFFSET
    private var windowHashState: ULong = FNV_OFFSET
    private var windowCount = 0
    private var windowFirst: List<Long>? = null
    private var windowVaried = false
    private val fingerprints = HashSet<ULong>()
    private val fingerprintOrder = ArrayDeque<ULong>()
    private var replaySuspectedFlag = false
    private val seenBuffers = BooleanArray(BUFFER_COUNT)

    // MAX MODE: feed log, trazas exactas y auditoría (persisten a reset()).
    private var maxModeEnabled = false
    private val feedLogEntries = ArrayDeque<FeedLogEntry>()
    private var feedSeq = 0
    private val exactKeys = ArrayDeque<ExactKeySample>()
    private val exactClicks = ArrayDeque<ExactClickSample>()
    private val auditLog = ArrayDeque<String>()
    private var sensitiveOmittedCount = 0

    // Monotonía por buffer: los hooks del SO intercalan categorías.
    private val lastTimes = DoubleArray(BUFFER_COUNT)
    private var lastTime = 0.0

    private var accepted = 0
    private var rejected = 0
    private var rollbacks = 0
    private var failed = false

    private var aiCounter = 0
    private var humanCounter = 0
    private var state = STATE_MEASURING
    private var lastSignatures: List<Signature> = emptyList()

    init {
        val age = config?.maxAgeMs ?: MAX_AGE_DEFAULT
        val conf = config?.confirmations ?: CONFIRMATIONS_DEFAULT
        maxAgeMs = if (age.isFinite()) {
            clamp(age, MAX_AGE_MIN, MAX_AGE_MAX).toInt()
        } else {
            MAX_AGE_DEFAULT.toInt()
        }
        confirmations = if (conf.isFinite()) {
            clamp(conf, CONFIRMATIONS_MIN, CONFIRMATIONS_MAX).toInt()
        } else {
            CONFIRMATIONS_DEFAULT.toInt()
        }
        decisiveSignatures = config?.decisiveSignatures ?: false
        val wantsMax = config?.maxMode ?: false
        val ack = config?.maxModeEthicsAck ?: false
        maxModeEnabled = wantsMax && ack
        if (wantsMax && ack) {
            auditEvent("max_mode_enabled")
        } else if (wantsMax) {
            auditEvent("max_mode_denied")
        }
    }

    /** Muestras aceptadas desde el último reset. */
    val acceptedCount: Int get() = accepted

    /** Muestras rechazadas desde el último reset (nunca lanza). */
    val rejectedCount: Int get() = rejected

    /** Rollbacks de reloj detectados por buffer. */
    val rollbackCount: Int get() = rollbacks

    /** Integridad comprometida: pegajoso hasta [reset]. */
    val integrityFailed: Boolean get() = failed

    /** Estado interno actual ("measuring", "human" o "ai"). */
    val currentState: String get() = state

    /** Firmas de la última evaluación (Java: `getSignatures()`). */
    val signatures: List<Signature> get() = lastSignatures

    // Tamaños de buffer, útiles para diagnóstico y pruebas de cota.
    val pointCount: Int get() = points.size
    val clickCount: Int get() = clicks.size
    val keyCount: Int get() = keys.size
    val scrollCount: Int get() = scrolls.size
    val inputCount: Int get() = inputs.size
    val buttonCount: Int get() = buttons.size
    val axisCount: Int get() = axes.size
    val discreteCount: Int get() = discretes.size
    val challengeCount: Int get() = challenges.size

    /** MAX MODE activo (siempre exige maxMode y maxModeEthicsAck, o ack en setMaxMode). */
    val maxMode: Boolean get() = maxModeEnabled

    /** Huella de replay detectada: fuerza measuring en evaluate con score forense. */
    val replaySuspected: Boolean get() = replaySuspectedFlag

    /** Hash de cadena FNV-1a 64 del stream aceptado (offset sin muestras). */
    val streamHash: ULong get() = streamHashState

    /** Número de huellas de ventana de 32 retenidas (sobrevive a reset()). */
    val fingerprintCount: Int get() = fingerprints.size

    /** Muestras exactas sensibles omitidas (persiste a reset(), como en la referencia). */
    val sensitiveOmitted: Int get() = sensitiveOmittedCount

    // ------------------------------------------------------------------ ingesta

    /**
     * Registra un evento de puntero. Devuelve true si se aceptó.
     * Rechaza NaN/Infinito, tiempos negativos, coordenadas no finitas y enums
     * fuera de rango; nunca lanza.
     */
    fun feedPointer(
        x: Double,
        y: Double,
        t: Double,
        kind: Int,
        pointerType: Int,
        trusted: Int,
    ): Boolean {
        if (!x.isFinite() || !y.isFinite() || !t.isFinite() || t < 0.0) {
            reject()
            return false
        }
        if (kind !in 0..2 || pointerType !in 0..3) {
            reject()
            return false
        }
        return accept(
            BUFFER_POINTS, t,
            listOf(0L, round100(x), round100(y), kind.toLong(), pointerType.toLong()),
        ) {
            push(points, PointerSample(x, y, t, kind, pointerType, normalizeTrusted(trusted)), capFor(BUFFER_POINTS))
        }
    }

    /** Registra un evento de clic. Devuelve true si se aceptó. */
    fun feedClick(
        x: Double,
        y: Double,
        t: Double,
        kind: Int,
        button: Int,
        trusted: Int,
    ): Boolean {
        if (!x.isFinite() || !y.isFinite() || !t.isFinite() || t < 0.0) {
            reject()
            return false
        }
        if (kind != 0 && kind != 1) {
            reject()
            return false
        }
        return accept(
            BUFFER_CLICKS, t,
            listOf(1L, round100(x), round100(y), kind.toLong(), button.toLong()),
        ) {
            push(clicks, ClickSample(x, y, t, kind, button, normalizeTrusted(trusted)), capFor(BUFFER_CLICKS))
        }
    }

    /** Registra un evento de teclado por categoría (nunca la tecla). */
    fun feedKey(t: Double, kind: Int, category: Int, trusted: Int): Boolean {
        if (!t.isFinite() || t < 0.0 || (kind != 0 && kind != 1) || category !in 0..7) {
            reject()
            return false
        }
        return accept(
            BUFFER_KEYS, t,
            listOf(2L, kind.toLong(), category.toLong()),
        ) {
            push(keys, KeySample(t, kind, category, normalizeTrusted(trusted)), capFor(BUFFER_KEYS))
        }
    }

    /** Registra un scroll (solo deltas y origen). */
    fun feedScroll(dx: Double, dy: Double, t: Double, trusted: Int, source: Int): Boolean {
        if (!dx.isFinite() || !dy.isFinite() || !t.isFinite() || t < 0.0 ||
            (source != 0 && source != 1)
        ) {
            reject()
            return false
        }
        return accept(
            BUFFER_SCROLLS, t,
            listOf(3L, round100(dx), round100(dy), source.toLong()),
        ) {
            push(scrolls, ScrollSample(dx, dy, t, normalizeTrusted(trusted), source), capFor(BUFFER_SCROLLS))
        }
    }

    /** Registra una entrada de texto por tipo (nunca el contenido). */
    fun feedInput(t: Double, inputType: Int, trusted: Int): Boolean {
        if (!t.isFinite() || t < 0.0 || inputType !in 0..5) {
            reject()
            return false
        }
        return accept(
            BUFFER_INPUTS, t,
            listOf(4L, inputType.toLong()),
        ) {
            push(inputs, InputSample(t, inputType, normalizeTrusted(trusted)), capFor(BUFFER_INPUTS))
        }
    }

    /**
     * Registra un botón discreto sin ratón (v1.1): mando, interruptor, pedal.
     * kind 0 = down, 1 = up; button en 0..255. Devuelve true si se aceptó.
     */
    fun feedButton(t: Double, kind: Int, button: Int, trusted: Int): Boolean {
        if (!t.isFinite() || t < 0.0 || (kind != 0 && kind != 1) || button !in 0..255) {
            reject()
            return false
        }
        return accept(
            BUFFER_BUTTONS, t,
            listOf(5L, kind.toLong(), button.toLong()),
        ) {
            push(buttons, ButtonSample(t, kind, button, normalizeTrusted(trusted)), capFor(BUFFER_BUTTONS))
        }
    }

    /**
     * Registra una muestra analógica (v1.1): stick, dial, mirada o sensor
     * continuo. axis en 0..3; value debe ser finito. True si se aceptó.
     */
    fun feedAxis(t: Double, axis: Int, value: Double, trusted: Int): Boolean {
        if (!t.isFinite() || !value.isFinite() || t < 0.0 || axis !in 0..3) {
            reject()
            return false
        }
        return accept(
            BUFFER_AXES, t,
            listOf(6L, axis.toLong(), round1000(value)),
        ) {
            push(axes, AxisSample(t, axis, value, normalizeTrusted(trusted)), capFor(BUFFER_AXES))
        }
    }

    /**
     * Registra un suceso categórico sin posición (v1.1): CLI, sesión o sensor
     * discreto. category en 0..15. Devuelve true si se aceptó.
     */
    fun feedDiscrete(t: Double, category: Int, trusted: Int): Boolean {
        if (!t.isFinite() || t < 0.0 || category !in 0..15) {
            reject()
            return false
        }
        return accept(
            BUFFER_DISCRETES, t,
            listOf(7L, category.toLong()),
        ) {
            push(discretes, DiscreteSample(t, category, normalizeTrusted(trusted)), capFor(BUFFER_DISCRETES))
        }
    }

    /**
     * Registra un desafío del host (v1.2): estímulo impredecible por
     * categoría 0..15, sin contenido. Verdadero si se aceptó.
     */
    fun feedChallenge(t: Double, category: Int, trusted: Int): Boolean {
        if (!t.isFinite() || t < 0.0 || category !in 0..15) {
            reject()
            return false
        }
        return accept(
            BUFFER_CHALLENGES, t,
            listOf(8L, category.toLong()),
        ) {
            push(challenges, ChallengeSample(t, category, normalizeTrusted(trusted)), capFor(BUFFER_CHALLENGES))
        }
    }

    /** Activa o desactiva MAX MODE. Activar sin ack se deniega y se audita. */
    @JvmOverloads
    fun setMaxMode(enabled: Boolean, ack: Boolean = false): Boolean {
        if (enabled && !ack) {
            auditEvent("max_mode_denied")
            return false
        }
        maxModeEnabled = enabled
        auditEvent(if (maxModeEnabled) "max_mode_enabled" else "max_mode_disabled")
        return true
    }

    /**
     * MAX MODE: tecla exacta (id opaco 0..1023, nunca el carácter). Alimenta
     * el buffer numérico normal; la identidad solo se guarda con MAX MODE
     * activo y la muestra no sensible (si es sensible, cuenta como omitida).
     */
    @JvmOverloads
    fun feedKeyExact(
        t: Double, kind: Int, keyId: Int, category: Int, trusted: Int, sensitive: Boolean = false,
    ): Boolean {
        if (!t.isFinite() || t < 0.0 || (kind != 0 && kind != 1) || keyId !in 0..1023 || category !in 0..7) {
            reject()
            return false
        }
        val trustedNorm = normalizeTrusted(trusted)
        val ok = accept(
            BUFFER_KEYS, t,
            listOf(2L, kind.toLong(), category.toLong()),
        ) {
            push(keys, KeySample(t, kind, category, trustedNorm), capFor(BUFFER_KEYS))
        }
        if (!ok) return false
        if (sensitive) {
            sensitiveOmittedCount++
        } else if (maxModeEnabled) {
            push(exactKeys, ExactKeySample(t, kind, keyId, trustedNorm), 8192)
        }
        return true
    }

    /** MAX MODE: clic exacto (posición completa) salvo muestra sensible. */
    @JvmOverloads
    fun feedClickExact(
        x: Double, y: Double, t: Double, kind: Int, button: Int, trusted: Int, sensitive: Boolean = false,
    ): Boolean {
        if (!x.isFinite() || !y.isFinite() || !t.isFinite() || t < 0.0 || (kind != 0 && kind != 1)) {
            reject()
            return false
        }
        val trustedNorm = normalizeTrusted(trusted)
        val ok = accept(
            BUFFER_CLICKS, t,
            listOf(1L, round100(x), round100(y), kind.toLong(), button.toLong()),
        ) {
            push(clicks, ClickSample(x, y, t, kind, button, trustedNorm), capFor(BUFFER_CLICKS))
        }
        if (!ok) return false
        if (sensitive) {
            sensitiveOmittedCount++
        } else if (maxModeEnabled) {
            push(exactClicks, ExactClickSample(x, y, t, kind, button, trustedNorm), 8192)
        }
        return true
    }

    /** Vacía trazas exactas y registro de orden de MAX MODE (la auditoría queda). */
    fun clearMaxTrace() {
        exactKeys.clear()
        exactClicks.clear()
        feedLogEntries.clear()
        auditEvent("trace_cleared")
    }
    /** Limpia buffers, contadores, integridad y estado. Deja la instancia como nueva. La cadena de hash se reinicia; las huellas de replay y la auditoría persisten. */
    fun reset() {
        points.clear()
        clicks.clear()
        keys.clear()
        scrolls.clear()
        inputs.clear()
        buttons.clear()
        axes.clear()
        discretes.clear()
        challenges.clear()
        streamHashState = FNV_OFFSET
        windowHashState = FNV_OFFSET
        windowCount = 0
        windowFirst = null
        windowVaried = false
        replaySuspectedFlag = false
        seenBuffers.fill(false)
        feedLogEntries.clear()
        exactKeys.clear()
        exactClicks.clear()
        feedSeq = 0
        // Las huellas de replay, la auditoría y sensitiveOmitted SOBREVIVEN a reset().
        for (index in 0 until BUFFER_COUNT) lastTimes[index] = 0.0
        lastTime = 0.0
        accepted = 0
        rejected = 0
        rollbacks = 0
        failed = false
        aiCounter = 0
        humanCounter = 0
        state = STATE_MEASURING
        lastSignatures = emptyList()
    }

    private fun reject() {
        rejected++
    }

    private fun auditEvent(name: String) {
        push(auditLog, name, AUDIT_CAP)
    }

    private fun capFor(buffer: Int): Int =
        if (buffer == BUFFER_POINTS) {
            if (maxModeEnabled) CAP_POINTER_MAX else CAP_POINTER
        } else if (maxModeEnabled) {
            CAP_EVENT_MAX
        } else {
            CAP_EVENT
        }

    /**
     * Ruta única de aceptación (v1.2): monotonía por buffer, commit,
     * cuantización + hash de cadena + ventana de replay y feed log MAX.
     * Devuelve false si hubo rollback (ya contado).
     */
    private fun accept(buffer: Int, t: Double, base: List<Long>, store: () -> Unit): Boolean {
        val previous = lastTimes[buffer]
        if (t < previous - 5.0) {
            rollbacks++
            reject()
            if (rollbacks >= 3) failed = true
            return false
        }
        val dtMs: Long = if (!seenBuffers[buffer]) 0L else floor((t - previous) + 0.5).toLong()
        seenBuffers[buffer] = true
        if (t > lastTimes[buffer]) lastTimes[buffer] = t
        if (t > lastTime) lastTime = t
        accepted++
        store()
        streamHashState = fnvUpdate(streamHashState, base + floor(t + 0.5).toLong())
        val windowTuple = base + dtMs
        windowHashState = fnvUpdate(windowHashState, windowTuple)
        val first = windowFirst
        if (first == null) {
            windowFirst = windowTuple
        } else if (windowTuple != first) {
            windowVaried = true
        }
        windowCount++
        if (windowCount == REPLAY_WINDOW) {
            if (windowVaried) {
                val fingerprint = windowHashState
                if (fingerprints.contains(fingerprint)) {
                    replaySuspectedFlag = true
                } else {
                    fingerprints.add(fingerprint)
                    fingerprintOrder.addLast(fingerprint)
                    while (fingerprintOrder.size > FINGERPRINT_CAP) {
                        val evicted = fingerprintOrder.removeFirst()
                        fingerprints.remove(evicted)
                    }
                }
            }
            windowHashState = FNV_OFFSET
            windowCount = 0
            windowFirst = null
            windowVaried = false
        }
        if (maxModeEnabled) {
            feedLogEntries.addLast(FeedLogEntry(feedSeq, BUFFER_NAMES[buffer], t))
            feedSeq++
            while (feedLogEntries.size > FEEDLOG_CAP) feedLogEntries.removeFirst()
        }
        return true
    }

    private fun normalizeTrusted(trusted: Int): Int = if (trusted == 0) 0 else 1

    // ------------------------------------------------------------------ evaluación

    /**
     * Evalúa el estado actual. [now] es opcional: si es null, NaN o Infinito se
     * usa el último timestamp aceptado. No lanza nunca.
     *
     * Un reloj que retrocede más de 5 ms respecto al último evento aceptado
     * marca la sesión como no íntegra (pegajoso hasta [reset]).
     */
    @JvmOverloads
    fun evaluate(now: Double? = null): Verdict {
        if (failed) {
            aiCounter = 0
            humanCounter = 0
            state = STATE_MEASURING
            return emptyVerdict()
        }

        val totalSeen = accepted.toLong() + rejected.toLong()
        if (rejected >= 3 && rejected.toLong() * 2L > totalSeen) {
            failed = true
            aiCounter = 0
            humanCounter = 0
            state = STATE_MEASURING
            return emptyVerdict()
        }

        if (totalSeen == 0L ||
            (points.isEmpty() && clicks.isEmpty() && keys.isEmpty() &&
                scrolls.isEmpty() && inputs.isEmpty() && buttons.isEmpty() &&
                axes.isEmpty() && discretes.isEmpty() && challenges.isEmpty())
        ) {
            return emptyVerdict()
        }

        val current: Double
        if (now != null && now.isFinite()) {
            if (now < lastTime - 5.0) {
                failed = true
                state = STATE_MEASURING
                return emptyVerdict()
            }
            current = now
        } else {
            current = lastTime
        }

        prune(max(current, lastTime) - maxAgeMs)
        if (points.isEmpty() && clicks.isEmpty() && keys.isEmpty() &&
            scrolls.isEmpty() && inputs.isEmpty() && buttons.isEmpty() &&
            axes.isEmpty() && discretes.isEmpty() && challenges.isEmpty()
        ) {
            return emptyVerdict()
        }

        var minTime = Double.POSITIVE_INFINITY
        var maxTime = Double.NEGATIVE_INFINITY
        fun track(t: Double) {
            if (t < minTime) minTime = t
            if (t > maxTime) maxTime = t
        }
        for (sample in points) track(sample.t)
        for (sample in clicks) track(sample.t)
        for (sample in keys) track(sample.t)
        for (sample in scrolls) track(sample.t)
        for (sample in inputs) track(sample.t)
        for (sample in buttons) track(sample.t)
        for (sample in axes) track(sample.t)
        for (sample in discretes) track(sample.t)
        for (sample in challenges) track(sample.t)
        val span = maxTime - minTime

        val data = computeMetrics()
        val metrics = data.metrics
        val volume = data.volume

        val mouseSignal = weighted(
            metrics,
            listOf(METRIC_WARP to 0.45, METRIC_HOVER to 0.30, METRIC_DENSITY to 0.25),
        )
        val clickSignal = weighted(
            metrics,
            listOf(
                METRIC_BURST to 0.30,
                METRIC_CADENCE to 0.25,
                METRIC_CLICK_HOLD to 0.20,
                METRIC_NO_APPROACH to 0.25,
            ),
        )
        val keyboardSignal = weighted(
            metrics,
            listOf(
                METRIC_KEY_RHYTHM to 0.22,
                METRIC_ZERO_HOLD to 0.18,
                METRIC_KEY_HOLD to 0.25,
                METRIC_ORPHAN_TEXT to 0.15,
                METRIC_PASTE to 0.10,
                METRIC_TEXT_RHYTHM to 0.10,
            ),
        )
        val scrollSignal = weighted(metrics, listOf(METRIC_SCROLL_UNIFORMITY to 1.0))
        val guardrailSignal = weighted(metrics, listOf(METRIC_UNTRUSTED to 1.0))
        val discreteSignal = weighted(
            metrics,
            listOf(
                METRIC_BUTTON_RHYTHM to 0.35,
                METRIC_BUTTON_HOLD to 0.20,
                METRIC_ZERO_BUTTON_HOLD to 0.15,
                METRIC_DISCRETE_RHYTHM to 0.20,
                METRIC_DISCRETE_BURST to 0.10,
            ),
        )
        val analogSignal = weighted(metrics, listOf(METRIC_AXIS_UNIFORMITY to 1.0))
        val challengeSignal = weighted(metrics, listOf(METRIC_CHALLENGE_RISK to 1.0))

        var totalWeight = 0.0
        var accumulated = 0.0
        if (mouseSignal != null) {
            totalWeight += 0.28
            accumulated += 0.28 * mouseSignal
        }
        if (clickSignal != null) {
            totalWeight += 0.30
            accumulated += 0.30 * clickSignal
        }
        if (keyboardSignal != null) {
            totalWeight += 0.24
            accumulated += 0.24 * keyboardSignal
        }
        if (scrollSignal != null) {
            totalWeight += 0.10
            accumulated += 0.10 * scrollSignal
        }
        if (guardrailSignal != null) {
            totalWeight += 0.08
            accumulated += 0.08 * guardrailSignal
        }
        if (discreteSignal != null) {
            totalWeight += 0.12
            accumulated += 0.12 * discreteSignal
        }
        if (analogSignal != null) {
            totalWeight += 0.08
            accumulated += 0.08 * analogSignal
        }
        if (challengeSignal != null) {
            totalWeight += 0.10
            accumulated += 0.10 * challengeSignal
        }
        val score = if (totalWeight > 0.0) clamp(accumulated / totalWeight, 0.0, 1.0) else 0.0

        val units = (
            2.0 * volume.downs + volume.clickIntervals + volume.keyDowns +
                volume.inputs + volume.wheelScrolls + volume.moves / 5.0 +
                volume.buttonDowns + volume.discreteEvents + volume.axisSamples / 10.0 +
                volume.answered
            )
        val confidence = clamp(units / 60.0, 0.0, 1.0)

        val computedSignatures = computeSignatures(metrics, volume)
        val signatures: List<Signature> = if (replaySuspectedFlag) {
            val withReplay = ArrayList<Signature>(computedSignatures.size + 1)
            withReplay.add(Signature(SIG_REPLAY, 1.0, 1.0))
            withReplay.addAll(computedSignatures)
            withReplay
        } else {
            computedSignatures
        }
        val top = signatures.firstOrNull()

        if (replaySuspectedFlag) {
            // Fail-closed v1.2: estado measuring forzado; score/confianza forenses.
            aiCounter = 0
            humanCounter = 0
            state = STATE_MEASURING
        } else if (confidence < EVIDENCE_MIN) {
            aiCounter = 0
            humanCounter = 0
            state = STATE_MEASURING
        } else if (decisiveSignatures && top != null && top.risk >= DECISIVE) {
            state = STATE_AI
            aiCounter = confirmations
            humanCounter = 0
        } else {
            if (score >= AI_MIN) {
                aiCounter++
                humanCounter = 0
            } else if (score <= HUMAN_MAX && confidence >= HUMAN_EVIDENCE_MIN &&
                span >= HUMAN_SPAN_MS
            ) {
                humanCounter++
                aiCounter = 0
            } else {
                aiCounter = 0
                humanCounter = 0
            }
            if (aiCounter >= confirmations) {
                state = STATE_AI
            } else if (humanCounter >= confirmations) {
                state = STATE_HUMAN
            } else if (state != STATE_AI && state != STATE_HUMAN) {
                state = STATE_MEASURING
            }
        }

        lastSignatures = signatures
        return Verdict(
            state = state,
            score = score,
            confidence = confidence,
            spanMs = span,
            signature = top?.id,
            signatureRisk = top?.risk ?: 0.0,
            signatureList = signatures,
            rejected = rejected,
        )
    }

    private fun emptyVerdict(): Verdict {
        lastSignatures = emptyList()
        return Verdict(rejected = rejected)
    }

    private fun prune(cutoff: Double) {
        pruneBuffer(points, cutoff) { it.t }
        pruneBuffer(clicks, cutoff) { it.t }
        pruneBuffer(keys, cutoff) { it.t }
        pruneBuffer(scrolls, cutoff) { it.t }
        pruneBuffer(inputs, cutoff) { it.t }
        pruneBuffer(buttons, cutoff) { it.t }
        pruneBuffer(axes, cutoff) { it.t }
        pruneBuffer(discretes, cutoff) { it.t }
        pruneBuffer(challenges, cutoff) { it.t }
    }

    // ------------------------------------------------------------------ métricas

    private fun computeMetrics(): MetricData {
        // v1.1: moves incluye ratón (0), pluma (1) y táctil (2); "other" (3) no.
        val moves = points.filter { it.kind == 0 && it.pointerType != 3 }.sortedBy { it.t }
        val sortedClicks = clicks.sortedBy { it.t }
        val sortedKeys = keys.sortedBy { it.t }
        val sortedScrolls = scrolls.sortedBy { it.t }
        val sortedInputs = inputs.sortedBy { it.t }
        val sortedButtons = buttons.sortedBy { it.t }
        val sortedAxes = axes.sortedBy { it.t }
        val sortedDiscretes = discretes.sortedBy { it.t }
        val sortedChallenges = challenges.sortedBy { it.t }

        val downs = sortedClicks.filter { it.kind == 0 && it.button == PRIMARY_BUTTON }
        val keyDowns = sortedKeys.filter { it.kind == 0 }

        // Holds de clic: down seguido inmediatamente por up del mismo botón.
        val clickHolds = ArrayList<Double>()
        for (index in 0 until sortedClicks.size - 1) {
            val down = sortedClicks[index]
            val up = sortedClicks[index + 1]
            if (down.kind != 0 || up.kind != 1 || down.button != up.button) continue
            val duration = up.t - down.t
            if (duration >= 0.0 && duration <= MAX_HOLD_MS) clickHolds.add(duration)
        }

        // Holds de tecla: down seguido inmediatamente por up.
        val keyHolds = ArrayList<Double>()
        for (index in 0 until sortedKeys.size - 1) {
            val down = sortedKeys[index]
            val up = sortedKeys[index + 1]
            if (down.kind != 0 || up.kind != 1) continue
            val duration = up.t - down.t
            if (duration >= 0.0 && duration <= MAX_HOLD_MS) keyHolds.add(duration)
        }

        // Clics de navegación: el primero o a >= 24 px del down anterior.
        val navigation = ArrayList<ClickSample>()
        for (index in downs.indices) {
            val click = downs[index]
            if (index == 0 ||
                distance(click.x - downs[index - 1].x, click.y - downs[index - 1].y) >= 24.0
            ) {
                navigation.add(click)
            }
        }

        // warp: pares de moves con 0 < dt <= 24 y saltos >= 180 px.
        var warp: Double? = null
        var pairs = 0
        var jumps = 0
        for (index in 1 until moves.size) {
            val dt = moves[index].t - moves[index - 1].t
            if (!(dt > 0.0 && dt <= 24.0)) continue
            pairs++
            if (distance(
                    moves[index].x - moves[index - 1].x,
                    moves[index].y - moves[index - 1].y,
                ) >= 180.0
            ) {
                jumps++
            }
        }
        if (pairs >= 5) warp = linear(jumps.toDouble() / pairs, 0.15, 0.6)

        // noApproach: clics sin 3 muestras cercanas en los 200 ms previos.
        var noApproach: Double? = null
        if (navigation.size >= 4) {
            if (moves.isEmpty()) {
                noApproach = 1.0
            } else {
                var missing = 0
                for (click in navigation) {
                    var close = 0
                    for (move in moves) {
                        val dt = click.t - move.t
                        if (dt < 0.0) break
                        if (dt > 200.0) continue
                        if (distance(move.x - click.x, move.y - click.y) <= 40.0) close++
                    }
                    if (close < 3) missing++
                }
                noApproach = linear(missing.toDouble() / navigation.size, 0.3, 0.8)
            }
        }

        // hover: primera muestra a <= 16 px en los 500 ms previos al clic.
        var hover: Double? = null
        if (navigation.size >= 4 && moves.isNotEmpty()) {
            val dwells = ArrayList<Double>()
            for (click in navigation) {
                for (move in moves) {
                    val dt = click.t - move.t
                    if (dt < 0.0) break
                    if (dt > 500.0) continue
                    if (distance(move.x - click.x, move.y - click.y) <= 16.0) {
                        dwells.add(dt)
                        break
                    }
                }
            }
            if (dwells.size >= 3) hover = 1.0 - linear(median(dwells), 40.0, 140.0)
        }

        var density: Double? = null
        if (navigation.size >= 4 && moves.isNotEmpty()) {
            density = 1.0 - linear(moves.size.toDouble() / navigation.size, 3.0, 12.0)
        }

        // burst: máximo de downs en una ventana de 2000 ms.
        var burst: Double? = null
        if (downs.size >= 8) {
            var best = 0
            var end = 0
            for (start in downs.indices) {
                if (end < start) end = start
                while (end < downs.size && downs[end].t - downs[start].t <= 2000.0) end++
                if (end - start > best) best = end - start
            }
            burst = linear(best / 2.0, 2.5, 5.0)
        }

        val clickIntervals = intervals(downs.map { it.t })
        var cadence: Double? = null
        if (clickIntervals.size >= 8) {
            val mu = mean(clickIntervals)
            if (mu > 0.0 && mu <= 600.0) {
                cadence = 1.0 - linear(cv(clickIntervals), 0.08, 0.35)
            }
        }

        var clickHold: Double? = null
        if (clickHolds.size >= 5) {
            clickHold = 1.0 - linear(median(clickHolds), 8.0, 45.0)
        }

        val clickRhythm = formulaRhythm(clickIntervals)
        val keyIntervals = intervals(keyDowns.map { it.t })
        val keyRhythm = formulaRhythm(keyIntervals)

        var zeroHold: Double? = null
        if (keyHolds.size >= 5) {
            var zero = 0
            for (hold in keyHolds) if (hold <= 5.0) zero++
            zeroHold = linear(zero.toDouble() / keyHolds.size, 0.3, 0.85)
        }

        var keyHold: Double? = null
        if (keyHolds.size >= 5) {
            keyHold = 1.0 - linear(median(keyHolds), 30.0, 70.0)
        }

        var paste: Double? = null
        if (sortedInputs.size >= 3) {
            var pasted = 0
            for (item in sortedInputs) {
                if (item.inputType == 1 || item.inputType == 2) pasted++
            }
            paste = linear(pasted.toDouble() / sortedInputs.size, 0.5, 0.9)
        }

        val inserts = sortedInputs.filter { it.inputType == 0 || it.inputType == 3 }
        var orphanText: Double? = null
        if (inserts.size >= 3) {
            val keyTimes = keyDowns.map { it.t }
            var orphan = 0
            for (item in inserts) {
                var preceded = false
                for (index in keyTimes.indices.reversed()) {
                    val dt = item.t - keyTimes[index]
                    if (dt < 0.0) continue
                    preceded = dt <= 1000.0
                    break
                }
                if (!preceded) orphan++
            }
            orphanText = linear(orphan.toDouble() / inserts.size, 0.15, 0.7)
        }

        val textRhythm = formulaRhythm(intervals(sortedInputs.map { it.t }))
        val exactRhythm = clickRhythm ?: keyRhythm

        val wheelScrolls = sortedScrolls.filter { it.source == 0 }
        val deltas = wheelScrolls.map { abs(it.dy) }
        // v1.1: con < 8 wheel (p. ej. arrastre táctil) manda document.
        var uniformityDeltas = deltas
        if (uniformityDeltas.size < 8) {
            uniformityDeltas = sortedScrolls.filter { it.source == 1 }.map { abs(it.dy) }
        }
        var scrollUniformity: Double? = null
        if (uniformityDeltas.size >= 8 && mean(uniformityDeltas) > 0.0) {
            scrollUniformity = 1.0 - linear(cv(uniformityDeltas), 0.08, 0.50)
        }

        // ---- Canales v1.1 (§3.5) ----
        val buttonDownsList = sortedButtons.filter { it.kind == 0 }
        val buttonIntervals = intervals(buttonDownsList.map { it.t })
        val buttonRhythm = formulaRhythm(buttonIntervals)

        // Holds de botón: down seguido inmediatamente por up, sin condición de botón.
        val buttonHolds = ArrayList<Double>()
        for (index in 0 until sortedButtons.size - 1) {
            val down = sortedButtons[index]
            val up = sortedButtons[index + 1]
            if (down.kind != 0 || up.kind != 1) continue
            val duration = up.t - down.t
            if (duration >= 0.0 && duration <= MAX_HOLD_MS) buttonHolds.add(duration)
        }

        var buttonHold: Double? = null
        if (buttonHolds.size >= 5) {
            buttonHold = 1.0 - linear(median(buttonHolds), 8.0, 45.0)
        }

        var zeroButtonHold: Double? = null
        if (buttonHolds.size >= 5) {
            var zero = 0
            for (hold in buttonHolds) if (hold <= 5.0) zero++
            zeroButtonHold = linear(zero.toDouble() / buttonHolds.size, 0.3, 0.85)
        }

        val discreteTimes = sortedDiscretes.map { it.t }
        val discreteRhythm = formulaRhythm(intervals(discreteTimes))

        var discreteBurst: Double? = null
        if (discreteTimes.size >= 8) {
            var best = 0
            var end = 0
            for (start in discreteTimes.indices) {
                if (end < start) end = start
                while (end < discreteTimes.size && discreteTimes[end] - discreteTimes[start] <= 2000.0) end++
                if (end - start > best) best = end - start
            }
            discreteBurst = linear(best / 2.0, 2.5, 5.0)
        }

        val axisDiffs = ArrayList<Double>()
        for (axisId in 0..3) {
            val series = sortedAxes.filter { it.axis == axisId }
            for (index in 1 until series.size) {
                axisDiffs.add(abs(series[index].value - series[index - 1].value))
            }
        }

        var axisUniformity: Double? = null
        if (axisDiffs.size >= 8 && mean(axisDiffs) > 0.0) {
            axisUniformity = 1.0 - linear(cv(axisDiffs), 0.08, 0.50)
        }

        // --- desafío-respuesta v1.2 ---
        val responseTimes = (buttonDownsList.map { it.t } + downs.map { it.t } + keyDowns.map { it.t }).sorted()
        val pairing = challengePairing(sortedChallenges.map { it.t }, responseTimes)
        val answeredRts = ArrayList<Double>()
        for (entry in pairing) {
            val rt = entry.second
            if (rt != null) answeredRts.add(rt)
        }
        var challengeRisk: Double? = null
        if (sortedChallenges.size >= 4) {
            val unansweredShare = 1.0 - answeredRts.size.toDouble() / sortedChallenges.size
            var tooFastCount = 0
            for (rt in answeredRts) if (rt < 80.0) tooFastCount++
            val tooFastShare = if (answeredRts.isNotEmpty()) tooFastCount.toDouble() / answeredRts.size else 0.0
            val cvComponent = if (answeredRts.size >= 4) 1.0 - linear(cv(answeredRts), 0.08, 0.35) else 0.0
            challengeRisk = clamp(
                0.5 * linear(unansweredShare, 0.1, 0.6) +
                    0.3 * linear(tooFastShare, 0.05, 0.5) +
                    0.2 * cvComponent,
                0.0, 1.0,
            )
        }
        val globalEvents = moves.size + sortedClicks.size + sortedKeys.size + sortedInputs.size +
            sortedButtons.size + sortedDiscretes.size + sortedChallenges.size
        var untrusted: Double? = null
        var trustedShare: Double? = null
        if (globalEvents >= 8) {
            var trustedCount = 0
            for (sample in moves) trustedCount += sample.trusted
            for (sample in sortedClicks) trustedCount += sample.trusted
            for (sample in sortedKeys) trustedCount += sample.trusted
            for (sample in sortedInputs) trustedCount += sample.trusted
            for (sample in sortedButtons) trustedCount += sample.trusted
            for (sample in sortedDiscretes) trustedCount += sample.trusted
            for (sample in sortedChallenges) trustedCount += sample.trusted
            val share = trustedCount.toDouble() / globalEvents
            trustedShare = share
            untrusted = linear(1.0 - share, 0.15, 0.7)
        }

        val metrics = HashMap<String, Double>(32)
        fun record(name: String, value: Double?) {
            if (value != null) metrics[name] = value
        }
        record(METRIC_BURST, burst)
        record(METRIC_CADENCE, cadence)
        record(METRIC_CLICK_HOLD, clickHold)
        record(METRIC_WARP, warp)
        record(METRIC_NO_APPROACH, noApproach)
        record(METRIC_HOVER, hover)
        record(METRIC_DENSITY, density)
        record(METRIC_UNTRUSTED, untrusted)
        record(METRIC_CLICK_RHYTHM, clickRhythm)
        record(METRIC_KEY_RHYTHM, keyRhythm)
        record(METRIC_ZERO_HOLD, zeroHold)
        record(METRIC_KEY_HOLD, keyHold)
        record(METRIC_PASTE, paste)
        record(METRIC_ORPHAN_TEXT, orphanText)
        record(METRIC_TEXT_RHYTHM, textRhythm)
        record(METRIC_EXACT_RHYTHM, exactRhythm)
        record(METRIC_SCROLL_UNIFORMITY, scrollUniformity)
        record(METRIC_BUTTON_RHYTHM, buttonRhythm)
        record(METRIC_BUTTON_HOLD, buttonHold)
        record(METRIC_ZERO_BUTTON_HOLD, zeroButtonHold)
        record(METRIC_DISCRETE_RHYTHM, discreteRhythm)
        record(METRIC_DISCRETE_BURST, discreteBurst)
        record(METRIC_AXIS_UNIFORMITY, axisUniformity)
        record(METRIC_CHALLENGE_RISK, challengeRisk)

        val volume = Volume(
            moves = moves.size,
            downs = downs.size,
            keyDowns = keyDowns.size,
            inputs = sortedInputs.size,
            wheelScrolls = wheelScrolls.size,
            clicks = sortedClicks.size,
            keys = sortedKeys.size,
            globalEvents = globalEvents,
            clickIntervals = clickIntervals.size,
            navigation = navigation.size,
            trustedShare = trustedShare ?: -1.0,
            buttonDowns = buttonDownsList.size,
            discreteEvents = sortedDiscretes.size,
            axisSamples = sortedAxes.size,
            challenges = sortedChallenges.size,
            answered = answeredRts.size,
        )
        return MetricData(metrics, volume)
    }

    // ------------------------------------------------------------------ firmas

    private fun computeSignatures(metrics: Map<String, Double>, volume: Volume): List<Signature> {
        fun combine(weights: List<Pair<String, Double>>, minStrong: Int): Double {
            var total = 0.0
            var accumulated = 0.0
            var strong = 0
            for ((name, weight) in weights) {
                val value = metrics[name] ?: continue
                total += weight
                accumulated += weight * value
                if (value >= STRONG) strong++
            }
            if (total <= 0.0) return 0.0
            val base = accumulated / total
            val factor = linear(strong.toDouble(), 1.0, max(2, minStrong).toDouble())
            return clamp(base * factor, 0.0, 1.0)
        }

        val trusted = volume.trustedShare
        val downs = volume.downs.toDouble()
        val navigation = volume.navigation.toDouble()

        val found = ArrayList<Signature>()
        val units = downs + volume.keyDowns + volume.inputs + floor(volume.moves / 4.0) +
            volume.buttonDowns + volume.discreteEvents
        val confidence = clamp(units / 30.0, 0.0, 1.0)

        if (trusted >= 0.0 && trusted >= 0.8 && downs >= 10.0 && navigation >= 4.0 &&
            metrics.containsKey(METRIC_WARP)
        ) {
            val risk = combine(
                listOf(
                    METRIC_BURST to 0.20,
                    METRIC_CADENCE to 0.14,
                    METRIC_WARP to 0.18,
                    METRIC_NO_APPROACH to 0.14,
                    METRIC_HOVER to 0.14,
                    METRIC_CLICK_HOLD to 0.10,
                    METRIC_DENSITY to 0.10,
                ),
                3,
            )
            if (risk > 0.0) found.add(Signature(SIG_SKYDIVE, risk, confidence))
        }

        if (trusted >= 0.0 && trusted >= 0.8) {
            val pointer = combine(
                listOf(
                    METRIC_WARP to 0.30,
                    METRIC_NO_APPROACH to 0.20,
                    METRIC_HOVER to 0.20,
                    METRIC_CLICK_HOLD to 0.15,
                    METRIC_DENSITY to 0.15,
                ),
                2,
            )
            val keyboard = combine(
                listOf(
                    METRIC_ZERO_HOLD to 0.50,
                    METRIC_EXACT_RHYTHM to 0.30,
                    METRIC_ORPHAN_TEXT to 0.20,
                ),
                2,
            )
            val risk = max(pointer, keyboard)
            if (risk > 0.0) found.add(Signature(SIG_OS_COMPUTER_USE, risk, confidence))
        }

        if (trusted >= 0.0 && trusted <= 0.6 && volume.globalEvents >= 10) {
            val risk = combine(
                listOf(
                    METRIC_UNTRUSTED to 0.35,
                    METRIC_EXACT_RHYTHM to 0.30,
                    METRIC_NO_APPROACH to 0.20,
                    METRIC_CLICK_HOLD to 0.10,
                    METRIC_ZERO_HOLD to 0.05,
                ),
                2,
            )
            if (risk > 0.0) found.add(Signature(SIG_CDP, risk, confidence))
        }

        if (trusted >= 0.0 && trusted <= 0.7 && (volume.inputs >= 3 || navigation >= 4.0)) {
            val risk = combine(
                listOf(
                    METRIC_UNTRUSTED to 0.25,
                    METRIC_PASTE to 0.30,
                    METRIC_ORPHAN_TEXT to 0.20,
                    METRIC_NO_APPROACH to 0.15,
                    METRIC_EXACT_RHYTHM to 0.10,
                ),
                2,
            )
            if (risk > 0.0) found.add(Signature(SIG_CLOUD, risk, confidence))
        }

        if (volume.inputs >= 3 && volume.keyDowns <= volume.inputs * 0.3) {
            val risk = combine(
                listOf(
                    METRIC_ORPHAN_TEXT to 0.50,
                    METRIC_PASTE to 0.25,
                    METRIC_TEXT_RHYTHM to 0.25,
                ),
                2,
            )
            if (risk > 0.0) found.add(Signature(SIG_TEXT, risk, confidence))
        }

        if (volume.buttonDowns + volume.discreteEvents >= 8) {
            val risk = combine(
                listOf(
                    METRIC_BUTTON_RHYTHM to 0.30,
                    METRIC_ZERO_BUTTON_HOLD to 0.25,
                    METRIC_DISCRETE_RHYTHM to 0.25,
                    METRIC_AXIS_UNIFORMITY to 0.20,
                ),
                2,
            )
            if (risk > 0.0) found.add(Signature(SIG_HEADLESS, risk, confidence))
        }

        if (volume.challenges >= 4) {
            val risk = metrics[METRIC_CHALLENGE_RISK]
            if (risk != null && risk > 0.0) found.add(Signature(SIG_CHALLENGE, risk, confidence))
        }

        found.sortWith(
            compareByDescending<Signature> { it.risk }.thenBy { SIGNATURE_ORDER.indexOf(it.id) },
        )
        return ArrayList(found)
    }

    private fun weighted(
        metrics: Map<String, Double>,
        weights: List<Pair<String, Double>>,
    ): Double? {
        var total = 0.0
        var accumulated = 0.0
        for ((name, weight) in weights) {
            val value = metrics[name] ?: continue
            total += weight
            accumulated += weight * value
        }
        if (total <= 0.0) return null
        return clamp(accumulated / total, 0.0, 1.0)
    }

    /**
     * Informe de diagnóstico MAX MODE en JSON compacto (solo números).
     * Cada llamada queda auditada como report_exported dentro del informe.
     */
    fun debugReport(): String {
        auditEvent("report_exported")
        val data = computeMetrics()
        val metrics = data.metrics
        val volume = data.volume
        val signalDefs: List<Pair<String, List<Pair<String, Double>>>> = listOf(
            "mouse" to listOf(METRIC_WARP to 0.45, METRIC_HOVER to 0.30, METRIC_DENSITY to 0.25),
            "click" to listOf(METRIC_BURST to 0.30, METRIC_CADENCE to 0.25, METRIC_CLICK_HOLD to 0.20, METRIC_NO_APPROACH to 0.25),
            "keyboard" to listOf(
                METRIC_KEY_RHYTHM to 0.22, METRIC_ZERO_HOLD to 0.18, METRIC_KEY_HOLD to 0.25,
                METRIC_ORPHAN_TEXT to 0.15, METRIC_PASTE to 0.10, METRIC_TEXT_RHYTHM to 0.10,
            ),
            "scroll" to listOf(METRIC_SCROLL_UNIFORMITY to 1.0),
            "guardrail" to listOf(METRIC_UNTRUSTED to 1.0),
            "discrete" to listOf(
                METRIC_BUTTON_RHYTHM to 0.35, METRIC_BUTTON_HOLD to 0.20, METRIC_ZERO_BUTTON_HOLD to 0.15,
                METRIC_DISCRETE_RHYTHM to 0.20, METRIC_DISCRETE_BURST to 0.10,
            ),
            "analog" to listOf(METRIC_AXIS_UNIFORMITY to 1.0),
            "challenge" to listOf(METRIC_CHALLENGE_RISK to 1.0),
        )
        var maxRun = 0
        var run = 0
        var previousBuffer: String? = null
        for (entry in feedLogEntries) {
            if (entry.buffer == previousBuffer) { run++ } else { previousBuffer = entry.buffer; run = 1 }
            if (run > maxRun) maxRun = run
        }
        val allTimes = ArrayList<Double>()
        for (sample in points) allTimes.add(sample.t)
        for (sample in clicks) allTimes.add(sample.t)
        for (sample in keys) allTimes.add(sample.t)
        for (sample in scrolls) allTimes.add(sample.t)
        for (sample in inputs) allTimes.add(sample.t)
        for (sample in buttons) allTimes.add(sample.t)
        for (sample in axes) allTimes.add(sample.t)
        for (sample in discretes) allTimes.add(sample.t)
        for (sample in challenges) allTimes.add(sample.t)
        var quantizedCount = 0
        for (t in allTimes) if (floor(t + 0.5).toLong() % 4L == 0L) quantizedCount++
        val quantizedShare = if (allTimes.isNotEmpty()) quantizedCount.toDouble() / allTimes.size else 0.0
        val responses = (buttons.filter { it.kind == 0 }.map { it.t } +
            clicks.filter { it.kind == 0 && it.button == PRIMARY_BUTTON }.map { it.t } +
            keys.filter { it.kind == 0 }.map { it.t }).sorted()
        val pairing = challengePairing(challenges.sortedBy { it.t }.map { it.t }, responses)
        val metricOrder = listOf(
            METRIC_BURST, METRIC_CADENCE, METRIC_CLICK_HOLD, METRIC_WARP, METRIC_NO_APPROACH,
            METRIC_HOVER, METRIC_DENSITY, METRIC_UNTRUSTED, METRIC_CLICK_RHYTHM, METRIC_KEY_RHYTHM,
            METRIC_ZERO_HOLD, METRIC_KEY_HOLD, METRIC_PASTE, METRIC_ORPHAN_TEXT, METRIC_TEXT_RHYTHM,
            METRIC_EXACT_RHYTHM, METRIC_SCROLL_UNIFORMITY, METRIC_BUTTON_RHYTHM, METRIC_BUTTON_HOLD,
            METRIC_ZERO_BUTTON_HOLD, METRIC_DISCRETE_RHYTHM, METRIC_DISCRETE_BURST,
            METRIC_AXIS_UNIFORMITY, METRIC_CHALLENGE_RISK,
        )
        val metricParts = ArrayList<String>()
        for (name in metricOrder) {
            val value = metrics[name]
            if (value != null) metricParts.add("\"" + name + "\":" + value.toString())
        }
        val signalParts = ArrayList<String>()
        for ((name, weights) in signalDefs) {
            val value = weighted(metrics, weights)
            if (value != null) signalParts.add("\"" + name + "\":" + value.toString())
        }
        val challengeParts = ArrayList<String>()
        for (entry in pairing) {
            val rt = entry.second
            challengeParts.add("{\"t\":" + entry.first.toString() + ",\"rt\":" + (rt?.toString() ?: "null") + "}")
        }
        val volumeParts = listOf(
            "\"moves\":" + volume.moves.toDouble().toString(),
            "\"downs\":" + volume.downs.toDouble().toString(),
            "\"keyDowns\":" + volume.keyDowns.toDouble().toString(),
            "\"inputs\":" + volume.inputs.toDouble().toString(),
            "\"wheelScrolls\":" + volume.wheelScrolls.toDouble().toString(),
            "\"clicks\":" + volume.clicks.toDouble().toString(),
            "\"keys\":" + volume.keys.toDouble().toString(),
            "\"globalEvents\":" + volume.globalEvents.toDouble().toString(),
            "\"clickIntervals\":" + volume.clickIntervals.toDouble().toString(),
            "\"buttonDowns\":" + volume.buttonDowns.toDouble().toString(),
            "\"discreteEvents\":" + volume.discreteEvents.toDouble().toString(),
            "\"axisSamples\":" + volume.axisSamples.toDouble().toString(),
            "\"challenges\":" + volume.challenges.toDouble().toString(),
            "\"answered\":" + volume.answered.toDouble().toString(),
            "\"navigation\":" + volume.navigation.toDouble().toString(),
            "\"trustedShare\":" + volume.trustedShare.toString(),
        )
        val bufferParts = listOf(
            "\"points\":" + points.size, "\"clicks\":" + clicks.size, "\"keys\":" + keys.size,
            "\"scrolls\":" + scrolls.size, "\"inputs\":" + inputs.size, "\"buttons\":" + buttons.size,
            "\"axes\":" + axes.size, "\"discretes\":" + discretes.size, "\"challenges\":" + challenges.size,
        )
        val auditParts = ArrayList<String>()
        for (name in auditLog) auditParts.add("\"" + name + "\"")
        val exactKeyParts = ArrayList<String>()
        if (maxModeEnabled) {
            for (sample in exactKeys) {
                exactKeyParts.add("{\"t\":" + sample.t.toString() + ",\"kind\":" + sample.kind + ",\"key\":" + sample.keyId + "}")
            }
        }
        val exactClickParts = ArrayList<String>()
        if (maxModeEnabled) {
            for (sample in exactClicks) {
                exactClickParts.add("{\"x\":" + sample.x.toString() + ",\"y\":" + sample.y.toString() + ",\"t\":" + sample.t.toString() + ",\"kind\":" + sample.kind + ",\"button\":" + sample.button + "}")
            }
        }
        val sb = StringBuilder()
        sb.append('{')
        sb.append("\"maxMode\":").append(maxModeEnabled)
        sb.append(",\"streamHash\":").append(streamHashState.toString())
        sb.append(",\"replaySuspected\":").append(replaySuspectedFlag)
        sb.append(",\"fingerprints\":").append(fingerprints.size)
        sb.append(",\"feedLog\":").append(feedLogEntries.size)
        sb.append(",\"maxFeedRun\":").append(maxRun)
        sb.append(",\"quantizedShare4ms\":").append(quantizedShare.toString())
        sb.append(",\"sensitiveOmitted\":").append(sensitiveOmittedCount)
        sb.append(",\"buffers\":{").append(bufferParts.joinToString(",")).append('}')
        sb.append(",\"metrics\":{").append(metricParts.joinToString(",")).append('}')
        sb.append(",\"signals\":{").append(signalParts.joinToString(",")).append('}')
        sb.append(",\"challenges\":[").append(challengeParts.joinToString(",")).append(']')
        sb.append(",\"volume\":{").append(volumeParts.joinToString(",")).append('}')
        sb.append(",\"ethicsAck\":").append(maxModeEnabled)
        sb.append(",\"audit\":[").append(auditParts.joinToString(",")).append(']')
        sb.append(",\"exactKeys\":[").append(exactKeyParts.joinToString(",")).append(']')
        sb.append(",\"exactClicks\":[").append(exactClickParts.joinToString(",")).append(']')
        sb.append('}')
        return sb.toString()
    }
    companion object {
        const val SPEC = "is-that-an-ai native v1"
        const val VERSION = "0.1.0"

        const val STATE_MEASURING = "measuring"
        const val STATE_HUMAN = "human"
        const val STATE_AI = "ai"

        const val MAX_AGE_DEFAULT = 15000.0
        const val MAX_AGE_MIN = 1000.0
        const val MAX_AGE_MAX = 120000.0
        const val CONFIRMATIONS_DEFAULT = 3.0
        const val CONFIRMATIONS_MIN = 1.0
        const val CONFIRMATIONS_MAX = 10.0

        const val HUMAN_MAX = 0.22
        const val AI_MIN = 0.45
        const val EVIDENCE_MIN = 0.35
        const val HUMAN_EVIDENCE_MIN = 0.50
        const val HUMAN_SPAN_MS = 1500.0
        const val DECISIVE = 0.80
        const val STRONG = 0.60

        const val CAP_POINTER = 4096
        const val CAP_EVENT = 2048
        const val CAP_POINTER_MAX = 16384
        const val CAP_EVENT_MAX = 8192
        const val MAX_HOLD_MS = 10000.0

        /** Catálogo canónico de ids de firma, en orden de desempate. */
        @JvmStatic
        fun signatureIds(): List<String> = SIGNATURE_ORDER.toList()
    }
}




