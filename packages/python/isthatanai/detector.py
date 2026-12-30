"""is-that-an-ai native core — implementación de referencia (Python).

Solo números: nunca contenido de teclas, texto, ventanas ni red. Sin
persistencia y sin aleatoriedad. Memoria acotada. Fail closed.

Esta implementación es la referencia de `spec/SPEC.md`: los demás ports deben
producir los mismos valores con tolerancia 1e-9.
"""

from __future__ import annotations

import math
import struct
from collections import deque
from dataclasses import dataclass, field
from typing import Iterable, Optional, Sequence

MAX_AGE_MS = 15000
DEFAULT_CONFIRMATIONS = 3
HUMAN_MAX = 0.22
AI_MIN = 0.45
EVIDENCE_MIN = 0.35
HUMAN_EVIDENCE_MIN = 0.50
HUMAN_SPAN_MS = 1500
DECISIVE = 0.80
STRONG = 0.60
CAP_POINTER = 4096
CAP_EVENT = 2048
CAP_POINTER_MAX = 16384
CAP_EVENT_MAX = 8192
FNV_OFFSET = 14695981039346656037
FNV_PRIME = 1099511628211
MASK64 = (1 << 64) - 1
REPLAY_WINDOW = 32
FINGERPRINT_CAP = 1024
FEEDLOG_CAP = 8192
MOUSE = 0
PRIMARY = 0
MAX_HOLD_MS = 10000

SIGNATURE_IDS = (
    "openai-skydive",
    "os-computer-use",
    "cdp-automation",
    "cloud-browser-agent",
    "llm-text-agent",
    "headless-input-agent",
    "challenge-evader",
    "replay-attack",
)


@dataclass(frozen=True)
class Signature:
    id: str
    risk: float
    confidence: float


@dataclass
class Verdict:
    state: str = "measuring"
    score: float = 0.0
    confidence: float = 0.0
    span_ms: float = 0.0
    signature: Optional[str] = None
    signature_risk: float = 0.0
    signatures: list[Signature] = field(default_factory=list)
    rejected: int = 0


def _finite(value: object) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value)


def clamp(value: float, low: float, high: float) -> float:
    if math.isnan(value):
        return low
    if value < low:
        return low
    if value > high:
        return high
    return value


def linear(value: float, low: float, high: float) -> float:
    if high <= low:
        return 0.0
    return clamp((value - low) / (high - low), 0.0, 1.0)


def mean(values: Sequence[float]) -> float:
    if not values:
        return 0.0
    total = 0.0
    for value in values:
        total += value
    return total / len(values)


def median(values: Sequence[float]) -> float:
    if not values:
        return 0.0
    ordered = sorted(values)
    middle = len(ordered) // 2
    if len(ordered) % 2 == 1:
        return ordered[middle]
    return (ordered[middle - 1] + ordered[middle]) / 2.0


def stddev(values: Sequence[float]) -> float:
    if not values:
        return 0.0
    mu = mean(values)
    total = 0.0
    for value in values:
        delta = value - mu
        total += delta * delta
    return math.sqrt(total / len(values))


def cv(values: Sequence[float]) -> float:
    mu = mean(values)
    if mu <= 0:
        return 0.0
    return stddev(values) / mu


def distance(dx: float, dy: float) -> float:
    return math.sqrt(dx * dx + dy * dy)


def intervals(times: Iterable[float]) -> list[float]:
    ordered = sorted(value for value in times if _finite(value))
    out: list[float] = []
    for index in range(1, len(ordered)):
        gap = ordered[index] - ordered[index - 1]
        if gap > 0:
            out.append(gap)
    return out


def formula_rhythm(values: Sequence[float]) -> Optional[float]:
    if len(values) < 8:
        return None
    mu = mean(values)
    deviation = stddev(values)
    variation = deviation / mu if mu > 0 else 1.0
    center = median(values)
    exact = sum(1 for value in values if abs(value - center) <= 0.5) / len(values)
    # Guarda de calibración: a ritmo lento (>600 ms de media, p. ej. escaneo
    # por interruptor a ~1 s/ítem) la regularidad por CV no es sospechosa —
    # el ritmo lo marca la máquina de asistencia, no un bot. El término
    # exacto sí sigue penalizando metrónomos lentos perfectamente exactos.
    cv_term = 0.0 if mu > 600 else 1.0 - linear(variation, 0.02, 0.25)
    return max(cv_term, linear(exact, 0.5, 0.9))


def weighted(metrics: dict[str, Optional[float]], weights: Sequence[tuple[str, float]]) -> Optional[float]:
    total = 0.0
    accumulated = 0.0
    for name, weight in weights:
        value = metrics.get(name)
        if value is None:
            continue
        total += weight
        accumulated += weight * value
    if total <= 0:
        return None
    return clamp(accumulated / total, 0.0, 1.0)


class Detector:
    """Detector nativo con buffers acotados y validación fail-closed."""

    def __init__(self, config: Optional[dict] = None) -> None:
        config = config or {}
        age = config.get("maxAgeMs", MAX_AGE_MS)
        confirmations = config.get("confirmations", DEFAULT_CONFIRMATIONS)
        self.max_age_ms = int(clamp(float(age), 1000.0, 120000.0)) if _finite(age) else MAX_AGE_MS
        self.confirmations = (
            int(clamp(float(confirmations), 1.0, 10.0)) if _finite(confirmations) else DEFAULT_CONFIRMATIONS
        )
        self.decisive_signatures = config.get("decisiveSignatures", False) is True
        _wants_max = config.get("maxMode", False) is True
        _ack = config.get("maxModeEthicsAck", False) is True
        self.max_mode = _wants_max and _ack
        self._audit: list[str] = []
        self._exact_keys: list[tuple[float, int, int, int]] = []
        self._exact_clicks: list[tuple[float, float, float, int, int, int]] = []
        self._sensitive_omitted = 0
        if _wants_max and _ack:
            self._audit_event("max_mode_enabled")
        elif _wants_max:
            self._audit_event("max_mode_denied")
        self._points: list[tuple[float, float, float, int, int, int]] = []
        self._clicks: list[tuple[float, float, float, int, int, int]] = []
        self._keys: list[tuple[float, int, int, int]] = []
        self._scrolls: list[tuple[float, float, float, int, int]] = []
        self._inputs: list[tuple[float, int, int]] = []
        self._buttons: list[tuple[float, int, int, int]] = []
        self._axes: list[tuple[float, int, float, int]] = []
        self._discretes: list[tuple[float, int, int]] = []
        self._challenges: list[tuple[float, int, int]] = []
        self._stream_hash = FNV_OFFSET
        self._window_hash = FNV_OFFSET
        self._window_count = 0
        self._window_first: Optional[list[int]] = None
        self._window_varied = False
        self._fingerprints: set[int] = set()
        self._fp_order: deque[int] = deque()
        self._replay_suspected = False
        self._seen_buffers: set[str] = set()
        self._feed_log: list[tuple[int, str, float]] = []
        self._seq = 0
        self.last_time = 0.0
        self._last = {
            "points": 0.0,
            "clicks": 0.0,
            "keys": 0.0,
            "scrolls": 0.0,
            "inputs": 0.0,
            "buttons": 0.0,
            "axes": 0.0,
            "discretes": 0.0,
            "challenges": 0.0,
        }
        self.accepted = 0
        self.rejected = 0
        self.rollbacks = 0
        self.integrity_failed = False
        self._ai_counter = 0
        self._human_counter = 0
        self._state = "measuring"

    # ------------------------------------------------------------------ ingesta
    def _reject(self) -> None:
        self.rejected += 1

    def _accept(self, buffer: str, time_value: float, target: list, item: tuple) -> None:
        previous = self._last[buffer]
        if time_value < previous - 5.0:
            self.rollbacks += 1
            self._reject()
            if self.rollbacks >= 3:
                self.integrity_failed = True
            return
        first_in_buffer = buffer not in self._seen_buffers
        dt_ms = 0 if first_in_buffer else math.floor((time_value - previous) + 0.5)
        self._seen_buffers.add(buffer)
        self._last[buffer] = max(previous, time_value)
        self.last_time = max(self.last_time, time_value)
        self.accepted += 1
        target.append(item)
        if buffer == "points":
            cap = CAP_POINTER_MAX if self.max_mode else CAP_POINTER
        else:
            cap = CAP_EVENT_MAX if self.max_mode else CAP_EVENT
        if len(target) > cap:
            del target[0 : len(target) - cap]
        # --- integridad v1.2: hash de cadena, huellas de replay, log MAX ---
        base = self._quantized(buffer, item)
        self._stream_hash = self._fnv_update(self._stream_hash, [*base, math.floor(time_value + 0.5)])
        window_tuple = [*base, dt_ms]
        self._window_hash = self._fnv_update(self._window_hash, window_tuple)
        if self._window_first is None:
            self._window_first = window_tuple
        elif window_tuple != self._window_first:
            self._window_varied = True
        self._window_count += 1
        if self._window_count == REPLAY_WINDOW:
            if self._window_varied:
                fingerprint = self._window_hash
                if fingerprint in self._fingerprints:
                    self._replay_suspected = True
                else:
                    self._fingerprints.add(fingerprint)
                    self._fp_order.append(fingerprint)
                    while len(self._fp_order) > FINGERPRINT_CAP:
                        self._fingerprints.discard(self._fp_order.popleft())
            self._window_hash = FNV_OFFSET
            self._window_count = 0
            self._window_first = None
            self._window_varied = False
        if self.max_mode:
            self._feed_log.append((self._seq, buffer, float(time_value)))
            self._seq += 1
            if len(self._feed_log) > FEEDLOG_CAP:
                del self._feed_log[0 : len(self._feed_log) - FEEDLOG_CAP]

    @staticmethod
    def _fnv_update(current: int, ints: Sequence[int]) -> int:
        value = current
        for number in ints:
            for byte in struct.pack("<q", int(number)):
                value ^= byte
                value = (value * FNV_PRIME) & MASK64
        return value

    @staticmethod
    def _quantized(buffer: str, item: tuple) -> list[int]:
        def r100(number: float) -> int:
            return math.floor(number * 100.0 + 0.5)

        if buffer == "points":
            return [0, r100(item[0]), r100(item[1]), int(item[3]), int(item[4])]
        if buffer == "clicks":
            return [1, r100(item[0]), r100(item[1]), int(item[3]), int(item[4])]
        if buffer == "keys":
            return [2, int(item[1]), int(item[2])]
        if buffer == "scrolls":
            return [3, r100(item[0]), r100(item[1]), int(item[4])]
        if buffer == "inputs":
            return [4, int(item[1])]
        if buffer == "buttons":
            return [5, int(item[1]), int(item[2])]
        if buffer == "axes":
            return [6, int(item[1]), math.floor(item[2] * 1000.0 + 0.5)]
        if buffer == "discretes":
            return [7, int(item[1])]
        return [8, int(item[1])]

    def stream_hash(self) -> int:
        return self._stream_hash

    def feed_challenge(self, t: float, category: int, trusted: int) -> None:
        """v1.2: estímulo impredecible del host (categoría, sin contenido)."""
        if not _finite(t) or t < 0 or category not in range(16):
            self._reject()
            return
        self._accept("challenges", float(t), self._challenges, (float(t), int(category), 1 if trusted else 0))

    def _audit_event(self, name: str) -> None:
        self._audit.append(name)
        if len(self._audit) > 1024:
            del self._audit[0 : len(self._audit) - 1024]

    def set_max_mode(self, enabled: bool, ack: bool = False) -> bool:
        """MAX MODE exige reconocimiento explícito (seguridad ética mínima)."""
        if enabled and not ack:
            self._audit_event("max_mode_denied")
            return False
        self.max_mode = bool(enabled)
        self._audit_event("max_mode_enabled" if self.max_mode else "max_mode_disabled")
        return True

    def feed_key_exact(
        self, t: float, kind: int, key_id: int, category: int, trusted: int, sensitive: bool = False
    ) -> None:
        """MAX MODE: identidad exacta de tecla (id opaco, nunca el carácter).

        Alimenta el buffer numérico normal; la identidad exacta solo se
        guarda si MAX MODE está activo y la muestra no es sensible.
        """
        if (
            not _finite(t)
            or t < 0
            or kind not in (0, 1)
            or not _finite(key_id)
            or not (0 <= int(key_id) <= 1023)
            or int(key_id) != key_id
            or category not in range(8)
        ):
            self._reject()
            return
        before = self.accepted
        self._accept("keys", float(t), self._keys, (float(t), int(kind), int(category), 1 if trusted else 0))
        if self.accepted == before:
            return
        if sensitive:
            self._sensitive_omitted += 1
        elif self.max_mode:
            self._exact_keys.append((float(t), int(kind), int(key_id), 1 if trusted else 0))
            if len(self._exact_keys) > 8192:
                del self._exact_keys[0 : len(self._exact_keys) - 8192]

    def feed_click_exact(
        self, x: float, y: float, t: float, kind: int, button: int, trusted: int, sensitive: bool = False
    ) -> None:
        """MAX MODE: clic exacto (posición completa) salvo muestra sensible."""
        if not (_finite(x) and _finite(y) and _finite(t)) or t < 0 or kind not in (0, 1) or not _finite(button):
            self._reject()
            return
        before = self.accepted
        self._accept(
            "clicks",
            float(t),
            self._clicks,
            (float(x), float(y), float(t), int(kind), int(button), 1 if trusted else 0),
        )
        if self.accepted == before:
            return
        if sensitive:
            self._sensitive_omitted += 1
        elif self.max_mode:
            self._exact_clicks.append(
                (float(x), float(y), float(t), int(kind), int(button), 1 if trusted else 0)
            )
            if len(self._exact_clicks) > 8192:
                del self._exact_clicks[0 : len(self._exact_clicks) - 8192]

    def clear_max_trace(self) -> None:
        """Vacía trazas exactas y registro de orden (la auditoría queda)."""
        self._exact_keys.clear()
        self._exact_clicks.clear()
        self._feed_log.clear()
        self._audit_event("trace_cleared")

    def feed_pointer(self, x: float, y: float, t: float, kind: int, pointer_type: int, trusted: int) -> None:
        if not (_finite(x) and _finite(y) and _finite(t)) or t < 0:
            self._reject()
            return
        if kind not in (0, 1, 2) or pointer_type not in (0, 1, 2, 3):
            self._reject()
            return
        self._accept(
            "points",
            float(t),
            self._points,
            (float(x), float(y), float(t), int(kind), int(pointer_type), 1 if trusted else 0),
        )

    def feed_click(self, x: float, y: float, t: float, kind: int, button: int, trusted: int) -> None:
        if not (_finite(x) and _finite(y) and _finite(t)) or t < 0:
            self._reject()
            return
        if kind not in (0, 1) or not _finite(button):
            self._reject()
            return
        self._accept(
            "clicks",
            float(t),
            self._clicks,
            (float(x), float(y), float(t), int(kind), int(button), 1 if trusted else 0),
        )

    def feed_key(self, t: float, kind: int, category: int, trusted: int) -> None:
        if not _finite(t) or t < 0 or kind not in (0, 1) or category not in range(8):
            self._reject()
            return
        self._accept("keys", float(t), self._keys, (float(t), int(kind), int(category), 1 if trusted else 0))

    def feed_scroll(self, dx: float, dy: float, t: float, trusted: int, source: int) -> None:
        if not (_finite(dx) and _finite(dy) and _finite(t)) or t < 0 or source not in (0, 1):
            self._reject()
            return
        self._accept("scrolls", float(t), self._scrolls, (float(dx), float(dy), float(t), 1 if trusted else 0, int(source)))

    def feed_input(self, t: float, input_type: int, trusted: int) -> None:
        if not _finite(t) or t < 0 or input_type not in range(6):
            self._reject()
            return
        self._accept("inputs", float(t), self._inputs, (float(t), int(input_type), 1 if trusted else 0))
    # ------------------------------------------------- canales v1.1 (sin interfaz)
    def feed_button(self, t: float, kind: int, button: int, trusted: int) -> None:
        """Pulsación discreta sin ratón: mando, interruptor, pedal, sensor."""
        if not _finite(t) or t < 0 or kind not in (0, 1) or not _finite(button) or not (0 <= int(button) <= 255):
            self._reject()
            return
        if int(button) != button:
            self._reject()
            return
        self._accept("buttons", float(t), self._buttons, (float(t), int(kind), int(button), 1 if trusted else 0))

    def feed_axis(self, t: float, axis: int, value: float, trusted: int) -> None:
        """Muestra analógica: stick, dial, mirada o sensor continuo."""
        if not (_finite(t) and _finite(value)) or t < 0 or axis not in (0, 1, 2, 3):
            self._reject()
            return
        self._accept("axes", float(t), self._axes, (float(t), int(axis), float(value), 1 if trusted else 0))

    def feed_discrete(self, t: float, category: int, trusted: int) -> None:
        """Suceso categórico sin posición: CLI, sesión, sensor discreto."""
        if not _finite(t) or t < 0 or category not in range(16):
            self._reject()
            return
        self._accept("discretes", float(t), self._discretes, (float(t), int(category), 1 if trusted else 0))
    # ------------------------------------------------------------------ análisis
    @staticmethod
    def _challenge_pairing(
        challenges: Sequence[tuple], responses: Sequence[float]
    ) -> list[tuple[float, Optional[float]]]:
        out: list[tuple[float, Optional[float]]] = []
        index = 0
        for item in challenges:
            start = item[0]
            while index < len(responses) and responses[index] < start:
                index += 1
            if index < len(responses) and responses[index] <= start + 2000.0:
                out.append((start, responses[index] - start))
                index += 1
            else:
                out.append((start, None))
        return out

    def _prune(self, cutoff: float) -> None:
        self._points = [item for item in self._points if item[2] >= cutoff]
        self._clicks = [item for item in self._clicks if item[2] >= cutoff]
        self._keys = [item for item in self._keys if item[0] >= cutoff]
        self._scrolls = [item for item in self._scrolls if item[2] >= cutoff]
        self._inputs = [item for item in self._inputs if item[0] >= cutoff]
        self._buttons = [item for item in self._buttons if item[0] >= cutoff]
        self._axes = [item for item in self._axes if item[0] >= cutoff]
        self._discretes = [item for item in self._discretes if item[0] >= cutoff]
        self._challenges = [item for item in self._challenges if item[0] >= cutoff]

    def _metrics(self) -> tuple[dict[str, Optional[float]], dict[str, float]]:
        # v1.1: moves incluye ratón (0), pluma (1) y táctil (2); "other" (3) no.
        moves = sorted(
            (item for item in self._points if item[3] == 0 and item[4] != 3), key=lambda item: item[2]
        )
        clicks = sorted(self._clicks, key=lambda item: item[2])
        keys = sorted(self._keys, key=lambda item: item[0])
        scrolls = sorted(self._scrolls, key=lambda item: item[2])
        inputs = sorted(self._inputs, key=lambda item: item[0])
        buttons = sorted(self._buttons, key=lambda item: item[0])
        axes = sorted(self._axes, key=lambda item: item[0])
        discretes = sorted(self._discretes, key=lambda item: item[0])
        challenges = sorted(self._challenges, key=lambda item: item[0])
        downs = [item for item in clicks if item[3] == 0 and item[4] == PRIMARY]
        key_downs = [item for item in keys if item[1] == 0]

        click_holds: list[float] = []
        for index in range(len(clicks) - 1):
            down, up = clicks[index], clicks[index + 1]
            if down[3] != 0 or up[3] != 1 or down[4] != up[4]:
                continue
            duration = up[2] - down[2]
            if 0 <= duration <= MAX_HOLD_MS:
                click_holds.append(float(duration))

        key_holds: list[float] = []
        for index in range(len(keys) - 1):
            down, up = keys[index], keys[index + 1]
            if down[1] != 0 or up[1] != 1:
                continue
            duration = up[0] - down[0]
            if 0 <= duration <= MAX_HOLD_MS:
                key_holds.append(float(duration))

        navigation: list[tuple] = []
        for index, click in enumerate(downs):
            if index == 0 or distance(click[0] - downs[index - 1][0], click[1] - downs[index - 1][1]) >= 24:
                navigation.append(click)

        times = [item[2] for item in moves]

        # warp
        warp: Optional[float] = None
        pairs = 0
        jumps = 0
        for index in range(1, len(moves)):
            dt = moves[index][2] - moves[index - 1][2]
            if not (0 < dt <= 24):
                continue
            pairs += 1
            if distance(moves[index][0] - moves[index - 1][0], moves[index][1] - moves[index - 1][1]) >= 180:
                jumps += 1
        if pairs >= 5:
            warp = linear(jumps / pairs, 0.15, 0.6)

        # noApproach
        no_approach: Optional[float] = None
        if len(navigation) >= 4:
            if not moves:
                no_approach = 1.0
            else:
                missing = 0
                for click in navigation:
                    close = 0
                    for move in moves:
                        dt = click[2] - move[2]
                        if dt < 0:
                            break
                        if dt > 200:
                            continue
                        if distance(move[0] - click[0], move[1] - click[1]) <= 40:
                            close += 1
                    if close < 3:
                        missing += 1
                no_approach = linear(missing / len(navigation), 0.3, 0.8)

        # hover
        hover: Optional[float] = None
        if len(navigation) >= 4 and moves:
            dwells: list[float] = []
            for click in navigation:
                for move in moves:
                    dt = click[2] - move[2]
                    if dt < 0:
                        break
                    if dt > 500:
                        continue
                    if distance(move[0] - click[0], move[1] - click[1]) <= 16:
                        dwells.append(dt)
                        break
            if len(dwells) >= 3:
                hover = 1.0 - linear(median(dwells), 40, 140)

        density: Optional[float] = None
        if len(navigation) >= 4 and moves:
            density = 1.0 - linear(len(moves) / len(navigation), 3, 12)

        # burst
        burst: Optional[float] = None
        if len(downs) >= 8:
            best = 0
            end = 0
            for start in range(len(downs)):
                if end < start:
                    end = start
                while end < len(downs) and downs[end][2] - downs[start][2] <= 2000:
                    end += 1
                best = max(best, end - start)
            burst = linear(best / 2.0, 2.5, 5.0)

        # cadence
        cadence: Optional[float] = None
        click_intervals = intervals(item[2] for item in downs)
        if len(click_intervals) >= 8:
            mu = mean(click_intervals)
            if 0 < mu <= 600:
                cadence = 1.0 - linear(cv(click_intervals), 0.08, 0.35)

        click_hold: Optional[float] = None
        if len(click_holds) >= 5:
            click_hold = 1.0 - linear(median(click_holds), 8, 45)

        click_rhythm = formula_rhythm(click_intervals)

        key_intervals = intervals(item[0] for item in key_downs)
        key_rhythm = formula_rhythm(key_intervals)

        zero_hold: Optional[float] = None
        if len(key_holds) >= 5:
            zero_hold = linear(sum(1 for hold in key_holds if hold <= 5) / len(key_holds), 0.3, 0.85)

        key_hold: Optional[float] = None
        if len(key_holds) >= 5:
            key_hold = 1.0 - linear(median(key_holds), 30, 70)

        paste: Optional[float] = None
        if len(inputs) >= 3:
            paste = linear(
                sum(1 for item in inputs if item[1] in (1, 2)) / len(inputs),
                0.5,
                0.9,
            )

        inserts = [item for item in inputs if item[1] in (0, 3)]
        orphan_text: Optional[float] = None
        if len(inserts) >= 3:
            key_times = [item[0] for item in key_downs]
            orphan = 0
            for item in inserts:
                preceded = False
                for key_time in reversed(key_times):
                    dt = item[0] - key_time
                    if dt < 0:
                        continue
                    preceded = dt <= 1000
                    break
                if not preceded:
                    orphan += 1
            orphan_text = linear(orphan / len(inserts), 0.15, 0.7)

        input_times = [item[0] for item in inputs]
        text_rhythm = formula_rhythm(intervals(input_times))
        exact_rhythm = click_rhythm if click_rhythm is not None else key_rhythm

        scroll_uniformity: Optional[float] = None
        deltas = [abs(item[1]) for item in scrolls if item[4] == 0]
        uniformity_deltas = deltas
        if len(uniformity_deltas) < 8:
            # v1.1: sin wheel suficiente (p. ej. arrastre táctil) manda document.
            uniformity_deltas = [abs(item[1]) for item in scrolls if item[4] == 1]
        if len(uniformity_deltas) >= 8 and mean(uniformity_deltas) > 0:
            scroll_uniformity = 1.0 - linear(cv(uniformity_deltas), 0.08, 0.50)
        # ------------------------------------------------ canales v1.1
        button_downs_list = [item for item in buttons if item[1] == 0]
        button_intervals = intervals(item[0] for item in button_downs_list)
        button_rhythm = formula_rhythm(button_intervals)

        button_holds: list[float] = []
        for index in range(len(buttons) - 1):
            down, up = buttons[index], buttons[index + 1]
            if down[1] != 0 or up[1] != 1:
                continue
            duration = up[0] - down[0]
            if 0 <= duration <= MAX_HOLD_MS:
                button_holds.append(float(duration))

        button_hold: Optional[float] = None
        if len(button_holds) >= 5:
            button_hold = 1.0 - linear(median(button_holds), 8, 45)

        zero_button_hold: Optional[float] = None
        if len(button_holds) >= 5:
            zero_button_hold = linear(
                sum(1 for hold in button_holds if hold <= 5) / len(button_holds), 0.3, 0.85
            )

        discrete_times = [item[0] for item in discretes]
        discrete_rhythm = formula_rhythm(intervals(discrete_times))

        discrete_burst: Optional[float] = None
        if len(discrete_times) >= 8:
            best = 0
            end = 0
            for start in range(len(discrete_times)):
                if end < start:
                    end = start
                while end < len(discrete_times) and discrete_times[end] - discrete_times[start] <= 2000:
                    end += 1
                best = max(best, end - start)
            discrete_burst = linear(best / 2.0, 2.5, 5.0)

        axis_diffs: list[float] = []
        for axis_id in range(4):
            series = [item for item in axes if item[1] == axis_id]
            for index in range(1, len(series)):
                axis_diffs.append(abs(series[index][2] - series[index - 1][2]))

        axis_uniformity: Optional[float] = None
        if len(axis_diffs) >= 8 and mean(axis_diffs) > 0:
            axis_uniformity = 1.0 - linear(cv(axis_diffs), 0.08, 0.50)
        # --- desafío-respuesta v1.2 ---
        response_times = sorted(
            [item[0] for item in button_downs_list]
            + [item[2] for item in downs]
            + [item[0] for item in key_downs]
        )
        pairing = self._challenge_pairing(challenges, response_times)
        answered_rts = [rt for _, rt in pairing if rt is not None]
        challenge_risk: Optional[float] = None
        if len(challenges) >= 4:
            unanswered = 1.0 - len(answered_rts) / len(challenges)
            too_fast = (
                sum(1 for rt in answered_rts if rt < 80.0) / len(answered_rts)
                if answered_rts
                else 0.0
            )
            cv_component = (
                1.0 - linear(cv(answered_rts), 0.08, 0.35) if len(answered_rts) >= 4 else 0.0
            )
            challenge_risk = clamp(
                0.5 * linear(unanswered, 0.1, 0.6)
                + 0.3 * linear(too_fast, 0.05, 0.5)
                + 0.2 * cv_component,
                0.0,
                1.0,
            )
        global_events = (
            len(moves)
            + len(clicks)
            + len(keys)
            + len(inputs)
            + len(buttons)
            + len(discretes)
            + len(challenges)
        )
        untrusted: Optional[float] = None
        trusted_share: Optional[float] = None
        if global_events >= 8:
            trusted = sum(
                [item[5] for item in moves]
                + [item[5] for item in clicks]
                + [item[3] for item in keys]
                + [item[2] for item in inputs]
                + [item[3] for item in buttons]
                + [item[2] for item in discretes]
                + [item[2] for item in challenges]
            )
            trusted_share = trusted / global_events
            untrusted = linear(1.0 - trusted_share, 0.15, 0.7)

        metrics: dict[str, Optional[float]] = {
            "burst": burst,
            "cadence": cadence,
            "clickHold": click_hold,
            "warp": warp,
            "noApproach": no_approach,
            "hover": hover,
            "density": density,
            "untrusted": untrusted,
            "clickRhythm": click_rhythm,
            "keyRhythm": key_rhythm,
            "zeroHold": zero_hold,
            "keyHold": key_hold,
            "paste": paste,
            "orphanText": orphan_text,
            "textRhythm": text_rhythm,
            "exactRhythm": exact_rhythm,
            "scrollUniformity": scroll_uniformity,
            "buttonRhythm": button_rhythm,
            "buttonHold": button_hold,
            "zeroButtonHold": zero_button_hold,
            "discreteRhythm": discrete_rhythm,
            "discreteBurst": discrete_burst,
            "axisUniformity": axis_uniformity,
            "challengeRisk": challenge_risk,
        }
        volume = {
            "moves": float(len(moves)),
            "downs": float(len(downs)),
            "keyDowns": float(len(key_downs)),
            "inputs": float(len(inputs)),
            "wheelScrolls": float(len(deltas)),
            "clicks": float(len(clicks)),
            "keys": float(len(keys)),
            "globalEvents": float(global_events),
            "clickIntervals": float(len(click_intervals)),
            "buttonDowns": float(len(button_downs_list)),
            "discreteEvents": float(len(discretes)),
            "axisSamples": float(len(axes)),
            "challenges": float(len(challenges)),
            "answered": float(len(answered_rts)),
            "navigation": float(len(navigation)),
            "trustedShare": trusted_share if trusted_share is not None else -1.0,
        }
        return metrics, volume

    def _signatures(self, metrics: dict[str, Optional[float]], volume: dict[str, float]) -> list[Signature]:
        def combine(weights: Sequence[tuple[str, float]], min_strong: int) -> float:
            total = 0.0
            accumulated = 0.0
            strong = 0
            for name, weight in weights:
                value = metrics.get(name)
                if value is None:
                    continue
                total += weight
                accumulated += weight * value
                if value >= STRONG:
                    strong += 1
            if total <= 0:
                return 0.0
            base = accumulated / total
            factor = linear(strong, 1, max(2, min_strong))
            return clamp(base * factor, 0.0, 1.0)

        trusted = volume["trustedShare"]
        downs = volume["downs"]
        navigation = volume["navigation"]

        found: list[Signature] = []
        units = (
            downs
            + volume["keyDowns"]
            + volume["inputs"]
            + math.floor(volume["moves"] / 4)
            + volume["buttonDowns"]
            + volume["discreteEvents"]
        )
        confidence = clamp(units / 30.0, 0.0, 1.0)

        if trusted >= 0 and trusted >= 0.8 and downs >= 10 and navigation >= 4 and metrics["warp"] is not None:
            risk = combine(
                (
                    ("burst", 0.20),
                    ("cadence", 0.14),
                    ("warp", 0.18),
                    ("noApproach", 0.14),
                    ("hover", 0.14),
                    ("clickHold", 0.10),
                    ("density", 0.10),
                ),
                3,
            )
            if risk > 0:
                found.append(Signature("openai-skydive", risk, confidence))

        if trusted >= 0 and trusted >= 0.8:
            pointer = combine(
                (("warp", 0.30), ("noApproach", 0.20), ("hover", 0.20), ("clickHold", 0.15), ("density", 0.15)),
                2,
            )
            keyboard = combine((("zeroHold", 0.50), ("exactRhythm", 0.30), ("orphanText", 0.20)), 2)
            risk = max(pointer, keyboard)
            if risk > 0:
                found.append(Signature("os-computer-use", risk, confidence))

        if trusted >= 0 and trusted <= 0.6 and volume["globalEvents"] >= 10:
            risk = combine(
                (
                    ("untrusted", 0.35),
                    ("exactRhythm", 0.30),
                    ("noApproach", 0.20),
                    ("clickHold", 0.10),
                    ("zeroHold", 0.05),
                ),
                2,
            )
            if risk > 0:
                found.append(Signature("cdp-automation", risk, confidence))

        if trusted >= 0 and trusted <= 0.7 and (volume["inputs"] >= 3 or navigation >= 4):
            risk = combine(
                (
                    ("untrusted", 0.25),
                    ("paste", 0.30),
                    ("orphanText", 0.20),
                    ("noApproach", 0.15),
                    ("exactRhythm", 0.10),
                ),
                2,
            )
            if risk > 0:
                found.append(Signature("cloud-browser-agent", risk, confidence))

        if volume["inputs"] >= 3 and volume["keyDowns"] <= volume["inputs"] * 0.3:
            risk = combine((("orphanText", 0.50), ("paste", 0.25), ("textRhythm", 0.25)), 2)
            if risk > 0:
                found.append(Signature("llm-text-agent", risk, confidence))

        if volume["buttonDowns"] + volume["discreteEvents"] >= 8:
            risk = combine(
                (
                    ("buttonRhythm", 0.30),
                    ("zeroButtonHold", 0.25),
                    ("discreteRhythm", 0.25),
                    ("axisUniformity", 0.20),
                ),
                2,
            )
            if risk > 0:
                found.append(Signature("headless-input-agent", risk, confidence))

        if volume["challenges"] >= 4 and metrics.get("challengeRisk") is not None:
            risk = metrics["challengeRisk"]
            if risk is not None and risk > 0:
                found.append(Signature("challenge-evader", risk, confidence))

        order = {name: index for index, name in enumerate(SIGNATURE_IDS)}
        found.sort(key=lambda item: (-item.risk, order[item.id]))
        return found

    def evaluate(self, now: Optional[float] = None) -> Verdict:
        if self.integrity_failed:
            self._ai_counter = 0
            self._human_counter = 0
            self._state = "measuring"
            return Verdict(rejected=self.rejected)
        total_seen = self.accepted + self.rejected
        if self.rejected >= 3 and self.rejected * 2 > total_seen:
            self.integrity_failed = True
            self._ai_counter = 0
            self._human_counter = 0
            self._state = "measuring"
            return Verdict(rejected=self.rejected)
        if total_seen == 0 or (
            not self._points
            and not self._clicks
            and not self._keys
            and not self._scrolls
            and not self._inputs
            and not self._buttons
            and not self._axes
            and not self._discretes
            and not self._challenges
        ):
            return Verdict(rejected=self.rejected)
        if _finite(now) and now < self.last_time - 5:
            self.integrity_failed = True
            self._state = "measuring"
            return Verdict(rejected=self.rejected)
        current = float(now) if _finite(now) else self.last_time
        cutoff = max(current, self.last_time) - self.max_age_ms
        self._prune(cutoff)

        all_times = (
            [item[2] for item in self._points]
            + [item[2] for item in self._clicks]
            + [item[0] for item in self._keys]
            + [item[2] for item in self._scrolls]
            + [item[0] for item in self._inputs]
            + [item[0] for item in self._buttons]
            + [item[0] for item in self._axes]
            + [item[0] for item in self._discretes]
            + [item[0] for item in self._challenges]
        )
        if not all_times:
            return Verdict(rejected=self.rejected)
        span = max(all_times) - min(all_times)

        metrics, volume = self._metrics()
        signals = (
            ("mouse", weighted(metrics, (("warp", 0.45), ("hover", 0.30), ("density", 0.25))), 0.28),
            (
                "click",
                weighted(metrics, (("burst", 0.30), ("cadence", 0.25), ("clickHold", 0.20), ("noApproach", 0.25))),
                0.30,
            ),
            (
                "keyboard",
                weighted(
                    metrics,
                    (
                        ("keyRhythm", 0.22),
                        ("zeroHold", 0.18),
                        ("keyHold", 0.25),
                        ("orphanText", 0.15),
                        ("paste", 0.10),
                        ("textRhythm", 0.10),
                    ),
                ),
                0.24,
            ),
            ("scroll", weighted(metrics, (("scrollUniformity", 1.0),)), 0.10),
            ("guardrail", weighted(metrics, (("untrusted", 1.0),)), 0.08),
            (
                "discrete",
                weighted(
                    metrics,
                    (
                        ("buttonRhythm", 0.35),
                        ("buttonHold", 0.20),
                        ("zeroButtonHold", 0.15),
                        ("discreteRhythm", 0.20),
                        ("discreteBurst", 0.10),
                    ),
                ),
                0.12,
            ),
            ("analog", weighted(metrics, (("axisUniformity", 1.0),)), 0.08),
            ("challenge", weighted(metrics, (("challengeRisk", 1.0),)), 0.10),
        )
        total_weight = 0.0
        accumulated = 0.0
        for _, value, weight in signals:
            if value is None:
                continue
            total_weight += weight
            accumulated += weight * value
        score = clamp(accumulated / total_weight, 0.0, 1.0) if total_weight > 0 else 0.0

        units = (
            2.0 * volume["downs"]
            + volume["clickIntervals"]
            + volume["keyDowns"]
            + volume["inputs"]
            + volume["wheelScrolls"]
            + volume["moves"] / 5.0
            + volume["buttonDowns"]
            + volume["discreteEvents"]
            + volume["axisSamples"] / 10.0
            + volume["answered"]
        )
        confidence = clamp(units / 60.0, 0.0, 1.0)
        signatures = self._signatures(metrics, volume)
        if self._replay_suspected:
            signatures.insert(0, Signature("replay-attack", 1.0, 1.0))
        top = signatures[0] if signatures else None

        if self._replay_suspected:
            # Fail-closed: estado measuring forzado; score/confianza quedan
            # solo como forense y la firma replay-attack va primera.
            self._ai_counter = 0
            self._human_counter = 0
            self._state = "measuring"
        elif confidence < EVIDENCE_MIN:
            self._ai_counter = 0
            self._human_counter = 0
            self._state = "measuring"
        elif self.decisive_signatures and top is not None and top.risk >= DECISIVE:
            self._state = "ai"
            self._ai_counter = self.confirmations
            self._human_counter = 0
        else:
            if score >= AI_MIN:
                self._ai_counter += 1
                self._human_counter = 0
            elif score <= HUMAN_MAX and confidence >= HUMAN_EVIDENCE_MIN and span >= HUMAN_SPAN_MS:
                self._human_counter += 1
                self._ai_counter = 0
            else:
                self._ai_counter = 0
                self._human_counter = 0
            if self._ai_counter >= self.confirmations:
                self._state = "ai"
            elif self._human_counter >= self.confirmations:
                self._state = "human"
            elif self._state not in ("ai", "human"):
                self._state = "measuring"

        return Verdict(
            state=self._state,
            score=score,
            confidence=confidence,
            span_ms=span,
            signature=top.id if top else None,
            signature_risk=top.risk if top else 0.0,
            signatures=list(signatures),
            rejected=self.rejected,
        )

    def debug_report(self) -> dict:
        """MAX MODE: informe de diagnóstico completo (solo números).

        Cada llamada queda en el audit log (la exportación se audita a sí
        misma dentro del informe).
        """
        self._audit_event("report_exported")
        metrics, volume = self._metrics()
        signal_map = {
            "mouse": (("warp", 0.45), ("hover", 0.30), ("density", 0.25)),
            "click": (("burst", 0.30), ("cadence", 0.25), ("clickHold", 0.20), ("noApproach", 0.25)),
            "keyboard": (
                ("keyRhythm", 0.22),
                ("zeroHold", 0.18),
                ("keyHold", 0.25),
                ("orphanText", 0.15),
                ("paste", 0.10),
                ("textRhythm", 0.10),
            ),
            "scroll": (("scrollUniformity", 1.0),),
            "guardrail": (("untrusted", 1.0),),
            "discrete": (
                ("buttonRhythm", 0.35),
                ("buttonHold", 0.20),
                ("zeroButtonHold", 0.15),
                ("discreteRhythm", 0.20),
                ("discreteBurst", 0.10),
            ),
            "analog": (("axisUniformity", 1.0),),
            "challenge": (("challengeRisk", 1.0),),
        }
        signals: dict[str, float] = {}
        for name, weights in signal_map.items():
            value = weighted(metrics, weights)
            if value is not None:
                signals[name] = value

        max_run = 0
        run = 0
        previous_buffer = None
        for _, buffer_name, _t in self._feed_log:
            if buffer_name == previous_buffer:
                run += 1
            else:
                previous_buffer = buffer_name
                run = 1
            max_run = max(max_run, run)

        all_times: list[float] = []
        all_times += [item[2] for item in self._points]
        all_times += [item[2] for item in self._clicks]
        all_times += [item[0] for item in self._keys]
        all_times += [item[2] for item in self._scrolls]
        all_times += [item[0] for item in self._inputs]
        all_times += [item[0] for item in self._buttons]
        all_times += [item[0] for item in self._axes]
        all_times += [item[0] for item in self._discretes]
        all_times += [item[0] for item in self._challenges]
        quantized = (
            sum(1 for t in all_times if math.floor(t + 0.5) % 4 == 0) / len(all_times)
            if all_times
            else 0.0
        )

        responses = sorted(
            [item[0] for item in self._buttons if item[1] == 0]
            + [item[2] for item in self._clicks if item[3] == 0 and item[4] == PRIMARY]
            + [item[0] for item in self._keys if item[1] == 0]
        )
        pairing = self._challenge_pairing(sorted(self._challenges, key=lambda i: i[0]), responses)

        return {
            "maxMode": self.max_mode,
            "streamHash": self._stream_hash,
            "replaySuspected": self._replay_suspected,
            "fingerprints": len(self._fingerprints),
            "feedLog": len(self._feed_log),
            "maxFeedRun": max_run,
            "quantizedShare4ms": quantized,
            "buffers": {
                "points": len(self._points),
                "clicks": len(self._clicks),
                "keys": len(self._keys),
                "scrolls": len(self._scrolls),
                "inputs": len(self._inputs),
                "buttons": len(self._buttons),
                "axes": len(self._axes),
                "discretes": len(self._discretes),
                "challenges": len(self._challenges),
            },
            "metrics": {k: v for k, v in metrics.items() if v is not None},
            "signals": signals,
            "challenges": [{"t": t, "rt": rt} for t, rt in pairing],
            "volume": dict(volume),
            "ethicsAck": self.max_mode,
            "audit": list(self._audit),
            "sensitiveOmitted": self._sensitive_omitted,
            "exactKeys": (
                [
                    {"t": t, "kind": kind, "key": key_id}
                    for t, kind, key_id, _trusted in self._exact_keys
                ]
                if self.max_mode
                else []
            ),
            "exactClicks": (
                [
                    {"x": x, "y": y, "t": t, "kind": kind, "button": button}
                    for x, y, t, kind, button, _trusted in self._exact_clicks
                ]
                if self.max_mode
                else []
            ),
        }
    def get_recent_points(self) -> list[tuple]:
        return list(self._points)

    def get_recent_clicks(self) -> list[tuple]:
        return list(self._clicks)

    def reset(self) -> None:
        self._points.clear()
        self._clicks.clear()
        self._keys.clear()
        self._scrolls.clear()
        self._inputs.clear()
        self._buttons.clear()
        self._axes.clear()
        self._discretes.clear()
        self._challenges.clear()
        self._stream_hash = FNV_OFFSET
        self._window_hash = FNV_OFFSET
        self._window_count = 0
        self._window_first = None
        self._window_varied = False
        self._replay_suspected = False
        self._seen_buffers.clear()
        self._feed_log.clear()
        self._exact_keys.clear()
        self._exact_clicks.clear()
        self._seq = 0
        # Las huellas de replay SOBREVIVEN al reset a propósito (anti-replay).
        self.last_time = 0.0
        self._last = {
            "points": 0.0,
            "clicks": 0.0,
            "keys": 0.0,
            "scrolls": 0.0,
            "inputs": 0.0,
            "buttons": 0.0,
            "axes": 0.0,
            "discretes": 0.0,
            "challenges": 0.0,
        }
        self.accepted = 0
        self.rejected = 0
        self.rollbacks = 0
        self.integrity_failed = False
        self._ai_counter = 0
        self._human_counter = 0
        self._state = "measuring"