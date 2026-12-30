"""Conformidad del port de referencia con `spec/SPEC.md`."""

from __future__ import annotations

import json
import math
import os
import unittest

from isthatanai import Detector

from tests import profiles

TOLERANCE = 1e-9


def assert_close(case: unittest.TestCase, actual: float, expected: float) -> None:
    case.assertTrue(
        math.isclose(actual, expected, rel_tol=0.0, abs_tol=TOLERANCE),
        f"{actual!r} != {expected!r}",
    )


class ConformanceTest(unittest.TestCase):
    def test_vectors_file_matches_reference(self) -> None:
        path = os.path.join(os.path.dirname(__file__), "..", "..", "..", "spec", "vectors.json")
        with open(path, encoding="utf-8") as handle:
            vectors = json.load(handle)
        self.assertEqual(vectors["spec"], "is-that-an-ai native v1")
        self.assertEqual([item["name"] for item in vectors["profiles"]], [
            "human",
            "bot",
            "skydive",
            "hostile",
            "insufficient",
            "touchHuman",
            "touchBot",
            "cliAgent",
            "gamepadBot",
            "sensorHuman",
            "fastHumanKeys",
            "proGamerButtons",
            "slowSwitchHuman",
            "pollBotExtreme",
            "challengeHuman",
            "challengeIgnored",
            "replayAttack",
            "maxExactKeys",
            "maxModeLong",
        ])

    def test_human_profile(self) -> None:
        verdict = profiles.human().evaluate()
        self.assertEqual(verdict.state, "human")
        assert_close(self, verdict.score, 0.05024937404049376)
        assert_close(self, verdict.confidence, 1.0)
        assert_close(self, verdict.span_ms, 11120.0)
        self.assertEqual(verdict.signatures, [])
        self.assertEqual(verdict.rejected, 0)

    def test_bot_profile(self) -> None:
        verdict = profiles.bot().evaluate()
        self.assertEqual(verdict.state, "ai")
        assert_close(self, verdict.score, 0.5820143052143052)
        assert_close(self, verdict.confidence, 1.0)
        self.assertEqual(verdict.signature, "os-computer-use")
        assert_close(self, verdict.signature_risk, 0.5546975546975547)
        self.assertEqual([item.id for item in verdict.signatures], ["os-computer-use"])

    def test_skydive_profile(self) -> None:
        verdict = profiles.skydive().evaluate()
        self.assertEqual(verdict.state, "ai")
        assert_close(self, verdict.score, 0.8787878787878789)
        assert_close(self, verdict.confidence, 0.7766666666666667)
        self.assertEqual(verdict.signature, "openai-skydive")
        assert_close(self, verdict.signature_risk, 1.0)
        self.assertEqual(
            [(item.id, round(item.risk, 12)) for item in verdict.signatures],
            [("openai-skydive", 1.0), ("os-computer-use", 1.0)],
        )

    def test_touch_human_profile_counts_touch_moves(self) -> None:
        verdict = profiles.touch_human().evaluate()
        self.assertEqual(verdict.state, "human")
        assert_close(self, verdict.score, 0.05024937404049376)
        assert_close(self, verdict.confidence, 1.0)
        self.assertEqual(verdict.signatures, [])

    def test_touch_bot_profile(self) -> None:
        verdict = profiles.touch_bot().evaluate()
        self.assertEqual(verdict.state, "ai")
        assert_close(self, verdict.score, 0.8615888615888615)
        assert_close(self, verdict.confidence, 1.0)
        self.assertEqual(verdict.signature, "openai-skydive")
        assert_close(self, verdict.signature_risk, 0.9810810810810812)

    def test_cli_agent_profile_without_mouse_or_keyboard(self) -> None:
        verdict = profiles.cli_agent().evaluate()
        self.assertEqual(verdict.state, "ai")
        assert_close(self, verdict.score, 0.5357142857142857)
        assert_close(self, verdict.confidence, 0.6666666666666666)
        self.assertEqual(verdict.signature, "llm-text-agent")
        assert_close(self, verdict.signature_risk, 0.75)

    def test_gamepad_bot_profile_headless(self) -> None:
        verdict = profiles.gamepad_bot().evaluate()
        self.assertEqual(verdict.state, "ai")
        assert_close(self, verdict.score, 0.7142857142857143)
        assert_close(self, verdict.confidence, 0.8333333333333334)
        self.assertEqual(verdict.signature, "headless-input-agent")
        assert_close(self, verdict.signature_risk, 1.0)

    def test_sensor_human_profile(self) -> None:
        verdict = profiles.sensor_human().evaluate()
        self.assertEqual(verdict.state, "human")
        assert_close(self, verdict.score, 0.04677347183584429)
        assert_close(self, verdict.confidence, 0.9)
        self.assertEqual(verdict.signatures, [])

    def test_fast_human_keys_expert_typist_stays_human(self) -> None:
        verdict = profiles.fast_human_keys().evaluate()
        self.assertEqual(verdict.state, "human")
        assert_close(self, verdict.score, 0.17768425567191762)
        assert_close(self, verdict.confidence, 1.0)

    def test_pro_gamer_buttons_stay_human(self) -> None:
        verdict = profiles.pro_gamer_buttons().evaluate()
        self.assertEqual(verdict.state, "human")
        assert_close(self, verdict.score, 0.10836247192900547)
        assert_close(self, verdict.confidence, 0.7666666666666667)

    def test_slow_switch_human_stays_human(self) -> None:
        verdict = profiles.slow_switch_human().evaluate()
        self.assertEqual(verdict.state, "human")
        assert_close(self, verdict.score, 0.0)
        assert_close(self, verdict.confidence, 0.64)
        self.assertEqual(verdict.signatures, [])

    def test_poll_bot_extreme_is_ai(self) -> None:
        verdict = profiles.poll_bot_extreme().evaluate()
        self.assertEqual(verdict.state, "ai")
        assert_close(self, verdict.score, 0.7142857142857143)
        self.assertEqual(verdict.signature, "headless-input-agent")
        assert_close(self, verdict.signature_risk, 1.0)
    def test_challenge_human_profile(self) -> None:
        verdict = profiles.challenge_human().evaluate()
        self.assertEqual(verdict.state, "human")
        assert_close(self, verdict.score, 0.08202031293442746)
        self.assertEqual(verdict.signature, "challenge-evader")
        assert_close(self, verdict.signature_risk, 0.16398488145851667)

    def test_challenge_ignored_profile(self) -> None:
        verdict = profiles.challenge_ignored().evaluate()
        self.assertEqual(verdict.signature, "challenge-evader")
        assert_close(self, verdict.signature_risk, 0.5)

    def test_replay_attack_profile_fails_closed(self) -> None:
        verdict = profiles.replay_attack().evaluate()
        self.assertEqual(verdict.state, "measuring")
        self.assertEqual(verdict.signature, "replay-attack")
        assert_close(self, verdict.signature_risk, 1.0)
        # La misma traza en una instancia nueva solo se detecta al repetirse:
        detector = profiles.replay_attack()
        detector.reset()
        self.assertEqual(detector.evaluate().state, "measuring")

    def test_max_exact_keys_profile_and_trace(self) -> None:
        detector = profiles.max_exact_keys()
        verdict = detector.evaluate()
        self.assertEqual(verdict.state, "human")
        assert_close(self, verdict.score, 0.05114177093410451)
        report = detector.debug_report()
        self.assertTrue(report["maxMode"])
        self.assertTrue(report["ethicsAck"])
        # 40 teclas exactas normales (down+up = 80 ids); las 8 sensibles fuera.
        self.assertEqual(len(report["exactKeys"]), 80)
        self.assertTrue(all(item["key"] != 999 for item in report["exactKeys"]))
        self.assertEqual(report["sensitiveOmitted"], 8)
        self.assertIn("max_mode_enabled", report["audit"])
        self.assertIn("report_exported", report["audit"])
        detector.clear_max_trace()
        self.assertEqual(detector.debug_report()["exactKeys"], [])

    def test_max_mode_requires_ethics_ack(self) -> None:
        denied = Detector({"confirmations": 1, "maxMode": True})
        self.assertFalse(denied.max_mode)
        self.assertFalse(denied.set_max_mode(True, ack=False))
        denied.feed_key_exact(1000.0, 0, 42, 0, 1)
        report = denied.debug_report()
        self.assertFalse(report["maxMode"])
        self.assertEqual(report["exactKeys"], [])
        self.assertIn("max_mode_denied", report["audit"])
        self.assertTrue(denied.set_max_mode(True, ack=True))
        denied.feed_key_exact(1100.0, 0, 42, 0, 1)
        self.assertEqual(len(denied.debug_report()["exactKeys"]), 1)

    def test_max_mode_long_profile_retains_beyond_regular_cap(self) -> None:
        detector = profiles.max_mode_long()
        verdict = detector.evaluate()
        self.assertEqual(verdict.state, "human")
        assert_close(self, verdict.score, 0.0)
        self.assertGreater(len(detector._points), 4096)
        report = detector.debug_report()
        self.assertEqual(report["buffers"]["points"], len(detector._points))
        self.assertGreater(report["feedLog"], 4096)

    def test_stream_hash_is_stable_and_session_bound(self) -> None:
        first = profiles.challenge_human()
        second = profiles.challenge_human()
        self.assertEqual(first.stream_hash(), second.stream_hash())
        self.assertNotEqual(first.stream_hash(), 14695981039346656037)
        first.feed_discrete(99999.0, 1, 1)
        self.assertNotEqual(first.stream_hash(), second.stream_hash())
    def test_v11_channels_reject_invalid_and_bounded(self) -> None:
        detector = Detector({"confirmations": 1})
        detector.feed_button(10.0, 0, 0, 1)
        detector.feed_button(20.0, 0, 256, 1)          # botón fuera de rango
        detector.feed_axis(30.0, 9, 0.5, 1)            # eje fuera de rango
        detector.feed_axis(40.0, 0, float("nan"), 1)   # valor no finito
        detector.feed_discrete(50.0, 16, 1)            # categoría fuera de rango
        detector.feed_discrete(60.0, 3, 1)
        self.assertEqual(detector.rejected, 4)
        for index in range(3000):
            detector.feed_discrete(100.0 + index * 80.0, 0, 1)
        self.assertEqual(len(detector._discretes), 2048)
    def test_hostile_profile_fails_closed(self) -> None:
        verdict = profiles.hostile().evaluate()
        self.assertEqual(verdict.state, "measuring")
        self.assertEqual(verdict.score, 0.0)
        self.assertEqual(verdict.confidence, 0.0)
        self.assertEqual(verdict.signatures, [])
        self.assertEqual(verdict.rejected, 11)

    def test_insufficient_evidence_is_measuring(self) -> None:
        verdict = Detector({"confirmations": 1}).evaluate()
        self.assertEqual(verdict.state, "measuring")
        self.assertEqual(verdict.score, 0.0)
        self.assertEqual(verdict.confidence, 0.0)

    def test_confirmations_prevent_single_sample_verdict(self) -> None:
        detector = profiles.bot(3)
        first = detector.evaluate()
        self.assertEqual(first.state, "measuring")
        second = detector.evaluate()
        self.assertEqual(second.state, "measuring")
        third = detector.evaluate()
        self.assertEqual(third.state, "ai")

    def test_clock_rollback_locks_measuring_until_reset(self) -> None:
        detector = profiles.human()
        self.assertEqual(detector.evaluate().state, "human")
        locked = detector.evaluate(0.0)
        self.assertEqual(locked.state, "measuring")
        self.assertEqual(locked.score, 0.0)
        self.assertEqual(detector.evaluate(20000.0).state, "measuring")
        detector.reset()
        self.assertEqual(detector.evaluate().state, "measuring")

    def test_bounded_buffers(self) -> None:
        detector = Detector({"confirmations": 1})
        for index in range(6000):
            detector.feed_pointer(0.0, 0.0, float(index), 0, 0, 1)
        self.assertEqual(len(detector._points), 4096)
        verdict = detector.evaluate()
        self.assertEqual(verdict.rejected, 0)
        self.assertGreaterEqual(len(detector.get_recent_points()), 1)

    def test_config_is_clamped(self) -> None:
        detector = Detector({"maxAgeMs": -100, "confirmations": 999})
        self.assertEqual(detector.max_age_ms, 1000)
        self.assertEqual(detector.confirmations, 10)
        other = Detector({"maxAgeMs": float("nan"), "confirmations": float("inf")})
        self.assertEqual(other.max_age_ms, 15000)
        self.assertEqual(other.confirmations, 3)


if __name__ == "__main__":
    unittest.main()