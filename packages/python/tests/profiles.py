"""Perfiles deterministas compartidos por la suite de conformidad."""

from isthatanai import Detector

HUMAN_JITTER = (0, 90, -40, 120, -70, 40, 150, -30, 80, 10, -90, 60)


def human() -> Detector:
    detector = Detector({"confirmations": 1})
    for index in range(12):
        x = 100.0 + (index % 5) * 150.0
        y = 120.0 + (index % 4) * 140.0
        click_t = 900.0 + index * 700.0 + HUMAN_JITTER[index]
        for step in range(80):
            if step < 50:
                offset = 500.0 - step * 9.8
                t = click_t - 320.0 + step * 4.0
            else:
                offset = 16.0 - (step - 50) * 0.55
                t = click_t - 120.0 + (step - 50) * 3.4
            detector.feed_pointer(x + offset, y, t, 0, 0, 1)
        detector.feed_click(x, y, click_t, 0, 0, 1)
        detector.feed_click(x, y, click_t + 70.0 + (index % 4) * 15.0, 1, 0, 1)

    key_t = 2500.0
    for index in range(40):
        detector.feed_key(key_t, 0, 0, 1)
        if index < 20:
            detector.feed_input(key_t + 10.0, 0, 1)
        detector.feed_key(key_t + 70.0 + (index % 5) * 12.0, 1, 0, 1)
        key_t += 120.0 + (index * 23) % 80

    scroll_t = 6000.0
    for index in range(20):
        dy = 40.0 + (index * 31) % 20 if index % 2 == 0 else 400.0 + (index * 97) % 200
        detector.feed_scroll(0.0, dy, scroll_t + index * 300.0, 1, 0)
    return detector


def bot(confirmations: int = 1) -> Detector:
    detector = Detector({"confirmations": confirmations})
    for index in range(20):
        x = 100.0 + (index % 4) * 200.0
        y = 200.0
        click_t = 200.0 + index * 200.0
        for step in range(8):
            offset = 300.0 * (1.0 - step / 7.0)
            detector.feed_pointer(x + offset, y, click_t - 200.0 + step * 25.0, 0, 0, 1)
        detector.feed_click(x, y, click_t, 0, 0, 1)
        detector.feed_click(x, y, click_t + 15.0, 1, 0, 1)

    key_t = 1000.0
    for _ in range(40):
        detector.feed_key(key_t, 0, 0, 1)
        detector.feed_input(key_t + 10.0, 0, 1)
        detector.feed_key(key_t + 15.0, 1, 0, 1)
        key_t += 80.0

    for index in range(20):
        detector.feed_scroll(0.0, 100.0, 5000.0 + index * 100.0, 1, 0)
    return detector


def skydive() -> Detector:
    detector = Detector({"confirmations": 1, "decisiveSignatures": True})
    for index in range(14):
        x = 120.0 + (index % 5) * 180.0
        y = 140.0 + (index % 4) * 160.0
        click_t = 200.0 + index * 200.0 + (index % 3) * 4.0
        detector.feed_pointer(x + 300.0, y, click_t - 24.0, 0, 0, 1)
        detector.feed_pointer(x, y, click_t - 10.0, 0, 0, 1)
        detector.feed_click(x, y, click_t, 0, 0, 1)
        detector.feed_click(x, y, click_t + 2.0, 1, 0, 1)
    return detector


def hostile() -> Detector:
    detector = Detector({"confirmations": 1})
    detector.feed_pointer(float("nan"), 0.0, 10.0, 0, 0, 1)
    detector.feed_pointer(0.0, float("inf"), 10.0, 0, 0, 1)
    detector.feed_pointer(0.0, 0.0, -5.0, 0, 0, 1)
    detector.feed_click(float("nan"), 0.0, 10.0, 0, 0, 1)
    detector.feed_click(0.0, 0.0, float("inf"), 0, 0, 1)
    detector.feed_key(-1.0, 0, 0, 1)
    detector.feed_scroll(0.0, 0.0, -3.0, 1, 0)
    for index in range(3):
        detector.feed_key(1000.0 - index * 20.0, 0, 0, 1)
        detector.feed_key(2000.0 - index * 50.0, 1, 0, 1)
    return detector

def touch_human() -> Detector:
    """Igual que human() pero con movimientos táctiles (pointerType 2)."""
    detector = Detector({"confirmations": 1})
    for index in range(12):
        x = 100.0 + (index % 5) * 150.0
        y = 120.0 + (index % 4) * 140.0
        click_t = 900.0 + index * 700.0 + HUMAN_JITTER[index]
        for step in range(80):
            if step < 50:
                offset = 500.0 - step * 9.8
                t = click_t - 320.0 + step * 4.0
            else:
                offset = 16.0 - (step - 50) * 0.55
                t = click_t - 120.0 + (step - 50) * 3.4
            detector.feed_pointer(x + offset, y, t, 0, 2, 1)
        detector.feed_click(x, y, click_t, 0, 0, 1)
        detector.feed_click(x, y, click_t + 70.0 + (index % 4) * 15.0, 1, 0, 1)

    key_t = 2500.0
    for index in range(40):
        detector.feed_key(key_t, 0, 0, 1)
        if index < 20:
            detector.feed_input(key_t + 10.0, 0, 1)
        detector.feed_key(key_t + 70.0 + (index % 5) * 12.0, 1, 0, 1)
        key_t += 120.0 + (index * 23) % 80

    scroll_t = 6000.0
    for index in range(20):
        dy = 40.0 + (index * 31) % 20 if index % 2 == 0 else 400.0 + (index * 97) % 200
        detector.feed_scroll(0.0, dy, scroll_t + index * 300.0, 1, 0)
    return detector


def touch_bot() -> Detector:
    """Táctil de bot: saltos instantáneos y clics de metrónomo."""
    detector = Detector({"confirmations": 1})
    for index in range(20):
        x = 100.0 + (index % 4) * 200.0
        y = 200.0
        click_t = 200.0 + index * 200.0
        detector.feed_pointer(x + 300.0, y, click_t - 24.0, 0, 2, 1)
        detector.feed_pointer(x, y, click_t - 10.0, 0, 2, 1)
        detector.feed_click(x, y, click_t, 0, 0, 1)
        detector.feed_click(x, y, click_t + 15.0, 1, 0, 1)
    return detector


def cli_agent() -> Detector:
    """Sin ratón ni teclado: texto que llega solo, cada 50 ms exactos."""
    detector = Detector({"confirmations": 1})
    for index in range(40):
        detector.feed_input(1000.0 + index * 50.0, 0, 1)
    return detector


def gamepad_bot() -> Detector:
    """Sin interfaz: botones de metrónomo y un eje perfectamente lineal."""
    detector = Detector({"confirmations": 1})
    for index in range(30):
        down_t = 1000.0 + index * 150.0
        detector.feed_button(down_t, 0, 0, 1)
        detector.feed_button(down_t + 3.0, 1, 0, 1)
    for index in range(200):
        detector.feed_axis(1000.0 + index * 16.0, 0, index * 0.01, 1)
    return detector


def sensor_human() -> Detector:
    """Sucesos discretos irregulares, botones con holds humanos, eje variable."""
    detector = Detector({"confirmations": 1})
    t = 1000.0
    for index in range(30):
        detector.feed_discrete(t, index % 4, 1)
        t += 90.0 + ((index * 37 + 11) % 430)
    t = 1200.0
    for index in range(12):
        detector.feed_button(t, 0, 0, 1)
        detector.feed_button(t + 70.0 + (index * 13) % 50, 1, 0, 1)
        t += 260.0 + ((index * 41) % 300)
    for index in range(120):
        wobble = ((index * 7) % 9) * 0.11 + ((index * 3) % 5) * 0.17
        detector.feed_axis(1000.0 + index * 40.0, 0, wobble, 1)
    return detector

def fast_human_keys() -> Detector:
    """Mecanógrafo experto: ráfagas de 45-85 ms con jitter, holds 40-70 ms.

    Calibración (telemetría humana real): el récord sostenido ronda 150 PPM
    (~80 ms/tecla de media) y las ráfagas cortas llegan a ~319 PPM, siempre
    con jitter motor de decenas de ms y holds >= 30 ms. Debe salir human.
    """
    detector = Detector({"confirmations": 1})
    t = 1000.0
    for index in range(80):
        gap = 12.0 + ((index * 29 + 7) % 39)          # 12..50 ms tras soltar
        hold = 35.0 + ((index * 13 + 3) % 31)         # 35..65 ms
        detector.feed_key(t, 0, 0, 1)
        if index % 2 == 0:
            detector.feed_input(t + 8.0, 0, 1)
        detector.feed_key(t + hold, 1, 0, 1)
        t += gap + hold
    return detector


def pro_gamer_buttons() -> Detector:
    """Jugador profesional: botones cada 110-190 ms, holds 45-90 ms, eje variable.

    Calibración: 180-400 APM sostenido (3-7 acciones/s) con jitter amplio;
    ningún humano mantiene intervalos exactos en +-0.5 ms. Debe salir human.
    """
    detector = Detector({"confirmations": 1})
    t = 1000.0
    for index in range(30):
        gap = 110.0 + ((index * 37 + 5) % 81)         # 110..190 ms irregular
        hold = 45.0 + ((index * 17 + 9) % 46)         # 45..90 ms
        detector.feed_button(t, 0, 0, 1)
        detector.feed_button(t + hold, 1, 0, 1)
        t += gap + hold
    for index in range(160):
        wobble = ((index * 11) % 13) * 0.09 + ((index * 5) % 7) * 0.13
        detector.feed_axis(1000.0 + index * 24.0, 0, wobble, 1)
    return detector


def slow_switch_human() -> Detector:
    """Usuario con interruptor (escaneo): eventos cada 0.8-1.6 s, holds largos.

    Calibración: el escaneo por interruptor usa ~1 s por ítem por defecto y
    la tasa se ajusta a la reacción del usuario; las pulsaciones son largas
    (150-350 ms). Debe salir human, nunca sospechoso por ser lento.
    """
    detector = Detector({"confirmations": 1})
    t = 1000.0
    for index in range(16):
        detector.feed_discrete(t, index % 3, 1)
        detector.feed_button(t + 120.0, 0, 0, 1)
        detector.feed_button(t + 120.0 + 150.0 + ((index * 31) % 200), 1, 0, 1)
        t += 650.0 + ((index * 53 + 17) % 300)        # 650..950 ms (escaneo ~1 s)
    for index in range(64):
        drift = ((index * 3) % 11) * 0.07 + ((index * 7) % 5) * 0.19
        detector.feed_axis(1000.0 + index * 200.0, 0, drift, 1)
    return detector


def poll_bot_extreme() -> Detector:
    """Automatización a ritmo de polling: eje a 1000 Hz, botones cada 8 ms.

    Calibración contraria: un mando a 1000 Hz reporta cada 1 ms exactos y un
    script puede pulsar cada 8 ms con hold de 1 ms; ningún humano sostiene
    eso. Debe salir ai con firma headless extrema.
    """
    detector = Detector({"confirmations": 1})
    for index in range(300):
        detector.feed_axis(1000.0 + index * 1.0, 0, index * 0.001, 1)
    for index in range(40):
        down_t = 2000.0 + index * 8.0
        detector.feed_button(down_t, 0, 0, 1)
        detector.feed_button(down_t + 1.0, 1, 0, 1)
    for index in range(40):
        detector.feed_discrete(3000.0 + index * 16.0, index % 4, 1)
    return detector

def challenge_human() -> Detector:
    """8 estímulos respondidos en 190-275 ms con jitter: humano."""
    detector = Detector({"confirmations": 1})
    rts = [210.0, 260.0, 190.0, 240.0, 205.0, 275.0, 225.0, 195.0]
    for index in range(8):
        start = 1000.0 + index * 1800.0
        detector.feed_challenge(start, index % 4, 1)
        detector.feed_button(start + rts[index], 0, 0, 1)
        detector.feed_button(start + rts[index] + 90.0, 1, 0, 1)
    t = 1200.0
    for index in range(30):
        detector.feed_discrete(t, index % 4, 1)
        t += 90.0 + ((index * 37 + 11) % 430)
    for index in range(120):
        wobble = ((index * 7) % 9) * 0.11 + ((index * 3) % 5) * 0.17
        detector.feed_axis(1000.0 + index * 100.0, 0, wobble, 1)
    return detector


def challenge_ignored() -> Detector:
    """Misma conducta humana pero los estímulos nunca se responden."""
    detector = Detector({"confirmations": 1})
    for index in range(8):
        detector.feed_challenge(1000.0 + index * 1800.0, index % 4, 1)
    t = 1200.0
    for index in range(30):
        detector.feed_discrete(t, index % 4, 1)
        t += 90.0 + ((index * 37 + 11) % 430)
    for index in range(120):
        wobble = ((index * 7) % 9) * 0.11 + ((index * 3) % 5) * 0.17
        detector.feed_axis(1000.0 + index * 100.0, 0, wobble, 1)
    return detector


def replay_attack() -> Detector:
    """La misma secuencia de 80 sucesos tres veces, desplazada +10 s."""
    detector = Detector({"confirmations": 1, "maxAgeMs": 120000})

    def feed_sequence(offset: float) -> None:
        for index in range(16):
            t = offset + index * 300.0
            x = 100.0 + (index * 10) % 300
            detector.feed_click(x, 200.0, t, 0, 0, 1)
            detector.feed_click(x, 200.0, t + 12.0, 1, 0, 1)
            detector.feed_key(t + 120.0, 0, index % 8, 1)
            detector.feed_button(t + 180.0, 0, index % 5, 1)
            detector.feed_button(t + 240.0, 1, index % 5, 1)

    feed_sequence(1000.0)
    feed_sequence(11000.0)
    feed_sequence(21000.0)
    return detector


def max_exact_keys() -> Detector:
    """MAX MODE con ack: teclas exactas irregulares + 4 sensibles omitidas."""
    detector = Detector({"confirmations": 1, "maxMode": True, "maxModeEthicsAck": True})
    t = 1000.0
    for index in range(40):
        gap = 120.0 + ((index * 23) % 80)
        hold = 70.0 + (index % 5) * 12.0
        detector.feed_key_exact(t, 0, 30 + (index % 40), 0, 1)
        if index % 2 == 0:
            detector.feed_input(t + 10.0, 0, 1)
        detector.feed_key_exact(t + hold, 1, 30 + (index % 40), 0, 1)
        t += gap
    for _ in range(4):
        detector.feed_key_exact(t, 0, 999, 7, 1, True)
        detector.feed_key_exact(t + 80.0, 1, 999, 7, 1, True)
        t += 300.0
    return detector


def max_mode_long() -> Detector:
    """MAX MODE: 6000 moves humanos retenidos (capacidad x4) + clics."""
    detector = Detector({"confirmations": 1, "maxMode": True, "maxModeEthicsAck": True})
    t = 1000.0
    for index in range(6000):
        # Pseudo-irregular (como un humano): sin periodo corto repetible.
        detector.feed_pointer(100.0 + ((index * 37) % 401) * 1.0, 200.0, t, 0, 0, 1)
        t += 2.0 + (index % 3)
    for index in range(12):
        click_t = 2000.0 + index * 900.0 + (index * 37) % 200
        detector.feed_click(300.0, 200.0, click_t, 0, 0, 1)
        detector.feed_click(300.0, 200.0, click_t + 85.0, 1, 0, 1)
    return detector