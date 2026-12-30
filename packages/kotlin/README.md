# Port Kotlin (JVM) — is-that-an-ai native v1

Port Kotlin puro del detector canónico descrito en `spec/SPEC.md` y de la
implementación de referencia `packages/python/isthatanai/detector.py`, incluida
la extensión v1.1 (§3.5: canales sin interfaz `feedButton`/`feedAxis`/
`feedDiscrete`, táctil/pluma y firma `headless-input-agent`). Los cinco
vectores v1.0 no cambian.

- Solo números: nunca texto, teclas, ventanas ni contenido.
- Sin dependencias de terceros, sin Gradle, sin red y sin disco.
- Sin estado global mutable: cada `Detector` es independiente.
- Sin acoplamiento a frameworks: no importa Android, Compose, Spring, etc.
- Fail closed: sin evidencia suficiente el estado es `measuring`, nunca `human`.

Conformidad verificada contra `spec/vectors.json` con tolerancia `1e-9` en
score, confianza, span y riesgos, y comparación exacta de estados y orden de
firmas. La suite incluye además pruebas de seguridad y un consumidor Java
externo que usa únicamente el jar público.

## Requisitos

- JDK 21 (`java` y `javac` en el `PATH`).
- `kotlinc` 2.5 solo para compilar. No se necesita Gradle ni Maven.
- El jar de la librería requiere `kotlin-stdlib` en runtime, como cualquier
  librería Kotlin/JVM. No requiere ninguna otra dependencia.

Rutas usadas en este repo (Windows):

```powershell
$KOTLINC = 'C:\Users\User\AppData\Local\Temp\opencode\toolchains\kotlinc\bin\kotlinc.bat'
$STDLIB  = 'C:\Users\User\AppData\Local\Temp\opencode\toolchains\kotlinc\lib\kotlin-stdlib.jar'
```

En Linux/macOS el separador de classpath es `:` en lugar de `;`.

## Estructura

```text
packages/kotlin/
├── src/main/kotlin/isthatanai/Detector.kt   Librería (Config, Signature, Verdict, Detector)
├── src/test/kotlin/Main.kt                  Suite de conformidad y seguridad
├── consumer/Consumer.java                   Consumidor externo desde Java
├── build/                                   Artefactos generados (no versionados)
└── README.md
```

## Compilar la librería

Desde la raíz del repositorio:

```powershell
& $KOTLINC -d packages\kotlin\build\isthatanai.jar packages\kotlin\src\main\kotlin\isthatanai\Detector.kt
```

Genera `packages/kotlin/build/isthatanai.jar`. Es un jar de librería normal:
incluye las clases `isthatanai.*` y no empaqueta `kotlin-stdlib`. Cualquier
consumidor JVM debe aportar el runtime de Kotlin (Gradle/Maven lo hacen con
`kotlin("stdlib")`; en Android lo aporta el plugin de Kotlin).

## Ejecutar las pruebas

Compilar la suite con el jar en el classpath:

```powershell
& $KOTLINC -cp packages\kotlin\build\isthatanai.jar -d packages\kotlin\build\conformance.jar packages\kotlin\src\test\kotlin\Main.kt
```

Ejecutar con `java`:

```powershell
java "-Dstdout.encoding=UTF-8" -cp "packages\kotlin\build\isthatanai.jar;packages\kotlin\build\conformance.jar;$STDLIB" isthatanai.conformance.MainKt
```

`-Dstdout.encoding=UTF-8` solo afecta a cómo se muestran las tildes en consola
en Windows; no cambia ningún resultado. El programa imprime `PASS` o `FAIL`
por prueba y termina con código de salida `1` si alguna falla.

Salida esperada (47 pruebas):

```text
== is-that-an-ai native v1 — conformidad Kotlin ==
tolerancia numérica: 1.0E-9

PASS  vector human
PASS  vector bot
PASS  vector skydive
PASS  vector hostile
PASS  vector insufficient
PASS  vector touchHuman
PASS  vector touchBot
PASS  vector cliAgent
PASS  vector gamepadBot
PASS  vector sensorHuman
PASS  vector fastHumanKeys
PASS  vector proGamerButtons
PASS  vector slowSwitchHuman
PASS  vector pollBotExtreme
PASS  vector challengeHuman
PASS  vector challengeIgnored
PASS  vector replayAttack
PASS  vector maxExactKeys
PASS  vector maxModeLong
PASS  confirmaciones: tres evaluaciones por defecto
PASS  reloj que retrocede bloquea hasta reset
PASS  buffers acotados: 4096 punteros y 2048 eventos
PASS  config hostil se acota
PASS  firma decisiva solo con opt-in
PASS  instancias independientes
PASS  getSignatures devuelve la última evaluación
PASS  reset deja la instancia como nueva
PASS  now no finito se ignora
PASS  valores extremos no lanzan excepciones
PASS  rechaza NaN, infinito, tiempos negativos y coordenadas no finitas
PASS  enums fuera de rango se rechazan y los límites se aceptan
PASS  monotonía por buffer, no global
PASS  tres rollbacks marcan integridad pegajosa hasta reset
PASS  rejected >= 3 y mayoría rechazada marca integridad
PASS  2 rechazos de 4 no marcan integridad
PASS  fail closed sin evidencia suficiente
PASS  trusted se normaliza a 0/1
PASS  purga por maxAge deja measuring
PASS  maxAge acota las muestras retenidas
PASS  v1.1 rechaza inválidos y acepta los límites de cada canal
PASS  v1.1 buffers acotados: 2048 en botón, eje y discreto
PASS  v1.1 monotonía por buffer y tres rollbacks pegajosos
PASS  v1.1 scrollUniformity con menos de 8 wheel usa document
PASS  v1.1 pointerType other (3) no alimenta moves
PASS  v1.2 MAX MODE sin ack se deniega, no guarda exactas y se audita
PASS  v1.2 las huellas de replay sobreviven a reset y la cadena se reinicia
PASS  v1.2 setMaxMode con ack, trazas exactas y clearMaxTrace auditado

Resultado: 47 PASS, 0 FAIL
```

## Consumidor externo Java

`consumer/Consumer.java` no conoce Kotlin: compila contra el jar y valida el
perfil `skydive` de `spec/vectors.json` y, de paso, el perfil v1.1
`gamepadBot` ejercitando `feedButton`/`feedAxis` desde Java puro.

```powershell
javac -cp packages\kotlin\build\isthatanai.jar -d packages\kotlin\build\consumer packages\kotlin\consumer\Consumer.java
java "-Dstdout.encoding=UTF-8" -cp "packages\kotlin\build\isthatanai.jar;packages\kotlin\build\consumer;$STDLIB" Consumer
```

Salida esperada:

```text
Consumer Java: PASS
  state=ai
  score=0.8787878787878789
  confidence=0.7766666666666667
  spanMs=2630.0
  signature=openai-skydive
  signatures=[Signature(id=openai-skydive, risk=1.0, confidence=0.7), Signature(id=os-computer-use, risk=1.0, confidence=0.7)]
```

Esto demuestra que el jar se puede consumir desde Java puro (y por tanto desde
Spring, JavaFX, Android o cualquier framework JVM) sin Kotlin en el código del
consumidor.

## API pública

### Kotlin

```kotlin
import isthatanai.Config
import isthatanai.Detector

val detector = Detector(Config(confirmations = 3.0, decisiveSignatures = false))

detector.feedPointer(x = 10.0, y = 20.0, t = 0.0, kind = 0, pointerType = 0, trusted = 1)
detector.feedClick(10.0, 20.0, 120.0, 0, 0, 1)
detector.feedKey(200.0, 0, 0, 1)          // kind 0 = down, categoría 0 = letra
detector.feedScroll(0.0, 100.0, 300.0, 1, 0)
detector.feedInput(400.0, 0, 1)
detector.feedButton(500.0, 0, 0, 1)     // v1.1: mando/interruptor
detector.feedAxis(510.0, 0, 0.25, 1)       // v1.1: eje analógico
detector.feedDiscrete(520.0, 1, 1)         // v1.1: suceso CLI/sensor

val verdict = detector.evaluate()
println("${verdict.state} ${verdict.score} ${verdict.confidence}")

detector.reset()
```

Cada `feed*` devuelve `true` si la muestra se aceptó y `false` si se rechazó
(entrada inválida o rollback). Nunca lanza. `evaluate(now)` acepta `null` o un
`Double?`; si es `null`, NaN o Infinito usa el último timestamp aceptado.

### Java

La misma clase es directamente usable desde Java:

```java
import isthatanai.Config;
import isthatanai.Detector;
import isthatanai.Signature;
import isthatanai.Verdict;
import java.util.List;

Detector detector = new Detector(new Config(15000.0, 3.0, false));
boolean accepted = detector.feedPointer(10.0, 20.0, 0.0, 0, 0, 1);
detector.feedClick(10.0, 20.0, 120.0, 0, 0, 1);
Verdict verdict = detector.evaluate();          // overload sin argumento
Verdict same = detector.evaluate(5000.0);       // overload con now
List<Signature> signatures = detector.getSignatures();
int rejected = detector.getRejectedCount();
detector.reset();
```

Constantes útiles: `Detector.STATE_MEASURING`, `Detector.STATE_HUMAN`,
`Detector.STATE_AI`, `Detector.SPEC`, `Detector.VERSION` y el catálogo
`Detector.signatureIds()`.

### Configuración

```kotlin
Config(
    maxAgeMs = 15000.0,          // 1000..120000; NaN/Infinito -> 15000
    confirmations = 3.0,         // 1..10; NaN/Infinito -> 3
    decisiveSignatures = false,  // opt-in: firma >= 0.80 decide de inmediato
    maxMode = false,             // MAX MODE: exige también el ack ético
    maxModeEthicsAck = false,    // doble opt-in; sin ack se deniega y se audita
)
```

Los valores se acotan dentro del constructor de `Detector`. Una configuración
hostil no puede desactivar el fail-closed ni alargar la memoria sin límite.

### Veredicto

`Verdict` es inmutable:

| Campo           | Tipo              | Significado                           |
| --------------- | ----------------- | ------------------------------------- |
| `state`         | `String`          | `measuring`, `human` o `ai`           |
| `score`         | `Double`          | 0..1; mayor = más probable que sea IA |
| `confidence`    | `Double`          | 0..1; evidencia disponible            |
| `spanMs`        | `Double`          | último - primer evento retenido       |
| `signature`     | `String?`         | id de la firma principal o `null`     |
| `signatureRisk` | `Double`          | riesgo de la firma principal          |
| `signatures`    | `List<Signature>` | ordenadas por riesgo descendente      |
| `rejected`      | `Int`             | rechazos acumulados                   |

`Signature` contiene solo `id`, `risk` y `confidence`.

## Extensión v1.1 — sin interfaz, sin ratón, sin teclado

Aditiva y retrocompatible (§3.5 de `spec/SPEC.md`): sin datos de los canales
nuevos, score, confianza y firmas son los v1.0 byte a byte. Los cinco vectores
v1.0 no cambian; se suman `touchHuman`, `touchBot`, `cliAgent`, `gamepadBot`,
`sensorHuman` y los cuatro perfiles de calibración con telemetría humana real
(`fastHumanKeys`, `proGamerButtons`, `slowSwitchHuman`, `pollBotExtreme`) y los
cinco de v1.2 (`challengeHuman`, `challengeIgnored`, `replayAttack`,
`maxExactKeys`, `maxModeLong`); ver
la tabla de conformidad). `formulaRhythm` incluye la guarda de calibración:
con media de intervalos > 600 ms el término por CV vale 0 (el exacto sigue).

### Canales nuevos (buffers de 2048, monotonía propia por buffer)

- `feedButton(t, kind, button 0..255, trusted): Boolean` — pulsación discreta
  sin ratón (mando, interruptor, pedal). `kind`: 0 down, 1 up.
- `feedAxis(t, axis 0..3, value finita, trusted): Boolean` — muestra analógica
  (stick, dial, mirada, sensor continuo). Un `value` no finito se rechaza.
- `feedDiscrete(t, category 0..15, trusted): Boolean` — suceso categórico sin
  posición (comando de CLI, sesión, sensor discreto).

Validación, normalización de `trusted`, rollbacks pegajosos (≥ 3 → integridad
fallida hasta `reset()`) y capacidad son idénticos a los feeds v1.0: devuelven
`false` y cuentan el rechazo, nunca lanzan. Son métodos Java directos, igual
que el resto de la API: desde Java se llaman `feedButton(t, kind, button,
trusted)`, `feedAxis(t, axis, value, trusted)` y `feedDiscrete(t, category,
trusted)` sin puentes ni adaptadores.

### Redefiniciones y señales v1.1

- `moves` = puntero `kind 0` con `pointerType` 0 (ratón), 1 (pluma) o 2
  (táctil); el tipo 3 (`other`) no alimenta las métricas de movimiento.
- `scrollUniformity`: si hay menos de 8 scrolls `wheel`, se usan los
  `document` (p. ej. arrastre táctil); con wheel suficientes manda el wheel.
- Los eventos globales de `untrusted` suman también botones y discretos; los
  ejes no (son muestreo continuo, no sucesos).
- Métricas: `buttonRhythm`, `buttonHold` (holds consecutivos down→up, sin
  condición de botón), `zeroButtonHold`, `discreteRhythm`, `discreteBurst` y
  `axisUniformity` (por eje, sobre las diferencias entre muestras del mismo eje).
- Señales finales: `discrete` (peso 0.12) y `analog` (peso 0.08); la confianza
  suma `buttonDowns + discreteEvents + axisSamples/10`, y la confianza de firma
  suma `buttonDowns + discreteEvents`.
- Firma `headless-input-agent`, última del catálogo: compuerta
  `buttonDowns + discreteEvents >= 8`, pesos `buttonRhythm .30`,
  `zeroButtonHold .25`, `discreteRhythm .25`, `axisUniformity .20`, `minStrong` 2.

### Calibración con telemetría humana real

Rangos humanos publicados (resumen de §3.5 del SPEC): cada hardware tiene su
velocidad y su jitter, y los umbrales dejan margen. Los bots se delatan por
_exactitud_ (jitter ≈ 0) o por _imposibilidad física_ (holds ≤ 5 ms,
intervalos < 50 ms sostenidos), nunca por ser simplemente rápidos o lentos:

| Fenómeno humano            | Rango real                                                              | Implicación en los umbrales                                                                                                           |
| -------------------------- | ----------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------- |
| Reacción visual simple     | ~200-250 ms (auditiva 150-200 ms)                                       | Ninguna acción dirigida aparece < 100 ms tras un estímulo nuevo                                                                       |
| Tecleo sostenido           | ~40-80 PPM típico; récord ≈150 PPM (~80 ms/tecla); ráfaga 15 s ≈319 PPM | Incluso el récord trae jitter de decenas de ms y holds ≥ 30 ms: `fastHumanKeys` queda < 0.22 (`human`)                                |
| Duración de pulsación      | clic ~50-140 ms; tecla rápida ~35-70 ms                                 | `zeroHold`/`zeroButtonHold` cortan en ≤ 5 ms: margen > 6× sobre el humano más rápido                                                  |
| Acciones por minuto (pros) | ~180-400 APM sostenido, picos > 1000 APM irregulares                    | Ni el pico es exacto en ±0.5 ms: el término `exact` no se dispara con humanos                                                         |
| Tapping con un dedo        | máximo voluntario ~5-7 taps/s                                           | Botones a > 10/s sostenidos ya son sospechosos si además son exactos                                                                  |
| Escaneo por interruptor    | ~1 s por ítem (rango útil 0.5-2 s)                                      | La guarda `mu > 600` de `formulaRhythm` evita castigar el ritmo que marca la asistencia: `slowSwitchHuman` sale `human` con score 0.0 |
| Polling HID                | 125 Hz (8 ms) a 1000 Hz (1 ms), exactos                                 | La automatización vive en intervalos exactos de 1-16 ms con diffs constantes: `pollBotExtreme` sale `ai` / `headless-input-agent`     |

Los cuatro perfiles de calibración fijan esos extremos en la suite: rápido
(`fastHumanKeys`, `human` 0.1776…), pro (`proGamerButtons`, `human` 0.1083…),
lento/escaneo (`slowSwitchHuman`, `human` 0.0 gracias a la guarda) y polling
(`pollBotExtreme`, `ai` 0.7142…, firma `headless-input-agent` con riesgo 1.0).

### Ejemplo: Android táctil, CLI y mando/sensores

En Android el host traduce el `MotionEvent` (p. ej. `toolType` táctil o lápiz)
a `pointerType` 2 o 1 y no inventa un ratón:

```kotlin
val detector = Detector(Config(confirmations = 1.0))

// Táctil/pluma (Android): pointerType 2 = táctil, 1 = pluma, 0 = ratón.
detector.feedPointer(x, y, t, kind = 0, pointerType = 2, trusted = 1)
detector.feedClick(x, y, t, kind = 0, button = 0, trusted = 1)

// CLI/TUI sin ratón: sucesos discretos numerados + texto por tipo.
detector.feedDiscrete(t, category = 1, trusted = 1) // comando de la sesión
detector.feedInput(t, inputType = 0, trusted = 1)   // insertText

val verdict = detector.evaluate()
```

Un mando o un conjunto de sensores ni siquiera necesita pantalla:

```kotlin
val gamepad = Detector(Config(confirmations = 1.0))
for (index in 0 until 30) {
    val downT = 1000.0 + index * 150.0
    gamepad.feedButton(downT, kind = 0, button = 0, trusted = 1)
    gamepad.feedButton(downT + 3.0, kind = 1, button = 0, trusted = 1)
}
for (index in 0 until 200) {
    gamepad.feedAxis(1000.0 + index * 16.0, axis = 0, value = index * 0.01, trusted = 1)
}
gamepad.evaluate() // perfil gamepadBot: ai / headless-input-agent
```

Y lo mismo desde Java puro, sin Kotlin en el código del consumidor:

```java
Detector gamepad = new Detector(new Config(15000.0, 1.0, false));
gamepad.feedButton(1000.0, 0, 0, 1);
gamepad.feedAxis(1000.0, 0, 0.0, 1);
gamepad.feedDiscrete(1000.0, 1, 1);
Verdict verdict = gamepad.evaluate();
```
## Extensión v1.2 — antimanipulación y MAX MODE

Aditiva (§3.6/§3.7): sin desafíos ni repeticiones, ningún valor v1.1 cambia.

### Desafío-respuesta y huella de replay

- `feedChallenge(t, category 0..15, trusted)` (buffer 2048). Cada desafío se
  empareja con la primera pulsación en `[t, t+2000]` entre buttonDowns, clics
  primarios down y keyDowns, en orden temporal y sin reutilizar respuestas.
  Con ≥ 4 desafíos, `challengeRisk` combina no respondidas, anticipadas
  (RT < 80 ms) y CV de los RT; es la señal `challenge` (peso final 0.10 tras
  `analog`), suma `answered` a la confianza y entra en los eventos globales.
  La firma `challenge-evader` usa ese riesgo directo y es la penúltima del
  catálogo.
- Cuantización canónica por muestra aceptada (tupla de enteros por buffer con
  `round100`/`round1000`, y `dt` desde la última muestra del mismo buffer para
  la ventana o la marca absoluta `floor(t+0.5)` para el stream). `streamHash()`
  expone la cadena FNV-1a 64 en orden de aceptación; `reset()` la reinicia.
- Huellas de replay: FNV-1a independiente por ventana de 32 aceptados (las
  ventanas constantes se ignoran), conjunto acotado de 1024 con FIFO que
  **sobrevive a `reset()`** a propósito. Al repetirse una huella,
  `replaySuspected` fuerza en `evaluate` el estado `measuring` (contadores a
  0, score/confianza conservados solo como forense) y antepone la firma
  `replay-attack` (1.0/1.0), última del catálogo.
- Modelo (§4.2): en cliente nada es a prueba de trampas. La defensa que cierra
  es el servidor recomputando el veredicto y comparando el `streamHash`;
  el veredicto del cliente es una pista de UX, el vinculante es el del servidor.

### MAX MODE (laboratorio, con garantías éticas mínimas)

El algoritmo no cambia salvo la retención ×4 (pointer 16384, resto 8192) para
streams largos. Nunca captura contenido.

1. **Doble opt-in**: `Config(maxMode = true, maxModeEthicsAck = true)` o
   `setMaxMode(enabled, ack)`. Activar sin ack se deniega, no guarda nada y
   queda auditado (`max_mode_denied`). El reconocimiento es del desarrollador;
   el consentimiento del usuario final es responsabilidad del host.
2. **Sin contenido, jamás**: no existe API para texto, contraseñas ni
   portapapeles. La identidad de tecla es un entero opaco 0..1023 que la
   librería nunca decodifica a caracteres.
3. **Marca sensible por muestra**: `feedKeyExact(..., sensitive = true)` y
   `feedClickExact(..., sensitive = true)` alimentan el buffer numérico pero
   descartan la identidad exacta; cada descarte se cuenta (`sensitiveOmitted`).
   Los anillos exactos (teclas y clics) retienen 8192.
4. **Retención acotada y borrado**: `clearMaxTrace()` vacía trazas exactas y
   feed log; `reset()` también vacía la traza exacta (pero conserva huellas y
   auditoría). Nada sale de la instancia sin que el host llame a
   `debugReport()`; la librería no usa red ni disco.
5. **Auditoría interna**: activaciones, denegaciones, exportaciones
   (`report_exported`) y borrados quedan en un log de máximo 1024 persistente,
   incluido en el propio informe.

`debugReport()` devuelve JSON compacto con `maxMode`, `ethicsAck`,
`streamHash`, `replaySuspected`, `fingerprints`, `feedLog`, `maxFeedRun`,
`quantizedShare4ms`, `sensitiveOmitted`, conteos por buffer, `metrics` y
`signals` presentes, `challenges` con su RT, `volume`, `audit`, y —solo con
MAX MODE activo— `exactKeys`/`exactClicks`. La traza MAX puede ser un dato
personal potencial (ritmos e identidades): trátala como tal; está pensada
para diagnóstico y calibración consentidas, no para vigilancia encubierta.

## Integración

### Gradle

Copiar `isthatanai.jar` a `libs/` y añadir el runtime de Kotlin:

```kotlin
dependencies {
    implementation(files("libs/isthatanai.jar"))
    implementation(kotlin("stdlib")) // en un proyecto Kotlin
    // o, en un proyecto Java puro:
    // implementation("org.jetbrains.kotlin:kotlin-stdlib:2.5.0")
}
```

### Maven

Instalar el jar en el repositorio local:

```powershell
mvn install:install-file "-Dfile=packages\kotlin\build\isthatanai.jar" "-DgroupId=com.isthatanai" "-DartifactId=isthatanai" "-Dversion=0.1.0" "-Dpackaging=jar"
```

Y declarar la dependencia junto con `kotlin-stdlib`:

```xml
<dependency>
  <groupId>com.isthatanai</groupId>
  <artifactId>isthatanai</artifactId>
  <version>0.1.0</version>
</dependency>
<dependency>
  <groupId>org.jetbrains.kotlin</groupId>
  <artifactId>kotlin-stdlib</artifactId>
  <version>2.5.0</version>
</dependency>
```

### Android

Copiar el jar a `app/libs/` y referenciarlo:

```kotlin
dependencies {
    implementation(files("libs/isthatanai.jar"))
    // El plugin kotlin-android ya aporta kotlin-stdlib.
    // En un módulo Java puro: implementation("org.jetbrains.kotlin:kotlin-stdlib:2.5.0")
}
```

El detector no usa APIs de Android, permisos, red ni almacenamiento. No requiere
reglas R8/ProGuard especiales porque no usa reflexión.

### Cualquier framework JVM

Spring, JavaFX, Swing, servidores, CLIs o tests: basta el jar y
`kotlin-stdlib` en el classpath. No hay inicialización global, ni hilos, ni
timers, ni efectos externos.

## Conformidad

Valores de `spec/vectors.json` reproducidos por este port:

| Perfil             | Estado      | Score               | Confidence         | Span (ms) | Firma principal        | Riesgo              | Firmas | Rejected |
| ------------------ | ----------- | ------------------- | ------------------ | --------- | ---------------------- | ------------------- | ------ | -------- |
| `human`            | `human`     | 0.05024937404049376 | 1.0                | 11120     | —                      | 0.0                 | 0      | 0        |
| `bot`              | `ai`        | 0.5820143052143052  | 1.0                | 6900      | `os-computer-use`      | 0.5546975546975547  | 1      | 0        |
| `skydive`          | `ai`        | 0.8787878787878789  | 0.7766666666666667 | 2630      | `openai-skydive`       | 1.0                 | 2      | 0        |
| `hostile`          | `measuring` | 0.0                 | 0.0                | 0         | —                      | 0.0                 | 0      | 11       |
| `insufficient`     | `measuring` | 0.0                 | 0.0                | 0         | —                      | 0.0                 | 0      | 0        |
| `touchHuman`       | `human`     | 0.05024937404049376 | 1.0                | 11120     | —                      | 0.0                 | 0      | 0        |
| `touchBot`         | `ai`        | 0.8615888615888615  | 1.0                | 3839      | `openai-skydive`       | 0.9810810810810812  | 2      | 0        |
| `cliAgent`         | `ai`        | 0.5357142857142857  | 0.6666666666666666 | 1950      | `llm-text-agent`       | 0.75                | 1      | 0        |
| `gamepadBot`       | `ai`        | 0.7142857142857143  | 0.8333333333333334 | 4353      | `headless-input-agent` | 1.0                 | 1      | 0        |
| `sensorHuman`      | `human`     | 0.04677347183584429 | 0.9                | 8061      | —                      | 0.0                 | 0      | 0        |
| `fastHumanKeys`    | `human`     | 0.17768425567191762 | 1.0                | 6443      | —                      | 0.0                 | 0      | 0        |
| `proGamerButtons`  | `human`     | 0.10836247192900547 | 0.7666666666666667 | 6367      | —                      | 0.0                 | 0      | 0        |
| `slowSwitchHuman`  | `human`     | 0.0                 | 0.64               | 12600     | —                      | 0.0                 | 0      | 0        |
| `pollBotExtreme`   | `ai`        | 0.7142857142857143  | 1.0                | 2624      | `headless-input-agent` | 1.0                 | 1      | 0        |
| `challengeHuman`   | `human`     | 0.08202031293442746 | 0.9666666666666667 | 12885     | `challenge-evader`     | 0.16398488145851667 | 1      | 0        |
| `challengeIgnored` | `human`     | 0.21578947368421053 | 0.7                | 12600     | `challenge-evader`     | 0.5                 | 1      | 0        |
| `replayAttack`     | `measuring` | 0.5666910153396639  | 1.0                | 24740     | `replay-attack`        | 1.0                 | 1      | 0        |
| `maxExactKeys`     | `human`     | 0.05114177093410451 | 1.0                | 7240      | —                      | 0.0                 | 0      | 0        |
| `maxModeLong`      | `human`     | 0.0                 | 1.0                | 14999     | —                      | 0.0                 | 0      | 0        |

En `skydive` el orden exacto es `openai-skydive` y después
`os-computer-use`, ambos con riesgo `1.0` y confianza `0.7`.

## Seguridad

- **Solo números.** No se recibe ni se guarda texto, teclas, rutas, ventanas ni
  contenido. Las teclas se reducen a categorías `0..7` y las entradas a tipos
  `0..5`.
- **Sin efectos externos.** No hay red, disco, variables de entorno, reloj del
  sistema, aleatoriedad ni hilos. El resultado depende solo de las muestras.
- **Validación estricta.** Se rechazan NaN, Infinito, tiempos negativos,
  coordenadas no finitas y enums fuera de rango. `trusted` se normaliza: solo
  `0` es no confiable; cualquier otro valor es confiable.
- **Monotonía por buffer.** Puntero, clic, tecla, scroll, input, botón, eje y discreto tienen su
  propio `lastTime`; los hooks del SO pueden intercalar categorías. Se rechaza
  `t < lastTime - 5`. Tres rollbacks marcan `integrityFailed`, que es pegajoso
  hasta `reset()`.
- **Proporción de rechazos.** `evaluate` marca integridad si
  `rejected >= 3 && rejected * 2 > accepted + rejected`.
- **Reloj de evaluación.** `evaluate(now)` con `now < lastTime - 5` marca
  integridad y devuelve `measuring`.
- **Memoria acotada.** Puntero 4096 muestras; clic, tecla, scroll, input, botón, eje y discreto 2048.
  Al superar la capacidad se descarta la muestra más antigua.
- **Config acotada.** `maxAgeMs` 1000..120000 y `confirmations` 1..10;
  NaN/Infinito vuelven a los valores por defecto. `decisiveSignatures` es
  opt-in y no puede activarse con una config corrupta.
- **Fail closed.** Sin muestras, o con `confidence < 0.35`, el estado es
  `measuring`, nunca `human`. `human` exige además `score <= 0.22`,
  `confidence >= 0.50` y `span >= 1500 ms`.
- **Confirmaciones.** Por defecto hacen falta 3 evaluaciones consecutivas para
  cambiar de estado. Un estado ya decidido se conserva hasta que el opuesto
  alcance las confirmaciones.
- **Sin excepciones.** La API pública no lanza: las entradas inválidas se
  rechazan con `false` y se contabilizan; `evaluate` siempre devuelve un
  `Verdict`.
- **Instancias independientes.** No hay `object` con buffers ni singletons;
  dos instancias simultáneas no comparten estado.

## Límites

- Es una heurística de comportamiento, no una prueba forense. Un `ai` alto es
  una señal para revisar, no una acusación; un `human` no demuestra que no haya
  automatización.
- Puede haber falsos positivos con herramientas de accesibilidad, escritorios
  remotos, macros legítimas o patrones de usuario muy regulares.
- Puede haber falsos negativos con agentes que imitan bien el ratón y el teclado,
  o con sesiones demasiado cortas.
- Necesita evidencia: sesiones pequeñas se quedan en `measuring`. Es el
  comportamiento correcto (fail closed), no un fallo.
- La app debe aportar timestamps monótonos en milisegundos. La librería no lee
  el reloj; si el reloj del host retrocede, la sesión se bloquea hasta
  `reset()`.
- Una instancia no es segura para uso simultáneo desde varios hilos sin
  sincronización externa. Instancias distintas sí son independientes.
- Este port es JVM. No incluye la ABI C de `spec/include/isthatanai.h`
  (opcional según la sección 4.1 de la especificación).
- No persiste nada: el historial vive solo en memoria y se pierde con
  `reset()` o al destruir la instancia.
- `decisiveSignatures` acelera la decisión cuando una firma tiene riesgo
  `>= 0.80`; úsalo solo si aceptas ese compromiso de sensibilidad.
