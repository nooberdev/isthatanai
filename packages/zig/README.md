# is-that-an-ai native — port Zig

Port nativo en **Zig puro** (solo `std`, cero dependencias de terceros) del
detector `is-that-an-ai`. Reproduce exactamente `spec/SPEC.md`, la
referencia `packages/python/isthatanai/detector.py` y los vectores de
`spec/vectors.json` (tolerancia `1e-9` en score/confianza/riesgos; estados y
orden de firmas exactos).

- **Solo números**: nunca texto, teclas, rutas, ventanas ni contenido.
- **Sin efectos externos**: sin red, disco, variables de entorno, reloj del
  sistema ni aleatoriedad. El resultado depende solo de las muestras.
- **Sin estado global mutable**: cada `Detector`/handle es independiente.
- **Memoria acotada**: 4096 punteros y 2048 elementos para
  click/key/scroll/input/button/axis/discrete/challenge (×4 en MAX MODE: ver
  §v1.2); al superar la capacidad se descarta el más antiguo.
- **Fail closed**: config hostil, integridad rota, baja confianza o ausencia de
  evidencia producen `measuring`, nunca `human`.

## Estructura

```text
packages/zig/
├── src/isthatanai.zig   núcleo idiomático (Detector, Config, Verdict, Signature)
├── src/abi.zig          frontera C exacta de spec/include/isthatanai.h (ABI v1)
├── test/consumer.c      consumidor externo C que enlaza la librería estática
├── build/               artefactos generados (librería, consumer.exe)
└── README.md
```

## Requisitos y build

Requiere Zig 0.17.1 (no se instala nada). En los ejemplos, `$zig` es el
ejecutable de la toolchain:

```powershell
$zig = 'C:\Users\User\AppData\Local\Temp\opencode\toolchains\zig-x86_64-windows-0.17.1\zig.exe'
```

Generar la librería estática desde la raíz del repo:

```powershell
New-Item -ItemType Directory -Force -Path packages\zig\build | Out-Null
& $zig build-lib -O ReleaseFast '-femit-bin=packages\zig\build\isthatanai.lib' packages\zig\src\abi.zig
```

> En PowerShell 5 los argumentos con `=` y extensión deben ir entre comillas
> (`'-femit-bin=packages\zig\build\isthatanai.lib'`); en `cmd.exe` o bash basta
> `-femit-bin=packages\zig\build\isthatanai.lib`. El archivo resultante es un
> archivo estático COFF/ar consumible por `zig cc`, MSVC, MinGW, Rust, Go o
> cualquier enlazador compatible.

## Pruebas

### 1. Conformidad y seguridad internas

```powershell
& $zig test packages\zig\src\isthatanai.zig
```

Incluye 33 tests con `std.testing`:

- Vectores `human`, `bot`, `skydive`, `hostile` e `insufficient`.
- Vectores v1.1 `touchHuman`, `touchBot`, `cliAgent`, `gamepadBot` y
  `sensorHuman`, más rechazo de entradas inválidas y buffers acotados de los
  canales `button`/`axis`/`discrete`.
- Vectores de calibración `fastHumanKeys`, `proGamerButtons`,
  `slowSwitchHuman` y `pollBotExtreme` (rangos humanos reales, ver abajo).
- Vectores v1.2 `challengeHuman`, `challengeIgnored`, `replayAttack`,
  `maxExactKeys` (informe sin la clave sensible 999, `sensitiveOmitted` 8) y
  `maxModeLong` (retención > 4096), más ética MAX (denegación sin ack) y
  replay que sobrevive a `reset()` con `streamHash` reiniciado.
- Confirmaciones (3 por defecto), rollback de reloj, integridad pegajosa hasta
  `reset()`, buffers acotados, clamps de config, modo decisivo opt-in.
- Rechazo de NaN/Inf/tiempos negativos/enums inválidos, normalización de
  `trusted` a 0/1, monotonicidad por buffer, ratio de rechazos, fail closed con
  baja confianza e independencia entre instancias.

### 2. Consumidor externo C

```powershell
& $zig cc -O2 -I spec\include packages\zig\test\consumer.c packages\zig\build\isthatanai.lib -o packages\zig\build\consumer.exe
.\packages\zig\build\consumer.exe
```

Salida esperada:

```text
consumer C OK: skydive state=ai signature=openai-skydive score=0.8787878787878789 confidence=0.7766666666666667
ABI version=1 version=0.1.0
```

El consumidor valida además el contrato de la ABI: handle NULL sin crash,
códigos de retorno, `ist_signatures` con `out == NULL`, capacidad parcial,
orden de firmas, `ist_abi_version() == 1` y `reset()`.

## Uso idiomático desde Zig

```zig
const std = @import("std");
const isthatanai = @import("packages/zig/src/isthatanai.zig");

pub fn main() !void {
    const allocator = std.heap.page_allocator;

    var detector = try isthatanai.Detector.init(allocator, .{
        .max_age_ms = 15000.0,
        .confirmations = 3,
        .decisive_signatures = false,
    });
    defer detector.deinit();

    // Las marcas de tiempo son milisegundos monótonos en f64.
    _ = detector.feedPointer(400.0, 240.0, 1000.0, 0, 0, 1);
    _ = detector.feedClick(100.0, 240.0, 1024.0, 0, 0, 1);
    _ = detector.feedClick(100.0, 240.0, 1026.0, 1, 0, 1);

    // now == null o no finito usa el último timestamp conocido.
    const verdict = detector.evaluate(null);
    std.debug.print("estado={s} score={d:.4} confianza={d:.4} firmas={d}\n", .{
        @tagName(verdict.state),
        verdict.score,
        verdict.confidence,
        verdict.signature_count,
    });
    for (verdict.signatureSlice()) |sig| {
        std.debug.print("  {s} risk={d:.4} confidence={d:.4}\n", .{
            sig.id, sig.risk, sig.confidence,
        });
    }
}
```

Los métodos de ingesta (`feedPointer`, `feedClick`, `feedKey`, `feedScroll`,
`feedInput`, `feedButton`, `feedAxis`, `feedDiscrete`, `feedChallenge`,
`feedKeyExact`, `feedClickExact`) devuelven `bool`:
`true` si la muestra se aceptó, `false` si se
rechazó (invalidación o rollback). `evaluate` devuelve un `Verdict` por valor
con las firmas inline; nunca entra en pánico (si falla una asignación temporal
hace fail closed). `reset()` limpia buffers, contadores e integridad.

## Extensión v1.1: sin interfaz, sin ratón, sin teclado

Aditiva y retrocompatible (SPEC §3.5): los cinco vectores v1.0 no cambian.

- **Canales nuevos** (buffers de 2048 con el allocator de la instancia,
  monotonicidad y rollbacks por buffer, poda y `reset()` como el resto):
  - `feedButton(t, kind, button, trusted)`: pulsación discreta sin ratón
    (mando, interruptor, pedal). `kind` 0 down | 1 up, `button` 0..255.
  - `feedAxis(t, axis, value, trusted)`: muestra analógica (stick, dial,
    sensor continuo). `axis` 0..3, `value` finito.
  - `feedDiscrete(t, category, trusted)`: suceso categórico sin posición
    (comando de CLI, sesión, sensor). `category` 0..15.
  - En la ABI C: `ist_feed_button`, `ist_feed_axis` e `ist_feed_discrete`
    (`callconv(.c)`, mismos códigos de retorno que el resto de `feed*`).
- **`moves` incluye puntero táctil/lápiz**: todo `kind` 0 con
  `pointerType != 3` (ratón, pluma o táctil); el tipo 3 (`other`) se acepta
  pero no alimenta las métricas de movimiento.
- **`scrollUniformity`**: si hay menos de 8 scrolls `wheel`, se usan los
  `document` (p. ej. arrastre táctil); con wheel suficientes manda wheel.
- **Métricas nuevas**: `buttonRhythm`, `buttonHold` (holds consecutivos
  down→up, sin condición de botón), `zeroButtonHold`, `discreteRhythm`,
  `discreteBurst` y `axisUniformity` (diffs por eje).
- **Señales al final del orden**: `discrete` (peso final 0.12) y `analog`
  (0.08). La confianza suma `buttonDowns + discreteEvents + axisSamples/10`;
  los eventos globales (para `untrusted`/`trustedShare`) suman también
  botones y discretos (los ejes no: son muestreo continuo).
- **Firma nueva**: `headless-input-agent` (puerta `(buttonDowns +
  discreteEvents) >= 8`; pesos .30/.25/.25/.20; `minStrong` 2), última en el
  catálogo. `MAX_SIGNATURES` pasa de 5 a 6 (el layout de `ist_signature` no
  cambia) y `signatureConfidence` suma `buttonDowns + discreteEvents`.
- **Vectores v1.1** (`spec/vectors.json`, tolerancia `1e-9`): `touchHuman`
  `human` (0.0502…), `touchBot` `ai`/`openai-skydive` (0.8615…), `cliAgent`
  `ai`/`llm-text-agent` (0.5357…), `gamepadBot` `ai`/`headless-input-agent`
  (0.7142…, riesgo 1.0) y `sensorHuman` `human` (0.0467…, confianza 0.9).

```zig
_ = detector.feedButton(1000.0, 0, 0, 1);   // down
_ = detector.feedButton(1003.0, 1, 0, 1);   // up (hold de 3 ms)
_ = detector.feedAxis(1000.0, 0, 0.25, 1);  // stick / sensor continuo
_ = detector.feedDiscrete(1010.0, 3, 1);    // suceso categórico
```

```c
ist_feed_button(h, 1000.0, 0, 0, 1);        /* down */
ist_feed_axis(h, 1000.0, 0, 0.25, 1);       /* eje 0 */
ist_feed_discrete(h, 1010.0, 3, 1);         /* categoría 3 */
```

### Calibración con telemetría humana real

Los umbrales distinguen por _exactitud_ (jitter ≈ 0) o _imposibilidad física_
(holds ≤ 5 ms, intervalos sostenidos imposibles), nunca por ser simplemente
rápido o lento: cada hardware tiene su velocidad y su jitter, y los cortes
dejan margen sobre el humano más extremo (SPEC §3.5).

| Fenómeno humano            | Rango real                                                         | Margen en los umbrales                                                                                                                                                                        |
| -------------------------- | ------------------------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Reacción visual simple     | ~200-250 ms (auditiva 150-200 ms)                                  | Ninguna acción dirigida aparece < 100 ms tras un estímulo nuevo                                                                                                                               |
| Tecleo sostenido           | ~40-80 PPM típico; récord ≈150 PPM (~80 ms/tecla); ráfaga ≈319 PPM | Siempre con jitter de decenas de ms y holds ≥ 30 ms: `fastHumanKeys` (45-85 ms con jitter, holds 35-65 ms) queda `human` con 0.1777                                                           |
| Duración de pulsación      | clic ~50-140 ms; tecla rápida ~35-70 ms                            | `zeroHold`/`zeroButtonHold` cortan en ≤ 5 ms: margen > 6x sobre el humano más rápido                                                                                                          |
| Acciones por minuto (pros) | ~180-400 APM sostenido (3-7/s), picos > 1000 APM irregulares       | Ni el pico es exacto en ±0.5 ms: el término `exact` no se dispara; `proGamerButtons` (110-190 ms, holds 45-90 ms) queda `human` con 0.1084                                                    |
| Tapping un dedo            | máximo voluntario ~5-7 taps/s                                      | Botones a > 10/s sostenidos ya son sospechosos si además son exactos                                                                                                                          |
| Escaneo por interruptor    | ~1 s/ítem por defecto (útil 0.5-2 s), a ≈0.65x de la reacción      | La guarda `mu > 600` de `formulaRhythm` anula el término CV (el ritmo lo marca la máquina de asistencia); `slowSwitchHuman` (0.8-1.6 s, holds 150-350 ms) queda `human` con score 0.0         |
| Polling HID                | mandos/teclados 125 Hz (8 ms) a 1000 Hz (1 ms) exactos             | La automatización vive en intervalos exactos de 1-16 ms con diffs constantes: `pollBotExtreme` (eje a 1 ms, botones cada 8 ms con hold de 1 ms) sale `ai`/`headless-input-agent` (riesgo 1.0) |

La guarda `mu > 600` solo anula el término por CV de `formulaRhythm`; el
término exacto sigue penalizando metrónomos lentos perfectamente exactos,
y no altera los diez perfiles anteriores (ninguno depende de él: en `human`
los intervalos de clic ~700 ms pierden el término CV, pero `clickRhythm` no
entra en el score y el veredicto/firmas no cambian).

## Extensión v1.2: antimanipulación y MAX MODE ético

Aditiva (SPEC §3.6-3.7, §4.2): sin desafíos ni repeticiones, ningún score,
confianza ni firma anterior cambia. Todo es _evidence_: en cliente el
atacante controla el proceso; el objetivo es que falsificar cueste más que
jugar limpio y que el fraude deje rastro verificable en servidor.

- **Desafío-respuesta**: `feedChallenge(t, category 0..15, trusted)`
  (buffer 2048). La siguiente pulsación (botón/clic/tecla down, en orden
  temporal y sin reutilizar respuestas) dentro de `[t, t+2000]` cuenta como
  respuesta. Con ≥ 4 desafíos: `challengeRisk = clamp(0.5·linear(no
  contestadas, 0.1, 0.6) + 0.3·linear(anticipadas, 0.05, 0.5) +
  0.2·cvComponente)` (anticipadas: RT < 80 ms; cvComponente solo con ≥ 4
  respuestas). Señal `challenge` (peso final 0.10, tras `analog`); la
  confianza suma las respuestas y los desafíos cuentan como eventos
  globales. Firma `challenge-evader` con el riesgo directo (gate ≥ 4).
- **Cuantización canónica**: tuplas `[buffer, campos…, marca]` con
  `round100(v)=floor(v·100+0.5)` y `round1000` análogo; `dt` por buffer
  para la ventana y marca absoluta para la cadena.
- **Hash de cadena**: FNV-1a 64 (offset 14695981039346656037, primo
  1099511628211) sobre i64 little-endian en orden de aceptación.
  `streamHash()` devuelve el estado (offset sin muestras); `reset()` lo
  reinicia. Sirve para detectar replays verbatim y pérdida/inyección en
  tránsito cliente→servidor; no prueba humanidad, prueba continuidad.
- **Huellas de replay**: FNV independiente por ventana de 32 muestras
  aceptadas; al completar se guarda en un conjunto FIFO de 1024. Las
  ventanas con las 32 tuplas idénticas se ignoran (reposo/polling). Si un
  hash se repite: `replaySuspected` → `evaluate` fuerza `measuring`
  (contadores a 0, score/confianza solo forenses) y antepone
  `replay-attack` (1.0/1.0). El conjunto de huellas **sobrevive a
  `reset()`** (también la auditoría); el reset sí reinicia cadena,
  ventana, log, trazas exactas y `replaySuspected`.
- **Firmas**: `SIGNATURE_IDS` crece a 8 (`challenge-evader`,
  `replay-attack`); el layout C no cambia y el consumidor de `skydive`
  (2 firmas) sigue pasando.
- **Vectores v1.2**: `challengeHuman` `human` (0.0820…, firma
  `challenge-evader` 0.1640), `challengeIgnored` (`challenge-evader` 0.5),
  `replayAttack` `measuring` forzado con `replay-attack` 1.0 (score
  forense 0.5667), `maxExactKeys` `human` (informe sin la clave sensible,
  `sensitiveOmitted` 8) y `maxModeLong` `human` 0.0 con retención > 4096.

### MAX MODE (diagnóstico, con garantías éticas mínimas)

Doble opt-in obligatorio: `Config.max_mode && max_mode_ethics_ack` (en la
ABI, `ist_set_max_mode(handle, enabled, acknowledge)`). Sin el
reconocimiento explícito del desarrollador se **deniega** y queda auditado
(`max_mode_denied`); el consentimiento del usuario final es responsabilidad
del host. Sin contenido jamás: no hay API de texto, contraseñas ni
portapapeles; la identidad de tecla es un id opaco (0..1023) que nunca se
decodifica. Si no puedes explicar a tus usuarios qué guarda MAX MODE y
por qué, no lo actives: es para diagnóstico, calibración y apps propias
consentidas, no para vigilancia encubierta.

- **Retención ×4 solo en MAX**: puntero 16384 y resto 8192 (los buffers se
  preasignan a esas capacidades y el cap lógico por instancia depende del
  modo: 4096/2048 normal, 16384/8192 en MAX; activar MAX a mitad conserva
  el historial retenido). El veredicto no cambia salvo por esa retención.
- **Trazas exactas** (anillos de 8192): `feedKeyExact(t, kind, keyId,
  category, trusted, sensitive)` y `feedClickExact(x, y, t, kind, button,
  trusted, sensitive)` alimentan también el buffer numérico normal.
  Solo guardan identidad en MAX y si no son sensibles; lo sensible se
  descarta (queda timing+categoría) y se cuenta en `sensitiveOmitted`.
- **Feed log** (orden de alimentación, máx. 8192) solo en MAX.
  `clearMaxTrace()` vacía trazas exactas y log (la auditoría queda);
  `reset()` también vacía la traza exacta.
- **Auditoría** acotada (1024, FIFO): activación, denegación, exportación
  de informe y borrado, incluida en el propio informe. Nada sale de la
  instancia sin que el host llame a `debugReport()`.
- **`debugReport()`** devuelve el JSON como `[]u8` propiedad del llamador
  (liberar con el allocator del detector). En la ABI, `ist_debug_report`
  genera el informe en un buffer propiedad del handle (libera el anterior
  con el allocator del handle), copia `min(needed, capacity-1)` + NUL y
  devuelve la longitud necesaria (`-1` si el handle es NULL). Incluye:
  `maxMode`, `ethicsAck`, `audit[]`, `exactKeys[]`, `exactClicks[]`,
  `sensitiveOmitted`, `feedLog`, `maxFeedRun`, `quantizedShare4ms`,
  `streamHash`, conteos por buffer, métricas/señales no nulas y desafíos
  con su RT. Fuera de MAX las listas exactas van vacías.

```zig
_ = detector.feedChallenge(1000.0, 2, 1);              // estimulo del host
_ = detector.feedButton(1210.0, 0, 0, 1);              // respuesta (RT 210 ms)
_ = detector.setMaxMode(true, true);                   // MAX con ack (sin ack: denegado)
_ = detector.feedKeyExact(2000.0, 0, 42, 0, 1, false); // id opaco, sin contenido
_ = detector.feedKeyExact(2100.0, 0, 999, 7, 1, true); // sensible: se omite y cuenta
detector.clearMaxTrace();
const hash = detector.streamHash();
const report = try detector.debugReport(); // []u8 JSON; liberar con su allocator
defer detector.allocator.free(report);
std.debug.print("hash={d} bytes_informe={d}\n", .{ hash, report.len });
```

```c
ist_feed_challenge(h, 1000.0, 2, 1);
uint64_t hash = ist_stream_hash(h);              /* 0 si handle NULL */
int32_t ok = ist_set_max_mode(h, 1, 1);          /* 1 si se aplico; sin ack, 0 */
ist_feed_key_exact(h, 2000.0, 0, 42, 0, 1, 0);   /* sensitive=0 */
char buf[4096];
int32_t needed = ist_debug_report(h, buf, sizeof(buf)); /* copia + NUL, devuelve needed */
```

## Uso desde C / C++

Incluir `spec/include/isthatanai.h` (la cabecera es la frontera común) y
enlazar `isthatanai.lib`. Véase `test/consumer.c` como ejemplo completo.

```c
#include "isthatanai.h"

int main(void) {
    ist_config cfg = { 15000.0, 1, 1 }; /* maxAgeMs, confirmations, decisivo */
    ist_handle *h = ist_create(&cfg);
    if (!h) return 1;

    ist_feed_pointer(h, 420.0, 140.0, 176.0, 0, 0, 1); /* move */
    ist_feed_pointer(h, 120.0, 140.0, 190.0, 0, 0, 1); /* move */
    ist_feed_click(h, 120.0, 140.0, 200.0, 0, 0, 1);   /* down */
    ist_feed_click(h, 120.0, 140.0, 202.0, 1, 0, 1);   /* up */

    ist_verdict v = ist_evaluate(h, NAN); /* NAN -> último timestamp */
    if (v.signature) {
        ist_signature sigs[8];
        int32_t n = ist_signatures(h, sigs, 8);
        (void)n;
    }
    ist_destroy(h);
    return 0;
}
```

En C++ la cabecera ya envuelve las declaraciones en `extern "C"`; el enlace es
el mismo:

```powershell
& $zig c++ -O2 -I spec\include app.cpp packages\zig\build\isthatanai.lib -o app.exe
```

## Uso desde Rust

Declarar las funciones `extern "C"` (o generar bindings con `bindgen` sobre
`spec/include/isthatanai.h`) y enlazar la librería estática:

```rust
use std::ffi::c_void;

#[repr(C)]
struct IstConfig { max_age_ms: f64, confirmations: i32, decisive_signatures: i32 }

#[repr(C)]
struct IstVerdict {
    state: i32,
    score: f64,
    confidence: f64,
    span_ms: f64,
    signature: *const std::ffi::c_char,
    signature_risk: f64,
    signature_count: i32,
    rejected: u64,
}

#[link(name = "isthatanai", kind = "static")]
extern "C" {
    fn ist_create(config: *const IstConfig) -> *mut c_void;
    fn ist_feed_key(h: *mut c_void, t: f64, kind: i32, category: i32, trusted: i32) -> i32;
    fn ist_evaluate(h: *mut c_void, now: f64) -> IstVerdict;
    fn ist_destroy(h: *mut c_void);
}

fn main() {
    let cfg = IstConfig { max_age_ms: 15000.0, confirmations: 1, decisive_signatures: 0 };
    unsafe {
        let h = ist_create(&cfg);
        assert!(!h.is_null());
        let _ = ist_feed_key(h, 10.0, 0, 0, 1);
        let v = ist_evaluate(h, f64::NAN);
        println!("state={} score={} rejected={}", v.state, v.score, v.rejected);
        ist_destroy(h);
    }
}
```

Enlazar con `RUSTFLAGS="-L .\packages\zig\build -l static=isthatanai"` (MSVC
requiere además las librerías de runtime que aporta la toolchain; usar
`zig cc`/`zig c++` o el enlazador de Zig evita fricción en Windows).

## Uso desde Go (cgo)

```go
package main

/*
#cgo CFLAGS: -I${SRCDIR}/../../../spec/include
#cgo LDFLAGS: ${SRCDIR}/../../build/isthatanai.lib
#include "isthatanai.h"
*/
import "C"
import "fmt"

func main() {
    h := C.ist_create(nil)
    if h == nil { panic("sin memoria") }
    defer C.ist_destroy(h)

    C.ist_feed_key(h, 10.0, 0, 0, 1)
    v := C.ist_evaluate(h, 10.0) // now válido >= last-5; también se admite NAN
    fmt.Println(int(v.state), float64(v.score), uint64(v.rejected))
}
```

(En Windows, cgo necesita un compilador C en `PATH`; `zig cc` puede usarse como
`CC` o compilar un ejecutable C intermedio.)

## Uso desde Python (ctypes)

Para `ctypes` se necesita una biblioteca compartida. Construirla con Zig:

```powershell
& $zig build-lib -dynamic -O ReleaseFast '-femit-bin=packages\zig\build\isthatanai.dll' packages\zig\src\abi.zig
```

Y cargarla definiendo los structs C:

```python
import ctypes

lib = ctypes.CDLL(r"packages/zig/build/isthatanai.dll")

class IstConfig(ctypes.Structure):
    _fields_ = [
        ("max_age_ms", ctypes.c_double),
        ("confirmations", ctypes.c_int32),
        ("decisive_signatures", ctypes.c_int32),
    ]

class IstVerdict(ctypes.Structure):
    _fields_ = [
        ("state", ctypes.c_int32),
        ("score", ctypes.c_double),
        ("confidence", ctypes.c_double),
        ("span_ms", ctypes.c_double),
        ("signature", ctypes.c_char_p),
        ("signature_risk", ctypes.c_double),
        ("signature_count", ctypes.c_int32),
        ("rejected", ctypes.c_uint64),
    ]

class IstSignature(ctypes.Structure):
    _fields_ = [
        ("id", ctypes.c_char_p),
        ("risk", ctypes.c_double),
        ("confidence", ctypes.c_double),
    ]

lib.ist_create.argtypes = [ctypes.POINTER(IstConfig)]
lib.ist_create.restype = ctypes.c_void_p
lib.ist_feed_key.argtypes = [ctypes.c_void_p, ctypes.c_double,
                             ctypes.c_int32, ctypes.c_int32, ctypes.c_int32]
lib.ist_feed_key.restype = ctypes.c_int32
lib.ist_evaluate.argtypes = [ctypes.c_void_p, ctypes.c_double]
lib.ist_evaluate.restype = IstVerdict
lib.ist_signatures.argtypes = [ctypes.c_void_p, ctypes.POINTER(IstSignature),
                               ctypes.c_int32]
lib.ist_signatures.restype = ctypes.c_int32
lib.ist_destroy.argtypes = [ctypes.c_void_p]
lib.ist_reset.argtypes = [ctypes.c_void_p]
lib.ist_abi_version.restype = ctypes.c_uint32
lib.ist_version.restype = ctypes.c_char_p

cfg = IstConfig(15000.0, 1, 0)
h = lib.ist_create(ctypes.byref(cfg))
assert h
assert lib.ist_feed_key(h, 10.0, 0, 0, 1) == 0
v = lib.ist_evaluate(h, float("nan"))  # NaN -> último timestamp
print(v.state, v.score, v.confidence, v.signature, v.rejected)
print("ABI", lib.ist_abi_version(), lib.ist_version())
lib.ist_destroy(h)
```

No hay memoria que liberar del lado del llamador: los buffers de salida son
propios y los punteros de ids/versión apuntan a memoria estática de la
librería.

## Seguridad

- **Validación de ingesta**: se rechazan NaN/Inf, `t` negativo, coordenadas no
  finitas, enums fuera de rango (`kind`, `pointer_type`, `category`,
  `source`, `input_type`; en v1.1 también `button` 0..255, `axis` 0..3,
  categoría discreta 0..15 y `value` de eje no finito).
  `trusted` se normaliza a
  `0`/`1` (cualquier valor distinto de 0 es confiable).
- **Monotonicidad por buffer**: si `t < lastTime[buffer] - 5` la muestra se
  rechaza y cuenta como rollback. Con 3 rollbacks la sesión queda
  `integrityFailed` de forma pegajosa hasta `reset()`. Los buffers son
  independientes entre sí.
- **Integridad en evaluación**: `rejected >= 3 && rejected * 2 > vistos`
  activa `integrityFailed`; `evaluate(now)` con `now < lastTimeGlobal - 5`
  también. Mientras esté activo el veredicto es `measuring` con score 0,
  confianza 0 y sin firmas.
- **Config acotada**: `max_age_ms` se acota a `1000..120000` (NaN/no finito ->
  `15000`); `confirmations` a `1..10` (NaN/no finito -> `3`; en la ABI,
  `0`/NULL -> `3`). `decisive_signatures` es opt-in explícito; una firma con
  riesgo `>= 0.80` solo decide de inmediato si se activó.
- **Fail closed**: con `confidence < 0.35` o sin evidencia el estado es
  `measuring`; un estado decidido solo cambia cuando el opuesto alcanza
  `confirmations`. Confirmaciones por defecto: 3.
- **Ruta pública sin panics**: la ABI devuelve códigos (`IST_OK`,
  `IST_REJECTED`, `IST_INVALID_HANDLE`) y tolera handle NULL; `ist_create`
  devuelve NULL solo si no hay memoria. Si falla una asignación temporal durante
  `evaluate`, el resultado es `measuring` (fail closed).
- **Antirreplay (v1.2)**: cuantización canónica + FNV-1a de cadena y por
  ventanas de 32; una ventana repetida fuerza `measuring` con firma
  `replay-attack` forense. Las huellas sobreviven a `reset()` acotadas (1024).
- **MAX MODE ético**: doble opt-in (sin ack se deniega y audita), sin APIs de
  contenido, descarte por muestra sensible contado, trazas acotadas (8192) y
  audit log (1024) en el informe. Trata la traza MAX como dato personal:
  minimización, consentimiento del host y plazos; diagnóstico, no vigilancia.
- **Aislamiento**: sin variables globales mutables; dos instancias simultáneas
  son independientes y producen resultados idénticos. Un handle no debe usarse
  simultáneamente desde varios hilos sin sincronización externa.

## Límites conocidos

- La ingesta solo entiende números y categorías; el host debe mapear sus
  eventos reales a las categorías de `spec/SPEC.md`. No hay hooks del sistema
  operativo ni lectura de texto/teclado/ventanas.
- Los buffers son acotados (4096/2048) y `evaluate` descarta lo anterior a
  `max(now, lastTime) - maxAgeMs`: el historial más antiguo no se conserva.
- `evaluate` no es una función pura: poda buffers y avanza los contadores de
  confirmación/estado; el veredicto forma parte de una máquina de estados.
  `reset()` reinicia todo salvo la configuración.
- `ist_signatures` devuelve las firmas de la última `ist_evaluate` del handle;
  antes de evaluar (o tras `reset`) el total es 0.
- La ABI es la v1 (`ISTHATANAI_ABI_VERSION == 1`, `ist_version() == "0.1.0"`).
  Los ids de firma y la versión son cadenas estáticas de solo lectura.
- La conformidad se verifica sobre los perfiles deterministas de
  `spec/vectors.json` con tolerancia `1e-9`; no sustituye una validación de
  producto con datos reales.
