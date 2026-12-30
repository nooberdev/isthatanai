import json
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from isthatanai import Detector  # noqa: E402
from tests import profiles  # noqa: E402


def describe(name: str, detector: Detector) -> dict:
    verdict = detector.evaluate()
    return {
        "name": name,
        "state": verdict.state,
        "score": verdict.score,
        "confidence": verdict.confidence,
        "spanMs": verdict.span_ms,
        "signature": verdict.signature,
        "signatureRisk": verdict.signature_risk,
        "signatures": [
            {"id": item.id, "risk": item.risk, "confidence": item.confidence}
            for item in verdict.signatures
        ],
        "rejected": verdict.rejected,
    }


def main() -> None:
    result = {
        "spec": "is-that-an-ai native v1",
        "tolerance": 1e-9,
        "profiles": [
            describe("human", profiles.human()),
            describe("bot", profiles.bot()),
            describe("skydive", profiles.skydive()),
            describe("hostile", profiles.hostile()),
            describe("insufficient", Detector({"confirmations": 1})),
            describe("touchHuman", profiles.touch_human()),
            describe("touchBot", profiles.touch_bot()),
            describe("cliAgent", profiles.cli_agent()),
            describe("gamepadBot", profiles.gamepad_bot()),
            describe("sensorHuman", profiles.sensor_human()),
            describe("fastHumanKeys", profiles.fast_human_keys()),
            describe("proGamerButtons", profiles.pro_gamer_buttons()),
            describe("slowSwitchHuman", profiles.slow_switch_human()),
            describe("pollBotExtreme", profiles.poll_bot_extreme()),
            describe("challengeHuman", profiles.challenge_human()),
            describe("challengeIgnored", profiles.challenge_ignored()),
            describe("replayAttack", profiles.replay_attack()),
            describe("maxExactKeys", profiles.max_exact_keys()),
            describe("maxModeLong", profiles.max_mode_long()),
        ],
    }
    target = os.path.join(os.path.dirname(__file__), "..", "..", "..", "spec", "vectors.json")
    with open(target, "w", encoding="utf-8") as handle:
        json.dump(result, handle, indent=2, ensure_ascii=False)
        handle.write("\n")
    print(json.dumps(result, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()