package isthatanai.conformance

import isthatanai.Config
import isthatanai.Detector
import isthatanai.Verdict
import kotlin.math.abs
import kotlin.system.exitProcess

/*
 * Suite de conformidad y seguridad del port Kotlin.
 *
 * Reproduce los perfiles deterministas de packages/python/tests/profiles.py y
 * compara contra spec/vectors.json con tolerancia 1e-9. Además cubre las
 * garantías de seguridad exigidas por spec/SPEC.md.
 */

private const val TOLERANCE = 1e-9

private var passed = 0
private var failed = 0

private fun test(name: String, body: () -> Unit) {
    try {
        body()
        passed++
        println("PASS  " + name)
    } catch (error: Throwable) {
        failed++
        val message = error.message ?: error.toString()
        println("FAIL  " + name + " -> " + message)
    }
}

private fun expect(condition: Boolean) {
    if (!condition) throw AssertionError("condición falsa")
}

private fun expect(condition: Boolean, message: () -> String) {
    if (!condition) throw AssertionError(message())
}

private fun expectClose(actual: Double, expected: Double, label: String) {
    if (!(abs(actual - expected) <= TOLERANCE)) {
        throw AssertionError(label + ": " + actual + " != " + expected + " (tolerancia " + TOLERANCE + ")")
    }
}

private fun expectState(verdict: Verdict, state: String) {
    expect(verdict.state == state) { "estado: " + verdict.state + " != " + state }
}

// ---------------------------------------------------------------------------
// Perfiles deterministas (idénticos a packages/python/tests/profiles.py)
// ---------------------------------------------------------------------------

private val HUMAN_JITTER = doubleArrayOf(
    0.0, 90.0, -40.0, 120.0, -70.0, 40.0, 150.0, -30.0, 80.0, 10.0, -90.0, 60.0,
)

private fun human(pointerType: Int = 0): Detector {
    val detector = Detector(Config(confirmations = 1.0))
    for (index in 0 until 12) {
        val x = 100.0 + (index % 5) * 150.0
        val y = 120.0 + (index % 4) * 140.0
        val clickT = 900.0 + index * 700.0 + HUMAN_JITTER[index]
        for (step in 0 until 80) {
            val offset: Double
            val t: Double
            if (step < 50) {
                offset = 500.0 - step * 9.8
                t = clickT - 320.0 + step * 4.0
            } else {
                offset = 16.0 - (step - 50) * 0.55
                t = clickT - 120.0 + (step - 50) * 3.4
            }
            detector.feedPointer(x + offset, y, t, 0, pointerType, 1)
        }
        detector.feedClick(x, y, clickT, 0, 0, 1)
        detector.feedClick(x, y, clickT + 70.0 + (index % 4) * 15.0, 1, 0, 1)
    }

    var keyT = 2500.0
    for (index in 0 until 40) {
        detector.feedKey(keyT, 0, 0, 1)
        if (index < 20) detector.feedInput(keyT + 10.0, 0, 1)
        detector.feedKey(keyT + 70.0 + (index % 5) * 12.0, 1, 0, 1)
        keyT += 120.0 + (index * 23) % 80
    }

    for (index in 0 until 20) {
        val dy = if (index % 2 == 0) {
            40.0 + (index * 31) % 20
        } else {
            400.0 + (index * 97) % 200
        }
        detector.feedScroll(0.0, dy, 6000.0 + index * 300.0, 1, 0)
    }
    return detector
}

private fun bot(confirmations: Double = 1.0, decisive: Boolean = false): Detector {
    val detector = Detector(Config(confirmations = confirmations, decisiveSignatures = decisive))
    for (index in 0 until 20) {
        val x = 100.0 + (index % 4) * 200.0
        val y = 200.0
        val clickT = 200.0 + index * 200.0
        for (step in 0 until 8) {
            val offset = 300.0 * (1.0 - step / 7.0)
            detector.feedPointer(x + offset, y, clickT - 200.0 + step * 25.0, 0, 0, 1)
        }
        detector.feedClick(x, y, clickT, 0, 0, 1)
        detector.feedClick(x, y, clickT + 15.0, 1, 0, 1)
    }

    var keyT = 1000.0
    for (index in 0 until 40) {
        detector.feedKey(keyT, 0, 0, 1)
        detector.feedInput(keyT + 10.0, 0, 1)
        detector.feedKey(keyT + 15.0, 1, 0, 1)
        keyT += 80.0
    }

    for (index in 0 until 20) {
        detector.feedScroll(0.0, 100.0, 5000.0 + index * 100.0, 1, 0)
    }
    return detector
}

private fun skydive(confirmations: Double = 1.0, decisive: Boolean = true): Detector {
    val detector = Detector(Config(confirmations = confirmations, decisiveSignatures = decisive))
    for (index in 0 until 14) {
        val x = 120.0 + (index % 5) * 180.0
        val y = 140.0 + (index % 4) * 160.0
        val clickT = 200.0 + index * 200.0 + (index % 3) * 4.0
        detector.feedPointer(x + 300.0, y, clickT - 24.0, 0, 0, 1)
        detector.feedPointer(x, y, clickT - 10.0, 0, 0, 1)
        detector.feedClick(x, y, clickT, 0, 0, 1)
        detector.feedClick(x, y, clickT + 2.0, 1, 0, 1)
    }
    return detector
}

private fun hostile(): Detector {
    val detector = Detector(Config(confirmations = 1.0))
    detector.feedPointer(Double.NaN, 0.0, 10.0, 0, 0, 1)
    detector.feedPointer(0.0, Double.POSITIVE_INFINITY, 10.0, 0, 0, 1)
    detector.feedPointer(0.0, 0.0, -5.0, 0, 0, 1)
    detector.feedClick(Double.NaN, 0.0, 10.0, 0, 0, 1)
    detector.feedClick(0.0, 0.0, Double.POSITIVE_INFINITY, 0, 0, 1)
    detector.feedKey(-1.0, 0, 0, 1)
    detector.feedScroll(0.0, 0.0, -3.0, 1, 0)
    for (index in 0 until 3) {
        detector.feedKey(1000.0 - index * 20.0, 0, 0, 1)
        detector.feedKey(2000.0 - index * 50.0, 1, 0, 1)
    }
    return detector
}

private fun touchHuman(): Detector = human(pointerType = 2)

private fun touchBot(): Detector {
    val detector = Detector(Config(confirmations = 1.0))
    for (index in 0 until 20) {
        val x = 100.0 + (index % 4) * 200.0
        val y = 200.0
        val clickT = 200.0 + index * 200.0
        detector.feedPointer(x + 300.0, y, clickT - 24.0, 0, 2, 1)
        detector.feedPointer(x, y, clickT - 10.0, 0, 2, 1)
        detector.feedClick(x, y, clickT, 0, 0, 1)
        detector.feedClick(x, y, clickT + 15.0, 1, 0, 1)
    }
    return detector
}

private fun cliAgent(): Detector {
    val detector = Detector(Config(confirmations = 1.0))
    for (index in 0 until 40) {
        detector.feedInput(1000.0 + index * 50.0, 0, 1)
    }
    return detector
}

private fun gamepadBot(): Detector {
    val detector = Detector(Config(confirmations = 1.0))
    for (index in 0 until 30) {
        val downT = 1000.0 + index * 150.0
        detector.feedButton(downT, 0, 0, 1)
        detector.feedButton(downT + 3.0, 1, 0, 1)
    }
    for (index in 0 until 200) {
        detector.feedAxis(1000.0 + index * 16.0, 0, index * 0.01, 1)
    }
    return detector
}

private fun sensorHuman(): Detector {
    val detector = Detector(Config(confirmations = 1.0))
    var t = 1000.0
    for (index in 0 until 30) {
        detector.feedDiscrete(t, index % 4, 1)
        t += 90.0 + ((index * 37 + 11) % 430)
    }
    t = 1200.0
    for (index in 0 until 12) {
        detector.feedButton(t, 0, 0, 1)
        detector.feedButton(t + 70.0 + (index * 13) % 50, 1, 0, 1)
        t += 260.0 + ((index * 41) % 300)
    }
    for (index in 0 until 120) {
        val wobble = ((index * 7) % 9) * 0.11 + ((index * 3) % 5) * 0.17
        detector.feedAxis(1000.0 + index * 40.0, 0, wobble, 1)
    }
    return detector
}

private fun fastHumanKeys(): Detector {
    val detector = Detector(Config(confirmations = 1.0))
    var t = 1000.0
    for (index in 0 until 80) {
        val gap = 12.0 + ((index * 29 + 7) % 39)
        val hold = 35.0 + ((index * 13 + 3) % 31)
        detector.feedKey(t, 0, 0, 1)
        if (index % 2 == 0) detector.feedInput(t + 8.0, 0, 1)
        detector.feedKey(t + hold, 1, 0, 1)
        t += gap + hold
    }
    return detector
}

private fun proGamerButtons(): Detector {
    val detector = Detector(Config(confirmations = 1.0))
    var t = 1000.0
    for (index in 0 until 30) {
        val gap = 110.0 + ((index * 37 + 5) % 81)
        val hold = 45.0 + ((index * 17 + 9) % 46)
        detector.feedButton(t, 0, 0, 1)
        detector.feedButton(t + hold, 1, 0, 1)
        t += gap + hold
    }
    for (index in 0 until 160) {
        val wobble = ((index * 11) % 13) * 0.09 + ((index * 5) % 7) * 0.13
        detector.feedAxis(1000.0 + index * 24.0, 0, wobble, 1)
    }
    return detector
}

private fun slowSwitchHuman(): Detector {
    val detector = Detector(Config(confirmations = 1.0))
    var t = 1000.0
    for (index in 0 until 16) {
        detector.feedDiscrete(t, index % 3, 1)
        detector.feedButton(t + 120.0, 0, 0, 1)
        detector.feedButton(t + 120.0 + 150.0 + ((index * 31) % 200), 1, 0, 1)
        t += 650.0 + ((index * 53 + 17) % 300)
    }
    for (index in 0 until 64) {
        val drift = ((index * 3) % 11) * 0.07 + ((index * 7) % 5) * 0.19
        detector.feedAxis(1000.0 + index * 200.0, 0, drift, 1)
    }
    return detector
}

private fun pollBotExtreme(): Detector {
    val detector = Detector(Config(confirmations = 1.0))
    for (index in 0 until 300) {
        detector.feedAxis(1000.0 + index * 1.0, 0, index * 0.001, 1)
    }
    for (index in 0 until 40) {
        val downT = 2000.0 + index * 8.0
        detector.feedButton(downT, 0, 0, 1)
        detector.feedButton(downT + 1.0, 1, 0, 1)
    }
    for (index in 0 until 40) {
        detector.feedDiscrete(3000.0 + index * 16.0, index % 4, 1)
    }
    return detector
}

private fun challengeHuman(): Detector {
    val detector = Detector(Config(confirmations = 1.0))
    val rts = doubleArrayOf(210.0, 260.0, 190.0, 240.0, 205.0, 275.0, 225.0, 195.0)
    for (index in 0 until 8) {
        val start = 1000.0 + index * 1800.0
        detector.feedChallenge(start, index % 4, 1)
        detector.feedButton(start + rts[index], 0, 0, 1)
        detector.feedButton(start + rts[index] + 90.0, 1, 0, 1)
    }
    var t = 1200.0
    for (index in 0 until 30) {
        detector.feedDiscrete(t, index % 4, 1)
        t += 90.0 + ((index * 37 + 11) % 430)
    }
    for (index in 0 until 120) {
        val wobble = ((index * 7) % 9) * 0.11 + ((index * 3) % 5) * 0.17
        detector.feedAxis(1000.0 + index * 100.0, 0, wobble, 1)
    }
    return detector
}

private fun challengeIgnored(): Detector {
    val detector = Detector(Config(confirmations = 1.0))
    for (index in 0 until 8) {
        detector.feedChallenge(1000.0 + index * 1800.0, index % 4, 1)
    }
    var t = 1200.0
    for (index in 0 until 30) {
        detector.feedDiscrete(t, index % 4, 1)
        t += 90.0 + ((index * 37 + 11) % 430)
    }
    for (index in 0 until 120) {
        val wobble = ((index * 7) % 9) * 0.11 + ((index * 3) % 5) * 0.17
        detector.feedAxis(1000.0 + index * 100.0, 0, wobble, 1)
    }
    return detector
}

private fun replayAttack(): Detector {
    val detector = Detector(Config(maxAgeMs = 120000.0, confirmations = 1.0))
    fun feedSequence(offset: Double) {
        for (index in 0 until 16) {
            val t = offset + index * 300.0
            val x = 100.0 + (index * 10) % 300
            detector.feedClick(x, 200.0, t, 0, 0, 1)
            detector.feedClick(x, 200.0, t + 12.0, 1, 0, 1)
            detector.feedKey(t + 120.0, 0, index % 8, 1)
            detector.feedButton(t + 180.0, 0, index % 5, 1)
            detector.feedButton(t + 240.0, 1, index % 5, 1)
        }
    }
    feedSequence(1000.0)
    feedSequence(11000.0)
    feedSequence(21000.0)
    return detector
}

private fun maxExactKeys(): Detector {
    val detector = Detector(Config(confirmations = 1.0, maxMode = true, maxModeEthicsAck = true))
    var t = 1000.0
    for (index in 0 until 40) {
        val gap = 120.0 + ((index * 23) % 80)
        val hold = 70.0 + (index % 5) * 12.0
        detector.feedKeyExact(t, 0, 30 + (index % 40), 0, 1)
        if (index % 2 == 0) detector.feedInput(t + 10.0, 0, 1)
        detector.feedKeyExact(t + hold, 1, 30 + (index % 40), 0, 1)
        t += gap
    }
    for (ignored in 0 until 4) {
        detector.feedKeyExact(t, 0, 999, 7, 1, true)
        detector.feedKeyExact(t + 80.0, 1, 999, 7, 1, true)
        t += 300.0
    }
    return detector
}

private fun maxModeLong(): Detector {
    val detector = Detector(Config(confirmations = 1.0, maxMode = true, maxModeEthicsAck = true))
    var t = 1000.0
    for (index in 0 until 6000) {
        detector.feedPointer(100.0 + ((index * 37) % 401) * 1.0, 200.0, t, 0, 0, 1)
        t += 2.0 + (index % 3)
    }
    for (index in 0 until 12) {
        val clickT = 2000.0 + index * 900.0 + (index * 37) % 200
        detector.feedClick(300.0, 200.0, clickT, 0, 0, 1)
        detector.feedClick(300.0, 200.0, clickT + 85.0, 1, 0, 1)
    }
    return detector
}

// ---------------------------------------------------------------------------
// Conformidad con spec/vectors.json
// ---------------------------------------------------------------------------

private fun vectorTests() {
    test("vector human") {
        val verdict = human().evaluate()
        expectState(verdict, Detector.STATE_HUMAN)
        expectClose(verdict.score, 0.05024937404049376, "score")
        expectClose(verdict.confidence, 1.0, "confidence")
        expectClose(verdict.spanMs, 11120.0, "spanMs")
        expect(verdict.signature == null) { "firma inesperada: " + verdict.signature }
        expectClose(verdict.signatureRisk, 0.0, "signatureRisk")
        expect(verdict.signatures.isEmpty()) { "firmas inesperadas: " + verdict.signatures }
        expect(verdict.rejected == 0) { "rejected: " + verdict.rejected }
    }

    test("vector bot") {
        val verdict = bot().evaluate()
        expectState(verdict, Detector.STATE_AI)
        expectClose(verdict.score, 0.5820143052143052, "score")
        expectClose(verdict.confidence, 1.0, "confidence")
        expectClose(verdict.spanMs, 6900.0, "spanMs")
        expect(verdict.signature == "os-computer-use") { "firma: " + verdict.signature }
        expectClose(verdict.signatureRisk, 0.5546975546975547, "signatureRisk")
        expect(verdict.signatures.size == 1) { "firmas: " + verdict.signatures }
        expect(verdict.signatures[0].id == "os-computer-use")
        expectClose(verdict.signatures[0].risk, 0.5546975546975547, "risk")
        expectClose(verdict.signatures[0].confidence, 1.0, "signature confidence")
        expect(verdict.rejected == 0)
    }

    test("vector skydive") {
        val verdict = skydive().evaluate()
        expectState(verdict, Detector.STATE_AI)
        expectClose(verdict.score, 0.8787878787878789, "score")
        expectClose(verdict.confidence, 0.7766666666666667, "confidence")
        expectClose(verdict.spanMs, 2630.0, "spanMs")
        expect(verdict.signature == "openai-skydive") { "firma: " + verdict.signature }
        expectClose(verdict.signatureRisk, 1.0, "signatureRisk")
        expect(verdict.signatures.size == 2) { "firmas: " + verdict.signatures }
        expect(verdict.signatures[0].id == "openai-skydive")
        expectClose(verdict.signatures[0].risk, 1.0, "risk skydive")
        expectClose(verdict.signatures[0].confidence, 0.7, "confianza skydive")
        expect(verdict.signatures[1].id == "os-computer-use")
        expectClose(verdict.signatures[1].risk, 1.0, "risk os")
        expectClose(verdict.signatures[1].confidence, 0.7, "confianza os")
        expect(verdict.rejected == 0)
    }

    test("vector hostile") {
        val verdict = hostile().evaluate()
        expectState(verdict, Detector.STATE_MEASURING)
        expectClose(verdict.score, 0.0, "score")
        expectClose(verdict.confidence, 0.0, "confidence")
        expectClose(verdict.spanMs, 0.0, "spanMs")
        expect(verdict.signature == null)
        expectClose(verdict.signatureRisk, 0.0, "signatureRisk")
        expect(verdict.signatures.isEmpty())
        expect(verdict.rejected == 11) { "rejected: " + verdict.rejected }
    }

    test("vector insufficient") {
        val verdict = Detector(Config(confirmations = 1.0)).evaluate()
        expectState(verdict, Detector.STATE_MEASURING)
        expectClose(verdict.score, 0.0, "score")
        expectClose(verdict.confidence, 0.0, "confidence")
        expect(verdict.signatures.isEmpty())
        expect(verdict.rejected == 0)
    }

    test("vector touchHuman") {
        val verdict = touchHuman().evaluate()
        expectState(verdict, Detector.STATE_HUMAN)
        expectClose(verdict.score, 0.05024937404049376, "score")
        expectClose(verdict.confidence, 1.0, "confidence")
        expectClose(verdict.spanMs, 11120.0, "spanMs")
        expect(verdict.signature == null) { "firma inesperada: " + verdict.signature }
        expectClose(verdict.signatureRisk, 0.0, "signatureRisk")
        expect(verdict.signatures.isEmpty()) { "firmas inesperadas: " + verdict.signatures }
        expect(verdict.rejected == 0) { "rejected: " + verdict.rejected }
    }

    test("vector touchBot") {
        val verdict = touchBot().evaluate()
        expectState(verdict, Detector.STATE_AI)
        expectClose(verdict.score, 0.8615888615888615, "score")
        expectClose(verdict.confidence, 1.0, "confidence")
        expectClose(verdict.spanMs, 3839.0, "spanMs")
        expect(verdict.signature == "openai-skydive") { "firma: " + verdict.signature }
        expectClose(verdict.signatureRisk, 0.9810810810810812, "signatureRisk")
        expect(verdict.signatures.size == 2) { "firmas: " + verdict.signatures }
        expect(verdict.signatures[0].id == "openai-skydive")
        expectClose(verdict.signatures[0].risk, 0.9810810810810812, "risk skydive")
        expectClose(verdict.signatures[0].confidence, 1.0, "confianza skydive")
        expect(verdict.signatures[1].id == "os-computer-use")
        expectClose(verdict.signatures[1].risk, 0.9716216216216216, "risk os")
        expectClose(verdict.signatures[1].confidence, 1.0, "confianza os")
        expect(verdict.rejected == 0)
    }

    test("vector cliAgent") {
        val verdict = cliAgent().evaluate()
        expectState(verdict, Detector.STATE_AI)
        expectClose(verdict.score, 0.5357142857142857, "score")
        expectClose(verdict.confidence, 0.6666666666666666, "confidence")
        expectClose(verdict.spanMs, 1950.0, "spanMs")
        expect(verdict.signature == "llm-text-agent") { "firma: " + verdict.signature }
        expectClose(verdict.signatureRisk, 0.75, "signatureRisk")
        expect(verdict.signatures.size == 1) { "firmas: " + verdict.signatures }
        expect(verdict.signatures[0].id == "llm-text-agent")
        expectClose(verdict.signatures[0].risk, 0.75, "risk text")
        expectClose(verdict.signatures[0].confidence, 1.0, "confianza text")
        expect(verdict.rejected == 0)
    }

    test("vector gamepadBot") {
        val verdict = gamepadBot().evaluate()
        expectState(verdict, Detector.STATE_AI)
        expectClose(verdict.score, 0.7142857142857143, "score")
        expectClose(verdict.confidence, 0.8333333333333334, "confidence")
        expectClose(verdict.spanMs, 4353.0, "spanMs")
        expect(verdict.signature == "headless-input-agent") { "firma: " + verdict.signature }
        expectClose(verdict.signatureRisk, 1.0, "signatureRisk")
        expect(verdict.signatures.size == 1) { "firmas: " + verdict.signatures }
        expect(verdict.signatures[0].id == "headless-input-agent")
        expectClose(verdict.signatures[0].risk, 1.0, "risk headless")
        expectClose(verdict.signatures[0].confidence, 1.0, "confianza headless")
        expect(verdict.rejected == 0)
    }

    test("vector sensorHuman") {
        val verdict = sensorHuman().evaluate()
        expectState(verdict, Detector.STATE_HUMAN)
        expectClose(verdict.score, 0.04677347183584429, "score")
        expectClose(verdict.confidence, 0.9, "confidence")
        expectClose(verdict.spanMs, 8061.0, "spanMs")
        expect(verdict.signature == null) { "firma inesperada: " + verdict.signature }
        expectClose(verdict.signatureRisk, 0.0, "signatureRisk")
        expect(verdict.signatures.isEmpty()) { "firmas inesperadas: " + verdict.signatures }
        expect(verdict.rejected == 0) { "rejected: " + verdict.rejected }
    }

    test("vector fastHumanKeys") {
        val verdict = fastHumanKeys().evaluate()
        expectState(verdict, Detector.STATE_HUMAN)
        expectClose(verdict.score, 0.17768425567191762, "score")
        expectClose(verdict.confidence, 1.0, "confidence")
        expectClose(verdict.spanMs, 6443.0, "spanMs")
        expect(verdict.signature == null) { "firma inesperada: " + verdict.signature }
        expectClose(verdict.signatureRisk, 0.0, "signatureRisk")
        expect(verdict.signatures.isEmpty()) { "firmas inesperadas: " + verdict.signatures }
        expect(verdict.rejected == 0) { "rejected: " + verdict.rejected }
    }

    test("vector proGamerButtons") {
        val verdict = proGamerButtons().evaluate()
        expectState(verdict, Detector.STATE_HUMAN)
        expectClose(verdict.score, 0.10836247192900547, "score")
        expectClose(verdict.confidence, 0.7666666666666667, "confidence")
        expectClose(verdict.spanMs, 6367.0, "spanMs")
        expect(verdict.signature == null) { "firma inesperada: " + verdict.signature }
        expectClose(verdict.signatureRisk, 0.0, "signatureRisk")
        expect(verdict.signatures.isEmpty()) { "firmas inesperadas: " + verdict.signatures }
        expect(verdict.rejected == 0) { "rejected: " + verdict.rejected }
    }

    test("vector slowSwitchHuman") {
        val verdict = slowSwitchHuman().evaluate()
        expectState(verdict, Detector.STATE_HUMAN)
        expectClose(verdict.score, 0.0, "score")
        expectClose(verdict.confidence, 0.64, "confidence")
        expectClose(verdict.spanMs, 12600.0, "spanMs")
        expect(verdict.signature == null) { "firma inesperada: " + verdict.signature }
        expectClose(verdict.signatureRisk, 0.0, "signatureRisk")
        expect(verdict.signatures.isEmpty()) { "firmas inesperadas: " + verdict.signatures }
        expect(verdict.rejected == 0) { "rejected: " + verdict.rejected }
    }

    test("vector pollBotExtreme") {
        val verdict = pollBotExtreme().evaluate()
        expectState(verdict, Detector.STATE_AI)
        expectClose(verdict.score, 0.7142857142857143, "score")
        expectClose(verdict.confidence, 1.0, "confidence")
        expectClose(verdict.spanMs, 2624.0, "spanMs")
        expect(verdict.signature == "headless-input-agent") { "firma: " + verdict.signature }
        expectClose(verdict.signatureRisk, 1.0, "signatureRisk")
        expect(verdict.signatures.size == 1) { "firmas: " + verdict.signatures }
        expect(verdict.signatures[0].id == "headless-input-agent")
        expectClose(verdict.signatures[0].risk, 1.0, "risk headless")
        expectClose(verdict.signatures[0].confidence, 1.0, "confianza headless")
        expect(verdict.rejected == 0)
    }

    test("vector challengeHuman") {
        val verdict = challengeHuman().evaluate()
        expectState(verdict, Detector.STATE_HUMAN)
        expectClose(verdict.score, 0.08202031293442746, "score")
        expectClose(verdict.confidence, 0.9666666666666667, "confidence")
        expectClose(verdict.spanMs, 12885.0, "spanMs")
        expect(verdict.signature == "challenge-evader") { "firma: " + verdict.signature }
        expectClose(verdict.signatureRisk, 0.16398488145851667, "signatureRisk")
        expect(verdict.signatures.size == 1) { "firmas: " + verdict.signatures }
        expect(verdict.signatures[0].id == "challenge-evader")
        expectClose(verdict.signatures[0].risk, 0.16398488145851667, "risk challenge")
        expectClose(verdict.signatures[0].confidence, 1.0, "confianza challenge")
        expect(verdict.rejected == 0)
    }

    test("vector challengeIgnored") {
        val verdict = challengeIgnored().evaluate()
        expectState(verdict, Detector.STATE_HUMAN)
        expectClose(verdict.score, 0.21578947368421053, "score")
        expectClose(verdict.confidence, 0.7, "confidence")
        expectClose(verdict.spanMs, 12600.0, "spanMs")
        expect(verdict.signature == "challenge-evader") { "firma: " + verdict.signature }
        expectClose(verdict.signatureRisk, 0.5, "signatureRisk")
        expect(verdict.signatures.size == 1) { "firmas: " + verdict.signatures }
        expect(verdict.signatures[0].id == "challenge-evader")
        expectClose(verdict.signatures[0].risk, 0.5, "risk challenge")
        expectClose(verdict.signatures[0].confidence, 1.0, "confianza challenge")
        expect(verdict.rejected == 0)
    }

    test("vector replayAttack") {
        val detector = replayAttack()
        val verdict = detector.evaluate()
        expectState(verdict, Detector.STATE_MEASURING)
        expectClose(verdict.score, 0.5666910153396639, "score")
        expectClose(verdict.confidence, 1.0, "confidence")
        expectClose(verdict.spanMs, 24740.0, "spanMs")
        expect(verdict.signature == "replay-attack") { "firma: " + verdict.signature }
        expectClose(verdict.signatureRisk, 1.0, "signatureRisk")
        expect(verdict.signatures.size == 1) { "firmas: " + verdict.signatures }
        expect(verdict.signatures[0].id == "replay-attack")
        expectClose(verdict.signatures[0].risk, 1.0, "risk replay")
        expectClose(verdict.signatures[0].confidence, 1.0, "confianza replay")
        expect(detector.replaySuspected) { "debe marcar replay" }
        expect(verdict.rejected == 0)
    }

    test("vector maxExactKeys") {
        val detector = maxExactKeys()
        val verdict = detector.evaluate()
        expectState(verdict, Detector.STATE_HUMAN)
        expectClose(verdict.score, 0.05114177093410451, "score")
        expectClose(verdict.confidence, 1.0, "confidence")
        expectClose(verdict.spanMs, 7240.0, "spanMs")
        expect(verdict.signature == null) { "firma inesperada: " + verdict.signature }
        expectClose(verdict.signatureRisk, 0.0, "signatureRisk")
        expect(verdict.signatures.isEmpty()) { "firmas inesperadas: " + verdict.signatures }
        expect(verdict.rejected == 0)
        val report = detector.debugReport()
        expect(report.contains("\"maxMode\":true")) { "informe sin maxMode" }
        expect(report.contains("\"sensitiveOmitted\":8")) { "sensitiveOmitted: " + report }
        expect(!report.contains("\"key\":999")) { "la tecla sensible 999 no debe guardarse" }
        expect(report.contains("\"key\":30")) { "falta la primera tecla exacta" }
        var keyCount = 0
        var from = 0
        while (true) {
            val at = report.indexOf("\"key\":", from)
            if (at < 0) break
            keyCount++
            from = at + 1
        }
        expect(keyCount == 80) { "exactKeys: " + keyCount }
        expect(report.contains("max_mode_enabled")) { "auditoría sin enabled" }
        expect(report.contains("report_exported")) { "auditoría sin export" }
    }

    test("vector maxModeLong") {
        val detector = maxModeLong()
        expect(detector.pointCount == 6000) { "retención MAX: " + detector.pointCount }
        val verdict = detector.evaluate()
        expectState(verdict, Detector.STATE_HUMAN)
        expectClose(verdict.score, 0.0, "score")
        expectClose(verdict.confidence, 1.0, "confidence")
        expectClose(verdict.spanMs, 14999.0, "spanMs")
        expect(verdict.signature == null) { "firma inesperada: " + verdict.signature }
        expect(verdict.signatures.isEmpty()) { "firmas inesperadas: " + verdict.signatures }
        expect(detector.pointCount > 4096) { "tras purga debe retener >4096: " + detector.pointCount }
        expect(verdict.rejected == 0)
    }
}

// ---------------------------------------------------------------------------
// Contrato de evaluación
// ---------------------------------------------------------------------------

private fun contractTests() {
    test("confirmaciones: tres evaluaciones por defecto") {
        val detector = bot(3.0)
        expectState(detector.evaluate(), Detector.STATE_MEASURING)
        expectState(detector.evaluate(), Detector.STATE_MEASURING)
        expectState(detector.evaluate(), Detector.STATE_AI)
    }

    test("reloj que retrocede bloquea hasta reset") {
        val detector = human()
        expectState(detector.evaluate(), Detector.STATE_HUMAN)
        val locked = detector.evaluate(0.0)
        expectState(locked, Detector.STATE_MEASURING)
        expectClose(locked.score, 0.0, "score bloqueado")
        expect(detector.integrityFailed) { "debe marcar integridad" }
        expectState(detector.evaluate(20000.0), Detector.STATE_MEASURING)
        detector.reset()
        expect(!detector.integrityFailed) { "reset debe limpiar integridad" }
        expect(detector.rejectedCount == 0)
        expectState(detector.evaluate(), Detector.STATE_MEASURING)
    }

    test("buffers acotados: 4096 punteros y 2048 eventos") {
        val detector = Detector(Config(confirmations = 1.0))
        for (index in 0 until 6000) {
            expect(detector.feedPointer(0.0, 0.0, index.toDouble(), 0, 0, 1)) {
                "puntero " + index + " rechazado"
            }
        }
        expect(detector.pointCount == 4096) { "pointCount: " + detector.pointCount }
        expect(detector.rejectedCount == 0) { "rejected: " + detector.rejectedCount }
        expect(detector.evaluate().rejected == 0)
        for (index in 0 until 3000) {
            expect(detector.feedKey(10000.0 + index, 0, 0, 1)) { "tecla " + index + " rechazada" }
        }
        expect(detector.keyCount == 2048) { "keyCount: " + detector.keyCount }
    }

    test("config hostil se acota") {
        val clamped = Detector(Config(maxAgeMs = -100.0, confirmations = 999.0))
        expect(clamped.maxAgeMs == 1000) { "maxAgeMs: " + clamped.maxAgeMs }
        expect(clamped.confirmations == 10) { "confirmations: " + clamped.confirmations }
        val fallback = Detector(Config(maxAgeMs = Double.NaN, confirmations = Double.POSITIVE_INFINITY))
        expect(fallback.maxAgeMs == 15000) { "maxAgeMs NaN: " + fallback.maxAgeMs }
        expect(fallback.confirmations == 3) { "confirmations Inf: " + fallback.confirmations }
        val hostile = Detector(
            Config(
                maxAgeMs = Double.NEGATIVE_INFINITY,
                confirmations = Double.NaN,
                decisiveSignatures = true,
            ),
        )
        expect(hostile.maxAgeMs == 15000)
        expect(hostile.confirmations == 3)
        expect(hostile.decisiveSignatures)
        expect(!Detector().decisiveSignatures)
        expect(Detector().maxAgeMs == 15000)
        expect(Detector().confirmations == 3)
    }

    test("firma decisiva solo con opt-in") {
        val gated = skydive(confirmations = 3.0, decisive = false)
        expectState(gated.evaluate(), Detector.STATE_MEASURING)
        expectState(gated.evaluate(), Detector.STATE_MEASURING)
        expectState(gated.evaluate(), Detector.STATE_AI)

        val decisive = skydive(confirmations = 3.0, decisive = true)
        expectState(decisive.evaluate(), Detector.STATE_AI)

        // El bot tiene firma de riesgo 0.55 < 0.80: el modo decisivo no basta.
        val weak = bot(confirmations = 3.0, decisive = true)
        expectState(weak.evaluate(), Detector.STATE_MEASURING)
        expectState(weak.evaluate(), Detector.STATE_MEASURING)
        expectState(weak.evaluate(), Detector.STATE_AI)
    }

    test("instancias independientes") {
        val humanDetector = human()
        val botDetector = bot()
        val humanVerdict = humanDetector.evaluate()
        val botVerdict = botDetector.evaluate()
        expectState(humanVerdict, Detector.STATE_HUMAN)
        expectState(botVerdict, Detector.STATE_AI)
        expectClose(humanVerdict.score, human().evaluate().score, "humano aislado")
        expectClose(botVerdict.score, 0.5820143052143052, "bot aislado")
        expect(humanDetector.rejectedCount == 0)
        expect(botDetector.rejectedCount == 0)
    }

    test("getSignatures devuelve la última evaluación") {
        val detector = skydive()
        expect(detector.signatures.isEmpty()) { "sin evaluar debe estar vacío" }
        val verdict = detector.evaluate()
        expect(detector.signatures.size == 2) { "firmas: " + detector.signatures }
        expect(detector.signatures == verdict.signatures)
        expect(detector.signatures[0].id == verdict.signature)
        expect(detector.signatures[0].id == "openai-skydive")
    }

    test("reset deja la instancia como nueva") {
        val detector = human()
        expectState(detector.evaluate(), Detector.STATE_HUMAN)
        detector.reset()
        expect(detector.acceptedCount == 0)
        expect(detector.rejectedCount == 0)
        expect(detector.rollbackCount == 0)
        expect(detector.pointCount == 0)
        expect(detector.signatures.isEmpty())
        expectState(detector.evaluate(), Detector.STATE_MEASURING)
    }

    test("now no finito se ignora") {
        val detector = human()
        expectState(detector.evaluate(Double.NaN), Detector.STATE_HUMAN)
        expectState(detector.evaluate(Double.POSITIVE_INFINITY), Detector.STATE_HUMAN)
        expect(!detector.integrityFailed)
    }

    test("valores extremos no lanzan excepciones") {
        val detector = Detector()
        detector.feedPointer(Double.MAX_VALUE, -Double.MAX_VALUE, Double.MAX_VALUE, 0, 0, 1)
        detector.feedPointer(Double.MIN_VALUE, 0.0, 0.0, 0, 0, 1)
        detector.feedClick(Double.MAX_VALUE, Double.MAX_VALUE, 100.0, 0, 0, 1)
        detector.feedKey(200.0, 0, 0, 1)
        detector.feedScroll(Double.MAX_VALUE, -Double.MAX_VALUE, 300.0, 1, 0)
        detector.feedInput(400.0, 0, 1)
        expect(detector.evaluate().state.isNotEmpty())
        expect(detector.evaluate(Double.NEGATIVE_INFINITY).state.isNotEmpty())
    }
}

// ---------------------------------------------------------------------------
// Seguridad: validación, integridad, cotas y fail-closed
// ---------------------------------------------------------------------------

private fun securityTests() {
    test("rechaza NaN, infinito, tiempos negativos y coordenadas no finitas") {
        val detector = Detector()
        expect(!detector.feedPointer(Double.NaN, 0.0, 10.0, 0, 0, 1))
        expect(!detector.feedPointer(0.0, Double.POSITIVE_INFINITY, 10.0, 0, 0, 1))
        expect(!detector.feedPointer(0.0, 0.0, -5.0, 0, 0, 1))
        expect(!detector.feedPointer(0.0, 0.0, Double.NEGATIVE_INFINITY, 0, 0, 1))
        expect(!detector.feedClick(Double.NaN, 0.0, 10.0, 0, 0, 1))
        expect(!detector.feedClick(0.0, 0.0, Double.POSITIVE_INFINITY, 0, 0, 1))
        expect(!detector.feedKey(Double.NaN, 0, 0, 1))
        expect(!detector.feedKey(-1.0, 0, 0, 1))
        expect(!detector.feedScroll(0.0, Double.NaN, 10.0, 1, 0))
        expect(!detector.feedScroll(0.0, 0.0, -3.0, 1, 0))
        expect(!detector.feedInput(Double.NaN, 0, 1))
        expect(!detector.feedInput(-1.0, 0, 1))
        expect(detector.rejectedCount == 12) { "rejected: " + detector.rejectedCount }
        expect(detector.acceptedCount == 0)
        expect(detector.pointCount == 0 && detector.clickCount == 0)
        expect(detector.keyCount == 0 && detector.scrollCount == 0 && detector.inputCount == 0)
    }

    test("enums fuera de rango se rechazan y los límites se aceptan") {
        val detector = Detector()
        expect(!detector.feedPointer(0.0, 0.0, 10.0, 3, 0, 1))
        expect(!detector.feedPointer(0.0, 0.0, 10.0, -1, 0, 1))
        expect(!detector.feedPointer(0.0, 0.0, 10.0, 0, 4, 1))
        expect(!detector.feedClick(0.0, 0.0, 10.0, 2, 0, 1))
        expect(!detector.feedClick(0.0, 0.0, 10.0, -1, 0, 1))
        expect(!detector.feedKey(10.0, 2, 0, 1))
        expect(!detector.feedKey(10.0, -1, 0, 1))
        expect(!detector.feedKey(10.0, 0, 8, 1))
        expect(!detector.feedKey(10.0, 0, -1, 1))
        expect(!detector.feedScroll(0.0, 0.0, 10.0, 1, 2))
        expect(!detector.feedScroll(0.0, 0.0, 10.0, 1, -1))
        expect(!detector.feedInput(10.0, 6, 1))
        expect(!detector.feedInput(10.0, -1, 1))
        expect(detector.rejectedCount == 13) { "rejected: " + detector.rejectedCount }

        // Límites válidos de cada enum.
        expect(detector.feedPointer(0.0, 0.0, 10.0, 2, 3, 1))
        expect(detector.feedClick(0.0, 0.0, 11.0, 1, 5, 1))
        expect(detector.feedKey(12.0, 1, 7, 1))
        expect(detector.feedScroll(0.0, 0.0, 13.0, 1, 1))
        expect(detector.feedInput(14.0, 5, 1))
        expect(detector.acceptedCount == 5)
    }

    test("monotonía por buffer, no global") {
        val detector = Detector()
        expect(detector.feedKey(1000.0, 0, 0, 1))
        expect(detector.feedClick(0.0, 0.0, 100.0, 0, 0, 1))
        expect(detector.feedPointer(0.0, 0.0, 50.0, 0, 0, 1))
        expect(detector.feedScroll(0.0, 1.0, 25.0, 1, 0))
        expect(detector.feedInput(20.0, 0, 1))
        expect(detector.acceptedCount == 5) { "aceptados: " + detector.acceptedCount }
        expect(!detector.feedKey(994.0, 0, 0, 1)) { "994 < 995 debe ser rollback" }
        expect(detector.rollbackCount == 1)
        expect(detector.rejectedCount == 1)
        expect(detector.feedKey(996.0, 0, 0, 1)) { "996 >= 995 debe aceptarse" }
        expect(detector.acceptedCount == 6)
    }

    test("tres rollbacks marcan integridad pegajosa hasta reset") {
        val detector = Detector()
        expect(detector.feedKey(1000.0, 0, 0, 1))
        expect(!detector.feedKey(900.0, 0, 0, 1))
        expect(!detector.feedKey(800.0, 0, 0, 1))
        expect(!detector.integrityFailed) { "dos rollbacks no bastan" }
        expect(!detector.feedKey(700.0, 0, 0, 1))
        expect(detector.integrityFailed) { "tres rollbacks deben bloquear" }
        expect(detector.rollbackCount == 3)
        expect(detector.rejectedCount == 3)
        expectState(detector.evaluate(), Detector.STATE_MEASURING)
        expect(detector.feedKey(2000.0, 0, 0, 1))
        expectState(detector.evaluate(2000.0), Detector.STATE_MEASURING)
        detector.reset()
        expect(!detector.integrityFailed)
        expect(detector.rejectedCount == 0)
        expect(detector.rollbackCount == 0)
    }

    test("rejected >= 3 y mayoría rechazada marca integridad") {
        val detector = Detector(Config(confirmations = 1.0))
        expect(!detector.feedKey(Double.NaN, 0, 0, 1))
        expect(!detector.feedKey(-1.0, 0, 0, 1))
        expect(!detector.feedKey(10.0, 5, 0, 1))
        expect(detector.feedKey(100.0, 0, 0, 1))
        val verdict = detector.evaluate()
        expectState(verdict, Detector.STATE_MEASURING)
        expectClose(verdict.score, 0.0, "score")
        expectClose(verdict.confidence, 0.0, "confidence")
        expect(verdict.signatures.isEmpty())
        expect(detector.integrityFailed) { "3 rechazos de 4 deben bloquear" }

        // Pegajoso: muestras válidas posteriores no lo limpian.
        expect(detector.feedKey(200.0, 0, 0, 1))
        expectState(detector.evaluate(200.0), Detector.STATE_MEASURING)

        detector.reset()
        expect(!detector.integrityFailed)
        expect(detector.feedKey(100.0, 0, 0, 1))
        val recovered = detector.evaluate()
        expect(!detector.integrityFailed)
        expect(recovered.rejected == 0)
    }

    test("2 rechazos de 4 no marcan integridad") {
        val detector = Detector()
        expect(!detector.feedKey(Double.NaN, 0, 0, 1))
        expect(!detector.feedKey(-1.0, 0, 0, 1))
        expect(detector.feedKey(1000.0, 0, 0, 1))
        expect(detector.feedKey(1100.0, 0, 0, 1))
        val verdict = detector.evaluate()
        expect(!detector.integrityFailed) { "2*2 > 4 es falso" }
        expect(verdict.rejected == 2)
    }

    test("fail closed sin evidencia suficiente") {
        val detector = Detector(Config(confirmations = 1.0))
        expect(detector.feedClick(10.0, 10.0, 100.0, 0, 0, 1))
        expect(detector.feedClick(10.0, 10.0, 170.0, 1, 0, 1))
        val verdict = detector.evaluate()
        expectState(verdict, Detector.STATE_MEASURING)
        expect(verdict.confidence < Detector.EVIDENCE_MIN) {
            "confidence: " + verdict.confidence
        }
        expectClose(verdict.score, 0.0, "score")
        expect(verdict.signature == null)
    }

    test("trusted se normaliza a 0/1") {
        fun keyDetector(trusted: Int): Detector {
            val detector = Detector(Config(confirmations = 1.0))
            for (index in 0 until 20) {
                detector.feedKey(1000.0 + index * 100.0, 0, 0, trusted)
            }
            return detector
        }

        val untrusted = keyDetector(0).evaluate()
        expect(untrusted.signature == "cdp-automation") {
            "firma: " + untrusted.signature
        }
        expectClose(untrusted.signatureRisk, 1.0, "risk cdp")
        expect(untrusted.signatures.any { it.id == "cdp-automation" })

        // Cualquier valor distinto de 0 se normaliza a 1 (confiable).
        val trusted = keyDetector(7).evaluate()
        expect(trusted.signatures.isEmpty()) {
            "trusted=7 no debe generar cdp: " + trusted.signatures
        }
        val negative = keyDetector(-5).evaluate()
        expect(negative.signatures.isEmpty()) {
            "trusted=-5 se normaliza a 1: " + negative.signatures
        }
    }

    test("purga por maxAge deja measuring") {
        val detector = Detector(Config(maxAgeMs = 1000.0, confirmations = 1.0))
        detector.feedKey(0.0, 0, 0, 1)
        val verdict = detector.evaluate(5000.0)
        expectState(verdict, Detector.STATE_MEASURING)
        expectClose(verdict.spanMs, 0.0, "span")
        expect(detector.keyCount == 0)
    }

    test("maxAge acota las muestras retenidas") {
        val detector = Detector(Config(maxAgeMs = 1000.0, confirmations = 1.0))
        for (index in 0..20) {
            detector.feedKey(index * 100.0, 0, 0, 1)
        }
        val verdict = detector.evaluate(2000.0)
        expect(detector.keyCount == 11) { "keyCount: " + detector.keyCount }
        expectClose(verdict.spanMs, 1000.0, "span")
    }
}

// ---------------------------------------------------------------------------
// v1.1: validación, cotas, monotonía propia y redefiniciones de §3.5
// ---------------------------------------------------------------------------

private fun v11Tests() {
    test("v1.1 rechaza inválidos y acepta los límites de cada canal") {
        val detector = Detector()
        // Botón: tiempo no finito/negativo, kind y button fuera de rango.
        expect(!detector.feedButton(Double.NaN, 0, 0, 1))
        expect(!detector.feedButton(-1.0, 0, 0, 1))
        expect(!detector.feedButton(0.0, 2, 0, 1))
        expect(!detector.feedButton(0.0, -1, 0, 1))
        expect(!detector.feedButton(0.0, 0, -1, 1))
        expect(!detector.feedButton(0.0, 0, 256, 1))
        // Eje: tiempo/valor no finitos y axis fuera de rango.
        expect(!detector.feedAxis(Double.NaN, 0, 0.0, 1))
        expect(!detector.feedAxis(0.0, 0, Double.POSITIVE_INFINITY, 1))
        expect(!detector.feedAxis(0.0, 0, Double.NaN, 1))
        expect(!detector.feedAxis(-1.0, 0, 0.0, 1))
        expect(!detector.feedAxis(0.0, -1, 0.0, 1))
        expect(!detector.feedAxis(0.0, 4, 0.0, 1))
        // Discreto: tiempo no finito/negativo y categoría fuera de rango.
        expect(!detector.feedDiscrete(Double.NaN, 0, 1))
        expect(!detector.feedDiscrete(-1.0, 0, 1))
        expect(!detector.feedDiscrete(0.0, -1, 1))
        expect(!detector.feedDiscrete(0.0, 16, 1))
        expect(detector.rejectedCount == 16) { "rejected: " + detector.rejectedCount }
        expect(detector.acceptedCount == 0)
        expect(detector.buttonCount == 0 && detector.axisCount == 0 && detector.discreteCount == 0)

        // Límites válidos de cada canal.
        expect(detector.feedButton(0.0, 0, 0, 1))
        expect(detector.feedButton(10.0, 1, 255, 1))
        expect(detector.feedAxis(0.0, 0, 0.0, 1))
        expect(detector.feedAxis(10.0, 3, -1.5, 1))
        expect(detector.feedDiscrete(0.0, 0, 1))
        expect(detector.feedDiscrete(10.0, 15, 1))
        expect(detector.acceptedCount == 6) { "aceptados: " + detector.acceptedCount }
        expect(detector.buttonCount == 2 && detector.axisCount == 2 && detector.discreteCount == 2)
    }

    test("v1.1 buffers acotados: 2048 en botón, eje y discreto") {
        val detector = Detector(Config(confirmations = 1.0))
        for (index in 0 until 3000) {
            expect(detector.feedButton(index.toDouble(), 0, 0, 1)) { "botón " + index + " rechazado" }
        }
        expect(detector.buttonCount == 2048) { "buttonCount: " + detector.buttonCount }
        for (index in 0 until 3000) {
            expect(detector.feedAxis(index.toDouble(), 0, index * 0.01, 1)) { "eje " + index + " rechazado" }
        }
        expect(detector.axisCount == 2048) { "axisCount: " + detector.axisCount }
        for (index in 0 until 3000) {
            expect(detector.feedDiscrete(index.toDouble(), 0, 1)) { "discreto " + index + " rechazado" }
        }
        expect(detector.discreteCount == 2048) { "discreteCount: " + detector.discreteCount }
        expect(detector.rejectedCount == 0) { "rejected: " + detector.rejectedCount }
    }

    test("v1.1 monotonía por buffer y tres rollbacks pegajosos") {
        val detector = Detector()
        expect(detector.feedButton(1000.0, 0, 0, 1))
        expect(detector.feedDiscrete(100.0, 0, 1)) { "otro buffer no debe ser rollback" }
        expect(detector.feedAxis(50.0, 0, 0.0, 1)) { "otro buffer no debe ser rollback" }
        expect(!detector.feedButton(900.0, 0, 0, 1)) { "900 < 995 debe ser rollback" }
        expect(!detector.feedDiscrete(0.0, 0, 1)) { "0 < 95 debe ser rollback" }
        expect(!detector.feedAxis(40.0, 0, 0.0, 1)) { "40 < 45 debe ser rollback" }
        expect(detector.rollbackCount == 3) { "rollbacks: " + detector.rollbackCount }
        expect(detector.integrityFailed) { "tres rollbacks deben bloquear" }
        expectState(detector.evaluate(), Detector.STATE_MEASURING)
        expect(detector.feedButton(2000.0, 0, 0, 1))
        expectState(detector.evaluate(2000.0), Detector.STATE_MEASURING)
        detector.reset()
        expect(!detector.integrityFailed)
        expect(detector.rejectedCount == 0)
        expect(detector.rollbackCount == 0)
        expect(detector.buttonCount == 0 && detector.axisCount == 0 && detector.discreteCount == 0)
    }

    test("v1.1 scrollUniformity con menos de 8 wheel usa document") {
        val detector = Detector(Config(confirmations = 1.0))
        for (index in 0 until 12) {
            expect(detector.feedScroll(0.0, 100.0, 1000.0 + index * 100.0, 1, 1))
        }
        val verdict = detector.evaluate()
        // Uniformidad document = 1 y sin otra señal: score 1, pero sin
        // unidades de evidencia (wheelScrolls = 0) queda en measuring.
        expectClose(verdict.score, 1.0, "score")
        expectClose(verdict.confidence, 0.0, "confidence")
        expectState(verdict, Detector.STATE_MEASURING)
        expect(verdict.rejected == 0)
    }

    test("v1.1 pointerType other (3) no alimenta moves") {
        // Como skydive pero con pointerType 3: sin moves no hay warp y la
        // firma openai-skydive (que lo exige) no puede aparecer.
        val detector = Detector(Config(confirmations = 1.0, decisiveSignatures = true))
        for (index in 0 until 14) {
            val x = 120.0 + (index % 5) * 180.0
            val y = 140.0 + (index % 4) * 160.0
            val clickT = 200.0 + index * 200.0 + (index % 3) * 4.0
            detector.feedPointer(x + 300.0, y, clickT - 24.0, 0, 3, 1)
            detector.feedPointer(x, y, clickT - 10.0, 0, 3, 1)
            detector.feedClick(x, y, clickT, 0, 0, 1)
            detector.feedClick(x, y, clickT + 2.0, 1, 0, 1)
        }
        val verdict = detector.evaluate()
        expect(verdict.signature != "openai-skydive") { "firma: " + verdict.signature }
        expect(verdict.signatures.none { it.id == "openai-skydive" }) { "firmas: " + verdict.signatures }
        expect(verdict.rejected == 0)
    }
}

// ---------------------------------------------------------------------------
// v1.2: antimanipulación, MAX MODE y ética mínima
// ---------------------------------------------------------------------------

private fun v12Tests() {
    test("v1.2 MAX MODE sin ack se deniega, no guarda exactas y se audita") {
        val detector = Detector()
        expect(!detector.setMaxMode(true, false)) { "sin ack debe denegarse" }
        expect(!detector.maxMode) { "MAX MODE no debe activarse" }
        expect(detector.feedKeyExact(1000.0, 0, 42, 0, 1)) { "alimenta el buffer numérico normal" }
        expect(detector.keyCount == 1)
        val report = detector.debugReport()
        expect(report.contains("\"maxMode\":false")) { "informe: " + report }
        expect(report.contains("\"exactKeys\":[]")) { "sin MAX no hay exactas: " + report }
        expect(!report.contains("\"key\":42")) { "la identidad no debe guardarse" }
        expect(report.contains("max_mode_denied")) { "denegación auditada: " + report }

        val fromConfig = Detector(Config(maxMode = true))
        expect(!fromConfig.maxMode) { "config sin ack tampoco activa" }
        expect(fromConfig.debugReport().contains("max_mode_denied")) { "denegación de config auditada" }
    }

    test("v1.2 las huellas de replay sobreviven a reset y la cadena se reinicia") {
        val detector = replayAttack()
        expectState(detector.evaluate(), Detector.STATE_MEASURING)
        expect(detector.replaySuspected) { "debe marcar replay" }
        val fingerprints = detector.fingerprintCount
        expect(fingerprints > 0) { "huellas: " + fingerprints }
        detector.reset()
        expect(detector.fingerprintCount == fingerprints) { "las huellas sobreviven al reset" }
        expect(!detector.replaySuspected) { "el sospechoso se limpia al resetear" }
        expect(detector.streamHash == 14695981039346656037uL) { "cadena reiniciada: " + detector.streamHash }
        expect(detector.pointCount == 0 && detector.challengeCount == 0)
        expectState(detector.evaluate(), Detector.STATE_MEASURING)
        expect(detector.debugReport().contains("\"fingerprints\":" + fingerprints)) { "informe con huellas" }
    }

    test("v1.2 setMaxMode con ack, trazas exactas y clearMaxTrace auditado") {
        val detector = Detector()
        expect(detector.setMaxMode(true, true)) { "con ack debe activarse" }
        expect(detector.maxMode)
        expect(detector.feedKeyExact(1000.0, 0, 77, 0, 1))
        expect(detector.feedClickExact(10.0, 20.0, 1100.0, 0, 0, 1))
        var report = detector.debugReport()
        expect(report.contains("\"key\":77")) { "tecla exacta en informe" }
        expect(report.contains("\"x\":10.0")) { "clic exacto en informe" }
        detector.clearMaxTrace()
        report = detector.debugReport()
        expect(report.contains("\"exactKeys\":[]")) { "trace limpiada: " + report }
        expect(report.contains("\"exactClicks\":[]")) { "trace limpiada: " + report }
        expect(report.contains("\"feedLog\":0")) { "feedLog limpiado: " + report }
        expect(report.contains("trace_cleared")) { "borrado auditado" }
        expect(report.contains("max_mode_enabled")) { "la auditoría persiste" }
        expect(detector.setMaxMode(false, false))
        expect(!detector.maxMode)
    }
}
fun main() {
    println("== is-that-an-ai native v1 — conformidad Kotlin ==")
    println("tolerancia numérica: " + TOLERANCE)
    println()
    vectorTests()
    contractTests()
    securityTests()
    v11Tests()
    v12Tests()
    println()
    println("Resultado: " + passed + " PASS, " + failed + " FAIL")
    if (failed > 0) exitProcess(1)
}


