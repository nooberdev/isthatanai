# is-that-an-ai native — port C++20

Implementación nativa en C++20 de `spec/SPEC.md`, sin dependencias externas.
Reproduce exactamente la referencia de `packages/python/isthatanai/detector.py`:
mismos scores, confianza, riesgos, estados, orden de firmas y contadores.

- Solo números: nunca texto, teclas, ventanas ni contenido.
- Sin red, disco, variables de entorno, reloj del sistema ni aleatoriedad.
- Memoria acotada (buffers con tope y descarte del más antiguo).
- Fail closed: sin evidencia suficiente el estado es `measuring`, nunca `human`.
- API C++ idiomática + ABI C común (`ISTHATANAI_ABI_VERSION = 1`) para enlazar
  desde C, Rust, Go, Python, Godot, Unreal o cualquier framework.

## Estructura

```text
packages/cpp/
├── include/
│   ├── isthatanai.hpp      API C++20 (Detector, State, Signature, Verdict, Config)
│   └── isthatanai_c.h      cabecera de conveniencia que reexporta la ABI común
├── src/
│   ├── isthatanai.cpp      implementación del detector
│   └── capi.cpp            implementación de la ABI C (spec/include/isthatanai.h)
├── test/
│   ├── conformance.cpp     conformidad con vectores + pruebas de seguridad
│   ├── capi_test.cpp       ABI C: instancias simultáneas y rechazos seguros
│   └── consumer.c          consumidor externo en C puro (perfil skydive)
├── CMakeLists.txt          librería estática + compartida + tests
└── README.md
```

La cabecera canónica de la ABI C es `spec/include/isthatanai.h`;
`packages/cpp/include/isthatanai_c.h` solo la incluye con ruta relativa para no
duplicar definiciones. También se puede usar directamente
`#include <isthatanai.h>` con `-I spec/include`.

## Compilación y pruebas

Desde la raíz del repositorio:

### 1. Conformidad C++ (comando directo exacto)

```powershell
clang++ -std=c++20 -O2 -Wall -Wextra -I packages/cpp/include packages/cpp/src/isthatanai.cpp packages/cpp/test/conformance.cpp -o packages/cpp/conformance.exe
.\packages\cpp\conformance.exe
```

En Linux/macOS: `./packages/cpp/conformance.exe`.

### 2. Verificación de sintaxis de la librería

```powershell
clang++ -std=c++20 -O2 -fsyntax-only -I packages/cpp/include packages/cpp/src/isthatanai.cpp
```

### 3. Librería estática y compartida + todos los tests (CMake)

```powershell
cmake -S packages/cpp -B packages/cpp/build -G Ninja -DCMAKE_C_COMPILER=clang -DCMAKE_CXX_COMPILER=clang++ -DCMAKE_BUILD_TYPE=Release
cmake --build packages/cpp/build --config Release
ctest --test-dir packages/cpp/build --output-on-failure
```

Artefactos generados en `packages/cpp/build`:

| Plataforma           | Estática                 | Compartida                                        |
| -------------------- | ------------------------ | ------------------------------------------------- |
| Windows (clang/MSVC) | `isthatanai_static.lib`  | `isthatanai.dll` + `isthatanai.lib` (importación) |
| Linux                | `libisthatanai_static.a` | `libisthatanai.so`                                |
| macOS                | `libisthatanai_static.a` | `libisthatanai.dylib`                             |

### 4. Consumidor externo en C puro

```powershell
clang -O2 -I spec/include packages/cpp/test/consumer.c packages/cpp/build/isthatanai_static.lib -o packages/cpp/consumer.exe
.\packages\cpp\consumer.exe
```

En Linux/macOS, enlazar `packages/cpp/build/libisthatanai_static.a`.

El consumidor construye el perfil `skydive` usando solo la ABI C y valida
`IST_STATE_AI`, `openai-skydive`, riesgo `1.0`, score `0.8787878787878789`,
confianza `0.7766666666666667`, span `2630` y las dos firmas en orden.

### 5. Test C++ de la ABI C (si se compila a mano)

```powershell
clang++ -std=c++20 -O2 -Wall -Wextra -I packages/cpp/include packages/cpp/src/isthatanai.cpp packages/cpp/src/capi.cpp packages/cpp/test/capi_test.cpp -o packages/cpp/capi_test.exe
.\packages\cpp\capi_test.exe
```

## API C++

```cpp
#include "isthatanai.hpp"

isthatanai::Config config;
config.maxAgeMs = 15000.0;          // 1000..120000; no finito -> 15000
config.confirmations = 3.0;         // 1..10; no finito -> 3
config.decisiveSignatures = false;  // opt-in para decidir por firma >= 0.80

isthatanai::Detector detector(config);
detector.feedPointer(x, y, t, kind, pointerType, trusted);
detector.feedClick(x, y, t, kind, button, trusted);
detector.feedKey(t, kind, category, trusted);
detector.feedScroll(dx, dy, t, trusted, source);
detector.feedInput(t, inputType, trusted);

isthatanai::Verdict verdict = detector.evaluate();        // usa el último t
// o evaluate(now) con un reloj monotónico de la app
// verdict.state (Measuring | Human | Ai), score, confidence, spanMs,
// signature, signatureRisk, signatures[], rejected
```

- Cada `feed*` devuelve `true` si la muestra se aceptó y `false` si se rechazó.
- `evaluate()` / `evaluate(std::optional<double> now)`: si `now` no es finito
  se usa el último timestamp conocido.
- `reset()` limpia buffers, contadores, integridad y estado.
- `rejectedCount()` devuelve los rechazos acumulados.
- Getters de configuración efectiva: `maxAgeMs()`, `confirmations()`,
  `decisiveSignatures()`.
- Buffers de solo lectura para diagnóstico: `recentPoints()`, `recentClicks()`,
  `recentKeys()`, `recentScrolls()`, `recentInputs()`.

## ABI C

La ABI es la de `spec/include/isthatanai.h` (versión 1):

```c
#include <isthatanai.h>

ist_handle *h = ist_create(NULL); /* configuración por defecto */
ist_feed_pointer(h, 100.0, 200.0, 10.0, 0, 0, 1);
ist_verdict v = ist_evaluate(h, NAN); /* NaN = último timestamp conocido */
printf("estado=%d score=%.6f\n", v.state, v.score);
ist_destroy(h);
```

Garantías de la frontera:

- Handle opaco; cada instancia es independiente (sin estado global mutable).
- Solo tipos primitivos; sin callbacks ni memoria que el llamador deba liberar.
- `ist_signatures` copia hasta `capacity` firmas y devuelve el total disponible
  (o `-1` si el handle es `NULL`); los `id` son cadenas estáticas.
- Funciones `noexcept`: ninguna excepción cruza la frontera. Handle `NULL`
  devuelve `IST_INVALID_HANDLE` en ingesta, veredicto medido a ceros en
  `ist_evaluate`, `-1` en `ist_signatures` y es seguro en `reset/destroy`.
- `ist_config.confirmations == 0` usa el valor por defecto (3).
- Una instancia puede usarse desde cualquier hilo, pero no simultáneamente
  desde varios sin sincronización externa.

## Integración desde cualquier lenguaje

El núcleo no depende de ningún framework. Cualquier lenguaje o motor que pueda
enlazar una biblioteca estática o compartida y llamar a funciones C puede
usarlo. No hay que liberar memoria de la librería: el handle se crea con
`ist_create` y se libera con `ist_destroy`; las firmas y la versión son
memoria estática de solo lectura.

### C

Incluir `<isthatanai.h>` con `-I spec/include` y enlazar la estática o la
compartida. Ejemplo completo en `packages/cpp/test/consumer.c`.

```powershell
clang -O2 -I spec/include mi_app.c packages/cpp/build/isthatanai_static.lib -o mi_app.exe
# o contra la compartida en Windows:
clang -O2 -I spec/include mi_app.c packages/cpp/build/isthatanai.lib -o mi_app.exe
```

En Linux/macOS con compartida: `-L packages/cpp/build -listhatanai` y
`LD_LIBRARY_PATH` / `DYLD_LIBRARY_PATH` (o RPATH) apuntando a la carpeta que
contiene `libisthatanai.so` / `libisthatanai.dylib`.

### Rust

Declarar las funciones de `spec/include/isthatanai.h` en un módulo
`extern "C"` (tipos `#[repr(C)]` para `ist_config`, `ist_verdict`,
`ist_signature`; `ist_handle` como `*mut c_void`). En `build.rs`:

```rust
println!("cargo:rustc-link-search=native=packages/cpp/build");
println!("cargo:rustc-link-lib=static=isthatanai_static"); // o dylib=isthatanai
```

En Windows con la estática también puede enlazarse el import lib de la DLL:
`cargo:rustc-link-lib=isthatanai`. No se necesita runtime de Rust dentro del
detector ni viceversa.

### Go (cgo)

```go
/*
#cgo CFLAGS: -I${SRCDIR}/../spec/include
#cgo LDFLAGS: -L${SRCDIR}/../packages/cpp/build -listhatanai_static -lstdc++
#include <isthatanai.h>
*/
import "C"
```

Con la biblioteca compartida usar `-listhatanai` y distribuir
`libisthatanai.so` / `isthatanai.dll` junto al ejecutable. Llamar a las
funciones `C.ist_*` dentro de una goroutine con sincronización por instancia
(una instancia no es segura para uso concurrente sin lock externo).

### Python (ctypes)

```python
import ctypes

lib = ctypes.CDLL(r"packages/cpp/build/isthatanai.dll")  # o libisthatanai.so

class Config(ctypes.Structure):
    _fields_ = [("max_age_ms", ctypes.c_double),
                ("confirmations", ctypes.c_int32),
                ("decisive_signatures", ctypes.c_int32)]

lib.ist_create.argtypes = [ctypes.POINTER(Config)]
lib.ist_create.restype = ctypes.c_void_p
lib.ist_feed_pointer.argtypes = [ctypes.c_void_p, ctypes.c_double, ctypes.c_double,
                                 ctypes.c_double, ctypes.c_int32, ctypes.c_int32,
                                 ctypes.c_int32]
lib.ist_feed_pointer.restype = ctypes.c_int32
lib.ist_destroy.argtypes = [ctypes.c_void_p]
# ... declarar ist_verdict / ist_signature como ctypes.Structure y el resto.

handle = lib.ist_create(None)
lib.ist_feed_pointer(handle, 100.0, 200.0, 10.0, 0, 0, 1)
# ... alimentar el perfil y llamar a ist_evaluate(handle, float("nan"))
lib.ist_destroy(handle)
```

`ctypes.c_char_p` para `id`/`signature`: son punteros estáticos, no se
liberan. También funciona Node con `koffi`, Java con Panama FFM, C# con
`DllImport`/`LibraryImport` y Flutter con `dart:ffi` usando la DLL/SO.

### Godot (GDExtension)

Crear una GDExtension propia (C++ o GDExtension C) que incluya
`spec/include/isthatanai.h` y enlace `isthatanai_static.lib` /
`libisthatanai_static.a`. El adaptador traduce las señales de entrada del
motor (`InputEventMouseMotion`, `InputEventMouseButton`, etc.) a
`ist_feed_*`; el núcleo no importa Godot. Si se usa la compartida, copiar
`isthatanai.dll`/`libisthatanai.so` junto a la extensión y declarar la
dependencia en el `.gdextension`.

### Unreal Engine

En el `Build.cs` del módulo:

```csharp
PublicIncludePaths.Add(Path.Combine(ModuleDirectory, "..", "..", "ports", "include"));
PublicAdditionalLibraries.Add(Path.Combine(ModuleDirectory, "..", "..", "ports", "cpp", "build", "isthatanai_static.lib"));
```

Llamar a la ABI C desde un `UGameInstanceSubsystem` o `AActor` (un handle por
instancia). En empaquetados con DLL compartida, añadir `isthatanai.dll` a
`RuntimeDependencies` y usar `FPlatformProcess::GetDllHandle` o el import lib.
El core no depende de Unreal ni de ningún header del motor.

### Artefactos y despliegue

- `isthatanai_static.lib` / `libisthatanai_static.a`: enlazado directo, sin
  archivos extra en tiempo de ejecución.
- `isthatanai.dll` (Windows) / `libisthatanai.so` (Linux) /
  `libisthatanai.dylib` (macOS): cargar con `LoadLibrary`/`dlopen`/`ctypes`
  o enlazar con el import lib/`-listhatanai`; distribuir el binario junto a la
  app.
- Las cabeceras públicas son `spec/include/isthatanai.h` y
  `packages/cpp/include/isthatanai.hpp`.

## Sin interfaz, sin ratón, sin teclado (v1.1)

Aditivo y retrocompatible (los vectores v1.0 no cambian): los movimientos
táctiles y de pluma cuentan como movimiento, hay fallback de scroll
`document` y tres canales nuevos — `feedButton`, `feedAxis`, `feedDiscrete`
(también en la ABI C: `ist_feed_button/axis/discrete`) — para CLI/TUI, backends
con sesión, kioscos táctiles, mandos, interruptores y sensores. Alimentan las
señales `discrete`/`analog` y la firma `headless-input-agent` solo cuando hay
datos; sin ellos, el resultado es el v1.0 exacto.

Calibración con telemetría humana real (14 perfiles): reacción ~200-250 ms,
tecleo récord ~150 PPM sostenido, pulsación humana 35-140 ms frente al corte
de 5 ms, pros 180-400 APM irregulares, escaneo por interruptor ~1 s/ítem
protegido por la guarda `mu > 600` en `formulaRhythm`, y polling HID exacto
de 1-8 ms en el extremo bot. Los bots se delatan por exactitud o
imposibilidad física, nunca por velocidad.

## Antimanipulación v1.2 y MAX MODE (ética mínima)

Capas aditivas (los 14 vectores anteriores no cambian):

- **Huella de replay**: ventanas de 32 sucesos cuantizados (FNV-1a) en un
  conjunto FIFO de 1024 que **sobrevive a `reset()`**. Repetir una grabación
  (aunque se desplace en el tiempo) fuerza `measuring` y firma
  `replay-attack` 1.0.
- **`streamHash()` / `ist_stream_hash`**: cadena FNV-1a de todo el stream
  aceptado para integridad cliente→servidor y deduplicación entre sesiones.
- **Desafío-respuesta**: `feedChallenge` registra estímulos impredecibles;
  ignorarlos/anticiparlos puntúa `challenge-evader`.
- **MAX MODE** (`maxMode` + `maxModeEthicsAck`, o `setMaxMode` /
  `ist_set_max_mode` con acknowledge): retención ×4, registro de orden y
  capturas exactas — `feedKeyExact` (ids opacos 0..1023, nunca caracteres) y
  `feedClickExact` — con marca `sensitive` por muestra, anillos acotados
  (8192), borrado con `clearMaxTrace()` y audit log en `debugReport()` /
  `ist_debug_report`. Sin ack explícito no se activa (y el intento queda
  auditado). **No hay API de contenido**: texto, contraseñas y portapapeles
  jamás se capturan.

En frontend el cliente es falsificable por definición: el veredicto
vinculante debe recomputarse en servidor con estos mismos ports desde los
eventos numéricos (conformance idéntica) comparando el hash.

## Seguridad

- **Solo números**: la API no acepta texto, claves, rutas, títulos de ventana ni
  contenido. Las categorías de tecla e input son enteros acotados.
- **Sin efectos externos**: no hay red, disco, entorno, reloj del sistema ni
  aleatoriedad. El resultado depende únicamente de las muestras y del `now`
  opcional.
- **Validación de ingesta**:
  - `t` debe ser finito y `>= 0`; coordenadas finitas.
  - Enums inválidos se rechazan: pointer kind 0..2, pointerType 0..3, click
    kind 0..1, key kind 0..1, categoría 0..7, scroll source 0..1, inputType 0..5.
  - `trusted` se normaliza a `0` si es 0 y `1` en cualquier otro caso.
  - Monotonía por buffer: se rechaza `t < lastTime[buffer] - 5`. Tres
    rollbacks dejan la sesión en `integrityFailed` pegajoso hasta `reset()`.
  - `evaluate(now)` con `now < lastTime - 5` marca `integrityFailed`.
- **Integridad global**: `evaluate` marca `integrityFailed` si
  `rejected >= 3 && rejected * 2 > accepted + rejected`. Una vez marcado,
  `evaluate` devuelve `measuring` con score 0, confianza 0 y sin firmas hasta
  `reset()`.
- **Memoria acotada**: `pointer` 4096 muestras; `click/scroll/key/input` 2048.
  Al superar el tope se descarta la muestra más antigua. La evaluación poda por
  `maxAgeMs` y ordena copias en `O(n log n)`.
- **Configuración hostil**: `maxAgeMs` se acota a 1000..120000 (no finito ->
  15000); `confirmations` a 1..10 (no finito -> 3; en la ABI C, 0 -> 3);
  `decisiveSignatures` es booleano opt-in. Ningún valor de configuración
  desactiva el fail-closed.
- **Fail closed**: sin muestras o con `confidence < 0.35` el estado es
  `measuring`, nunca `human`. La firma decisiva (`risk >= 0.80`) solo decide
  si `decisiveSignatures == true`.
- **Confirmaciones**: por defecto 3 evaluaciones consecutivas para cambiar de
  estado; un estado ya decidido se conserva hasta que el opuesto alcance las
  confirmaciones.
- **Frontera ABI segura**: handle opaco, ids estáticos, sin estado global
  mutable, todo `noexcept` con `try/catch(...)` interno; entradas inválidas
  devuelven `IST_REJECTED`/`IST_INVALID_HANDLE` sin abortar ni lanzar.
- **Límite conocido**: una misma instancia no debe usarse concurrentemente desde
  varios hilos sin sincronización externa (documentado en la cabecera común).
