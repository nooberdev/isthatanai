# Especificación canónica — is-that-an-ai native v1

Esta especificación define el comportamiento **exacto** que deben reproducir todos
los ports nativos (Rust, Python, C#, Kotlin, Swift, Zig y C++). El objetivo es que
las mismas muestras produzcan el mismo score, la misma confianza, el mismo
veredicto y las mismas firmas de agente en todos los lenguajes.

- Solo números: nunca texto, teclas, rutas, ventanas ni contenido.
- Sin red, sin disco, sin aleatoriedad, sin reloj del sistema obligatorio.
- Memoria acotada y tiempo de evaluación O(n log n) como máximo.
- Fail closed: sin evidencia suficiente el estado es `measuring`, nunca `human`.

## 1. Muestras

Todas las marcas de tiempo son milisegundos `f64` monótonos (los produce la app
con un reloj monotónico). La librería no llama al reloj salvo que la app pase
`now` a `evaluate`.

```
Pointer { x, y, t, kind: 0 move | 1 enter | 2 leave, pointerType: 0 mouse | 1 pen | 2 touch | 3 other, trusted: 0|1 }
Click   { x, y, t, kind: 0 down | 1 up, button: entero (0 principal), trusted }
Key     { t, kind: 0 down | 1 up, category: 0..7, trusted }
Scroll  { dx, dy, t, trusted, source: 0 wheel | 1 document }
Input   { t, inputType: 0..5, trusted }
Button  { t, kind: 0 down | 1 up, button: 0..255, trusted }              (v1.1)
Axis    { t, axis: 0..3, value: f64 finito, trusted }                    (v1.1)
Discrete{ t, category: 0..15, trusted }                                  (v1.1)
Challenge{ t, category: 0..15, trusted }                                   (v1.2)
```

Categorías de tecla: 0 letra, 1 número, 2 espacio, 3 borrar, 4 enter,
5 flechas, 6 modificador, 7 otra imprimible.
Tipos de input: 0 insertText, 1 insertFromPaste, 2 insertFromDrop,
3 insertReplacementText/IME, 4 deleteContentBackward, 5 otro.

## 2. Ingesta y validación

Cada `feed*` aplica, en este orden:

1. `t` debe ser finito y `>= 0`. Si no, se rechaza.
2. Cada buffer tiene su propio `lastTime` (los hooks del SO pueden intercalar
   categorías). Si `t < lastTime[buffer] - 5`, se rechaza y se incrementa
   `rollbacks`. Con `rollbacks >= 3` la sesión queda `integrityFailed` (sticky
   hasta `reset()`).
3. Coordenadas (pointer/click) deben ser finitas. Si no, se rechaza.
4. Enums fuera de rango se rechazan. `trusted` se normaliza: `0` si es 0, `1` en
   cualquier otro caso finito.
5. Se actualiza `lastTime[buffer] = max(...)`, el `lastTime` global (máximo de
   todos los buffers), `accepted += 1` y se guarda.
6. Capacidad: pointer 4096; click/scroll/key/input/button/axis/discrete 2048. Al superar la capacidad
   se descarta la muestra **más antigua**. Memoria constante.

`rejected` cuenta rechazos. `evaluate` marca `integrityFailed` si
`rejected >= 3 && rejected * 2 > accepted + rejected` o si
`now < lastTime - 5`.

## 3. Evaluación

```
evaluate(now?):
  if integrityFailed: return measuring (score 0, confidence 0, sin firmas)
  if no hay muestras: return measuring
  now = finito(now) ? now : lastTime
  cutoff = max(now, lastTime) - maxAgeMs(15000)
  descartar muestras con t < cutoff
  ordenar copias por t (estable)
  calcular métricas, señales, firmas y veredicto
```

### 3.1 Métricas

`linear(x,a,b) = clamp((x-a)/(b-a), 0, 1)`.
`mean`, `median` (media de los dos centrales si n par), `stddev` poblacional,
`cv = stddev/mean` (0 si mean <= 0).

| Métrica            | Evidencia mínima                        | Valor                                                                                                                                  |
| ------------------ | --------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------- |
| `burst`            | >= 8 downs                              | `linear(maxClicksEnVentana2000ms / 2, 2.5, 5)`                                                                                         |
| `cadence`          | >= 8 intervalos down→down               | `1 - linear(cv(intervalos), 0.08, 0.35)`; `null` si media <= 0 o > 600                                                                 |
| `clickHold`        | >= 5 holds down→up                      | `1 - linear(median(holds), 8, 45)`                                                                                                     |
| `warp`             | >= 5 pares de moves con `0 < dt <= 24`  | `linear(share(dist >= 180), 0.15, 0.6)`                                                                                                |
| `noApproach`       | >= 4 clics de navegación                | clic de navegación = primero o a >= 24 px del down anterior. Sin moves: `1`. Si no, `linear(shareSin3Muestras<=40pxEn200ms, 0.3, 0.8)` |
| `hover`            | >= 4 navegación, moves > 0, >= 3 dwells | dwell = `click.t - t` de la **primera** muestra a <= 16 px en los 500 ms previos; `1 - linear(median(dwells), 40, 140)`                |
| `density`          | >= 4 navegación, moves > 0              | `1 - linear(moves / navegación, 3, 12)`                                                                                                |
| `untrusted`        | >= 8 eventos globales                   | eventos = moves + clicks + keys + inputs; `linear(1 - trustedShare, 0.15, 0.7)`                                                        |
| `clickRhythm`      | >= 8 intervalos de clic                 | `formulaRhythm(intervalos)`                                                                                                            |
| `keyRhythm`        | >= 8 intervalos de keydown              | `formulaRhythm(intervalos)`                                                                                                            |
| `zeroHold`         | >= 5 holds de tecla                     | `linear(share(hold <= 5ms), 0.3, 0.85)`                                                                                                |
| `keyHold`          | >= 5 holds de tecla                     | `1 - linear(median(holds), 30, 70)`                                                                                                    |
| `paste`            | >= 3 inputs                             | `linear(share(inputType 1 o 2), 0.5, 0.9)`                                                                                             |
| `orphanText`       | >= 3 inserts (tipo 0 o 3)               | `linear(shareSinKeydownEn1000msPrevios, 0.15, 0.7)`                                                                                    |
| `textRhythm`       | >= 8 inputs                             | `formulaRhythm(intervalos entre inputs)`                                                                                               |
| `scrollUniformity` | >= 8 wheel; si hay < 8, >= 8 document   | `1 - linear(cv(abs(dy)), 0.08, 0.50)`; `null` si media 0                                                                               |

`formulaRhythm(intervalos)` (>= 8, solo positivos):

```
mu = mean; sd = stddev; cv = sd/mu (1 si mu <= 0)
exact = share(|x - median| <= 0.5)
risk = max(cvTerm, linear(exact, 0.5, 0.9))
cvTerm = (mu > 600) ? 0 : 1 - linear(cv, 0.02, 0.25)   // guarda v1.1: ritmo lento regular (escaneo ~1 s) no puntúa por CV
```

Los holds se emparejan en orden temporal: un `down` seguido inmediatamente por
un `up` del mismo botón (clic) o sin condición de botón (tecla). Duraciones
negativas o > 10000 ms se descartan.

`trustedShare` se calcula sobre los mismos eventos globales; es `null` con < 8.

### 3.2 Señales

Media ponderada **solo sobre métricas presentes** (las ausentes no diluyen):

| Señal       | Pesos internos                                                                                     |
| ----------- | -------------------------------------------------------------------------------------------------- |
| `mouse`     | warp .45, hover .30, density .25                                                                   |
| `click`     | burst .30, cadence .25, clickHold .20, noApproach .25                                              |
| `keyboard`  | keyRhythm .22, zeroHold .18, keyHold .25, orphanText .15, paste .10, textRhythm .10                |
| `scroll`    | scrollUniformity 1.0                                                                               |
| `discrete`  | buttonRhythm .35, buttonHold .20, zeroButtonHold .15, discreteRhythm .20, discreteBurst .10 (v1.1) |
| `analog`    | axisUniformity 1.0 (v1.1)                                                                          |
| `guardrail` | untrusted 1.0                                                                                      |

`signal = sum(w*v)/sum(w)`; `null` si no hay ninguna métrica presente.

### 3.3 Score y confianza

Pesos finales, en este orden exacto de acumulación:

| Señal     | Peso |
| --------- | ---- |
| mouse     | 0.28 |
| click     | 0.30 |
| keyboard  | 0.24 |
| scroll    | 0.10 |
| guardrail | 0.08 |
| discrete  | 0.12 |
| analog    | 0.08 |

`score = sum(peso * señal) / sum(peso)` sobre señales no nulas, en `f64`.

```
units = 2*downs + intervalosDeClic + keyDowns + inputs + wheelScrolls + moves/5 + buttonDowns + discreteEvents + axisSamples/10
confidence = clamp(units / 60, 0, 1)
span = lastEventTime - firstEventTime
```

### 3.4 Veredicto

Constantes: `HUMAN_MAX = 0.22`, `AI_MIN = 0.45`, `EVIDENCE_MIN = 0.35`,
`HUMAN_EVIDENCE_MIN = 0.50`, `HUMAN_SPAN_MS = 1500`, `DECISIVE = 0.80`.
`confirmations` por defecto 3 (config 1..10).

```
if integrityFailed or confidence < EVIDENCE_MIN:
    reset contadores; estado = measuring
else:
    if decisiveSignatures and topSignature.risk >= 0.80:
        estado = ai (inmediato)
    else:
        if score >= AI_MIN: aiCounter++; humanCounter = 0
        elif score <= HUMAN_MAX and confidence >= 0.50 and span >= 1500:
            humanCounter++; aiCounter = 0
        else: aiCounter = 0; humanCounter = 0
        if aiCounter >= confirmations: estado = ai
        elif humanCounter >= confirmations: estado = human
        elif estado anterior era measuring: estado = measuring
```

Un estado ya decidido se conserva hasta que el opuesto alcance
`confirmations` (evita parpadeo). El modo decisivo requiere opt-in explícito.

### 3.5 Extensión v1.1 — sin interfaz, sin ratón, sin teclado

Aditiva y retrocompatible: los cinco vectores v1.0 no cambian (no usan los
canales nuevos y la redefinición de `moves` incluye ratón como antes). Sirve
para apps CLI/TUI, backends con sesiones interactivas, kioscos táctiles,
mandos, interruptores de accesibilidad, sensores discretos y cualquier fuente
que produzca sucesos numerados con tiempo, sin pantalla ni ratón.

**Canales nuevos** (validación §2 por buffer; capacidades 2048):

- `Button { t, kind 0 down | 1 up, button 0..255, trusted }`: pulsaciones
  discretas sin ratón (botón de mando, interruptor, pedal, tecla de terminal
  sin semántica de teclado).
- `Axis { t, axis 0..3, value: f64 finito, trusted }`: muestras analógicas
  (stick, dial, mirada, sensor continuo). `value` no finito se rechaza.
- `Discrete { t, category 0..15, trusted }`: sucesos categóricos sin posición
  (cambio de sensor, comando de CLI, suceso de sesión).

**Redefiniciones (solo afectan a flujos que usan lo nuevo):**

- `moves` = puntero `kind 0` con `pointerType` 0 (ratón), 1 (pluma) o 2
  (táctil). El tipo 3 (`other`) no alimenta métricas de movimiento. Así, una
  app táctil o de lápiz obtiene warp/hover/density sin inventar un ratón.
- Eventos globales (para `untrusted`/`trustedShare`) suman también botones y
  discretos; los ejes no (son muestreo continuo, no sucesos).
- `scrollUniformity`: si hay menos de 8 scrolls `wheel`, se usan los
  `document` (p. ej. arrastre táctil). Con wheel presentes manda el wheel.

**Métricas nuevas** (`formulaRhythm` y `linear` como en §3.1):

| Métrica          | Evidencia mínima                                                       | Valor                                                       |
| ---------------- | ---------------------------------------------------------------------- | ----------------------------------------------------------- |
| `buttonRhythm`   | >= 8 intervalos down→down de botón                                     | `formulaRhythm(intervalos)`                                 |
| `buttonHold`     | >= 5 holds down→up (consecutivos, sin condición de botón, como teclas) | `1 - linear(median(holds), 8, 45)`                          |
| `zeroButtonHold` | >= 5 holds de botón                                                    | `linear(share(hold <= 5ms), 0.3, 0.85)`                     |
| `discreteRhythm` | >= 8 intervalos entre discretos                                        | `formulaRhythm(intervalos)`                                 |
| `discreteBurst`  | >= 8 discretos                                                         | `linear(maxEnVentana2000ms / 2, 2.5, 5)`                    |
| `axisUniformity` | >= 8 diferencias entre muestras del mismo eje                          | `1 - linear(cv(abs(diffs)), 0.08, 0.50)`; `null` si media 0 |

Las señales `discrete` y `analog` (§3.2/§3.3) y la firma
| `headless-input-agent` | (buttonDowns + discreteEvents) >= 8 | buttonRhythm .30, zeroButtonHold .25, discreteRhythm .25, axisUniformity .20 | 2 |
| `challenge-evader` | desafios >= 4 (v1.2) | challengeRisk directo (§3.6) | — |
| `replay-attack` | ventana repetida (v1.2) | riesgo 1.0 directo, antepuesta en evaluate (§3.6) | — |
sin ellos el score/confianza/firmas son byte a byte los v1.0.

**Calibración con telemetría humana real** (rangos publicados, de lento a extremo;
cada hardware tiene su velocidad y su jitter, y los umbrales dejan margen):

| Fenómeno humano                          | Rango real                                                                        | Implicación en los umbrales                                                                                    |
| ---------------------------------------- | --------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------- |
| Reacción visual simple                   | ~200-250 ms (media ≈231 ms; auditiva 150-200 ms)                                  | Ninguna acción dirigida aparece <100 ms tras un estímulo nuevo                                                 |
| Tecleo sostenido                         | ~40-80 PPM típico; récord sostenido ≈150 PPM (~80 ms/tecla); ráfaga 15 s ≈319 PPM | Incluso el récord trae jitter de decenas de ms y holds ≥30 ms: el perfil `fastHumanKeys` debe quedar < 0.22    |
| Duración de pulsación (clic/tecla/botón) | clic de ratón ~50-140 ms; tecla rápida ~35-70 ms                                  | `zeroHold`/`zeroButtonHold` cortan en ≤5 ms: margen >6× sobre el humano más rápido                             |
| Acciones por minuto (pros)               | ~180-400 APM sostenido (3-7/s), picos >1000 APM esporádicos e irregulares         | Ni el pico es exacto en ±0.5 ms: `exact` no se dispara con humanos                                             |
| Tapping un dedo                          | máximo voluntario ~5-7 taps/s                                                     | Botones a >10/s sostenidos ya son sospechosos si además son exactos                                            |
| Escaneo por interruptor                  | ~1 s por ítem por defecto (rango útil 0.5-2 s), tasa ≈0.65× reacción              | La guarda `mu > 600` de `formulaRhythm` evita castigar el ritmo que marca la máquina de asistencia             |
| Polling HID                              | mandos/teclados: 125 Hz (8 ms) a 1000 Hz (1 ms) exactos                           | La automatización vive en intervalos exactos de 1-16 ms con diffs constantes: `pollBotExtreme` debe salir `ai` |

Regla general: los bots se delatan por _exactitud_ (jitter ≈ 0) o por
_imposibilidad física_ (holds ≤5 ms, intervalos <50 ms sostenidos), nunca por
ser simplemente rápidos o simplemente lentos. Los perfiles de calibración
fijan esos cuatro extremos (rápido, pro, lento, polling) en la suite.
**Guía de mapeo por tipo de app** (el host traduce; la librería no sabe de UI):

| App                    | Qué alimentar                                                                  |
| ---------------------- | ------------------------------------------------------------------------------ |
| CLI/TUI interactiva    | `feedKey` + `feedInput` (ritmo de tecleo/pegado); `feedDiscrete` para comandos |
| Backend con sesión     | telemetría numérica del cliente por sesión, o sucesos de la propia sesión      |
| Táctil / lápiz         | `feedPointer` con `pointerType` 1                                              | 2 + `feedClick` |
| Mando / interruptores  | `feedButton` + `feedAxis`                                                      |
| Sensores discretos     | `feedDiscrete` (+ `feedAxis` si son continuos)                                 |
| Batch / API sin sesión | nada que medir: el detector permanece en `measuring` (correcto)                |

### 3.6 Extensión v1.2 — antimanipulación (frontend/hostil)

Aditiva: sin datos de desafío ni repeticiones, ningún score/confianza/firma
v1.1 cambia. Todo lo de aquí es _evidence_, no magia: en cliente el atacante
controla el proceso, así que el objetivo es que falsificar cueste más que
jugar limpio y que el fraude deje rastro verificable en servidor (ver §4.2).

**Cuantización canónica** (idéntica en todos los ports): para cada muestra
aceptada se forma una tupla de enteros `[buffer, campos..., marca]`:

- `buffer`: 0 points, 1 clicks, 2 keys, 3 scrolls, 4 inputs, 5 buttons,
  6 axes, 7 discretes, 8 challenges.
- campos: points `round100(x), round100(y), kind, pointerType`;
  clicks `round100(x), round100(y), kind, button`; keys `kind, category`;
  scrolls `round100(dx), round100(dy), source`; inputs `input_type`;
  buttons `kind, button`; axes `axis, round1000(value)`;
  discretes/challenges `category`. Siendo `round100(v) = floor(v*100 + 0.5)`
  y `round1000(v) = floor(v*1000 + 0.5)` (enteros i64).
- `marca` para ventana: `dt` en ms desde la última muestra aceptada **del
  mismo buffer** (`floor(dt + 0.5)`, 0 si es la primera), invariante a
  desplazamiento. `marca` para stream: `floor(t + 0.5)` absoluto.

**Hash de cadena (integridad)**: FNV-1a 64 (offset
`14695981039346656037`, primo `1099511628211`) sobre cada entero de la tupla
de stream en little-endian i64, en orden de aceptación. `streamHash()`
devuelve el estado actual (0 sin muestras). `reset()` reinicia la cadena.
El host/servidor puede comparar hashes entre sesiones (detectar replays
verbatim) y entre cliente y servidor (detectar pérdida/inyección en tránsito).
No prueba humanidad: prueba continuidad e identidad del stream.

**Huellas de replay (por instancia)**: con la tupla de ventana se alimenta
un FNV-1a independiente que se reinicia cada 32 muestras aceptadas; al
completar la ventana se guarda su hash en un conjunto acotado (1024, FIFO).
Las ventanas con las 32 tuplas idénticas se ignoran (dispositivo en reposo
a ritmo de polling = no es evidencia). Si un hash de ventana se repite, hay
replay: `replaySuspected = true`. El conjunto **sobrevive a `reset()`** (un
reset no borra la memoria de repetición) pero sí se acota en tamaño.
Efecto en `evaluate`: estado forzado a `measuring` (fail-closed, contadores
a 0), score/confianza calculados se conservan solo como forense, y se antepone
la firma `replay-attack` (riesgo 1.0, confianza 1.0) como firma principal.

**Desafío-respuesta**: `Challenge { t, category 0..15, trusted }` (buffer
2048). El host muestra estímulos impredecibles y la siguiente pulsación
(botón/clic/tecla down, en orden temporal, sin reutilizar respuestas) en
`[t, t+2000]` cuenta como respuesta. Con >= 4 desafíos:

- `challengeRisk = clamp(0.5*linear(noContestadas, 0.1, 0.6) +
  0.3*linear(anticipadas, 0.05, 0.5) + 0.2*cvComponente)` donde
  anticipadas = share con RT < 80 ms (imposible ante estímulo impredecible;
  reacción humana ~150-250 ms) y `cvComponente = 1 - linear(cv(RT), 0.08, 0.35)`
  si hay >= 4 respuestas (0 si no).
- Señal `challenge` = challengeRisk, peso final 0.10 tras `analog`.
- Confianza: `+= respuestas`.
- Firma `challenge-evader`: riesgo = challengeRisk directo (no pasa por
  `combine`), gate >= 4 desafíos.
- Los desafíos cuentan como eventos globales para `trustedShare`.

Perfiles v1.2 (carpeta Python genera `vectors.json`): `challengeHuman`
(cada estímulo respondido en 190-275 ms con jitter: `human`),
`challengeIgnored` (conducta humana pero estímulos sin responder: firma
`challenge-evader` presente), `replayAttack` (misma secuencia de 48 sucesos
dos veces desplazada +10 s con `maxAgeMs=120000`: `replay-attack`, estado
`measuring` forzado).

### 3.7 MAX MODE — monitorización extrema con garantías éticas mínimas

`maxMode` + `maxModeEthicsAck` (config, ambos `false` por defecto; en la ABI
C, `ist_set_max_mode(handle, enabled, acknowledge)` para no cambiar el layout
de `ist_config`). Sin reconocimiento explícito, MAX MODE **no se activa** y
el intento queda en el audit log. Es el modo laboratorio/crudo: rastrea
**las teclas exactas** (identidad de tecla como id opaco 0..1023, nunca el
carácter escrito), **los clics exactos** (coordenadas completas en orden) y
todo lo demás con fidelidad total, renunciando a la ligereza del modo regular.
El algoritmo de veredicto no cambia salvo por la retención ×4
(pointer 16384, resto 8192: en streams largos retiene más historia).

**Seguridad ética mínima (no negociable, también en MAX MODE):**

1. **Doble opt-in**: `maxMode && maxModeEthicsAck`. Activar sin ack se deniega
   y se audita (`max_mode_denied`). El reconocimiento es del desarrollador;
   el consentimiento del usuario final es responsabilidad del host.
2. **Sin contenido, jamás**: no existe ninguna API que capture texto
   tecleado, contraseñas, portapapeles ni contenido de inputs. La identidad
   de tecla es un entero opaco; la librería nunca lo decodifica a caracteres.
3. **Marca sensible por muestra**: `feedKeyExact(..., sensitive=true)` /
   `feedClickExact(..., sensitive=true)` descartan la identidad exacta (solo
   queda timing+categoría numérica) — p. ej. campos de contraseña. Cada
   descarte se cuenta en el informe (`sensitiveOmitted`).
4. **Retención acotada y borrado**: anillos exactos de 8192 (teclas/clics) y
   de orden de alimentación; `clearMaxTrace()` los vacía; `reset()` también
   vacía la traza exacta. Nada sale de la instancia sin que el host llame a
   `debugReport()` (la librería no usa red ni disco).
5. **Auditoría interna**: cada activación, denegación, exportación de informe
   y borrado queda en un audit log (máx. 1024) incluido en el propio informe.
6. En MAX MODE la traza es un dato personal potencial (ritmos e identidades):
   trátala como tal (minimización, consentimiento, plazos). Está pensada
   para diagnóstico, calibración y apps propias consentidas — no para
   vigilancia encubierta.

**API MAX MODE**: `feedKeyExact(t, kind, keyId 0..1023, category, trusted, sensitive=false)`,
`feedClickExact(x, y, t, kind, button, trusted, sensitive=false)` (ambas
alimentan también el buffer numérico normal), `setMaxMode(enabled, ack)`,
`clearMaxTrace()`, `debugReport()` (dict en Python, JSON en el resto y en la
ABI vía `ist_debug_report`) con además: `ethicsAck`, `audit[]`,
`exactKeys[{t,kind,key}]`, `exactClicks[{x,y,t,kind,button}]`,
`sensitiveOmitted`, `feedLog`, `maxFeedRun`, `quantizedShare4ms`, conteos por
buffer, métricas/señales crudas y desafíos con su RT. Fuera de MAX MODE las
listas exactas van vacías y el registro de orden no se guarda.

## 4. Firmas de agente

`combine(pesos, minStrong)`: igual que una señal, y además
`factor = linear(strong, 1, max(2, minStrong))` donde `strong` cuenta valores
`>= 0.60`; `risk = clamp(media * factor, 0, 1)`. Devuelve riesgo 0 si no hay
ninguna métrica.

`exactRhythm` = `clickRhythm` si no es nulo, si no `keyRhythm`.
`trustedShare` debe existir (>= 8 eventos globales).

| Firma                  | Compuerta                                                     | Pesos                                                                                                                                                                            | minStrong |
| ---------------------- | ------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------- |
| `openai-skydive`       | trusted >= 0.8, downs >= 10, navegación >= 4, `warp` presente | burst .20, cadence .14, warp .18, noApproach .14, hover .14, clickHold .10, density .10                                                                                          | 3         |
| `os-computer-use`      | trusted >= 0.8                                                | puntero: warp .30, noApproach .20, hover .20, clickHold .15, density .15 (min 2); teclado: zeroHold .50, exactRhythm .30, orphanText .20 (min 2). Riesgo = max(puntero, teclado) | 2         |
| `cdp-automation`       | trusted <= 0.6, eventos >= 10                                 | untrusted .35, exactRhythm .30, noApproach .20, clickHold .10, zeroHold .05                                                                                                      | 2         |
| `cloud-browser-agent`  | trusted <= 0.7, (inputs >= 3 o navegación >= 4)               | untrusted .25, paste .30, orphanText .20, noApproach .15, exactRhythm .10                                                                                                        | 2         |
| `llm-text-agent`       | inputs >= 3, keyDowns <= inputs*0.3                           | orphanText .50, paste .25, textRhythm .25                                                                                                                                        | 2         |
| `headless-input-agent` | (buttonDowns + discreteEvents) >= 8                           | buttonRhythm .30, zeroButtonHold .25, discreteRhythm .25, axisUniformity .20                                                                                                     | 2         |

Se descartan firmas con riesgo 0. Orden: riesgo descendente; empate por orden de
catálogo (skydive, os, cdp, cloud, text, headless, challenge, replay).

`signatureConfidence = clamp((downs + keyDowns + inputs + floor(moves/4) + buttonDowns + discreteEvents) / 30, 0, 1)`.

## 4.1 Interoperabilidad (requisito de producto)

Cada port debe poder integrarse en **cualquier** app, framework o librería, no
solo en una demo propia:

1. **Cero dependencias de terceros** en el núcleo. Solo la biblioteca estándar
   del lenguaje (Rust std, Python stdlib, C# BCL, Kotlin/JVM stdlib de Kotlin,
   Swift Foundation opcional, Zig std, C++ std).
2. **Cero acoplamiento a framework**: prohibido importar Tauri, Electron, SDL,
   Godot, Unity, Android, SwiftUI, Qt, etc. dentro del detector. Los adaptadores
   van, si existen, en un archivo aparte y son opcionales.
3. **Sin estado global mutable**: todo vive en una instancia/handle. Dos
   instancias simultáneas deben ser independientes y dar resultados idénticos;
   cargar la librería dos veces no debe romper nada.
4. **Sin efectos externos**: ni red, ni disco, ni variables de entorno, ni reloj
   del sistema, ni aleatoriedad. El resultado depende solo de las muestras.
5. **Frontera segura**: las entradas inválidas se rechazan con códigos/valores,
   nunca con excepciones, panics, abortos ni aserciones que crucen la API
   pública.
6. **Artefacto consumible**: cada port produce el artefacto normal de su
   ecosistema (crate + staticlib/cdylib, jar, assembly .NET, staticlib+header,
   módulo Zig, paquete Python) y una API idiomática.
7. **ABI C común** en `spec/include/isthatanai.h` (`ISTHATANAI_ABI_VERSION`
   = 1) para Rust, C++, Zig y Swift: handle opaco, solo tipos primitivos, sin
   callbacks, sin memoria que el llamador deba liberar, ids y versión en
   memoria estática. Opcional y documentada en C#, Kotlin y Python.
8. **Prueba de consumidor externo** obligatoria: además de los tests internos,
   un programa mínimo fuera del proyecto (C que enlaza la staticlib, Java que
   usa el jar, C# que referencia el DLL, C que llama a la ABI) debe compilar,
   ejecutarse y validar al menos un veredicto contra los vectores.

### 4.2 Modelo antimanipulación (frontend y cliente hostil)

La librería corre en el cliente: quien controle el proceso puede leerla,
parchearla o alimentarla con datos falsos fabricados a mano. Ningún detector
cliente es "a prueba de trampas" en sentido absoluto, y esta librería no
finje lo contrario. Lo que sí hace, por capas:

1. **Subir el coste de falsificar conducta**: firmas conductuales (ritmo,
   holds, trayectorias), integridad de reloj y fail-closed. Un guion simple
   (replay, pulsos exactos, teletransportes) se detecta; uno sofisticado que
   sintetice jitter humano creíble en todo es trabajo de ingeniería continua.
2. **Huellas de replay en instancia** (§3.6): reenviar una grabación dentro
   de la misma instancia (aunque se desplace en el tiempo) se detecta aunque
   se llame a `reset()`; el conjunto de huellas sobrevive al reset.
3. **Desafío-respuesta** (§3.6): estímulos impredecibles del host no se
   pueden responder con una grabación previa; ignorarlos o anticiparlos
   puntúa como riesgo.
4. **Hash de cadena** (§3.6): integridad del stream cliente→servidor,
   detección de pérdida/inyección en tránsito y deduplicación entre
   sesiones (mismo hash = mismo stream).

**La defensa que sí cierra el modelo es servidor**: el cliente envía los
eventos numéricos (con su `streamHash`), y el servidor recomputa el veredicto
con estos mismos ports (conformance idéntica) además de comparar el hash
recibido con el recomputado. El veredicto del cliente es entonces solo una
pista de UX; el vinculante es el del servidor, donde el atacante no controla
el código. Recomendado siempre que exista backend. Sin backend, acepta el
riesgo residual: la librería sube el precio del fraude, no lo imposibilita.

**MAX MODE (§3.7) es la excepción consciente**: rastrea identidades exactas
a cambio de detalle, con doble opt-in, descartes por sensibilidad, retención
acotada y auditoría. Nunca captura contenido (texto/contraseñas/portapapeles
no tienen API). Si no puedes explicar a tus usuarios qué guarda MAX MODE y
por qué, no lo actives.

## 5. API pública (idéntica en todos los lenguajes)

```
Detector(config)
  feedPointer(x, y, t, kind, pointerType, trusted)
  feedClick(x, y, t, kind, button, trusted)
  feedKey(t, kind, category, trusted)
  feedScroll(dx, dy, t, trusted, source)
  feedInput(t, inputType, trusted)
  feedButton(t, kind, button, trusted)          (v1.1)
  feedAxis(t, axis, value, trusted)             (v1.1)
  feedDiscrete(t, category, trusted)            (v1.1)
  feedChallenge(t, category, trusted)           (v1.2)
  streamHash() -> u64                           (v1.2, integridad del stream)
  feedKeyExact(t, kind, keyId, category, trusted, sensitive?)   (MAX MODE)
  feedClickExact(x, y, t, kind, button, trusted, sensitive?)    (MAX MODE)
  setMaxMode(enabled, ack) / clearMaxTrace() / debugReport()    (MAX MODE)
  evaluate(now?) -> Verdict { state, score, confidence, spanMs, signature, signatureRisk, signatures[] }
  reset()
  rejectedCount()
```

`config`: `maxAgeMs` (15000), `confirmations` (3), `decisiveSignatures` (false).
Los valores se acotan; una config hostil no puede desactivar el fail-closed.

Metadatos de la ABI: `ist_abi_version() == 1` e `ist_version() == "0.1.0"`
(cadena estática idéntica en todos los ports).

## 6. Vectores de conformidad

Diecinueve perfiles deterministas (mismos en todos los ports; los 14 primeros fijan v1.0/v1.1+calibración y los 5 últimos v1.2/MAX):

- `human`: 12 clics irregulares, 80 moves por clic con aproximación, holds
  70-115 ms, 40 teclas irregulares, 20 inputs precedidos de keydown, 20 scrolls
  de delta muy variable. `trusted = 1`.
- `bot`: 20 clics exactos cada 200 ms, 8 moves por clic, hold 15 ms, 40 teclas
  cada 80 ms, hold 15 ms, 20 scrolls fijos de 100, 20 inputs precedidos.
  `trusted = 1`.
- `skydive`: 14 clics cada ~200 ms, 2 moves por clic (salto de 300 px y objetivo),
  hold 2 ms, sin teclado/scroll. `trusted = 1`.
- `hostile`: NaN, Infinity, tiempos negativos y desordenados; todo rechazado.
- `touchHuman` (v1.1): como `human` pero moves táctiles (`pointerType 2`). `trusted = 1`.
- `touchBot` (v1.1): moves táctiles con saltos en <24 ms, clics cada 200 ms exactos, hold 2 ms. `trusted = 1`.
- `cliAgent` (v1.1): sin ratón; inputs `insertText` cada 50 ms exactos, 0 keydowns, `trusted = 1`.
- `gamepadBot` (v1.1): sin interfaz; botones down cada 150 ms exactos con hold 3 ms y un eje con diferencias constantes. `trusted = 1>.
- `sensorHuman` (v1.1): eventos discretos irregulares y botones con holds 70-120 ms. `trusted = 1`.
- `fastHumanKeys` (v1.1, calibración): mecanógrafo experto, intervalos down→down de ~50-115 ms con jitter, holds 35-65 ms, 80 teclas. Debe salir `human`.
- `proGamerButtons` (v1.1, calibración): botones cada 110-190 ms con jitter, holds 45-90 ms, eje variable. Debe salir `human`.
- `slowSwitchHuman` (v1.1, calibración): escaneo por interruptor, sucesos cada 650-950 ms, holds 150-350 ms. Debe salir `human`.
- `pollBotExtreme` (v1.1, calibración): eje a 1000 Hz exacto, botones cada 8 ms con hold de 1 ms, discretos cada 16 ms. Debe salir `ai` con `headless-input-agent`.
- `challengeHuman` (v1.2): 8 estímulos respondidos en 190-275 ms con jitter. Debe salir `human`.
- `challengeIgnored` (v1.2): misma conducta pero estímulos sin responder. Firma principal `challenge-evader`.
- `replayAttack` (v1.2): la misma secuencia de 80 sucesos tres veces desplazada. Firma `replay-attack`, estado `measuring` forzado.
- `maxModeLong` (v1.2): 6000 moves retenidos con MAX MODE activo. Veredicto fijado por el generador.

Los valores esperados exactos se publican en `spec/vectors.json` y cada port los
verifica con tolerancia `1e-9` en score/confianza/riesgos y comparación exacta de
estado y firma.
