# is-that-an-ai native — port Swift

Paquete SwiftPM **sin dependencias externas** (solo la biblioteca estándar de
Swift; no necesita Foundation) que reproduce exactamente el núcleo canónico de
`spec/SPEC.md` y la referencia de `packages/python/isthatanai/detector.py`.
Incluye la ABI C común de `spec/include/isthatanai.h` (versión 1) mediante
`@_cdecl`.

## Requisitos

- Swift 5.9 o superior (Xcode 15+ en Apple; toolchain oficial en Linux).
- Verificado con **Swift 6.4.4 en Windows** (2026-12-15): `swift build` y
  `swift test` en verde (37 XCTest, 0 fallos). En Windows sin Visual Studio
  puede hacer falta el shim `link.exe` (lld-link) y enlazar el SDK de Windows
  del toolchain; `spec/run-all.ps1` lo automatiza.
- No hay dependencias de terceros, frameworks de UI ni acceso a red/disco/reloj.

## Compilar y probar

Desde `packages/swift`:

```bash
swift build
swift test
swift build -c release
```

Los tests de conformidad (`Tests/IsThatAnAITests/ConformanceTests.swift`)
verifican los diecinueve perfiles de `spec/vectors.json` con tolerancia `1e-9`:

| Perfil             | Estado      | Score               | Confianza          | Firma principal                                        |
| ------------------ | ----------- | ------------------- | ------------------ | ------------------------------------------------------ |
| `human`            | `human`     | 0.05024937404049376 | 1.0                | —                                                      |
| `bot`              | `ai`        | 0.5820143052143052  | 1.0                | `os-computer-use` (0.5546975546975547)                 |
| `skydive`          | `ai`        | 0.8787878787878789  | 0.7766666666666667 | `openai-skydive` (1.0) y luego `os-computer-use` (1.0) |
| `hostile`          | `measuring` | 0.0                 | 0.0                | — (`rejected = 11`)                                    |
| `insufficient`     | `measuring` | 0.0                 | 0.0                | —                                                      |
| `touchHuman`       | `human`     | 0.05024937404049376 | 1.0                | —                                                      |
| `touchBot`         | `ai`        | 0.8615888615888615  | 1.0                | `openai-skydive` (0.9810810810810812)                  |
| `cliAgent`         | `ai`        | 0.5357142857142857  | 0.6666666666666666 | `llm-text-agent` (0.75)                                |
| `gamepadBot`       | `ai`        | 0.7142857142857143  | 0.8333333333333334 | `headless-input-agent` (1.0)                           |
| `sensorHuman`      | `human`     | 0.04677347183584429 | 0.9                | —                                                      |
| `fastHumanKeys`    | `human`     | 0.17768425567191762 | 1.0                | —                                                      |
| `proGamerButtons`  | `human`     | 0.10836247192900547 | 0.7666666666666667 | —                                                      |
| `slowSwitchHuman`  | `human`     | 0.0                 | 0.64               | —                                                      |
| `pollBotExtreme`   | `ai`        | 0.7142857142857143  | 1.0                | `headless-input-agent` (1.0)                           |
| `challengeHuman`   | `human`     | 0.08202031293442746 | 0.9666666666666667 | `challenge-evader` (0.16398488145851667)               |
| `challengeIgnored` | `human`     | 0.21578947368421053 | 0.7                | `challenge-evader` (0.5)                               |
| `replayAttack`     | `measuring` | 0.5666910153396639  | 1.0                | `replay-attack` (1.0)                                  |
| `maxExactKeys`     | `human`     | 0.05114177093410451 | 1.0                | —                                                      |
| `maxModeLong`      | `human`     | 0.0                 | 1.0                | —                                                      |

También cubren seguridad: NaN/Inf/tiempos negativos, enums inválidos,
normalización de `trusted`, rollbacks por buffer, `integrityFailed` pegajoso,
límites de buffers (4096 punteros / 2048 eventos, incluidos button/axis/discrete), configuración hostil acotada,
fail-closed por baja evidencia, confirmaciones, opt-in de firmas decisivas,
independencia entre instancias y la ABI C.

## API Swift

```swift
import IsThatAnAI

let detector = Detector(config: Config(
    maxAgeMs: 15000,          // 1000..120000; NaN/Inf -> 15000
    confirmations: 3,         // 1..10; NaN/Inf -> 3
    decisiveSignatures: false // opt-in para decidir por firma >= 0.80
))

detector.feedPointer(x: 100, y: 200, t: 1000, kind: 0, pointerType: 0, trusted: 1)
detector.feedClick(x: 100, y: 200, t: 1010, kind: 0, button: 0, trusted: 1)
detector.feedKey(t: 1050, kind: 0, category: 0, trusted: 1)
detector.feedScroll(dx: 0, dy: 100, t: 1100, trusted: 1, source: 0)
detector.feedInput(t: 1150, inputType: 0, trusted: 1)
detector.feedButton(t: 1200, kind: 0, button: 0, trusted: 1)    // v1.1
detector.feedAxis(t: 1210, axis: 0, value: 0.25, trusted: 1)    // v1.1
detector.feedDiscrete(t: 1220, category: 3, trusted: 1)         // v1.1

let verdict = detector.evaluate()      // o evaluate(now: ahora)
// verdict.state: .measuring | .human | .ai
// verdict.score, verdict.confidence, verdict.spanMs
// verdict.signature, verdict.signatureRisk, verdict.signatures
detector.reset()
let rechazadas = detector.rejectedCount()
```

- `feed*` devuelve `Bool` (`true` aceptada, `false` rechazada) y nunca lanza
  excepciones ni entra en pánico por datos inválidos.
- `evaluate(now:)` con `nil`, NaN o infinito usa el último timestamp conocido.
- Todo el estado vive en la instancia `Detector`; no hay estado global mutable ni
  singletons. Dos instancias simultáneas son independientes.

## Extensión v1.1 — sin interfaz, sin ratón, sin teclado

Aditiva y retrocompatible: los cinco vectores v1.0 no cambian. La redefinición
de `moves` incluye ratón, pluma y táctil (`pointerType` 0|1|2;` other`=3 no alimenta métricas de movimiento),
y `scrollUniformity` usa los scrolls `document` si hay menos de 8 `wheel`.

Canales nuevos (buffers de 2048, misma validación por buffer, rollbacks pegajosos,
poda por antigüedad y `reset()`):

- `feedButton(t:kind:button:trusted:)` — pulsaciones discretas (`kind` 0 down | 1 up, `button` 0..255): mando, interruptor, pedal.
- `feedAxis(t:axis:value:trusted:)` — muestras analógicas (`axis` 0..3, `value` finito): stick, dial, mirada, sensor continuo.
- `feedDiscrete(t:category:trusted:)` — sucesos categóricos (`category` 0..15): comandos de CLI, sesión, sensor discreto.

| App                    | Qué alimentar                                                                  |
| ---------------------- | ------------------------------------------------------------------------------ |
| CLI / TUI interactiva  | `feedKey` + `feedInput` (ritmo de tecleo/pegado); `feedDiscrete` para comandos |
| Backend con sesión     | telemetría numérica del cliente por sesión, o sucesos de la propia sesión      |
| Táctil / lápiz         | `feedPointer` con `pointerType` 1                                              | 2 + `feedClick` |
| Mando / interruptores  | `feedButton` + `feedAxis`                                                      |
| Sensores discretos     | `feedDiscrete` (+ `feedAxis` si son continuos)                                 |
| Batch / API sin sesión | nada que medir: el detector permanece en `measuring` (correcto)                |

Métricas nuevas: `buttonRhythm`, `buttonHold`, `zeroButtonHold`, `discreteRhythm`,
`discreteBurst`, `axisUniformity` (señales `discrete` 0.12 / `analog` 0.08 al final;
confianza += `buttonDowns + discreteEvents + axisSamples/10`). Firma nueva, última del catálogo:
`headless-input-agent` (compuerta `buttonDowns + discreteEvents >= 8`). En la ABI C:
`ist_feed_button`, `ist_feed_axis`, `ist_feed_discrete` con los mismos códigos de retorno.

Ejemplo (el adaptador vive en la app, no en la librería; la librería no importa SwiftUI):

```swift
import IsThatAnAI

// --- SwiftUI (app): un arrastre táctil alimenta moves de tipo 2 ---
struct PadView: View {
    @State private var detector = Detector(config: Config(confirmations: 1))
    @State private var verdict: Verdict? = nil

    var body: some View {
        Color.clear
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let nowMs = performanceNowMs() // reloj monotónico de la app
                        detector.feedPointer(
                            x: Double(value.location.x), y: Double(value.location.y),
                            t: nowMs, kind: 0, pointerType: 2, trusted: 1 // táctil
                        )
                    }
                    .onEnded { _ in
                        verdict = detector.evaluate()
                    }
            )
    }
}

// --- Mando / interruptores / sensores (sin interfaz) ---
let headless = Detector(config: Config(confirmations: 1))
headless.feedButton(t: 1000, kind: 0, button: 0, trusted: 1)  // down
headless.feedButton(t: 1003, kind: 1, button: 0, trusted: 1)  // up
headless.feedAxis(t: 1016, axis: 0, value: 0.42, trusted: 1)   // stick/sensor
headless.feedDiscrete(t: 1100, category: 3, trusted: 1)       // suceso de sesión
let headlessVerdict = headless.evaluate()
// headlessVerdict.signature puede ser "headless-input-agent"
```

### Calibración con telemetría humana real

Cada hardware tiene su velocidad y su jitter, y los umbrales dejan margen: los
bots se delatan por _exactitud_ (jitter ≈ 0) o por _imposibilidad física_
(holds ≤5 ms, intervalos <50 ms sostenidos), nunca por ser simplemente rápidos
o simplemente lentos. Rangos humanos publicados, de lento a extremo:

| Fenómeno humano                          | Rango real                                                                        | Implicación en los umbrales                                                                                                                                                                                            |
| ---------------------------------------- | --------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Reacción visual simple                   | ~200-250 ms (media ≈231 ms; auditiva 150-200 ms)                                  | Ninguna acción dirigida aparece <100 ms tras un estímulo nuevo                                                                                                                                                         |
| Tecleo sostenido                         | ~40-80 PPM típico; récord sostenido ≈150 PPM (~80 ms/tecla); ráfaga 15 s ≈319 PPM | Incluso el récord trae jitter de decenas de ms y holds ≥30 ms: el perfil `fastHumanKeys` debe quedar < 0.22 (`human`)                                                                                                  |
| Duración de pulsación (clic/tecla/botón) | clic de ratón ~50-140 ms; tecla rápida ~35-70 ms                                  | `zeroHold`/`zeroButtonHold` cortan en ≤5 ms: margen >6× sobre el humano más rápido                                                                                                                                     |
| Acciones por minuto (pros)               | ~180-400 APM sostenido (3-7/s), picos >1000 APM esporádicos e irregulares         | Ni el pico es exacto en ±0.5 ms: el término `exact` de `formulaRhythm` no se dispara con humanos (`proGamerButtons` → `human`)                                                                                         |
| Tapping un dedo                          | máximo voluntario ~5-7 taps/s                                                     | Botones a >10/s sostenidos ya son sospechosos si además son exactos                                                                                                                                                    |
| Escaneo por interruptor                  | ~1 s por ítem por defecto (rango útil 0.5-2 s), tasa ≈0.65× reacción              | La guarda `mu > 600` de `formulaRhythm` pone el término CV = 0 a ritmo lento (el ritmo lo marca la máquina de asistencia, no un bot); el término exacto se mantiene. Así, `slowSwitchHuman` sale `human` con score 0.0 |
| Polling HID                              | mandos/teclados: 125 Hz (8 ms) a 1000 Hz (1 ms) exactos                           | La automatización vive en intervalos exactos de 1-16 ms con diffs constantes: `pollBotExtreme` debe salir `ai` con `headless-input-agent`                                                                              |

Por qué hay margen: los cortes quedan muy por fuera del rango humano extremo
(≤5 ms frente a holds ≥30-35 ms incluso en tecleo récord; exactitud ±0.5 ms
frente a jitter motor de decenas de ms; 600 ms de media frente al escaneo de
~1 s/ítem), de modo que ser rápido (profesional o mecanógrafo) o lento
(interruptor de asistencia) no puntúa: solo puntúan la precisión de metrónomo
o lo físicamente imposible. Los cuatro perfiles de calibración fijan esos
extremos en la suite: `fastHumanKeys`, `proGamerButtons`,
`slowSwitchHuman` y `pollBotExtreme`.

### Extensión v1.2 — antimanipulación y MAX MODE

Aditiva: sin desafíos ni repeticiones, ningún score/confianza/firma v1.1 cambia.
Todo esto es _evidence_, no magia: en cliente el atacante controla el proceso;
la defensa que cierra el modelo es el servidor recomputando el veredicto y
comparando el `streamHash` (el veredicto del cliente es solo una pista de UX).

- **Desafío-respuesta:** `feedChallenge(t:category:trusted:)` (buffer 2048). La siguiente
  pulsación (botón/clic/tecla down, en orden temporal, sin reutilizar respuestas)
  en `[t, t+2000]` cuenta como respuesta. Con ≥4 desafíos, la señal `challenge` (peso 0.10
  tras `analog`) es `challengeRisk` (sin responder / anticipadas <80 ms / CV de RT)
  y la firma `challenge-evader` lleva ese riesgo directo. La confianza suma las respuestas
  y los desafíos cuentan como eventos globales.
- **Replay:** cada muestra aceptada se cuantiza de forma canónica
  (`floor(v*100+0.5)`, ejes `floor(v*1000+0.5)`, `dt` por buffer para la ventana).
  Un FNV-1a independiente reinicia cada 32 muestras; al completarla guarda su hash
  en un conjunto FIFO de 1024 (las ventanas con las 32 tuplas idénticas se ignoran).
  Si un hash se repite, `replaySuspected`: `evaluate` fuerza ``measuring`(contadores a 0,
  score/confianza solo como forense) y antepone la firma`replay-attack`(1.0/1.0). El
  conjunto **sobrevive a`reset()`** (un reset no borra la memoria de repetición),
  acotado a 1024 huellas.
- **Hash de cadena:** FNV-1a 64 sobre las tuplas cuantizadas con marca absoluta,
  en orden de aceptación. `streamHash()` devuelve el estado (offset FNV sin muestras);
  `reset()` reinicia la cadena. Prueba continuidad e identidad del stream, no humanidad.

**MAX MODE (diagnóstico, con garantías éticas mínimas):** retención ×4 por instancia
(puntero 16384, resto 8192), registro de orden de alimentación (`feedLog`, cap. 8192, solo en MAX)
y `debugReport() -> String` (JSON con las mismas claves que la referencia: `maxMode`,
`ethicsAck`, `streamHash`, `replaySuspected`, `fingerprints`, `feedLog`, `maxFeedRun`,
`quantizedShare4ms`, `sensitiveOmitted`, `buffers`, `metrics`, `signals`,
`challenges[{t,rt}]`, `audit`, `exactKeys[{t,kind,key}]`, `exactClicks[{x,y,t,kind,button}]`).
En la ABI C: `ist_feed_challenge`, `ist_stream_hash`, `ist_set_max_mode`,
`ist_feed_key_exact`, `ist_feed_click_exact`, `ist_debug_report` (buffer propio del handle, devuelve la longitud necesaria).

```swift
let d = Detector(config: Config(confirmations: 1))
d.feedChallenge(t: 1000, category: 0, trusted: 1)   // estímulo del host
d.feedButton(t: 1210, kind: 0, button: 0, trusted: 1) // respuesta en 210 ms
let hash = d.streamHash() // FNV-1a para comparar cliente/servidor

// MAX MODE: doble opt-in obligatorio; sin ack no se activa y queda auditado.
let max = Detector(config: Config(maxMode: true, maxModeEthicsAck: true))
max.feedKeyExact(t: 1000, kind: 0, keyId: 42, category: 0, trusted: 1)
max.feedKeyExact(t: 1100, kind: 0, keyId: 999, category: 7, trusted: 1, sensitive: true) // se omite
let report = max.debugReport() // JSON; contiene la clave 42, nunca la 999
```

**Ética mínima de MAX MODE (no negociable):**

1. **Doble opt-in:** `maxMode && maxModeEthicsAck`. `setMaxMode(enabled:ack:)` sin ack devuelve
   `false`, no activa nada y audita `max_mode_denied`. El reconocimiento es del desarrollador;
   el consentimiento del usuario final es responsabilidad del host.
2. **Sin contenido, jamás:** no hay API que capture texto tecleado, contraseñas, portapapeles
   ni contenido de inputs. La identidad de tecla es un entero opaco (0..1023) que la librería
   nunca decodifica a caracteres.
3. **Marca sensible por muestra:** `sensitive: true` en `feedKeyExact`/`feedClickExact` descarta la
   identidad exacta (solo queda timing y categoría) — p. ej. campos de contraseña. Cada descarte
   cuenta en `sensitiveOmitted` del informe.
4. **Retención acotada y borrado:** anillos exactos de 8192, `feedLog` de 8192 y auditoría de 1024.
   `clearMaxTrace()` vacía trazas exactas y log (audita `trace_cleared`); `reset()` también vacía la traza. Nada
   sale de la instancia sin que el host llame a `debugReport()` (sin red ni disco).
5. **Auditoría interna:** activación, denegación, exportación y borrado quedan en el audit log, incluido en el informe.
6. En MAX MODE la traza es un dato personal potencial: trátala como tal (minimización, consentimiento,
   plazos). Está pensada para diagnóstico y apps propias consentidas, no para vigilancia encubierta.
   Si no puedes explicar qué guarda y por qué, no lo actives.
## Integración en iOS / macOS / visionOS

Añade el paquete local como dependencia SwiftPM (o copia `packages/swift` al repo) y
enlaza el producto `IsThatAnAI`:

```swift
// Package.swift del consumidor
.package(path: "../isthatanai/packages/swift"),
// en el target:
.product(name: "IsThatAnAI", package: "IsThatAnAI")
```

El detector no importa SwiftUI, UIKit, AppKit ni ningún framework: los
adaptadores de captura de eventos (gestos, teclado, scroll) son responsabilidad
de la app, que solo debe pasar números y timestamps monótonos en milisegundos.
En Xcode también puedes arrastrar la carpeta `packages/swift` como _Local Package_.
La API usa solo la biblioteca estándar, por lo que funciona igual en iOS, macOS,
visionOS, tvOS/watchOS y Linux sin cambios.

## Integración desde C / C++ / Rust / Go (ABI C v1)

La cabecera pública es `Sources/CIsThatAnAI/include/isthatanai.h` (hay una
copia idéntica en `packages/swift/include/isthatanai.h`), copia exacta de
`spec/include/isthatanai.h`. El paquete expone:

- `IsThatAnAI` (producto de librería SwiftPM),
- `IsThatAnAIStatic` (librería estática),
- `IsThatAnAIDynamic` (librería dinámica).

```bash
cd packages/swift
swift build -c release
# Según la plataforma, en .build/release/ se generan los artefactos
# (libIsThatAnAI.a / libIsThatAnAI.so / libIsThatAnAI.dylib o el .xcframework
# que produzcas con swift build / xcodebuild).
```

Uso mínimo desde C (enlazando la librería estática o dinámica y añadiendo
`spec/include` al include path):

```c
#include "isthatanai.h"
#include <stdio.h>

int main(void) {
  ist_config cfg = {15000.0, 3, 0}; /* 0 confirmaciones => 3 */
  ist_handle *h = ist_create(&cfg); /* NULL usa valores por defecto */
  if (!h) return 1;

  ist_feed_pointer(h, 100, 200, 1000, 0, 0, 1);
  ist_feed_click(h, 100, 200, 1010, 0, 0, 1);

  ist_verdict v = ist_evaluate(h, 0.0); /* now no finito -> último timestamp */
  printf("state=%d score=%.6f rejected=%llu\n",
         v.state, v.score, (unsigned long long)v.rejected);

  ist_signature sigs[4];
  int total = ist_signatures(h, sigs, 4);
  printf("signatures=%d\n", total);

  ist_reset(h);
  ist_destroy(h);
  return 0;
}
```

Reglas de la ABI:

- Handle opaco; cada instancia es independiente. `ist_create` devuelve `NULL`
  solo si no hay memoria.
- `ist_feed_*` devuelve `IST_OK` (0), `IST_REJECTED` (1) o
  `IST_INVALID_HANDLE` (2) si el handle es `NULL`.
- `ist_evaluate(NULL, now)` devuelve un veredicto fail-closed (`measuring`, ceros).
- `ist_signatures` copia hasta `capacity` firmas de la última evaluación en un
  buffer del llamador y devuelve el total disponible (o `-1` si el handle es
  `NULL`). La librería nunca asigna memoria que el llamador deba liberar.
- Los punteros `id` y `ist_version()` apuntan a memoria estática de solo
  lectura válida durante toda la vida del proceso.
- `ist_abi_version()` devuelve `1`; `ist_version()` devuelve `"0.1.0"`.
- Una instancia puede usarse desde cualquier hilo, pero no simultáneamente desde
  varios sin sincronización externa (no hay locks internos).

En Rust, Go, C#, Python (ctypes), Node (koffi) o cualquier lenguaje con FFI se
declara la misma cabecera C y se enlaza el artefacto estático o dinámico; los
tipos son solo primitivos (`double`, `int32_t`, `uint64_t`, punteros opacos).

## Seguridad y límites

- **Solo números**: nunca se leen valores de teclas, texto, rutas, ventanas ni
  contenido; las categorías son enteros 0..7 / 0..5.
- **Sin efectos externos**: ni red, ni disco, ni variables de entorno, ni reloj
  del sistema, ni aleatoriedad. `evaluate` solo usa el `now` que pase la app o
  el último timestamp conocido.
- **Validación de frontera**: se rechazan NaN, infinitos, `t < 0`, coordenadas no
  finitas, enums fuera de rango y `t < lastTime[buffer] - 5` (rollback). Las
  entradas inválidas incrementan `rejected` y nunca lanzan excepciones.
- **Integridad**: 3 rollbacks en un buffer marcan `integrityFailed` de forma
  pegajosa hasta `reset()`; también se marca si en `evaluate` hay
  `rejected >= 3 && rejected * 2 > accepted + rejected` o si
  `now < lastTimeGlobal - 5`. Mientras tanto el veredicto es `measuring` con
  score y confianza 0 y sin firmas.
- **Memoria acotada**: 4096 muestras de puntero y 2048 de cada uno de
  click/key/scroll/input/button/axis/discrete/challenge (×4 en MAX MODE: 16384/8192); al superar la capacidad se descarta la más antigua.
- **Configuración hostil**: `maxAgeMs` se acota a 1000..120000 (NaN/Inf ->
  15000) y `confirmations` a 1..10 (NaN/Inf -> 3; en la ABI C `0` usa el valor
  por defecto 3). Nada de esto puede desactivar el fail-closed.
- **Fail closed**: con confianza `< 0.35` o sin evidencia el estado es siempre
  `measuring`, nunca `human`. Se necesitan 3 confirmaciones por defecto (o las
  configuradas) para pasar a `human`/`ai`; el modo decisivo por firma
  (`risk >= 0.80`) requiere `decisiveSignatures: true`.
- **Privacidad**: la librería no persiste datos ni identifica usuarios; los
  buffers contienen únicamente timestamps, coordenadas y categorías numéricas.
