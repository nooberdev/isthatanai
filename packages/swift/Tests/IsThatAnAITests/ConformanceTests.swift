// ConformanceTests.swift — conformidad con spec/vectors.json y pruebas de seguridad.
// Sin Foundation: solo XCTest y el módulo IsThatAnAI.

import XCTest
@testable import IsThatAnAI

private let tolerance = 1e-9
private let humanJitter: [Double] = [
    0.0, 90.0, -40.0, 120.0, -70.0, 40.0,
    150.0, -30.0, 80.0, 10.0, -90.0, 60.0,
]

private func assertClose(
    _ actual: Double,
    _ expected: Double,
    accuracy: Double = tolerance,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    XCTAssertTrue(
        abs(actual - expected) <= accuracy,
        "\(actual) != \(expected) (tol \(accuracy))",
        file: file,
        line: line
    )
}

// MARK: - Perfiles deterministas (espejo de packages/python/tests/profiles.py)

private func human(pointerType: Int = 0) -> Detector {
    let detector = Detector(config: Config(confirmations: 1))
    for index in 0..<12 {
        let x = 100.0 + Double(index % 5) * 150.0
        let y = 120.0 + Double(index % 4) * 140.0
        let clickT = 900.0 + Double(index) * 700.0 + humanJitter[index]
        for step in 0..<80 {
            let offset: Double
            let t: Double
            if step < 50 {
                offset = 500.0 - Double(step) * 9.8
                t = clickT - 320.0 + Double(step) * 4.0
            } else {
                offset = 16.0 - Double(step - 50) * 0.55
                t = clickT - 120.0 + Double(step - 50) * 3.4
            }
            detector.feedPointer(
                x: x + offset, y: y, t: t, kind: 0, pointerType: pointerType, trusted: 1
            )
        }
        detector.feedClick(x: x, y: y, t: clickT, kind: 0, button: 0, trusted: 1)
        detector.feedClick(
            x: x, y: y,
            t: clickT + 70.0 + Double(index % 4) * 15.0,
            kind: 1, button: 0, trusted: 1
        )
    }

    var keyT = 2500.0
    for index in 0..<40 {
        detector.feedKey(t: keyT, kind: 0, category: 0, trusted: 1)
        if index < 20 {
            detector.feedInput(t: keyT + 10.0, inputType: 0, trusted: 1)
        }
        detector.feedKey(
            t: keyT + 70.0 + Double(index % 5) * 12.0,
            kind: 1, category: 0, trusted: 1
        )
        keyT += 120.0 + Double((index * 23) % 80)
    }

    var scrollT = 6000.0
    for index in 0..<20 {
        let dy: Double = index % 2 == 0
            ? 40.0 + Double((index * 31) % 20)
            : 400.0 + Double((index * 97) % 200)
        detector.feedScroll(
            dx: 0.0, dy: dy,
            t: scrollT + Double(index) * 300.0,
            trusted: 1, source: 0
        )
    }
    return detector
}

private func bot(confirmations: Int = 1) -> Detector {
    let detector = Detector(config: Config(confirmations: Double(confirmations)))
    for index in 0..<20 {
        let x = 100.0 + Double(index % 4) * 200.0
        let y = 200.0
        let clickT = 200.0 + Double(index) * 200.0
        for step in 0..<8 {
            let offset = 300.0 * (1.0 - Double(step) / 7.0)
            detector.feedPointer(
                x: x + offset, y: y,
                t: clickT - 200.0 + Double(step) * 25.0,
                kind: 0, pointerType: 0, trusted: 1
            )
        }
        detector.feedClick(x: x, y: y, t: clickT, kind: 0, button: 0, trusted: 1)
        detector.feedClick(x: x, y: y, t: clickT + 15.0, kind: 1, button: 0, trusted: 1)
    }

    var keyT = 1000.0
    for _ in 0..<40 {
        detector.feedKey(t: keyT, kind: 0, category: 0, trusted: 1)
        detector.feedInput(t: keyT + 10.0, inputType: 0, trusted: 1)
        detector.feedKey(t: keyT + 15.0, kind: 1, category: 0, trusted: 1)
        keyT += 80.0
    }

    for index in 0..<20 {
        detector.feedScroll(
            dx: 0.0, dy: 100.0,
            t: 5000.0 + Double(index) * 100.0,
            trusted: 1, source: 0
        )
    }
    return detector
}

private func skydive(
    confirmations: Int = 1,
    decisiveSignatures: Bool = true
) -> Detector {
    let detector = Detector(config: Config(
        confirmations: Double(confirmations),
        decisiveSignatures: decisiveSignatures
    ))
    for index in 0..<14 {
        let x = 120.0 + Double(index % 5) * 180.0
        let y = 140.0 + Double(index % 4) * 160.0
        let clickT = 200.0 + Double(index) * 200.0 + Double(index % 3) * 4.0
        detector.feedPointer(
            x: x + 300.0, y: y, t: clickT - 24.0,
            kind: 0, pointerType: 0, trusted: 1
        )
        detector.feedPointer(
            x: x, y: y, t: clickT - 10.0,
            kind: 0, pointerType: 0, trusted: 1
        )
        detector.feedClick(x: x, y: y, t: clickT, kind: 0, button: 0, trusted: 1)
        detector.feedClick(x: x, y: y, t: clickT + 2.0, kind: 1, button: 0, trusted: 1)
    }
    return detector
}

private func touchHuman() -> Detector {
    return human(pointerType: 2)
}

private func touchBot() -> Detector {
    let detector = Detector(config: Config(confirmations: 1))
    for index in 0..<20 {
        let x = 100.0 + Double(index % 4) * 200.0
        let y = 200.0
        let clickT = 200.0 + Double(index) * 200.0
        detector.feedPointer(
            x: x + 300.0, y: y, t: clickT - 24.0,
            kind: 0, pointerType: 2, trusted: 1
        )
        detector.feedPointer(
            x: x, y: y, t: clickT - 10.0,
            kind: 0, pointerType: 2, trusted: 1
        )
        detector.feedClick(x: x, y: y, t: clickT, kind: 0, button: 0, trusted: 1)
        detector.feedClick(x: x, y: y, t: clickT + 15.0, kind: 1, button: 0, trusted: 1)
    }
    return detector
}

private func cliAgent() -> Detector {
    let detector = Detector(config: Config(confirmations: 1))
    for index in 0..<40 {
        detector.feedInput(t: 1000.0 + Double(index) * 50.0, inputType: 0, trusted: 1)
    }
    return detector
}

private func gamepadBot() -> Detector {
    let detector = Detector(config: Config(confirmations: 1))
    for index in 0..<30 {
        let downT = 1000.0 + Double(index) * 150.0
        detector.feedButton(t: downT, kind: 0, button: 0, trusted: 1)
        detector.feedButton(t: downT + 3.0, kind: 1, button: 0, trusted: 1)
    }
    for index in 0..<200 {
        detector.feedAxis(
            t: 1000.0 + Double(index) * 16.0, axis: 0,
            value: Double(index) * 0.01, trusted: 1
        )
    }
    return detector
}

private func sensorHuman() -> Detector {
    let detector = Detector(config: Config(confirmations: 1))
    var discreteT = 1000.0
    for index in 0..<30 {
        detector.feedDiscrete(t: discreteT, category: index % 4, trusted: 1)
        discreteT += 90.0 + Double((index * 37 + 11) % 430)
    }
    var buttonT = 1200.0
    for index in 0..<12 {
        detector.feedButton(t: buttonT, kind: 0, button: 0, trusted: 1)
        detector.feedButton(
            t: buttonT + 70.0 + Double((index * 13) % 50),
            kind: 1, button: 0, trusted: 1
        )
        buttonT += 260.0 + Double((index * 41) % 300)
    }
    for index in 0..<120 {
        let wobble = Double((index * 7) % 9) * 0.11 + Double((index * 3) % 5) * 0.17
        detector.feedAxis(
            t: 1000.0 + Double(index) * 40.0, axis: 0, value: wobble, trusted: 1
        )
    }
    return detector
}

private func fastHumanKeys() -> Detector {
    let detector = Detector(config: Config(confirmations: 1))
    var t = 1000.0
    for index in 0..<80 {
        let gap = 12.0 + Double((index * 29 + 7) % 39)
        let hold = 35.0 + Double((index * 13 + 3) % 31)
        detector.feedKey(t: t, kind: 0, category: 0, trusted: 1)
        if index % 2 == 0 {
            detector.feedInput(t: t + 8.0, inputType: 0, trusted: 1)
        }
        detector.feedKey(t: t + hold, kind: 1, category: 0, trusted: 1)
        t += gap + hold
    }
    return detector
}

private func proGamerButtons() -> Detector {
    let detector = Detector(config: Config(confirmations: 1))
    var t = 1000.0
    for index in 0..<30 {
        let gap = 110.0 + Double((index * 37 + 5) % 81)
        let hold = 45.0 + Double((index * 17 + 9) % 46)
        detector.feedButton(t: t, kind: 0, button: 0, trusted: 1)
        detector.feedButton(t: t + hold, kind: 1, button: 0, trusted: 1)
        t += gap + hold
    }
    for index in 0..<160 {
        let wobble = Double((index * 11) % 13) * 0.09 + Double((index * 5) % 7) * 0.13
        detector.feedAxis(
            t: 1000.0 + Double(index) * 24.0, axis: 0, value: wobble, trusted: 1
        )
    }
    return detector
}

private func slowSwitchHuman() -> Detector {
    let detector = Detector(config: Config(confirmations: 1))
    var t = 1000.0
    for index in 0..<16 {
        detector.feedDiscrete(t: t, category: index % 3, trusted: 1)
        detector.feedButton(t: t + 120.0, kind: 0, button: 0, trusted: 1)
        detector.feedButton(
            t: t + 120.0 + 150.0 + Double((index * 31) % 200),
            kind: 1, button: 0, trusted: 1
        )
        t += 650.0 + Double((index * 53 + 17) % 300)
    }
    for index in 0..<64 {
        let drift = Double((index * 3) % 11) * 0.07 + Double((index * 7) % 5) * 0.19
        detector.feedAxis(
            t: 1000.0 + Double(index) * 200.0, axis: 0, value: drift, trusted: 1
        )
    }
    return detector
}

private func pollBotExtreme() -> Detector {
    let detector = Detector(config: Config(confirmations: 1))
    for index in 0..<300 {
        detector.feedAxis(
            t: 1000.0 + Double(index) * 1.0, axis: 0,
            value: Double(index) * 0.001, trusted: 1
        )
    }
    for index in 0..<40 {
        let downT = 2000.0 + Double(index) * 8.0
        detector.feedButton(t: downT, kind: 0, button: 0, trusted: 1)
        detector.feedButton(t: downT + 1.0, kind: 1, button: 0, trusted: 1)
    }
    for index in 0..<40 {
        detector.feedDiscrete(
            t: 3000.0 + Double(index) * 16.0, category: index % 4, trusted: 1
        )
    }
    return detector
}

private func challengeHuman() -> Detector {
    let detector = Detector(config: Config(confirmations: 1))
    let rts: [Double] = [210.0, 260.0, 190.0, 240.0, 205.0, 275.0, 225.0, 195.0]
    for index in 0..<8 {
        let start = 1000.0 + Double(index) * 1800.0
        detector.feedChallenge(t: start, category: index % 4, trusted: 1)
        detector.feedButton(t: start + rts[index], kind: 0, button: 0, trusted: 1)
        detector.feedButton(
            t: start + rts[index] + 90.0, kind: 1, button: 0, trusted: 1
        )
    }
    var t = 1200.0
    for index in 0..<30 {
        detector.feedDiscrete(t: t, category: index % 4, trusted: 1)
        t += 90.0 + Double((index * 37 + 11) % 430)
    }
    for index in 0..<120 {
        let wobble = Double((index * 7) % 9) * 0.11 + Double((index * 3) % 5) * 0.17
        detector.feedAxis(
            t: 1000.0 + Double(index) * 100.0, axis: 0, value: wobble, trusted: 1
        )
    }
    return detector
}

private func challengeIgnored() -> Detector {
    let detector = Detector(config: Config(confirmations: 1))
    for index in 0..<8 {
        detector.feedChallenge(
            t: 1000.0 + Double(index) * 1800.0, category: index % 4, trusted: 1
        )
    }
    var t = 1200.0
    for index in 0..<30 {
        detector.feedDiscrete(t: t, category: index % 4, trusted: 1)
        t += 90.0 + Double((index * 37 + 11) % 430)
    }
    for index in 0..<120 {
        let wobble = Double((index * 7) % 9) * 0.11 + Double((index * 3) % 5) * 0.17
        detector.feedAxis(
            t: 1000.0 + Double(index) * 100.0, axis: 0, value: wobble, trusted: 1
        )
    }
    return detector
}

private func replayAttack() -> Detector {
    let detector = Detector(config: Config(maxAgeMs: 120000, confirmations: 1))
    func feedSequence(offset: Double) {
        for index in 0..<16 {
            let t = offset + Double(index) * 300.0
            let x = 100.0 + Double((index * 10) % 300)
            detector.feedClick(x: x, y: 200.0, t: t, kind: 0, button: 0, trusted: 1)
            detector.feedClick(x: x, y: 200.0, t: t + 12.0, kind: 1, button: 0, trusted: 1)
            detector.feedKey(t: t + 120.0, kind: 0, category: index % 8, trusted: 1)
            detector.feedButton(t: t + 180.0, kind: 0, button: index % 5, trusted: 1)
            detector.feedButton(t: t + 240.0, kind: 1, button: index % 5, trusted: 1)
        }
    }
    feedSequence(offset: 1000.0)
    feedSequence(offset: 11000.0)
    feedSequence(offset: 21000.0)
    return detector
}

private func maxExactKeys() -> Detector {
    let detector = Detector(config: Config(
        confirmations: 1, maxMode: true, maxModeEthicsAck: true
    ))
    var t = 1000.0
    for index in 0..<40 {
        let gap = 120.0 + Double((index * 23) % 80)
        let hold = 70.0 + Double(index % 5) * 12.0
        detector.feedKeyExact(
            t: t, kind: 0, keyId: 30 + (index % 40), category: 0, trusted: 1
        )
        if index % 2 == 0 {
            detector.feedInput(t: t + 10.0, inputType: 0, trusted: 1)
        }
        detector.feedKeyExact(
            t: t + hold, kind: 1, keyId: 30 + (index % 40), category: 0, trusted: 1
        )
        t += gap
    }
    for _ in 0..<4 {
        detector.feedKeyExact(
            t: t, kind: 0, keyId: 999, category: 7, trusted: 1, sensitive: true
        )
        detector.feedKeyExact(
            t: t + 80.0, kind: 1, keyId: 999, category: 7, trusted: 1, sensitive: true
        )
        t += 300.0
    }
    return detector
}

private func maxModeLong() -> Detector {
    let detector = Detector(config: Config(
        confirmations: 1, maxMode: true, maxModeEthicsAck: true
    ))
    var t = 1000.0
    for index in 0..<6000 {
        detector.feedPointer(
            x: 100.0 + Double((index * 37) % 401), y: 200.0, t: t,
            kind: 0, pointerType: 0, trusted: 1
        )
        t += 2.0 + Double(index % 3)
    }
    for index in 0..<12 {
        let clickT = 2000.0 + Double(index) * 900.0 + Double((index * 37) % 200)
        detector.feedClick(x: 300.0, y: 200.0, t: clickT, kind: 0, button: 0, trusted: 1)
        detector.feedClick(
            x: 300.0, y: 200.0, t: clickT + 85.0, kind: 1, button: 0, trusted: 1
        )
    }
    return detector
}

private func hostile() -> Detector {
    let detector = Detector(config: Config(confirmations: 1))
    detector.feedPointer(x: .nan, y: 0.0, t: 10.0, kind: 0, pointerType: 0, trusted: 1)
    detector.feedPointer(x: 0.0, y: .infinity, t: 10.0, kind: 0, pointerType: 0, trusted: 1)
    detector.feedPointer(x: 0.0, y: 0.0, t: -5.0, kind: 0, pointerType: 0, trusted: 1)
    detector.feedClick(x: .nan, y: 0.0, t: 10.0, kind: 0, button: 0, trusted: 1)
    detector.feedClick(x: 0.0, y: 0.0, t: .infinity, kind: 0, button: 0, trusted: 1)
    detector.feedKey(t: -1.0, kind: 0, category: 0, trusted: 1)
    detector.feedScroll(dx: 0.0, dy: 0.0, t: -3.0, trusted: 1, source: 0)
    for index in 0..<3 {
        detector.feedKey(t: 1000.0 - Double(index) * 20.0, kind: 0, category: 0, trusted: 1)
        detector.feedKey(t: 2000.0 - Double(index) * 50.0, kind: 1, category: 0, trusted: 1)
    }
    return detector
}

// MARK: - Conformidad con spec/vectors.json

final class ConformanceTests: XCTestCase {
    func testHumanProfile() {
        let verdict = human().evaluate()
        XCTAssertEqual(verdict.state, .human)
        assertClose(verdict.score, 0.05024937404049376)
        assertClose(verdict.confidence, 1.0)
        assertClose(verdict.spanMs, 11120.0)
        XCTAssertTrue(verdict.signatures.isEmpty)
        XCTAssertNil(verdict.signature)
        XCTAssertEqual(verdict.signatureRisk, 0.0)
        XCTAssertEqual(verdict.rejected, 0)
    }

    func testBotProfile() {
        let verdict = bot().evaluate()
        XCTAssertEqual(verdict.state, .ai)
        assertClose(verdict.score, 0.5820143052143052)
        assertClose(verdict.confidence, 1.0)
        assertClose(verdict.spanMs, 6900.0)
        XCTAssertEqual(verdict.signature, "os-computer-use")
        assertClose(verdict.signatureRisk, 0.5546975546975547)
        XCTAssertEqual(verdict.signatures.map { $0.id }, ["os-computer-use"])
        assertClose(verdict.signatures[0].risk, 0.5546975546975547)
        assertClose(verdict.signatures[0].confidence, 1.0)
        XCTAssertEqual(verdict.rejected, 0)
    }

    func testSkydiveProfile() {
        let verdict = skydive().evaluate()
        XCTAssertEqual(verdict.state, .ai)
        assertClose(verdict.score, 0.8787878787878789)
        assertClose(verdict.confidence, 0.7766666666666667)
        assertClose(verdict.spanMs, 2630.0)
        XCTAssertEqual(verdict.signature, "openai-skydive")
        assertClose(verdict.signatureRisk, 1.0)
        XCTAssertEqual(
            verdict.signatures.map { $0.id },
            ["openai-skydive", "os-computer-use"]
        )
        XCTAssertEqual(verdict.signatures.count, 2)
        if verdict.signatures.count == 2 {
            assertClose(verdict.signatures[0].risk, 1.0)
            assertClose(verdict.signatures[1].risk, 1.0)
            assertClose(verdict.signatures[0].confidence, 0.7)
            assertClose(verdict.signatures[1].confidence, 0.7)
        }
        XCTAssertEqual(verdict.rejected, 0)
    }

    func testTouchHumanProfile() {
        let verdict = touchHuman().evaluate()
        XCTAssertEqual(verdict.state, .human)
        assertClose(verdict.score, 0.05024937404049376)
        assertClose(verdict.confidence, 1.0)
        assertClose(verdict.spanMs, 11120.0)
        XCTAssertTrue(verdict.signatures.isEmpty)
        XCTAssertNil(verdict.signature)
        XCTAssertEqual(verdict.signatureRisk, 0.0)
        XCTAssertEqual(verdict.rejected, 0)
    }

    func testTouchBotProfile() {
        let verdict = touchBot().evaluate()
        XCTAssertEqual(verdict.state, .ai)
        assertClose(verdict.score, 0.8615888615888615)
        assertClose(verdict.confidence, 1.0)
        assertClose(verdict.spanMs, 3839.0)
        XCTAssertEqual(verdict.signature, "openai-skydive")
        assertClose(verdict.signatureRisk, 0.9810810810810812)
        XCTAssertEqual(
            verdict.signatures.map { $0.id },
            ["openai-skydive", "os-computer-use"]
        )
        XCTAssertEqual(verdict.signatures.count, 2)
        if verdict.signatures.count == 2 {
            assertClose(verdict.signatures[0].risk, 0.9810810810810812)
            assertClose(verdict.signatures[0].confidence, 1.0)
            assertClose(verdict.signatures[1].risk, 0.9716216216216216)
            assertClose(verdict.signatures[1].confidence, 1.0)
        }
        XCTAssertEqual(verdict.rejected, 0)
    }

    func testCLIAgentProfile() {
        let verdict = cliAgent().evaluate()
        XCTAssertEqual(verdict.state, .ai)
        assertClose(verdict.score, 0.5357142857142857)
        assertClose(verdict.confidence, 0.6666666666666666)
        assertClose(verdict.spanMs, 1950.0)
        XCTAssertEqual(verdict.signature, "llm-text-agent")
        assertClose(verdict.signatureRisk, 0.75)
        XCTAssertEqual(verdict.signatures.map { $0.id }, ["llm-text-agent"])
        XCTAssertEqual(verdict.signatures.count, 1)
        if verdict.signatures.count == 1 {
            assertClose(verdict.signatures[0].risk, 0.75)
            assertClose(verdict.signatures[0].confidence, 1.0)
        }
        XCTAssertEqual(verdict.rejected, 0)
    }

    func testGamepadBotProfile() {
        let verdict = gamepadBot().evaluate()
        XCTAssertEqual(verdict.state, .ai)
        assertClose(verdict.score, 0.7142857142857143)
        assertClose(verdict.confidence, 0.8333333333333334)
        assertClose(verdict.spanMs, 4353.0)
        XCTAssertEqual(verdict.signature, "headless-input-agent")
        assertClose(verdict.signatureRisk, 1.0)
        XCTAssertEqual(verdict.signatures.map { $0.id }, ["headless-input-agent"])
        XCTAssertEqual(verdict.signatures.count, 1)
        if verdict.signatures.count == 1 {
            assertClose(verdict.signatures[0].risk, 1.0)
            assertClose(verdict.signatures[0].confidence, 1.0)
        }
        XCTAssertEqual(verdict.rejected, 0)
    }

    func testSensorHumanProfile() {
        let verdict = sensorHuman().evaluate()
        XCTAssertEqual(verdict.state, .human)
        assertClose(verdict.score, 0.04677347183584429)
        assertClose(verdict.confidence, 0.9)
        assertClose(verdict.spanMs, 8061.0)
        XCTAssertTrue(verdict.signatures.isEmpty)
        XCTAssertNil(verdict.signature)
        XCTAssertEqual(verdict.signatureRisk, 0.0)
        XCTAssertEqual(verdict.rejected, 0)
    }

    func testFastHumanKeysProfile() {
        let verdict = fastHumanKeys().evaluate()
        XCTAssertEqual(verdict.state, .human)
        assertClose(verdict.score, 0.17768425567191762)
        assertClose(verdict.confidence, 1.0)
        assertClose(verdict.spanMs, 6443.0)
        XCTAssertTrue(verdict.signatures.isEmpty)
        XCTAssertNil(verdict.signature)
        XCTAssertEqual(verdict.signatureRisk, 0.0)
        XCTAssertEqual(verdict.rejected, 0)
    }

    func testProGamerButtonsProfile() {
        let verdict = proGamerButtons().evaluate()
        XCTAssertEqual(verdict.state, .human)
        assertClose(verdict.score, 0.10836247192900547)
        assertClose(verdict.confidence, 0.7666666666666667)
        assertClose(verdict.spanMs, 6367.0)
        XCTAssertTrue(verdict.signatures.isEmpty)
        XCTAssertNil(verdict.signature)
        XCTAssertEqual(verdict.signatureRisk, 0.0)
        XCTAssertEqual(verdict.rejected, 0)
    }

    func testSlowSwitchHumanProfile() {
        let verdict = slowSwitchHuman().evaluate()
        XCTAssertEqual(verdict.state, .human)
        assertClose(verdict.score, 0.0)
        assertClose(verdict.confidence, 0.64)
        assertClose(verdict.spanMs, 12600.0)
        XCTAssertTrue(verdict.signatures.isEmpty)
        XCTAssertNil(verdict.signature)
        XCTAssertEqual(verdict.signatureRisk, 0.0)
        XCTAssertEqual(verdict.rejected, 0)
    }

    func testPollBotExtremeProfile() {
        let verdict = pollBotExtreme().evaluate()
        XCTAssertEqual(verdict.state, .ai)
        assertClose(verdict.score, 0.7142857142857143)
        assertClose(verdict.confidence, 1.0)
        assertClose(verdict.spanMs, 2624.0)
        XCTAssertEqual(verdict.signature, "headless-input-agent")
        assertClose(verdict.signatureRisk, 1.0)
        XCTAssertEqual(verdict.signatures.map { $0.id }, ["headless-input-agent"])
        XCTAssertEqual(verdict.signatures.count, 1)
        if verdict.signatures.count == 1 {
            assertClose(verdict.signatures[0].risk, 1.0)
            assertClose(verdict.signatures[0].confidence, 1.0)
        }
        XCTAssertEqual(verdict.rejected, 0)
    }

    func testChallengeHumanProfile() {
        let verdict = challengeHuman().evaluate()
        XCTAssertEqual(verdict.state, .human)
        assertClose(verdict.score, 0.08202031293442746)
        assertClose(verdict.confidence, 0.9666666666666667)
        assertClose(verdict.spanMs, 12885.0)
        XCTAssertEqual(verdict.signature, "challenge-evader")
        assertClose(verdict.signatureRisk, 0.16398488145851667)
        XCTAssertEqual(verdict.signatures.map { $0.id }, ["challenge-evader"])
        XCTAssertEqual(verdict.signatures.count, 1)
        if verdict.signatures.count == 1 {
            assertClose(verdict.signatures[0].risk, 0.16398488145851667)
            assertClose(verdict.signatures[0].confidence, 1.0)
        }
        XCTAssertEqual(verdict.rejected, 0)
    }

    func testChallengeIgnoredProfile() {
        let verdict = challengeIgnored().evaluate()
        XCTAssertEqual(verdict.state, .human)
        assertClose(verdict.score, 0.21578947368421053)
        assertClose(verdict.confidence, 0.7)
        assertClose(verdict.spanMs, 12600.0)
        XCTAssertEqual(verdict.signature, "challenge-evader")
        assertClose(verdict.signatureRisk, 0.5)
        XCTAssertEqual(verdict.signatures.map { $0.id }, ["challenge-evader"])
        XCTAssertEqual(verdict.signatures.count, 1)
        if verdict.signatures.count == 1 {
            assertClose(verdict.signatures[0].risk, 0.5)
            assertClose(verdict.signatures[0].confidence, 1.0)
        }
        XCTAssertEqual(verdict.rejected, 0)
    }

    func testReplayAttackProfile() {
        let verdict = replayAttack().evaluate()
        XCTAssertEqual(verdict.state, .measuring)
        assertClose(verdict.score, 0.5666910153396639)
        assertClose(verdict.confidence, 1.0)
        assertClose(verdict.spanMs, 24740.0)
        XCTAssertEqual(verdict.signature, "replay-attack")
        assertClose(verdict.signatureRisk, 1.0)
        XCTAssertEqual(verdict.signatures.map { $0.id }, ["replay-attack"])
        XCTAssertEqual(verdict.signatures.count, 1)
        if verdict.signatures.count == 1 {
            assertClose(verdict.signatures[0].risk, 1.0)
            assertClose(verdict.signatures[0].confidence, 1.0)
        }
        XCTAssertEqual(verdict.rejected, 0)
    }

    func testMaxExactKeysProfile() {
        let detector = maxExactKeys()
        let verdict = detector.evaluate()
        XCTAssertEqual(verdict.state, .human)
        assertClose(verdict.score, 0.05114177093410451)
        assertClose(verdict.confidence, 1.0)
        assertClose(verdict.spanMs, 7240.0)
        XCTAssertNil(verdict.signature)
        XCTAssertEqual(verdict.signatureRisk, 0.0)
        XCTAssertTrue(verdict.signatures.isEmpty)
        XCTAssertEqual(verdict.rejected, 0)

        let report = detector.debugReport()
        XCTAssertTrue(report.contains("\"maxMode\":true"))
        XCTAssertTrue(report.contains("\"ethicsAck\":true"))
        XCTAssertTrue(report.contains("\"sensitiveOmitted\":8"))
        XCTAssertTrue(report.contains("\"max_mode_enabled\""))
        XCTAssertTrue(report.contains("\"report_exported\""))
        XCTAssertFalse(report.contains("\"key\":999"))
        let keyOccurrences = report.components(separatedBy: "\"key\":").count - 1
        XCTAssertEqual(keyOccurrences, 80)

        detector.clearMaxTrace()
        let clearedReport = detector.debugReport()
        XCTAssertTrue(clearedReport.contains("\"exactKeys\":[]"))
        XCTAssertTrue(clearedReport.contains("\"trace_cleared\""))
    }

    func testMaxModeLongProfile() {
        let detector = maxModeLong()
        let verdict = detector.evaluate()
        XCTAssertEqual(verdict.state, .human)
        assertClose(verdict.score, 0.0)
        assertClose(verdict.confidence, 1.0)
        assertClose(verdict.spanMs, 14999.0)
        XCTAssertNil(verdict.signature)
        XCTAssertTrue(verdict.signatures.isEmpty)
        XCTAssertEqual(verdict.rejected, 0)
        XCTAssertGreaterThan(detector.points.count, 4096)
        let report = detector.debugReport()
        XCTAssertTrue(
            report.contains("\"points\":\(detector.points.count)")
        )
        XCTAssertTrue(report.contains("\"feedLog\":6024"))
    }

    func testMaxModeEthicsDeniedWithoutAck() {
        // Hash de cadena: offset FNV sin muestras y cambio tras alimentar.
        let empty = Detector(config: Config(confirmations: 1))
        XCTAssertEqual(empty.streamHash(), 14695981039346656037)
        let denied = Detector(config: Config(confirmations: 1, maxMode: true))
        XCTAssertFalse(denied.maxMode)
        XCTAssertFalse(denied.setMaxMode(enabled: true, ack: false))
        XCTAssertFalse(denied.maxMode)
        XCTAssertTrue(denied.feedKeyExact(
            t: 1000.0, kind: 0, keyId: 42, category: 0, trusted: 1
        ))
        let deniedReport = denied.debugReport()
        XCTAssertTrue(deniedReport.contains("\"maxMode\":false"))
        XCTAssertTrue(deniedReport.contains("\"exactKeys\":[]"))
        XCTAssertTrue(deniedReport.contains("\"max_mode_denied\""))
        XCTAssertNotEqual(denied.streamHash(), 14695981039346656037)

        XCTAssertTrue(denied.setMaxMode(enabled: true, ack: true))
        XCTAssertTrue(denied.maxMode)
        XCTAssertTrue(denied.feedKeyExact(
            t: 1100.0, kind: 0, keyId: 42, category: 0, trusted: 1
        ))
        XCTAssertTrue(denied.debugReport().contains("\"key\":42"))
    }

    func testHostileProfileFailsClosed() {
        let verdict = hostile().evaluate()
        XCTAssertEqual(verdict.state, .measuring)
        XCTAssertEqual(verdict.score, 0.0)
        XCTAssertEqual(verdict.confidence, 0.0)
        XCTAssertEqual(verdict.spanMs, 0.0)
        XCTAssertNil(verdict.signature)
        XCTAssertEqual(verdict.signatureRisk, 0.0)
        XCTAssertTrue(verdict.signatures.isEmpty)
        XCTAssertEqual(verdict.rejected, 11)
    }

    func testInsufficientEvidenceIsMeasuring() {
        let verdict = Detector(config: Config(confirmations: 1)).evaluate()
        XCTAssertEqual(verdict.state, .measuring)
        XCTAssertEqual(verdict.score, 0.0)
        XCTAssertEqual(verdict.confidence, 0.0)
        XCTAssertTrue(verdict.signatures.isEmpty)
        XCTAssertEqual(verdict.rejected, 0)
    }

    func testConfirmationsPreventSingleSampleVerdict() {
        let detector = bot(confirmations: 3)
        XCTAssertEqual(detector.evaluate().state, .measuring)
        XCTAssertEqual(detector.evaluate().state, .measuring)
        XCTAssertEqual(detector.evaluate().state, .ai)
    }

    func testDecisiveSignaturesRequireOptIn() {
        // Sin opt-in, una firma con riesgo >= 0.80 no decide de inmediato.
        let normal = skydive(confirmations: 3, decisiveSignatures: false)
        XCTAssertEqual(normal.evaluate().state, .measuring)
        XCTAssertEqual(normal.evaluate().state, .measuring)
        XCTAssertEqual(normal.evaluate().state, .ai)

        // Con opt-in, la primera evaluación con firma decisiva pasa a ai.
        let decisive = skydive(confirmations: 3, decisiveSignatures: true)
        let first = decisive.evaluate()
        XCTAssertEqual(first.state, .ai)
        XCTAssertEqual(first.signature, "openai-skydive")
    }

    func testClockRollbackLocksMeasuringUntilReset() {
        let detector = human()
        XCTAssertEqual(detector.evaluate().state, .human)
        let locked = detector.evaluate(now: 0.0)
        XCTAssertEqual(locked.state, .measuring)
        XCTAssertEqual(locked.score, 0.0)
        XCTAssertEqual(locked.confidence, 0.0)
        XCTAssertTrue(locked.signatures.isEmpty)
        XCTAssertEqual(detector.evaluate(now: 20000.0).state, .measuring)
        detector.reset()
        XCTAssertEqual(detector.evaluate().state, .measuring)
    }

    func testBoundedBuffers() {
        let detector = Detector(config: Config(confirmations: 1))
        for index in 0..<6000 {
            detector.feedPointer(
                x: 0.0, y: 0.0, t: Double(index),
                kind: 0, pointerType: 0, trusted: 1
            )
        }
        XCTAssertEqual(detector.points.count, 4096)
        XCTAssertEqual(detector.points.first?.t, 1904.0)
        XCTAssertEqual(detector.points.last?.t, 5999.0)
        XCTAssertEqual(detector.evaluate().rejected, 0)

        let events = Detector(config: Config(confirmations: 1))
        for index in 0..<2500 {
            let t = Double(index) * 10.0
            events.feedClick(x: 0.0, y: 0.0, t: t, kind: 0, button: 0, trusted: 1)
            events.feedKey(t: t, kind: 0, category: 0, trusted: 1)
            events.feedScroll(dx: 0.0, dy: 1.0, t: t, trusted: 1, source: 0)
            events.feedInput(t: t, inputType: 0, trusted: 1)
            events.feedButton(t: t, kind: 0, button: 0, trusted: 1)
            events.feedAxis(t: t, axis: 0, value: Double(index), trusted: 1)
            events.feedDiscrete(t: t, category: 0, trusted: 1)
        }
        XCTAssertEqual(events.clicks.count, 2048)
        XCTAssertEqual(events.keys.count, 2048)
        XCTAssertEqual(events.scrolls.count, 2048)
        XCTAssertEqual(events.inputs.count, 2048)
        XCTAssertEqual(events.buttons.count, 2048)
        XCTAssertEqual(events.axes.count, 2048)
        XCTAssertEqual(events.discretes.count, 2048)
        XCTAssertEqual(events.buttons.first?.t, 4520.0)
        XCTAssertEqual(events.axes.first?.t, 4520.0)
        XCTAssertEqual(events.discretes.first?.t, 4520.0)
        XCTAssertEqual(events.rejectedCount(), 0)
    }

    func testConfigIsClamped() {
        let detector = Detector(config: Config(maxAgeMs: -100.0, confirmations: 999.0))
        XCTAssertEqual(detector.maxAgeMs, 1000.0)
        XCTAssertEqual(detector.confirmations, 10)

        let other = Detector(config: Config(maxAgeMs: .nan, confirmations: .nan))
        XCTAssertEqual(other.maxAgeMs, 15000.0)
        XCTAssertEqual(other.confirmations, 3)

        let infinite = Detector(config: Config(maxAgeMs: .infinity, confirmations: .infinity))
        XCTAssertEqual(infinite.maxAgeMs, 15000.0)
        XCTAssertEqual(infinite.confirmations, 3)

        let low = Detector(config: Config(maxAgeMs: 5000.0, confirmations: -4.0))
        XCTAssertEqual(low.maxAgeMs, 5000.0)
        XCTAssertEqual(low.confirmations, 1)

        let defaults = Detector()
        XCTAssertEqual(defaults.maxAgeMs, 15000.0)
        XCTAssertEqual(defaults.confirmations, 3)
        XCTAssertFalse(defaults.decisiveSignatures)
    }

    func testInvalidInputsRejectedAndTrustedNormalized() {
        let d = Detector(config: Config(confirmations: 1))
        XCTAssertFalse(d.feedPointer(x: .nan, y: 0.0, t: 10.0, kind: 0, pointerType: 0, trusted: 1))
        XCTAssertFalse(d.feedPointer(x: 0.0, y: .infinity, t: 10.0, kind: 0, pointerType: 0, trusted: 1))
        XCTAssertFalse(d.feedPointer(x: 0.0, y: 0.0, t: -1.0, kind: 0, pointerType: 0, trusted: 1))
        XCTAssertFalse(d.feedPointer(x: 0.0, y: 0.0, t: 10.0, kind: 3, pointerType: 0, trusted: 1))
        XCTAssertFalse(d.feedPointer(x: 0.0, y: 0.0, t: 10.0, kind: 0, pointerType: 4, trusted: 1))
        XCTAssertFalse(d.feedClick(x: .nan, y: 0.0, t: 10.0, kind: 0, button: 0, trusted: 1))
        XCTAssertFalse(d.feedClick(x: 0.0, y: 0.0, t: .nan, kind: 0, button: 0, trusted: 1))
        XCTAssertFalse(d.feedClick(x: 0.0, y: 0.0, t: 10.0, kind: 2, button: 0, trusted: 1))
        XCTAssertFalse(d.feedKey(t: .nan, kind: 0, category: 0, trusted: 1))
        XCTAssertFalse(d.feedKey(t: 10.0, kind: 2, category: 0, trusted: 1))
        XCTAssertFalse(d.feedKey(t: 10.0, kind: 0, category: 8, trusted: 1))
        XCTAssertFalse(d.feedScroll(dx: .infinity, dy: 0.0, t: 10.0, trusted: 1, source: 0))
        XCTAssertFalse(d.feedScroll(dx: 0.0, dy: 0.0, t: 10.0, trusted: 1, source: 2))
        XCTAssertFalse(d.feedInput(t: -0.5, inputType: 0, trusted: 1))
        XCTAssertFalse(d.feedInput(t: 10.0, inputType: 6, trusted: 1))
        XCTAssertEqual(d.rejectedCount(), 15)

        XCTAssertTrue(d.feedPointer(x: 1.0, y: 2.0, t: 10.0, kind: 0, pointerType: 0, trusted: 7))
        XCTAssertEqual(d.points.last?.trusted, 1)
        XCTAssertTrue(d.feedPointer(x: 1.0, y: 2.0, t: 11.0, kind: 0, pointerType: 0, trusted: 0))
        XCTAssertEqual(d.points.last?.trusted, 0)
        XCTAssertTrue(d.feedInput(t: 12.0, inputType: 0, trusted: -3))
        XCTAssertEqual(d.inputs.last?.trusted, 1)
    }

    func testInvalidV11InputsRejectedAndTrustedNormalized() {
        let d = Detector(config: Config(confirmations: 1))
        // Button: t no finito/negativo, kind fuera de rango, button fuera de 0..255.
        XCTAssertFalse(d.feedButton(t: .nan, kind: 0, button: 0, trusted: 1))
        XCTAssertFalse(d.feedButton(t: -1.0, kind: 0, button: 0, trusted: 1))
        XCTAssertFalse(d.feedButton(t: 10.0, kind: 2, button: 0, trusted: 1))
        XCTAssertFalse(d.feedButton(t: 10.0, kind: 0, button: -1, trusted: 1))
        XCTAssertFalse(d.feedButton(t: 10.0, kind: 0, button: 256, trusted: 1))
        // Axis: t/value no finitos, t negativo, axis fuera de 0..3.
        XCTAssertFalse(d.feedAxis(t: .nan, axis: 0, value: 0.0, trusted: 1))
        XCTAssertFalse(d.feedAxis(t: 10.0, axis: 0, value: .nan, trusted: 1))
        XCTAssertFalse(d.feedAxis(t: 10.0, axis: 0, value: .infinity, trusted: 1))
        XCTAssertFalse(d.feedAxis(t: -1.0, axis: 0, value: 0.0, trusted: 1))
        XCTAssertFalse(d.feedAxis(t: 10.0, axis: -1, value: 0.0, trusted: 1))
        XCTAssertFalse(d.feedAxis(t: 10.0, axis: 4, value: 0.0, trusted: 1))
        // Discrete: t no finito/negativo, category fuera de 0..15.
        XCTAssertFalse(d.feedDiscrete(t: .infinity, category: 0, trusted: 1))
        XCTAssertFalse(d.feedDiscrete(t: -1.0, category: 0, trusted: 1))
        XCTAssertFalse(d.feedDiscrete(t: 10.0, category: -1, trusted: 1))
        XCTAssertFalse(d.feedDiscrete(t: 10.0, category: 16, trusted: 1))
        XCTAssertEqual(d.rejectedCount(), 15)

        // trusted se normaliza: 0 -> 0, cualquier otro valor -> 1.
        XCTAssertTrue(d.feedButton(t: 100.0, kind: 0, button: 255, trusted: 7))
        XCTAssertEqual(d.buttons.last?.trusted, 1)
        XCTAssertTrue(d.feedAxis(t: 100.0, axis: 3, value: -0.5, trusted: 0))
        XCTAssertEqual(d.axes.last?.trusted, 0)
        XCTAssertTrue(d.feedDiscrete(t: 100.0, category: 15, trusted: -3))
        XCTAssertEqual(d.discretes.last?.trusted, 1)
        XCTAssertEqual(d.rejectedCount(), 15)
    }

    func testV11RollbacksArePerBuffer() {
        let d = Detector(config: Config(confirmations: 1))
        XCTAssertTrue(d.feedButton(t: 1000.0, kind: 0, button: 0, trusted: 1))
        // Otro buffer con marca menor no es rollback.
        XCTAssertTrue(d.feedDiscrete(t: 100.0, category: 0, trusted: 1))
        XCTAssertTrue(d.feedAxis(t: 100.0, axis: 0, value: 0.0, trusted: 1))
        // Rollback en el buffer de botones: cuenta, pero no bloquea hasta 3.
        XCTAssertFalse(d.feedButton(t: 900.0, kind: 0, button: 0, trusted: 1))
        XCTAssertEqual(d.rollbacks, 1)
        XCTAssertFalse(d.integrityFailed)
        XCTAssertEqual(d.rejectedCount(), 1)
    }

    func testDocumentScrollFallbackWhenNoWheel() {
        // Sin wheel suficiente (< 8), scrollUniformity usa los document:
        // deltas constantes -> uniformidad 1 -> score 1 (evidencia baja:
        // wheelScrolls cuenta solo wheel, asi que el estado sigue measuring).
        let d = Detector(config: Config(confirmations: 1))
        for index in 0..<20 {
            d.feedScroll(
                dx: 0.0, dy: 100.0,
                t: 1000.0 + Double(index) * 100.0,
                trusted: 1, source: 1
            )
        }
        let verdict = d.evaluate()
        assertClose(verdict.score, 1.0)
        XCTAssertEqual(verdict.state, .measuring)
    }

    func testSignatureCatalogOrderV11() {
        XCTAssertEqual(signatureCatalog, [
            "openai-skydive",
            "os-computer-use",
            "cdp-automation",
            "cloud-browser-agent",
            "llm-text-agent",
            "headless-input-agent",
            "challenge-evader",
            "replay-attack",
        ])
    }

    func testRollbacksArePerBufferAndSticky() {
        let toleranceDetector = Detector(config: Config(confirmations: 1))
        XCTAssertTrue(toleranceDetector.feedPointer(
            x: 0.0, y: 0.0, t: 1000.0, kind: 0, pointerType: 0, trusted: 1
        ))
        // Otro buffer con marca menor no es rollback.
        XCTAssertTrue(toleranceDetector.feedKey(t: 100.0, kind: 0, category: 0, trusted: 1))
        // t == lastTime - 5 se acepta (la condición es estricta t < last - 5).
        XCTAssertTrue(toleranceDetector.feedPointer(
            x: 0.0, y: 0.0, t: 995.0, kind: 0, pointerType: 0, trusted: 1
        ))
        XCTAssertEqual(toleranceDetector.rejectedCount(), 0)
        XCTAssertEqual(toleranceDetector.rollbacks, 0)

        let d = Detector(config: Config(confirmations: 1))
        XCTAssertTrue(d.feedPointer(x: 0.0, y: 0.0, t: 1000.0, kind: 0, pointerType: 0, trusted: 1))
        XCTAssertFalse(d.feedPointer(x: 0.0, y: 0.0, t: 900.0, kind: 0, pointerType: 0, trusted: 1))
        XCTAssertFalse(d.feedPointer(x: 0.0, y: 0.0, t: 900.0, kind: 0, pointerType: 0, trusted: 1))
        XCTAssertFalse(d.integrityFailed)
        XCTAssertFalse(d.feedPointer(x: 0.0, y: 0.0, t: 900.0, kind: 0, pointerType: 0, trusted: 1))
        XCTAssertEqual(d.rollbacks, 3)
        XCTAssertTrue(d.integrityFailed)

        let locked = d.evaluate()
        XCTAssertEqual(locked.state, .measuring)
        XCTAssertEqual(locked.score, 0.0)
        XCTAssertEqual(locked.confidence, 0.0)
        XCTAssertTrue(locked.signatures.isEmpty)
        XCTAssertEqual(locked.rejected, 3)

        // Sticky: muestras válidas posteriores no desbloquean la sesión.
        XCTAssertTrue(d.feedPointer(x: 1.0, y: 1.0, t: 2000.0, kind: 0, pointerType: 0, trusted: 1))
        XCTAssertEqual(d.evaluate(now: 2000.0).state, .measuring)
        XCTAssertTrue(d.integrityFailed)

        d.reset()
        XCTAssertFalse(d.integrityFailed)
        XCTAssertEqual(d.rollbacks, 0)
        XCTAssertEqual(d.rejectedCount(), 0)
        XCTAssertEqual(d.evaluate().state, .measuring)
    }

    func testRejectedRatioMarksIntegrityFailedSticky() {
        let d = Detector(config: Config(confirmations: 1))
        XCTAssertFalse(d.feedPointer(x: .nan, y: 0.0, t: 1.0, kind: 0, pointerType: 0, trusted: 1))
        XCTAssertFalse(d.feedPointer(x: .nan, y: 0.0, t: 2.0, kind: 0, pointerType: 0, trusted: 1))
        XCTAssertFalse(d.feedPointer(x: .nan, y: 0.0, t: 3.0, kind: 0, pointerType: 0, trusted: 1))
        XCTAssertEqual(d.rollbacks, 0)
        XCTAssertTrue(d.feedPointer(x: 0.0, y: 0.0, t: 10.0, kind: 0, pointerType: 0, trusted: 1))
        let v = d.evaluate()
        XCTAssertEqual(v.state, .measuring)
        XCTAssertEqual(v.score, 0.0)
        XCTAssertEqual(v.confidence, 0.0)
        XCTAssertTrue(d.integrityFailed)
        XCTAssertEqual(d.evaluate().state, .measuring)
    }

    func testFailClosedWithLowEvidence() {
        let d = Detector(config: Config(confirmations: 1))
        _ = d.feedClick(x: 10.0, y: 10.0, t: 100.0, kind: 0, button: 0, trusted: 1)
        _ = d.feedClick(x: 10.0, y: 10.0, t: 150.0, kind: 1, button: 0, trusted: 1)
        let v = d.evaluate()
        XCTAssertLessThan(v.confidence, 0.35)
        XCTAssertEqual(v.state, .measuring)
    }

    func testInstancesAreIndependentAndDeterministic() {
        let a = bot()
        let b = bot()
        let va = a.evaluate()
        let vb = b.evaluate()
        XCTAssertEqual(va, vb)
        XCTAssertEqual(va.state, .ai)

        let empty = Detector(config: Config(confirmations: 1))
        let ve = empty.evaluate()
        XCTAssertEqual(ve.state, .measuring)
        XCTAssertEqual(va.state, .ai)
        assertClose(va.score, 0.5820143052143052)
    }

    // MARK: - ABI C

    private func feedBotViaC(_ handle: OpaquePointer) {
        for index in 0..<20 {
            let x = 100.0 + Double(index % 4) * 200.0
            let y = 200.0
            let clickT = 200.0 + Double(index) * 200.0
            for step in 0..<8 {
                let offset = 300.0 * (1.0 - Double(step) / 7.0)
                _ = ist_feed_pointer(
                    handle, x + offset, y,
                    clickT - 200.0 + Double(step) * 25.0, 0, 0, 1
                )
            }
            _ = ist_feed_click(handle, x, y, clickT, 0, 0, 1)
            _ = ist_feed_click(handle, x, y, clickT + 15.0, 1, 0, 1)
        }
        var keyT = 1000.0
        for _ in 0..<40 {
            _ = ist_feed_key(handle, keyT, 0, 0, 1)
            _ = ist_feed_input(handle, keyT + 10.0, 0, 1)
            _ = ist_feed_key(handle, keyT + 15.0, 1, 0, 1)
            keyT += 80.0
        }
        for index in 0..<20 {
            _ = ist_feed_scroll(handle, 0.0, 100.0, 5000.0 + Double(index) * 100.0, 1, 0)
        }
    }

    func testCABI() {
        XCTAssertEqual(ist_abi_version(), 1)
        XCTAssertEqual(String(cString: ist_version()), "0.1.0")

        // Handle NULL: códigos de error y veredicto fail-closed.
        XCTAssertEqual(ist_feed_pointer(nil, 0.0, 0.0, 0.0, 0, 0, 1), 2)
        XCTAssertEqual(ist_feed_click(nil, 0.0, 0.0, 0.0, 0, 0, 1), 2)
        XCTAssertEqual(ist_feed_key(nil, 0.0, 0, 0, 1), 2)
        XCTAssertEqual(ist_feed_scroll(nil, 0.0, 0.0, 0.0, 1, 0), 2)
        XCTAssertEqual(ist_feed_input(nil, 0.0, 0, 1), 2)
        XCTAssertEqual(ist_signatures(nil, nil, 0), -1)
        ist_reset(nil)
        ist_destroy(nil)
        let nullVerdict = ist_evaluate(nil, .nan)
        XCTAssertEqual(nullVerdict.state, 0)
        XCTAssertEqual(nullVerdict.score, 0.0)
        XCTAssertEqual(nullVerdict.confidence, 0.0)
        XCTAssertEqual(nullVerdict.signature_count, 0)
        XCTAssertEqual(nullVerdict.rejected, 0)

        // Configuración C con confirmations = 0 -> valor por defecto 3.
        var config = ist_config()
        config.max_age_ms = 15000.0
        config.confirmations = 0
        config.decisive_signatures = 0
        guard let handle = ist_create(&config) else {
            XCTFail("ist_create devolvió NULL")
            return
        }
        defer { ist_destroy(handle) }

        XCTAssertEqual(ist_feed_pointer(handle, .nan, 0.0, 0.0, 0, 0, 1), 1)
        feedBotViaC(handle)
        XCTAssertEqual(ist_evaluate(handle, .nan).state, 0)
        XCTAssertEqual(ist_evaluate(handle, .nan).state, 0)
        let verdict = ist_evaluate(handle, .nan)
        XCTAssertEqual(verdict.state, 2)
        assertClose(verdict.score, 0.5820143052143052)
        assertClose(verdict.confidence, 1.0)
        assertClose(verdict.span_ms, 6900.0)
        XCTAssertNotNil(verdict.signature)
        if let signature = verdict.signature {
            XCTAssertEqual(String(cString: signature), "os-computer-use")
        }
        assertClose(verdict.signature_risk, 0.5546975546975547)
        XCTAssertEqual(verdict.signature_count, 1)
        XCTAssertEqual(verdict.rejected, 1)

        XCTAssertEqual(ist_signatures(handle, nil, 0), 1)
        var buffer = [ist_signature](repeating: ist_signature(), count: 4)
        let total: Int32 = buffer.withUnsafeMutableBufferPointer { pointer in
            ist_signatures(handle, pointer.baseAddress, 4)
        }
        XCTAssertEqual(total, 1)
        XCTAssertNotNil(buffer[0].id)
        if let id = buffer[0].id {
            XCTAssertEqual(String(cString: id), "os-computer-use")
        }
        assertClose(buffer[0].risk, 0.5546975546975547)
        assertClose(buffer[0].confidence, 1.0)

        ist_reset(handle)
        let afterReset = ist_evaluate(handle, .nan)
        XCTAssertEqual(afterReset.state, 0)
        XCTAssertEqual(afterReset.rejected, 0)
        XCTAssertEqual(ist_signatures(handle, nil, 0), 0)
    }

    func testCABIv11Feeds() {
        // Handle NULL: IST_INVALID_HANDLE (2) en los tres feeds nuevos.
        XCTAssertEqual(ist_feed_button(nil, 0.0, 0, 0, 1), 2)
        XCTAssertEqual(ist_feed_axis(nil, 0.0, 0, 0.0, 1), 2)
        XCTAssertEqual(ist_feed_discrete(nil, 0.0, 0, 1), 2)

        var config = ist_config()
        config.max_age_ms = 15000.0
        config.confirmations = 1
        config.decisive_signatures = 0

        // Valores invalidos -> IST_REJECTED (1).
        guard let badHandle = ist_create(&config) else {
            XCTFail("ist_create devolvió NULL")
            return
        }
        XCTAssertEqual(ist_feed_button(badHandle, .nan, 0, 0, 1), 1)
        XCTAssertEqual(ist_feed_button(badHandle, 10.0, 2, 0, 1), 1)
        XCTAssertEqual(ist_feed_button(badHandle, 10.0, 0, 256, 1), 1)
        XCTAssertEqual(ist_feed_button(badHandle, 10.0, 0, -1, 1), 1)
        XCTAssertEqual(ist_feed_axis(badHandle, 10.0, 0, .nan, 1), 1)
        XCTAssertEqual(ist_feed_axis(badHandle, 10.0, 0, .infinity, 1), 1)
        XCTAssertEqual(ist_feed_axis(badHandle, 10.0, 4, 0.0, 1), 1)
        XCTAssertEqual(ist_feed_axis(badHandle, -1.0, 0, 0.0, 1), 1)
        XCTAssertEqual(ist_feed_discrete(badHandle, 10.0, 16, 1), 1)
        XCTAssertEqual(ist_feed_discrete(badHandle, 10.0, -1, 1), 1)
        // Valores limite validos -> IST_OK (0).
        XCTAssertEqual(ist_feed_button(badHandle, 10.0, 1, 255, 1), 0)
        XCTAssertEqual(ist_feed_axis(badHandle, 10.0, 3, -0.5, 1), 0)
        XCTAssertEqual(ist_feed_discrete(badHandle, 10.0, 15, 1), 0)
        ist_destroy(badHandle)

        // gamepadBot a traves de la ABI: feeds validos -> IST_OK (0) y
        // veredicto ai con la firma headless-input-agent.
        guard let handle = ist_create(&config) else {
            XCTFail("ist_create devolvió NULL")
            return
        }
        defer { ist_destroy(handle) }

        for index in 0..<30 {
            let downT = 1000.0 + Double(index) * 150.0
            XCTAssertEqual(ist_feed_button(handle, downT, 0, 0, 1), 0)
            XCTAssertEqual(ist_feed_button(handle, downT + 3.0, 1, 0, 1), 0)
        }
        for index in 0..<200 {
            XCTAssertEqual(
                ist_feed_axis(
                    handle, 1000.0 + Double(index) * 16.0, 0,
                    Double(index) * 0.01, 1
                ),
                0
            )
        }

        let verdict = ist_evaluate(handle, .nan)
        XCTAssertEqual(verdict.state, 2)
        assertClose(verdict.score, 0.7142857142857143)
        assertClose(verdict.confidence, 0.8333333333333334)
        assertClose(verdict.span_ms, 4353.0)
        XCTAssertNotNil(verdict.signature)
        if let signature = verdict.signature {
            XCTAssertEqual(String(cString: signature), "headless-input-agent")
        }
        assertClose(verdict.signature_risk, 1.0)
        XCTAssertEqual(verdict.signature_count, 1)
        XCTAssertEqual(verdict.rejected, 0)

        XCTAssertEqual(ist_signatures(handle, nil, 0), 1)
        var buffer = [ist_signature](repeating: ist_signature(), count: 4)
        let total: Int32 = buffer.withUnsafeMutableBufferPointer { pointer in
            ist_signatures(handle, pointer.baseAddress, 4)
        }
        XCTAssertEqual(total, 1)
        XCTAssertNotNil(buffer[0].id)
        if let id = buffer[0].id {
            XCTAssertEqual(String(cString: id), "headless-input-agent")
        }
        assertClose(buffer[0].risk, 1.0)
        assertClose(buffer[0].confidence, 1.0)
    }

    func testCABIv12() {
        // NULL: códigos de la ABI v1.2.
        XCTAssertEqual(ist_feed_challenge(nil, 0.0, 0, 1), 2)
        XCTAssertEqual(ist_feed_key_exact(nil, 0.0, 0, 42, 0, 1, 0), 2)
        XCTAssertEqual(ist_feed_click_exact(nil, 0.0, 0.0, 0.0, 0, 0, 1, 0), 2)
        XCTAssertEqual(ist_stream_hash(nil), 0)
        XCTAssertEqual(ist_set_max_mode(nil, 1, 1), 0)
        XCTAssertEqual(ist_debug_report(nil, nil, 0), -1)

        var config = ist_config()
        config.max_age_ms = 15000.0
        config.confirmations = 1
        config.decisive_signatures = 0
        guard let handle = ist_create(&config) else {
            XCTFail("ist_create devolvió NULL")
            return
        }
        defer { ist_destroy(handle) }

        XCTAssertEqual(ist_set_max_mode(handle, 1, 0), 0)
        XCTAssertEqual(ist_set_max_mode(handle, 1, 1), 1)
        XCTAssertEqual(ist_feed_challenge(handle, 5000.0, 16, 1), 1)
        XCTAssertEqual(ist_feed_challenge(handle, 1000.0, 0, 1), 0)
        XCTAssertEqual(ist_feed_key_exact(handle, 1100.0, 0, 42, 0, 1, 0), 0)
        XCTAssertEqual(ist_feed_key_exact(handle, 1200.0, 0, 999, 7, 1, 1), 0)
        XCTAssertEqual(ist_feed_click_exact(handle, 10.0, 20.0, 1300.0, 0, 0, 1, 0), 0)
        XCTAssertEqual(ist_feed_click_exact(handle, 10.0, 20.0, 1400.0, 0, 0, 1, 1), 0)

        let hashA = ist_stream_hash(handle)
        XCTAssertNotEqual(hashA, 0)
        XCTAssertEqual(ist_stream_hash(handle), hashA)

        var buffer = [CChar](repeating: 0, count: 65536)
        let needed: Int32 = buffer.withUnsafeMutableBufferPointer { pointer in
            ist_debug_report(handle, pointer.baseAddress, Int32(pointer.count))
        }
        XCTAssertGreaterThan(needed, 0)
        let report = String(cString: buffer)
        XCTAssertTrue(report.contains("\"maxMode\":true"))
        XCTAssertTrue(report.contains("\"key\":42"))
        XCTAssertFalse(report.contains("\"key\":999"))
        XCTAssertTrue(report.contains("\"sensitiveOmitted\":2"))
        XCTAssertTrue(report.contains("\"x\":10.0"))
        XCTAssertEqual(ist_stream_hash(handle), hashA)

        // needed sin buffer: solo longitud (una llamada nueva audita otro
        // report_exported, por lo que la longitud solo debe ser positiva).
        XCTAssertGreaterThan(ist_debug_report(handle, nil, 0), 0)
    }
}
