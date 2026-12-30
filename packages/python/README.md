# is-that-an-ai — Python (referencia)

Port de referencia de [`../../spec/SPEC.md`](../../spec/SPEC.md). Clasifica **entrada humana vs
agente de IA** en apps nativas usando **solo números**: tiempos, coordenadas,
categorías de tecla y flags `trusted`. Nunca lee texto, teclas, ventanas, red ni
disco.

Es la implementación contra la que se validan los demás lenguajes: `spec/vectors.json` (en la carpeta `spec/` del repo)
se genera desde aquí.

## Instalación

Copia la carpeta `isthatanai/` junto a tu app (sin dependencias: solo stdlib).

```text
packages/python/
├── isthatanai/
│   ├── __init__.py
│   └── detector.py
├── tests/
│   ├── profiles.py
│   └── test_conformance.py
└── tools/print_vectors.py
```

## Uso

```python
from isthatanai import Detector

detector = Detector({"confirmations": 3, "maxAgeMs": 15000})

# Puntero: x, y, t (ms monótonos), kind (0 move | 1 enter | 2 leave),
# pointerType (0 mouse | 1 pen | 2 touch | 3 otro), trusted (0/1)
detector.feed_pointer(120.0, 80.0, 0.0, 0, 0, 1)
detector.feed_pointer(140.0, 82.0, 16.0, 0, 0, 1)

# Clic: kind 0 down | 1 up, button 0 principal
detector.feed_click(150.0, 84.0, 120.0, 0, 0, 1)
detector.feed_click(150.0, 84.0, 190.0, 1, 0, 1)

# Teclado: kind 0 down | 1 up, categoría 0..7 (letra, número, espacio,
# borrar, enter, flechas, modificador, otra imprimible)
detector.feed_key(400.0, 0, 0, 1)
detector.feed_key(470.0, 1, 0, 1)

# Scroll: dx, dy, t, trusted, source (0 wheel | 1 documento)
detector.feed_scroll(0.0, 120.0, 600.0, 1, 0)

# Input: t, inputType (0 insertText | 1 paste | 2 drop | 3 IME |
# 4 deleteContentBackward | 5 otro), trusted
detector.feed_input(700.0, 0, 1)

verdict = detector.evaluate()        # o evaluate(now_ms)
print(verdict.state)                  # "measuring" | "human" | "ai"
print(verdict.score, verdict.confidence)
print([(s.id, s.risk) for s in verdict.signatures])
```

`evaluate` es incremental: el estado solo cambia tras `confirmations`
evaluaciones consecutivas (3 por defecto), salvo una firma decisiva con
`decisiveSignatures=True`.

## API

| Método                                               | Descripción                                                                                                      |
| ---------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------- |
| `Detector(config)`                                   | `maxAgeMs` (1000..120000), `confirmations` (1..10), `decisiveSignatures` (bool)                                  |
| `feed_pointer(x, y, t, kind, pointer_type, trusted)` | move / enter / leave                                                                                             |
| `feed_click(x, y, t, kind, button, trusted)`         | down / up                                                                                                        |
| `feed_key(t, kind, category, trusted)`               | solo categoría numérica                                                                                          |
| `feed_scroll(dx, dy, t, trusted, source)`            | wheel / documento                                                                                                |
| `feed_input(t, input_type, trusted)`                 | inserción / pegado                                                                                               |
| `feed_button(t, kind, button, trusted)`              | v1.1: pulsación discreta (mando, interruptor, pedal)                                                             |
| `feed_axis(t, axis, value, trusted)`                 | v1.1: muestra analógica (stick, dial, mirada, sensor)                                                            |
| `feed_discrete(t, category, trusted)`                | v1.1: suceso categórico (CLI, sesión, sensor)                                                                    |
| `evaluate(now=None)`                                 | `Verdict` con `state`, `score`, `confidence`, `span_ms`, `signature`, `signature_risk`, `signatures`, `rejected` |
| `reset()`                                            | limpia buffers, contadores e integridad                                                                          |

Firmas disponibles: `openai-skydive`, `os-computer-use`, `cdp-automation`,
`cloud-browser-agent`, `llm-text-agent`, `headless-input-agent` (v1.1).

## Sin interfaz, sin ratón, sin teclado (v1.1)

La extensión v1.1 es aditiva: los cinco vectores v1.0 no cambian. Sirve para
CLI/TUI, backends con sesiones interactivas, kioscos táctiles, mandos,
interruptores de accesibilidad y sensores. Tres ideas clave:

- Los movimientos **táctiles y de pluma** ya cuentan como movimiento (antes
  solo el ratón), así que una app táctil obtiene las mismas métricas.
- Sin wheel suficiente, el scroll de **documento** alimenta la uniformidad.
- Los canales **button/axis/discrete** alimentan las señales `discrete` y
  `analog` y la firma `headless-input-agent` solo cuando hay datos.

```python
# CLI sin teclado físico: texto que llega solo cada 50 ms -> agente
for i in range(40):
    detector.feed_input(1000.0 + i * 50.0, 0, 1)
verdict = detector.evaluate()
# verdict.state == "ai", firma "llm-text-agent"

# Mando sin interfaz: botones de metrónomo + eje lineal -> agente
for i in range(30):
    detector.feed_button(1000.0 + i * 150.0, 0, 0, 1)
    detector.feed_button(1000.0 + i * 150.0 + 3.0, 1, 0, 1)
for i in range(200):
    detector.feed_axis(1000.0 + i * 16.0, 0, i * 0.01, 1)
```

En un proceso por lotes o una API sin sesión interactiva no hay conducta que
medir: el detector permanece en `measuring`, que es la respuesta honesta.

## Antimanipulación (v1.2) y MAX MODE

En frontend el atacante controla el código: ningún detector cliente es
imposible de falsificar, así que la estrategia es subir el coste y dejar
rastro verificable:

- **Huellas de replay**: reenviar una grabación (aunque se desplace en el
  tiempo o se llame a `reset()`) se detecta por ventanas de 32 sucesos:
  estado `measuring` forzado + firma `replay-attack`.
- **`stream_hash()`**: hash de cadena FNV-1a de todo el stream. El servidor
  lo recomputa y lo compara (integridad en tránsito y dedup entre sesiones).
- **Desafío-respuesta** (`feed_challenge`): estímulos impredecibles que una
  grabación no puede responder; ignorarlos/anticiparlos puntúa
  (`challenge-evader`).
- **Recomputación en servidor (la defensa que cierra el modelo)**: el cliente
  envía los eventos numéricos con su `stream_hash()`; tu backend crea un
  `Detector` por sesión con este mismo port, lo alimenta y compara hash y
  veredicto. El veredicto del navegador es solo UX; el vinculante es el del
  servidor, donde el atacante no controla el código.

**MAX MODE** (`maxMode: true` + `maxModeEthicsAck: true`, ambos obligatorios):
monitoriza todo al detalle — identidad exacta de teclas (`feed_key_exact`,
ids opacos, nunca caracteres) y clics exactos (`feed_click_exact`) — a cambio
de retención ×4 y trazas sensibles. Ética mínima no negociable: sin ack
explícito no se activa (y el intento queda auditado), **no existe API de
contenido** (nada de texto/contraseñas/portapapeles), las muestras marcadas
`sensitive=True` descartan la identidad exacta, la traza es acotada (8192) y
borrable (`clear_max_trace()`), y cada activación/exportación/borrado se
registra en el audit log que trae `debug_report()`. Úsalo para diagnosticar
en tus propias apps con consentimiento; no para vigilancia encubierta.

## Seguridad

- **Solo números.** No hay parámetros ni campos de texto. Las categorías de tecla
  y los tipos de input son enums numéricos.
- **Fail closed.** Sin evidencia suficiente (`confidence < 0.35`) o con integridad
  rota el estado es `measuring`, nunca `human`.
- **Anti-manipulación de reloj.** Cada buffer exige tiempos monótonos
  (`t >= lastTime - 5 ms`). Tres rollbacks bloquean la sesión
  (`integrityFailed`) hasta `reset()`.
- **Rechazo de entradas hostiles.** NaN, infinito, tiempos negativos, coordenadas
  no finitas y enums fuera de rango se descartan. Si los rechazos dominan
  (`rejected >= 3` y más de la mitad del total), la sesión queda bloqueada.
- **Memoria acotada.** Puntero 4096 muestras, resto 2048; se descarta la más
  antigua. Sin crecimiento sin límite.
- **Sin efectos externos.** Sin red, sin disco, sin reloj del sistema, sin
  aleatoriedad: el resultado depende solo de las muestras.
- **Config hostil acotada.** `maxAgeMs` y `confirmations` se recortan a rangos
  seguros; NaN vuelve a los valores por defecto.

Límite conocido: un atacante con control total del proceso puede falsificar
`trusted` y los tiempos. La librería sube el coste del engaño (firmas
conductuales, integridad, fail-closed), no sustituye al sandboxing del sistema.

## Pruebas

```powershell
cd packages/python
python -m unittest discover -s tests -t . -p "test_*.py" -v
```

10 pruebas: conformidad de los 19 vectores registrados en `spec/vectors.json`, confirmaciones, rollback de reloj,
buffers acotados y config hostil.

Regenerar `spec/vectors.json`:

```powershell
cd packages/python
python -m tools.print_vectors
```

## Rendimiento (Python 3.12, referencia no optimizada)

| Escenario                                                  | `evaluate()` |
| ---------------------------------------------------------- | ------------ |
| Perfil humano (960 moves, 24 clics, 40 teclas)             | ~4.9 ms      |
| Buffers llenos (4096 moves + 2048 clics, `maxAgeMs` 120 s) | ~5.1 ms      |

Python es la referencia de corrección, no el objetivo de velocidad. Los ports
compilados (Rust, C++, Zig, Kotlin, C#, Swift) son los indicados para producción.
