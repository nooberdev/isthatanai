# is-that-an-ai — ports nativos

Detección de **agentes de IA vs humanos** para apps nativas, en un port por
lenguaje. Mismo algoritmo, mismos vectores, mismos veredictos: puedes cambiar de
lenguaje sin recalibrar nada.

- **Solo números.** Tiempos, coordenadas, categorías y flags `trusted`. Nunca
  texto, teclas, ventanas, red ni disco.
- **Fail closed.** Sin evidencia suficiente el estado es `measuring`, nunca
  `human`.
- **Casi a prueba de trampas.** Monotonía por buffer, rechazo de NaN/Inf,
  bloqueo pegajoso ante manipulación del reloj, buffers acotados.
- **Compatible con cualquier framework.** Núcleo sin dependencias y, en los
  lenguajes de sistema, una ABI C estable (`spec/include/isthatanai.h`) para enlazar
  desde C, C++, Rust, Go, Python (ctypes), Node (koffi), Unity, Godot, Unreal…

## Estructura

```text
spec/
├── SPEC.md              # algoritmo canónico, constante por constante
├── vectors.json         # valores esperados de los 19 vectores
├── include/isthatanai.h # ABI C común (v1)
├── run-all.ps1          # suite de conformidad de los ports disponibles
└── README.md            # este documento
packages/
├── python/              # referencia de corrección (genera spec/vectors.json)
├── rust/                # crate + staticlib + cdylib + ABI C
├── cpp/                 # C++20 + staticlib/DLL + ABI C
├── zig/                 # Zig + staticlib + ABI C
├── csharp/              # assembly .NET (C# 5 compatible)
├── kotlin/              # jar JVM, API amigable para Java/Android
└── swift/               # paquete SwiftPM + @_cdecl
```

El antiguo adaptador JS de esta carpeta ya no existe como port: la
integración TypeScript vive en la librería principal (`packages/typescript`),
fuera de `spec/run-all.ps1`.

## Matriz de conformidad

Valores idénticos en todos los ports (tolerancia `1e-9` en score, confianza y
riesgos; estado y orden de firmas exactos):

| Vector             | Estado      | Score               | Confianza          | Firma principal                                   |
| ------------------ | ----------- | ------------------- | ------------------ | ------------------------------------------------- |
| `human`            | `human`     | 0.05024937404049376 | 1.0                | —                                                 |
| `bot`              | `ai`        | 0.5820143052143052  | 1.0                | `os-computer-use` 0.5546975546975547              |
| `skydive`          | `ai`        | 0.8787878787878789  | 0.7766666666666667 | `openai-skydive` 1.0, luego `os-computer-use` 1.0 |
| `hostile`          | `measuring` | 0                   | 0                  | — (11 rechazos)                                   |
| `insufficient`     | `measuring` | 0                   | 0                  | —                                                 |
| `touchHuman`       | `human`     | 0.05024937404049376 | 1.0                | — (moves táctiles cuentan)                        |
| `touchBot`         | `ai`        | 0.8615888615888615  | 1.0                | `openai-skydive` 0.9810810810810812               |
| `cliAgent`         | `ai`        | 0.5357142857142857  | 0.6666666666666666 | `llm-text-agent` 0.75 (sin ratón ni teclado)      |
| `gamepadBot`       | `ai`        | 0.7142857142857143  | 0.8333333333333334 | `headless-input-agent` 1.0 (sin interfaz)         |
| `sensorHuman`      | `human`     | 0.04677347183584429 | 0.9                | —                                                 |
| `fastHumanKeys`    | `human`     | 0.17768425567191762 | 1.0                | — (mecanógrafo experto, calibración)              |
| `proGamerButtons`  | `human`     | 0.10836247192900547 | 0.7666666666666667 | — (jugador pro, calibración)                      |
| `slowSwitchHuman`  | `human`     | 0                   | 0.64               | — (escaneo por interruptor ~1 s, calibración)     |
| `pollBotExtreme`   | `ai`        | 0.7142857142857143  | 1.0                | `headless-input-agent` 1.0 (polling 1000 Hz)      |
| `challengeHuman`   | `human`     | 0.08202031293442746 | 0.9666666666666667 | `challenge-evader` 0.16398488145851667 (bajo)     |
| `challengeIgnored` | `human`     | 0.21578947368421053 | 0.7                | `challenge-evader` 0.5 (estímulos sin responder)  |
| `replayAttack`     | `measuring` | 0.5666910153396639  | 1.0                | `replay-attack` 1.0 (forzado, fail-closed)        |
| `maxExactKeys`     | `human`     | 0.05114177093410451 | 1.0                | — (MAX MODE con ack)                              |
| `maxModeLong`      | `human`     | 0                   | 1.0                | — (6000 moves retenidos en MAX MODE)              |

| Port   | Artefacto                                       | Prueba                                                          | Estado                                                      |
| ------ | ----------------------------------------------- | --------------------------------------------------------------- | ----------------------------------------------------------- |
| Python | paquete `isthatanai`                            | `python -m unittest discover -s tests -t . -p "test_*.py"`      | verificado (27 tests)                                       |
| Rust   | rlib, `.lib`, `.dll` + ABI C                    | `cargo test --offline --manifest-path packages/rust/Cargo.toml` | verificado (44 tests + consumidor C)                        |
| C++    | `.lib`, `.dll` + ABI C                          | `clang++ ... packages/cpp/test/conformance.cpp`                 | verificado (conformidad + ABI + consumidor C)               |
| Zig    | `.lib` + ABI C                                  | `zig test packages/zig/src/isthatanai.zig`                      | verificado (33 tests + consumidor C)                        |
| C#     | `IsThatAnAi.dll` (.NET Framework/Unity/moderno) | `csc /target:library ...` + `conformance.exe`                   | verificado (220 aserciones + consumidor)                    |
| Kotlin | `isthatanai.jar` (JVM/Android)                  | `kotlinc` + `java ... MainKt`                                   | verificado (47 tests + consumidor Java)                     |
| Swift  | SwiftPM + `@_cdecl`                             | `swift test`                                                    | verificado con Swift 6.4.4 en Windows (37 XCTest, 0 fallos) |

## El algoritmo en treinta segundos

1. La app entrega eventos numéricos con un reloj monótono: puntero, clic, tecla,
   scroll e input.
2. El detector calcula 16 métricas conductuales: ráfagas de clics, cadencia,
   tiempo de pulsación, saltos de puntero, falta de aproximación, hover,
   densidad, uniformidad de scroll, ritmo exacto de teclado/texto, pegado, texto
   huérfano, holds nulos y proporción de eventos no confiables.
3. Las métricas se agrupan en cinco señales (ratón 0.28, clic 0.30, teclado 0.24,
   scroll 0.10, guardrail 0.08) y se combinan en un score `0..1`.
4. Se calculan firmas de agente: `openai-skydive`, `os-computer-use`,
   `cdp-automation`, `cloud-browser-agent`, `llm-text-agent`.
5. El veredicto requiere evidencia (`confidence >= 0.35`) y 3 evaluaciones
   consecutivas; una firma con riesgo `>= 0.8` puede decidir de inmediato si la
   app activa `decisiveSignatures`.

Detalle exacto: [`SPEC.md`](SPEC.md).

## API común

```text
Detector(config)
  feedPointer(x, y, t, kind, pointerType, trusted)
  feedClick(x, y, t, kind, button, trusted)
  feedKey(t, kind, category, trusted)
  feedScroll(dx, dy, t, trusted, source)
  feedInput(t, inputType, trusted)
  evaluate(now?) -> { state, score, confidence, span, signature, signatureRisk, signatures[] }
  reset()
```

`trusted` se toma de la plataforma (`NSEvent`/`InputEvent.isTrusted`/etc.). Si
no está disponible, pasa `0`: el guardrail subirá el riesgo en vez de fingir
confianza.

## Sin interfaz, sin ratón, sin teclado (v1.1) y calibración humana

Extensión aditiva (los vectores v1.0 no cambian ni un decimal): los
movimientos **táctiles y de pluma** cuentan como movimiento, el scroll de
**documento** alimenta la uniformidad si no hay wheel suficiente, y hay tres
canales nuevos para todo lo demás — `feedButton` (mando, interruptor, pedal),
`feedAxis` (stick, dial, mirada, sensor continuo) y `feedDiscrete` (CLI,
sesión, sensor categórico) — con espejo en la ABI C
(`ist_feed_button/axis/discrete`). Alimentan las señales `discrete`/`analog`
y la firma `headless-input-agent` solo cuando hay datos. En un proceso por
lotes o API sin sesión no hay conducta que medir: el veredicto honesto sigue
siendo `measuring`.

**Calibración con telemetría humana real**, de lento a extremo, fijada en
cuatro perfiles (`fastHumanKeys`, `proGamerButtons`, `slowSwitchHuman`,
`pollBotExtreme`): reacción visual ~200-250 ms; tecleo sostenido ≈150 PPM
(récord) y ráfagas ≈319 PPM, siempre con jitter; pulsación humana 35-140 ms
frente al corte de ≤5 ms de `zeroHold`; pros a 180-400 APM **irregulares**;
escaneo por interruptor a ~1 s/ítem protegido por la guarda `mu > 600` de
`formulaRhythm` (el ritmo lento regular que marca una máquina de asistencia
no puntúa por CV, aunque un metrónomo lento exacto sí se delata por el
término exacto); y polling HID de 1-8 ms exactos en el extremo bot. Regla:
los bots se delatan por **exactitud** o **imposibilidad física**, nunca por
ser simplemente rápidos o lentos.

## Antimanipulación v1.2 y MAX MODE (con ética mínima)

En frontend el atacante controla el código: ningún detector cliente es
imposible de falsificar. La v1.2 sube el coste y deja rastro verificable,
sin tocar ningún score fijado:

- **Huellas de replay por ventana** (32 sucesos cuantizados, FNV-1a):
  reenviar una grabación —aunque se desplace en el tiempo o se llame a
  `reset()`— fuerza `measuring` y firma `replay-attack`.
- **`streamHash()` / `ist_stream_hash`**: cadena de integridad del stream
  para comparar cliente↔servidor y deduplicar sesiones (mismo hash = mismo
  stream).
- **Desafío-respuesta** (`feedChallenge`): estímulos impredecibles que una
  grabación no puede responder; ignorarlos/anticiparlos firma
  `challenge-evader`.
- **MAX MODE** (doble opt-in `maxMode + maxModeEthicsAck`): retención ×4,
  registro de orden de alimentación y captura exacta de teclas/clics
  (`feedKeyExact`/`feedClickExact` con ids opacos, nunca caracteres), a cambio
  de trazas sensibles. Ética mínima no negociable: sin ack explícito no se
  activa (y el intento se audita), **no existe API de contenido** (nada de
  texto/contraseñas/portapapeles), descarte por muestra `sensitive`,
  retención acotada (8192) con `clearMaxTrace()`, y audit log de cada
  activación/exportación/borrado en `debugReport()`.

La defensa que cierra el modelo es **recomputar en servidor**: el cliente
envía eventos numéricos + `streamHash`, el backend recomputa con estos
mismos ports (conformance idéntica) y compara. El veredicto del navegador es
una pista de UX; el vinculante es el del servidor.

## Rendimiento

Peor caso acotado: buffers saturados (4096 moves + 2048 clics retenidos,
`maxAgeMs = 120000`), 100 evaluaciones consecutivas en esta máquina
(Windows, 2026-12-15). Mediana por llamada a `evaluate()`:

| Port                      | Mediana | p95    | Comando                                                                                                                                       |
| ------------------------- | ------- | ------ | --------------------------------------------------------------------------------------------------------------------------------------------- |
| Python (referencia, 3.12) | 4.8 ms  | 6.7 ms | Mismo escenario de saturación (4096 moves + 2048 clics, `maxAgeMs=120000`)                                                                    |
| Rust (release)            | 5.4 ms  | 5.8 ms | `cargo run --release --offline --manifest-path packages/rust/Cargo.toml --example bench`                                                      |
| C++ (clang++ -O2)         | 6.4 ms  | 8.0 ms | `clang++ -std=c++20 -O2 -I packages/cpp/include packages/cpp/src/isthatanai.cpp packages/cpp/bench/bench.cpp -o packages/cpp/bench/bench.exe` |
| Zig (ReleaseFast)         | 7.1 ms  | 9.7 ms | `zig build-exe -O ReleaseFast packages/zig/src/bench.zig`                                                                                     |

Interpretación honesta: con la ventana por defecto (15 s) y ventanas
interactivas típicas (~1000 moves), `evaluate()` queda muy por debajo de
1 ms en los ports compilados. El coste crece con `moves × clics de
navegación` (escaneos de aproximación/hover); es preferible evaluar al ritmo
de eventos (p. ej. cada 250–500 ms o tras ráfagas) que por frame. La
memoria es constante por construcción (4096/2048), así que el tiempo
también está acotado.

## Seguridad

| Defensa                         | Comportamiento                                                                           |
| ------------------------------- | ---------------------------------------------------------------------------------------- |
| Entradas no finitas             | Rechazadas (NaN, ±Inf, tiempos negativos, coordenadas no finitas)                        |
| Enums fuera de rango            | Rechazadas                                                                               |
| Reloj hacia atrás               | `t < lastTime[buffer] - 5 ms` se rechaza; 3 rollbacks bloquean la sesión hasta `reset()` |
| Rechazos dominantes             | `rejected >= 3` y más de la mitad del total ⇒ `integrityFailed`                          |
| `now` anterior al último evento | `integrityFailed`                                                                        |
| Memoria                         | 4096 punteros, 2048 por buffer de eventos; se descarta lo más antiguo                    |
| Config hostil                   | `maxAgeMs` 1000..120000, `confirmations` 1..10, NaN ⇒ defaults                           |
| Evidencia insuficiente          | Nunca `human`; como mucho `measuring`                                                    |

Límite honesto: quien controla el proceso puede falsificar `trusted` y los
tiempos. El port sube el coste del engaño; no sustituye al sandbox del sistema.

## Ejecutar todo

```powershell
powershell -ExecutionPolicy Bypass -File spec/run-all.ps1
```

Compila y ejecuta las pruebas de cada port disponible, incluidos los consumidores
externos (C, Java, C#). Si falta un toolchain (python, cargo/clang, clang++, csc, kotlinc/java, zig o swift), imprime `SKIP` y continúa con el resto sin contar como fallo; solo un fallo real de un toolchain presente se acumula en el resumen y termina con código 1. Termina con
código 0 solo si todo pasa.

## Regenerar los vectores

```powershell
cd packages/python
python -m tools.print_vectors
```

Cualquier cambio de algoritmo empieza en `SPEC.md` y en el port Python; después
se replica y se valida en el resto.
