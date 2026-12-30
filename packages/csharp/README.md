# Port C# de `is-that-an-ai native v1`

Implementación nativa en C# del detector, más un ejecutable de conformidad y un
consumidor externo. Reproduce exactamente la referencia Python de `spec/SPEC.md`
(score, confianza, span, estado y firmas) y no tiene dependencias de terceros:
solo BCL (`System`, `System.Collections.Generic`, `System.Reflection` en los tests).

```
packages/csharp/
├── IsThatAnAi/Detector.cs   Librería completa (namespace público IsThatAnAi)
├── Tests/Program.cs         Conformidad + pruebas de seguridad
├── Consumer/Program.cs      Consumidor externo que solo referencia el DLL
└── README.md
```

Los artefactos generados son `IsThatAnAi.dll`, `conformance.exe` y
`consumer.exe`. La librería no incluye ningún test ni código de consola.

## Requisitos

- Windows con el compilador heredado de .NET Framework 4.x:
  `C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe`.
- No hace falta .NET SDK, NuGet ni Visual Studio. C# 5 es el límite del
  compilador usado; `Detector.cs` evita interpolación de strings, `nameof`,
  tuplas, `records`, `init` y miembros con cuerpo de expresión.

## Compilación

Compilar la librería como assembly:

```powershell
& 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe' /nologo /langversion:5 /optimize+ /target:library /out:packages\csharp\IsThatAnAi.dll packages\csharp\IsThatAnAi\Detector.cs
```

Compilar la conformidad **referenciando el DLL** (no recompilando el detector):

```powershell
& 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe' /nologo /langversion:5 /optimize+ /out:packages\csharp\conformance.exe /r:packages\csharp\IsThatAnAi.dll packages\csharp\Tests\Program.cs
& .\packages\csharp\conformance.exe
```

Compilar y ejecutar el consumidor externo:

```powershell
& 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe' /nologo /langversion:5 /optimize+ /out:packages\csharp\consumer.exe /r:packages\csharp\IsThatAnAi.dll packages\csharp\Consumer\Program.cs
& .\packages\csharp\consumer.exe
```

El ejecutable de conformidad imprime `PASS`/`FAIL` por aserción y devuelve
código de salida 1 si falla cualquier comprobación. El consumidor valida
`skydive` (estado `ai`, firma `openai-skydive`) usando únicamente la API pública
del DLL.

## API pública

Namespace `IsThatAnAi`. Todo el estado vive en la instancia; no hay estado global
mutable ni buffers estáticos.

```csharp
Config config = new Config();
config.MaxAgeMs = 15000;        // se acota a 1000..120000
config.Confirmations = 3;       // se acota a 1..10
config.DecisiveSignatures = false;

Detector detector = new Detector(config);

detector.FeedPointer(x, y, t, kind, pointerType, trusted);
detector.FeedClick(x, y, t, kind, button, trusted);
detector.FeedKey(t, kind, category, trusted);
detector.FeedScroll(dx, dy, t, trusted, source);
detector.FeedInput(t, inputType, trusted);

Verdict verdict = detector.Evaluate();       // usa el último tiempo observado
Verdict withClock = detector.Evaluate(nowMs); // reloj monotónico de la app

Console.WriteLine(verdict.State);            // "human" | "ai" | "measuring"
Console.WriteLine(verdict.Score);
Console.WriteLine(verdict.Confidence);
Console.WriteLine(verdict.SpanMs);
Console.WriteLine(verdict.Signature);        // id de la firma principal o null
Console.WriteLine(verdict.SignatureRisk);
foreach (Signature signature in verdict.Signatures) { /* id, risk, confidence */ }

detector.Reset();
int rejected = detector.RejectedCount;
```

Tipos públicos: `Detector`, `Config`, `Verdict`, `Signature` y las muestras
numéricas `PointerSample`, `ClickSample`, `KeySample`, `ScrollSample`,
`InputSample` (solo lectura, para diagnóstico). `Detector` también expone
`AcceptedCount`, `RejectedCount`, `RollbackCount`, `IntegrityFailed`,
`MaxAgeMs`, `Confirmations`, `DecisiveSignatures` y contadores de buffer.

Cada `Detector` es independiente. Conviene una instancia por flujo de entrada o
pestaña; la clase no está sincronizada internamente, así que no se comparte una
misma instancia entre hilos sin sincronización externa.

## Integración

El detector no conoce ningún framework: no importa Unity, Godot, ASP.NET, MAUI
ni tipos de UI. Solo recibe números y devuelve un veredicto. Eso permite usarlo
como assembly, como proyecto referenciado o copiando el único `.cs`.

### Unity

1. Copiar `IsThatAnAi.dll` a `Assets/Plugins/` (o copiar
   `IsThatAnAi/Detector.cs` a `Assets/Scripts/`).
2. En el Inspector del DLL, marcar `Any Platform`. Con el backend Mono y
   `API Compatibility Level: .NET 4.x` el assembly se carga directamente.
3. Crear un `Detector` por jugador/sesión desde `Awake` o `Start`, alimentarlo
   desde los eventos de entrada y llamar a `Evaluate(Time.realtimeSinceStartup * 1000)`.
   Nunca usar `Time.time` para tiempos que puedan pausarse.

Para Unity moderno con IL2CPP o .NET Standard 2.1, la opción más portable es
copiar `Detector.cs` al proyecto o recompilarlo como `netstandard2.0` (ver más
abajo). El código es C# 5 válido y compila sin cambios en versiones modernas.

### ASP.NET (Framework 4.8)

Referenciar `IsThatAnAi.dll` desde el proyecto web y registrar un `Detector`
por sesión o por usuario, nunca uno global compartido:

```csharp
// Global.asax o un contenedor DI
container.Register<Detector>(() => new Detector(new Config()), Lifestyle.Scoped);
```

Los `Feed*` se llaman desde los endpoints que reciben telemetría numérica; el
servidor no necesita ver texto ni teclas. Para ASP.NET Core, recompilar el
mismo `Detector.cs` como `netstandard2.0` y registrarlo como `Scoped`.

### MAUI

Crear una class library `netstandard2.0` que incluya `Detector.cs` (o un
`<Compile Include="...\Detector.cs" Link="Detector.cs" />`) y referenciarla desde
el proyecto MAUI. Registrar el detector en `MauiProgram`:

```csharp
builder.Services.AddSingleton<Detector>(new Detector(new Config()));
```

Al ser singleton, la app debe usar una instancia por flujo de entrada; si hay
varias ventanas o usuarios simultáneos, registrar `Transient`/crear una por flujo.

### Godot C#

- Godot 3 (Mono, .NET Framework 4.7): agregar `IsThatAnAi.dll` al proyecto y
  referenciarlo desde el `.csproj`, o copiar `Detector.cs`.
- Godot 4 (.NET 6+): copiar `Detector.cs` al proyecto o compilarlo como
  `netstandard2.0`; el DLL heredado de .NET Framework no es el objetivo natural
  de ese runtime.

Alimentar el detector desde `_Input`/`_UnhandledInput` con coordenadas y
tiempos numéricos; jamás pasar el texto del evento.

### WinForms, WPF y bibliotecas .NET Framework

Agregar una referencia a `IsThatAnAi.dll` y consumir la API pública. No hay
inicialización global, hilos propios ni archivos de configuración.

### Recompilar con el SDK moderno (recomendado para .NET Core / 5+ / MAUI / Godot 4)

El mismo `Detector.cs` compila sin cambios con el SDK actual. Ejemplo de
`IsThatAnAi.csproj`:

```xml
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>netstandard2.0</TargetFramework>
    <LangVersion>latest</LangVersion>
    <Nullable>disable</Nullable>
    <ImplicitUsings>disable</ImplicitUsings>
  </PropertyGroup>
</Project>
```

No agrega dependencias: solo usa `System` y `System.Collections.Generic`. Para
publicar en NuGet o empaquetar en Unity/MAUI, ese assembly `netstandard2.0` es la
opción recomendada.

## Sin interfaz, sin ratón, sin teclado (v1.1)

Aditivo y retrocompatible (los vectores v1.0 no cambian): los movimientos
táctiles y de pluma cuentan como movimiento, el scroll de documento alimenta
la uniformidad si no hay wheel suficiente, y hay tres canales nuevos —
`FeedButton` (mando, interruptor, pedal), `FeedAxis` (stick, dial, mirada,
sensor continuo) y `FeedDiscrete` (CLI, sesión, sensor categórico) — para
apps sin interfaz, backends con sesiones interactivas, kioscos táctiles y
sensores. Alimentan las señales `discrete`/`analog` y la firma
`headless-input-agent` solo cuando hay datos; en batch sin interacción el
veredicto sigue siendo `measuring`, que es lo correcto.

Calibración con telemetría humana real (14 perfiles en la suite): reacción
~200-250 ms, tecleo récord ~150 PPM sostenido con holds ≥30 ms, pulsación
humana 35-140 ms frente al corte de 5 ms, pros 180-400 APM irregulares,
escaneo por interruptor ~1 s/ítem protegido por la guarda `mu > 600` en el
ritmo, y polling HID exacto de 1-8 ms en el extremo bot (`pollBotExtreme`).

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

- **Solo números.** La API no acepta strings, texto, teclas, títulos de ventana
  ni rutas. Las teclas se reducen a categoría 0..7 y las entradas a tipo 0..5.
  El test de conformidad verifica por reflexión que ningún método público ni
  constructor de `Detector` recibe `string`.
- **Validación por buffer.** Cada buffer mantiene su propio `lastTime`; un
  `t < lastTime - 5` se rechaza y cuenta como rollback. Tres rollbacks dejan la
  sesión en `integrityFailed` de forma pegajosa hasta `Reset()`.
- **Rechazo de datos hostiles.** Se rechazan `NaN`, `Infinity`, tiempos
  negativos, coordenadas no finitas y enums fuera de rango. `trusted` se
  normaliza a 0 o 1.
- **Integridad global.** `evaluate` marca `integrityFailed` si
  `rejected >= 3 && rejected * 2 > accepted + rejected`, o si el `now` recibido
  es anterior a `lastTime - 5`. En ese estado siempre devuelve `measuring`,
  score 0 y confianza 0.
- **Memoria acotada.** Puntero 4096 muestras; clic, tecla, scroll e input 2048.
  Al superar la capacidad se descarta la muestra más antigua.
- **Config hostil acotada.** `maxAgeMs` 1000..120000 (NaN usa 15000),
  `confirmations` 1..10 (NaN usa 3) y `decisiveSignatures` solo por opt-in.
- **Fail closed.** Sin evidencia o con `confidence < 0.35` el estado es
  `measuring`, nunca `human`. Un estado ya decidido se conserva hasta que el
  opuesto alcance las confirmaciones.
- **Sin efectos externos.** No hay red, disco, variables de entorno,
  aleatoriedad, reloj del sistema, P/Invoke ni procesos. `Evaluate()` usa el
  último tiempo observado; `Evaluate(now)` usa el número que pasa la app.
- **Sin excepciones en la ruta pública.** Entradas inválidas se cuentan como
  rechazos y no lanzan. Las operaciones de evaluación están acotadas y no
  dependen de memoria dinámica no controlada.
- **Sin estado global mutable.** Solo hay constantes y tablas de pesos
  inmutables. Dos instancias simultáneas son independientes y producen los
  mismos valores (verificado en la suite y en el consumidor).

## Conformidad

Tolerancia 1e-9 en score, confianza y riesgos; estado y orden de firmas exactos.
Referencia: `spec/vectors.json` y `packages/python/isthatanai/detector.py`.

| Perfil       | Estado    | Score               | Confianza          | Span  | Firma principal | Riesgo             | Rechazos |
| ------------ | --------- | ------------------- | ------------------ | ----- | --------------- | ------------------ | -------- |
| human        | human     | 0.05024937404049376 | 1                  | 11120 | —               | 0                  | 0        |
| bot          | ai        | 0.5820143052143052  | 1                  | 6900  | os-computer-use | 0.5546975546975547 | 0        |
| skydive      | ai        | 0.8787878787878789  | 0.7766666666666667 | 2630  | openai-skydive  | 1                  | 0        |
| hostile      | measuring | 0                   | 0                  | 0     | —               | 0                  | 11       |
| insufficient | measuring | 0                   | 0                  | 0     | —               | 0                  | 0        |

La suite incluye además: confirmaciones (3 evaluaciones), rollback de reloj
pegajoso hasta `reset`, buffers acotados, clamps de configuración, ingesta
inválida, normalización de `trusted`, rollback por buffer, integridad por
proporción de rechazos, fail-closed, firma decisiva opt-in, independencia entre
instancias, API sin strings y determinismo.

Orden de acumulación exacto del score: mouse 0.28, click 0.30, keyboard 0.24,
scroll 0.10, guardrail 0.08. Orden del catálogo de firmas: skydive, os, cdp,
cloud, text.
