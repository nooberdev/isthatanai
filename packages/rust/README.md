# is-that-an-ai native — port Rust

Librería nativa sin dependencias externas (`std` únicamente) que reproduce
exactamente `spec/SPEC.md` y la implementación de referencia
`packages/python/isthatanai/detector.py`. Solo ingiere números: nunca texto,
teclas concretas, títulos de ventana ni rutas. Sin red, sin disco, sin
aleatoriedad y sin reloj del sistema.

## Comandos

Desde la raíz del repositorio:

```powershell
# Tests de conformidad, seguridad y ABI
cargo test --offline --manifest-path packages/rust/Cargo.toml

# Build de release: rlib + staticlib + cdylib
cargo build --release --offline --manifest-path packages/rust/Cargo.toml
```

El build de release genera en `packages/rust/target/release/`:

| Artefacto                               | Tipo                | Uso                                                                                                    |
| --------------------------------------- | ------------------- | ------------------------------------------------------------------------------------------------------ |
| `libisthatanai.rlib`                    | rlib                | Dependencia Rust (`isthatanai = { path = "packages/rust" }`)                                           |
| `isthatanai.lib`                        | staticlib           | Enlazar C/C++/Zig/Swift en Windows (en Linux/macOS: `libisthatanai.a`)                                 |
| `isthatanai.dll` + `isthatanai.dll.lib` | cdylib + import lib | Cargar dinámicamente o enlazar en Windows (en Linux: `libisthatanai.so`; macOS: `libisthatanai.dylib`) |

### Consumidor externo en C (prueba obligatoria)

El programa `packages/rust/test/consumer.c` incluye `spec/include/isthatanai.h`,
construye el perfil `skydive` usando solo las funciones C y valida
`state == IST_STATE_AI`, `signature == "openai-skydive"`, score, confianza,
span, riesgo y el orden de las firmas.

Comando exacto que funciona en este entorno (Windows MSVC + clang 19): la
staticlib de Rust requiere además las librerías del sistema, incluida
`Userenv` para `GetUserProfileDirectoryW`:

```powershell
clang -O2 -I spec/include packages/rust/test/consumer.c `
  packages/rust/target/release/isthatanai.lib `
  -lUser32 -lKernel32 -lAdvapi32 -lWs2_32 -lbcrypt -lntdll -lUserenv `
  -o packages/rust/target/consumer.exe
```

(Ejecutar sin `-lUserenv` falla con `GetUserProfileDirectoryW` sin resolver.)

Alternativa contra la cdylib (el import lib `isthatanai.dll.lib`; copiar
`isthatanai.dll` junto al `.exe` o tenerla en el `PATH`):

```powershell
clang -O2 -I spec/include packages/rust/test/consumer.c `
  packages/rust/target/release/isthatanai.dll.lib `
  -o packages/rust/target/consumer_cdylib.exe
Copy-Item packages/rust/target/release/isthatanai.dll packages/rust/target/isthatanai.dll -Force
& packages/rust/target/consumer.exe
& packages/rust/target/consumer_cdylib.exe
```

Salida esperada del consumidor:

```text
verdict: state=2 score=0.8787878787878789 confidence=0.77666666666666673 span_ms=2630 signature=openai-skydive signature_risk=1 signature_count=2 rejected=0
signatures: total=2 copied=2 first=openai-skydive (risk=1 conf=0.69999999999999996) second=os-computer-use (risk=1 conf=0.69999999999999996)
consumer OK
```

## API Rust

```rust
use isthatanai::{Config, Detector};

let mut detector = Detector::new(Config {
    max_age_ms: 15000.0,
    confirmations: 3.0,
    decisive_signatures: false,
});
detector.feed_pointer(100.0, 200.0, 1000.0, 0, 0, 1); // x, y, t, kind, pointerType, trusted
detector.feed_click(100.0, 200.0, 1050.0, 0, 0, 1);
detector.feed_key(1100.0, 0, 0, 1);
detector.feed_scroll(0.0, 100.0, 1200.0, 1, 0);
detector.feed_input(1300.0, 0, 1);
let verdict = detector.evaluate(None);
detector.reset();
```

Campos de `Verdict`: `state` (`"measuring"`, `"human"` o `"ai"`), `score`,
`confidence`, `span_ms`, `signature`, `signature_risk`, `signatures` y
`rejected`. También existen `get_recent_points()`, `get_recent_clicks()`,
`rejected_count()`, `max_age_ms()`, `confirmations()` y
`decisive_signatures()`.

## Conformidad

Los valores fijados por `spec/vectors.json` se verifican con tolerancia
`1e-9` en score, confianza y riesgos, y comparación exacta de estado y orden
de firmas:

- `human`: `human`, score `0.05024937404049376`, confidence `1.0`, span `11120`, sin firmas.
- `bot`: `ai`, score `0.5820143052143052`, firma principal `os-computer-use` con riesgo `0.5546975546975547`.
- `skydive`: `ai`, score `0.8787878787878789`, confidence `0.7766666666666667`, firmas `openai-skydive` (1.0) y `os-computer-use` (1.0), ambas con confianza `0.7`.
- `hostile`: `measuring`, score `0`, confidence `0`, `rejected = 11`.
- `insufficient`: `measuring`, score `0`, confidence `0`.

## Sin interfaz, sin ratón, sin teclado (v1.1)

Aditivo y retrocompatible (los vectores v1.0 no cambian): movimientos
táctiles/de pluma cuentan como movimiento, hay fallback de scroll `document`
y tres canales nuevos — `feed_button(t, kind, button, trusted)`,
`feed_axis(t, axis, value, trusted)` y `feed_discrete(t, category, trusted)`
— con su espejo en la ABI C (`ist_feed_button/axis/discrete`). Alimentan las
señales `discrete`/`analog` y la firma `headless-input-agent` solo cuando hay
datos. Sirve para CLI/TUI, backends con sesión, kioscos táctiles, mandos,
interruptores y sensores; en batch sin interacción el veredicto sigue siendo
`measuring`, que es lo correcto.

Calibración con telemetría humana real (14 perfiles): reacción visual
~200-250 ms, tecleo récord ~150 PPM sostenido / ~319 PPM en ráfaga, pulsación
humana 35-140 ms frente al corte de 5 ms, pros 180-400 APM irregulares,
escaneo por interruptor ~1 s/ítem protegido por la guarda `mu > 600` en
`formula_rhythm`, y polling HID de 1-8 ms exactos en el extremo bot
(`pollBotExtreme`). Los bots se delatan por exactitud o imposibilidad
física, nunca por velocidad.

## Antimanipulación v1.2 y MAX MODE (ética mínima)

Capas aditivas (los 14 vectores anteriores no cambian):

- **Huella de replay**: ventanas de 32 sucesos cuantizados (FNV-1a) en un
  conjunto FIFO de 1024 que **sobrevive a `reset()`**. Repetir una grabación
  (aunque se desplace en el tiempo) fuerza `measuring` y firma
  `replay-attack` 1.0.
- **`stream_hash()` / `ist_stream_hash`**: cadena FNV-1a de todo el stream
  aceptado. El servidor la recomputa y compara (integridad en tránsito y
  deduplicación entre sesiones: mismo hash = mismo stream).
- **Desafío-respuesta**: `feed_challenge` registra estímulos impredecibles;
  ignorarlos/anticiparlos puntúa `challenge-evader`.
- **MAX MODE** (`max_mode` + `max_mode_ethics_ack`, o `set_max_mode` /
  `ist_set_max_mode` con acknowledge): retención ×4, registro de orden y
  capturas exactas — `feed_key_exact` (ids opacos 0..1023, nunca caracteres)
  y `feed_click_exact` — con marca `sensitive` por muestra para descartar
  identidad en campos sensibles, anillos acotados (8192), borrado con
  `clear_max_trace()` y audit log en `debug_report()` / `ist_debug_report`.
  Sin ack explícito no se activa (y el intento queda auditado). **No hay API
  de contenido**: texto, contraseñas y portapapeles jamás se capturan.

En frontend el cliente es falsificable por definición: el veredicto
vinculante debe recomputarse en servidor con estos mismos ports desde los
eventos numéricos (conformance idéntica) comparando el hash. El veredicto
local es una pista de UX.

## Seguridad

- **Solo números:** la API no acepta texto, teclas concretas, títulos de
  ventana, rutas ni contenido; las categorías son enteros 0..7 / 0..5.
- **Validación por buffer:** cada buffer tiene su propio `lastTime`; se rechaza
  `t < lastTime[buffer] - 5`. Tres rollbacks dejan la sesión en
  `integrityFailed` de forma pegajosa (`sticky`) hasta `reset()`.
- **Entradas inválidas:** se rechazan `NaN`, `±Infinity`, tiempos negativos,
  coordenadas no finitas y enums fuera de rango. `trusted` se normaliza a
  `0`/`1` (0 si es 0; cualquier otro entero -> 1). Los rechazos por enum no
  cuentan como rollback.
- **Integridad de evaluación:** `integrityFailed` si
  `rejected >= 3 && rejected * 2 > accepted + rejected`, o si
  `evaluate(now)` recibe un `now < lastTime - 5`. Un veredicto bloqueado
  devuelve `measuring` con score y confianza 0 y sin firmas.
- **Memoria acotada:** punteros 4096; click/scroll/key/input 2048. Al superar
  la capacidad se descarta la muestra más antigua.
- **Configuración hostil:** `max_age_ms` se acota a 1000..120000 (no finito ->
  15000) y `confirmations` a 1..10 (no finito -> 3). `decisive_signatures` es
  opt-in explícito y solo decide si la firma principal tiene riesgo >= 0.80.
- **Fail closed:** sin muestras o con `confidence < 0.35` el estado es
  `measuring`, nunca `human`. Se necesitan `confirmations` evaluaciones por
  defecto (3) para cambiar de estado.
- **Sin efectos externos:** sin red, sin disco, sin variables de entorno, sin
  reloj del sistema y sin aleatoriedad. El resultado depende solo de las
  muestras. Sin estado global mutable: dos instancias son independientes
  (probado en `tests/conformance.rs` y `tests/abi.rs`).
- **Frontera C segura:** handles nulos devuelven códigos/valores fail-closed,
  ninguna entrada provoca pánico, los buffers de salida son del llamador y los
  ids/versión son cadenas estáticas de solo lectura; nada que el llamador deba
  liberar.

## Integración desde cualquier lenguaje

La ABI C v1 está en `spec/include/isthatanai.h` (`ISTHATANAI_ABI_VERSION = 1`)
y se implementa en `src/abi.rs` con `#[no_mangle] pub extern "C"`. Cada
instancia es un handle opaco `ist_handle *` que envuelve su propio `Detector`
(sin estado global mutable). Funciones exportadas:

`ist_create`, `ist_destroy`, `ist_reset`, `ist_feed_pointer`, `ist_feed_click`,
`ist_feed_key`, `ist_feed_scroll`, `ist_feed_input`, `ist_evaluate`,
`ist_signatures`, `ist_abi_version`, `ist_version`.

Ejemplo C mínimo (el completo está en `packages/rust/test/consumer.c`):

```c
#include <string.h>
#include "isthatanai.h"

ist_config cfg = { 15000.0, 1, 1 }; /* max_age_ms, confirmations, decisive */
ist_handle *h = ist_create(&cfg);
ist_feed_pointer(h, 420.0, 140.0, 176.0, 0, 0, 1);
ist_feed_pointer(h, 120.0, 140.0, 190.0, 0, 0, 1);
ist_feed_click(h, 120.0, 140.0, 200.0, 0, 0, 1);
ist_feed_click(h, 120.0, 140.0, 202.0, 1, 0, 1);

ist_verdict v = ist_evaluate(h, NAN); /* NaN o -inf -> último timestamp */
int ai = (v.state == IST_STATE_AI) &&
         (v.signature != NULL && strcmp(v.signature, "openai-skydive") == 0);

ist_signature sigs[4];
int32_t total = ist_signatures(h, sigs, 4); /* devuelve total disponible */
ist_reset(h);
ist_destroy(h);
```

`ist_signatures` copia hasta `capacity` firmas de la última evaluación
(ordenadas por riesgo descendente, empate por orden de catálogo) y devuelve el
total disponible; con `out == NULL` devuelve solo el total; con handle `NULL`
devuelve `-1`. `ist_evaluate` con handle `NULL` devuelve un veredicto
fail-closed (`measuring`).

Consumidores posibles: C/C++ (`isthatanai.h` + staticlib o cdylib), C# P/Invoke
o `ctypes` de Python, Node con koffi/N-API, Go cgo, Java Panama/Foreign Function
& Memory API, Godot GDExtension, Unreal, Unity, Flutter FFI o cualquier
framework que pueda llamar a una ABI C o enlazar una librería estática/dinámica.

## Archivos

- `packages/rust/Cargo.toml` — paquete `isthatanai`, sin dependencias, crate-type
  `rlib` + `staticlib` + `cdylib`.
- `packages/rust/src/lib.rs` — núcleo `Detector` (conformidad exacta y seguridad).
- `packages/rust/src/abi.rs` — implementación `extern "C"` de `spec/include/isthatanai.h`.
- `packages/rust/tests/conformance.rs` — vectores fijados y pruebas de seguridad
  e independencia de instancias.
- `packages/rust/tests/abi.rs` — pruebas Rust de la ABI C (handles nulos,
  firmas, configuración, instancias independientes).
- `packages/rust/test/consumer.c` — consumidor externo C contra la staticlib.
