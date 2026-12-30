// Generador del laboratorio honesto (Etapa 8). Script independiente, sin
// dependencias nuevas: importa los MISMOS perfiles y la MISMA evaluación que
// tests/lab-report.test.ts y vuelca la tabla medida a LAB_REPORT.md (raíz).
//
// Sin red, sin storage, sin DOM al importar. Los datos son solo números.

import {
  AGENT_SIGNATURE_THRESHOLD,
  agentSignatureDetectsAI,
  agentSignatureRisk,
  type ClickSample,
  detectAgentSignatures,
  type PointerSample,
  SYNTHETIC_AI_THRESHOLD,
} from "../packages/typescript/src/index";
import { evaluateAll, LAB_PROFILES, type LabRow } from "../packages/typescript/tests/lab-profiles";

const DATE = "2026-11-26";
const DECISIVE_DATE = "2026-11-30";
const fmt = (value: number | null): string => (value === null ? "—" : value.toFixed(4));
const yesNo = (value: boolean): string => (value ? "sí" : "no");

function truthLabel(row: LabRow): string {
  return row.truth === "human" ? "humano" : "agente";
}

type Align = "left" | "right";

/**
 * Tabla markdown ya formateada como la espera Biome: cada celda se acolcha a
 * el ancho máximo de su columna y las columnas numéricas (`---:`) se alinean
 * a la derecha. Así el reporte generado no necesita retoques a mano.
 */
function markdownTable(headers: string[], aligns: Align[], rows: string[][]): string {
  const widths = headers.map((header, i) =>
    Math.max(header.length, ...rows.map((row) => row[i].length)),
  );
  const line = (cells: string[]): string =>
    `| ${cells
      .map((cell, i) => (aligns[i] === "right" ? cell.padStart(widths[i]) : cell.padEnd(widths[i])))
      .join(" | ")} |`;
  const rule = widths.map((width, i) =>
    aligns[i] === "right" ? `${"-".repeat(width - 1)}:` : "-".repeat(width),
  );
  return [line(headers), line(rule), ...rows.map(line)].join("\n");
}

function mainTable(rows: LabRow[]): string {
  return markdownTable(
    ["Perfil", "Señal", "Score", "Veredicto", "¿Detectado?", "Esperado", "Limitaciones"],
    ["left", "left", "right", "left", "left", "left", "left"],
    rows.map((row) => [
      row.profile,
      row.signal,
      fmt(row.score),
      row.band,
      yesNo(row.detected),
      truthLabel(row),
      row.note,
    ]),
  );
}

function decisiveTable(rows: LabRow[]): string {
  return markdownTable(
    ["Perfil", "Score base", "Riesgo sintético", "Veredicto decisivo", "¿Detectado?", "Esperado"],
    ["left", "right", "right", "left", "left", "left"],
    rows.map((row) => [
      row.id,
      fmt(row.score),
      fmt(row.syntheticRisk),
      row.decisiveDetected ? "ai" : "human",
      yesNo(row.decisiveDetected),
      truthLabel(row),
    ]),
  );
}

function signalTable(rows: LabRow[]): string {
  return markdownTable(
    ["Perfil", "mouse", "click", "scroll", "keyboard"],
    ["left", "right", "right", "right", "right"],
    rows.map((row) => [
      row.id,
      fmt(row.mouseScore),
      fmt(row.clickScore),
      fmt(row.scrollScore),
      fmt(row.keyboardScore),
    ]),
  );
}

/**
 * [SIMULATED] Skydive: computer use del escritorio con eventos REALES
 * (trusted). Misma construccion determinista que el test de firmas
 * (cifras publicas: 300 clics/min, clic casi instantaneo). No es una
 * traza real de Skydive.
 */
function skydiveProfile(clicks = 14): { points: PointerSample[]; clicks: ClickSample[] } {
  const points: PointerSample[] = [];
  const out: ClickSample[] = [];
  let seq = 1;
  for (let i = 0; i < clicks; i += 1) {
    const t = i * 200 + (i % 3) * 4;
    const x = 120 + (i % 5) * 180;
    const y = 140 + (i % 4) * 160;
    points.push({ seq: seq++, x: x + 300, y, t: t - 24, kind: 0, pointerType: 0, trusted: 1 });
    points.push({ seq: seq++, x, y, t: t - 10, kind: 0, pointerType: 0, trusted: 1 });
    out.push({ seq: seq++, x, y, t, kind: 0, button: 0, trusted: 1 });
    out.push({ seq: seq++, x, y, t: t + 2, kind: 1, button: 0, trusted: 1 });
  }
  return { points, clicks: out };
}

/**
 * [SIMULATED] Humano rapido: clics frecuentes pero con trayecto continuo,
 * hover y clic de duracion normal. No debe activar la firma de Skydive.
 */
function fastHumanProfile(clicks = 14): { points: PointerSample[]; clicks: ClickSample[] } {
  const points: PointerSample[] = [];
  const out: ClickSample[] = [];
  let seq = 1;
  let t = 0;
  for (let i = 0; i < clicks; i += 1) {
    const x = 100 + (i % 5) * 150;
    const y = 120 + (i % 4) * 140;
    const interval = 180 + ((i * 37) % 80);
    for (let step = 0; step < 25; step += 1) {
      const remaining = 400 * (1 - step / 24) ** 3;
      points.push({
        seq: seq++,
        x: x + remaining,
        y,
        t: t - 260 + step * 10,
        kind: 0,
        pointerType: 0,
        trusted: 1,
      });
    }
    out.push({ seq: seq++, x, y, t, kind: 0, button: 0, trusted: 1 });
    out.push({ seq: seq++, x, y, t: t + 70, kind: 1, button: 0, trusted: 1 });
    t += interval;
  }
  return { points, clicks: out };
}

function agentSignatureTable(): string {
  const skydiveTop = detectAgentSignatures(skydiveProfile())[0];
  const fastRisk = agentSignatureRisk(fastHumanProfile());
  const humanRisks = LAB_PROFILES.filter((profile) => profile.truth === "human").map((profile) =>
    agentSignatureRisk({
      points: profile.mouse,
      clicks: profile.clicks,
      scrolls: profile.scrolls,
      keys: profile.keys,
      inputs: profile.inputs,
    }),
  );
  const maxHumanRisk = Math.max(0, ...humanRisks);
  return markdownTable(
    ["Perfil simulado", "Firma esperada", "Riesgo", `¿Decisiva (≥ ${AGENT_SIGNATURE_THRESHOLD})?`],
    ["left", "left", "right", "left"],
    [
      [
        "[SIMULATED] Skydive (trusted, ~5 clic/s)",
        skydiveTop?.id ?? "ninguna",
        fmt(skydiveTop?.risk ?? 0),
        yesNo(agentSignatureDetectsAI(skydiveTop?.risk ?? 0)),
      ],
      [
        "[SIMULATED] humano rápido con trayecto",
        "ninguna",
        fmt(fastRisk),
        yesNo(agentSignatureDetectsAI(fastRisk)),
      ],
      [
        `${humanRisks.length} perfiles humanos del laboratorio`,
        "ninguna",
        fmt(maxHumanRisk),
        yesNo(agentSignatureDetectsAI(maxHumanRisk)),
      ],
    ],
  );
}

function buildReport(rows: LabRow[]): string {
  const undetectedAgents = rows.filter((row) => row.truth === "agent" && !row.detected);
  const replay = rows.find((row) => row.id === "human-keyboard-replay");
  const naive = rows.find((row) => row.id === "naive-bot-combined");
  const naiveKeyboard = rows.find((row) => row.id === "naive-bot-keyboard");

  return `# Laboratorio honesto — Etapa 8

> **SIMULATED PROFILES, NOT REAL-AGENT SESSIONS.**
> Perfiles **simulados**, no sesiones de agentes reales. La única fila
> \`REAL-DERIVED\` es un volcado **numérico** de una sesión humana de teclado
> grabada el 2026-11-26; no es una traza de agente. Nadie ejecutó a Grok Bot ni
> a otro agente para producir estas filas. Los veredictos son probabilísticos:
> esta tabla mide **qué detecta hoy la librería**, no cuánto dura en la vida real.

- Fecha: ${DATE}
- Comandos: \`bun test packages/typescript/tests/lab-report.test.ts\` y \`bun tools/lab-report.ts\`
- Código: \`packages/typescript/tests/lab-profiles.ts\` (perfiles) y
  \`tests/lab-report.test.ts\` (mismas bandas, verificadas).

## Resultados medidos

${mainTable(rows)}

\`¿Detectado?\` = el veredicto fue **agente** (score ≥ 0.55). \`Esperado\` es la
etiqueta de origen del perfil, no un deseo: cuando \`Esperado = agente\` y
\`¿Detectado? = no\`, hay un **falso negativo** y se dice aquí.

### Modo decisivo (opt-in, medido el ${DECISIVE_DATE})

\`decisiveSyntheticDetection: true\` permite que la evidencia sintética decisiva
cambie el veredicto aunque el score calibrado sea bajo. El umbral es
${SYNTHETIC_AI_THRESHOLD}; el **score por defecto no se toca**, solo se emite un
veredicto alternativo para quien acepta esa recalibración. Las mismas muestras
alimentan ambas tablas.

${decisiveTable(rows)}

### Firmas de agente (catálogo, sin tocar el score)

Además del score, la sesión se compara con un catálogo numérico de familias de
agentes: computer use de OpenAI (**Skydive**), computer use genérico del sistema
operativo, automatización CDP (Playwright/Puppeteer/Selenium), navegadores en la
nube y agentes de texto. Cada firma exige varias señales fuertes independientes
(warp del cursor, cadencia de ráfaga, hover casi nulo, clic seco, holds nulos,
eventos no confiables, pegado dominante, ritmo de fórmula); una sola señal no
decide.

${agentSignatureTable()}

Los perfiles Skydive/humano rápido se construyen en este generador con la misma
construcción determinista que \`packages/typescript/tests/agent-signatures.test.ts\`; no se añaden a
\`LAB_PROFILES\` para no alterar la tabla calibrada de ocho perfiles. Son
**simulaciones deterministas** construidas con cifras públicas (300 clics/min de
Skydive en modo Fastest, clic casi instantáneo), no trazas reales. En la ruta por
defecto las firmas solo se exponen con \`getAgentSignatures()\`; el veredicto
decisivo sigue requiriendo \`decisiveSyntheticDetection: true\`.

### Desglose por señal (score 0 = humano, 1 = agente; «—» = sin evidencia)

${signalTable(rows)}

## Metodología

1. **Perfiles deterministas.** Generadores con LCG de semilla fija (sin
   \`Math.random\`, sin dependencias). Ningún dato contiene teclas, texto,
   red, storage ni DOM; solo \`t\`, duraciones, magnitudes y categorías 0..7.
   Toda fila se etiqueta \`SIMULATED\` o \`REAL-DERIVED\` en su propio nombre.
2. **Fuentes.** ratón/clic/scroll humanos y de bots: generadores imitando los
   perfiles ya calibrados en \`tests/fleet-calibration.test.ts\` y
   \`tests/e2e-retune.test.ts\`. Teclado humano \`REAL-DERIVED\`: la sesión
   grabada \`calibracion-teclado(1).json\` (mediana IKI 189ms, hold 94ms,
   pausas de 1000/6813ms), volcada solo como \`[t, kind, category]\`.
   Teclado de agente naive: IKI fijo 7ms y hold 10ms, en la banda de las
   referencias públicas (Browser Use 5.31ms, Skyvern 9.52ms, Manus 1.39ms,
   FP-Agent arXiv:2605.01247). El humano de referencia CMU tiene IKI p50 191ms.
3. **Evaluación.** Un \`ScoreComputer\` **nuevo por fila** (sin EMA arrastrado):
   \`evaluate(mouse, windowMs, clicks, scrolls, keys, inputs)\`. Se exige
   evidencia mínima por señal (10 movimientos, 10 clics, 8 scrolls, o las vías
   de teclado calibradas). Bandas: \`≤ 0.25\` (HUMAN_MAX) → humano,
   \`≥ 0.55\` (AI_MIN) → agente; entre medias, **duda** (no cuenta como éxito).
   El test además confirma el bot naive con \`IsThatAnAI\` usando un reloj
   \`now\` inyectado y eventos sintéticos ordenados por \`timeStamp\`.
4. **Repetibilidad.** Los mismos perfiles alimentan el test y este script a
   través de \`evaluateProfile()\`; las cifras de arriba son las que imprimen
   ambos, no valores reescritos a mano.
5. **Modo decisivo.** La segunda tabla usa \`syntheticPatternRisk()\` sobre las
   mismas muestras numéricas: ciclos de clic/scroll/teclado y comparación de las
   dos mitades del teclado cuando la grabación se repite. No hay red ni storage.

## Honestidad: lo que NO se detecta

- **Agente humanizado: detectado SOLO en modo decisivo.** En la ruta por
  defecto siguen siendo falsos negativos (${undetectedAgents.map((row) => fmt(row.score)).join(" y ")}):
  el jitter de ciclo corto rompe \`exactRhythm\` e \`intervalRegularity\`.
  Con \`decisiveSyntheticDetection: true\` el riesgo sintético es
  ${rows
    .filter((row) => row.id.startsWith("humanized-agent"))
    .map((row) => fmt(row.syntheticRisk))
    .join(" y ")}
  y el veredicto pasa a \`ai\`. Un agente con acceso al código puede disfrazarse
  mejor todavía.
- **Replay idéntico: marcado en modo decisivo.** La sesión humana real repetida
  dos veces (\`${replay?.id ?? "human-keyboard-replay"}\`, score
  ${fmt(replay?.score ?? null)}, riesgo ${fmt(replay?.syntheticRisk ?? null)})
  queda como humana en la ruta calibrada; el modo decisivo compara ambas
  mitades en memoria y la marca como replay. Sigue sin detectarse una grabación
  idéntica tras recargar la página: eso exigiría persistencia o servidor.
- **Mouse del bot naive, insuficiente por sí solo:** ${fmt(naive?.mouseScore ?? null)}
  (banda de duda). La detección global del bot naive (${fmt(naive?.score ?? null)})
  viene de clics+scroll y roza AI_MIN: un cambio de jitter podría hacerla caer
  en duda.
- **Bot naive de teclado:** ${fmt(naiveKeyboard?.score ?? null)} se detecta
  porque su cadencia es perfectamente regular. Eso es una traza sintética, no
  la medición de un agente real ejecutándose aquí.
- **Firmas de agente: heurísticas, no atestación.** El perfil de Skydive es una
  simulación con sus cifras públicas, no una captura del producto real. Un agente
  que controle aplicaciones nativas fuera de la página no genera ningún evento
  observables aquí; la firma solo describe lo que la página recibe.
- **Muestra pequeña:** un solo sujeto humano real, y ratón/clic/scroll humano
  son simulaciones. No hay medición de falsos positivos sobre población, ni de
  dispositivos móviles/tablets, ni de accesibilidad.
- **Veredictos, no verdad:** el código corre en el navegador; un bot que lo
  parchea o que genera eventos confiables de verdad puede evadirlo. Sin
  servidor no se puede comparar una grabación entre sesiones.

## Reglas respetadas

Cero red, cero almacenamiento persistente, cero cookies/fingerprinting, nunca
se guarda qué tecla se pulsó (solo tiempos y categorías numéricas). Importar
estos módulos no toca \`window\`, \`document\` ni \`navigator\`.
`;
}

const rows = evaluateAll();
const markdown = buildReport(rows);
const output = new URL("../LAB_REPORT.md", import.meta.url);
await Bun.write(output, markdown);
console.log(`LAB_REPORT.md escrito: ${output.pathname}`);
console.log(`\n${markdown}`);
