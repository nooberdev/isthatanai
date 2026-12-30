// Firmas de agentes de IA conocidos, medidas SOLO con números ya recolectados.
//
// Este módulo responde a una pregunta distinta de la calibración histórica:
// ¿el patrón de entrada coincide con el de un agente concreto? No sustituye al
// score (que sigue intacto) y no cambia ningún veredicto por sí solo: el
// detector lo usa como evidencia ADITIVA y, solo con el opt-in
// `decisiveSyntheticDetection`, puede fijar el veredicto en `ai`.
//
// SIN DOM, SIN red, SIN storage, SIN leer texto ni atributos: solo x/y/t,
// botones, categorías numéricas y `trusted`.
//
// Catálogo y qué mira cada firma:
// - `openai-skydive`: computer use de OpenAI (Skydive, GPT-6.1 Terra) sobre el
//   escritorio. Eventos REALES del sistema (trusted), cadencia de 3-6 clics/s,
//   cursor que salta al objetivo (warp), sin aproximación ni hover, clic de
//   duración casi nula y muy pocos movimientos por clic. Es la firma más
//   específica: exige al menos 3 señales fuertes independientes.
// - `os-computer-use`: agentes de escritorio genéricos (Anthropic/Gemini/
//   Copilot con control del SO). Misma familia que Skydive pero sin exigir
//   alta cadencia: warp + falta de aproximación + hover corto + clic seco.
// - `cdp-automation`: Playwright/Puppeteer/Selenium/CDP. Eventos NO confiables,
//   ritmo exacto, clics de 0 ms y pulsaciones de tecla nulas.
// - `cloud-browser-agent`: navegadores en la nube (Operator/ChatGPT agent,
//   Comet, Browserbase). No confiable + relleno por pegado/inserción sin
//   teclas + sin aproximación de puntero.
// - `llm-text-agent`: un LLM escribiendo en un campo (ChatGPT/Claude). Texto
//   insertado sin keydowns previos, pegado dominante y ritmo de inserciones
//   regular.
//
// Convención de valores: cada medida está en [0,1], 1 = más probable agente.
// `null` significa "no hay evidencia suficiente" y NO se promedia como 0:
// las señales ausentes no diluyen a las presentes. Un patrón solo puede subir
// el riesgo si hay al menos `minStrong` señales fuertes (>= 0.6).
//
// Umbrales documentados (todos con `linear`, saturación lineal):
// - burstRate: clics/s en la ventana más densa de 2 s; 2.5 -> 0, 5 -> 1.
//   (Skydive anuncia hasta 300 clics/min = 5/s en modo Fastest).
// - cadence: CV de intervalos down->down con mediana <= 600 ms; 0.08 -> 1,
//   0.35 -> 0.
// - warp: saltos de >= 180 px en <= 24 ms entre muestras de puntero; 15% -> 0,
//   60% -> 1 (un humano a 5000 px/s recorre ~80 px por frame de 16 ms).
// - noApproach: clics "de navegación" (objetivo a >= 24 px del anterior) sin
//   3 muestras de puntero a <= 40 px en los 200 ms previos; 30% -> 0, 80% -> 1.
//   Si no hay NINGUNA muestra de puntero en la sesión, un flujo de clics de
//   navegación es evidencia directa (un humano no puede clicar dos objetivos
//   lejanos sin mover el puntero).
// - hover: mediana de ms desde que el puntero entró en 16 px del objetivo
//   hasta el down; 40 ms -> 0, 140 ms -> 1 (invertido: menos espera = más IA).
// - clickHold: mediana de duración down->up; 8 ms -> 1, 45 ms -> 0 (invertido).
// - pointerDensity: muestras de puntero por clic de navegación; 3 -> 0, 12 -> 1
//   (invertido: un humano genera decenas de muestras por trayecto).
// - untrusted: share de eventos con `trusted === 0`; 15% -> 0, 70% -> 1.
// - exactRhythm: `formulaRhythm` sobre intervalos de clic (>= 8) o de tecla.
// - zeroHold: share de holds de tecla <= 5 ms; 30% -> 0, 85% -> 1.
// - paste: share de mutaciones insertFromPaste/Drop; 50% -> 0, 90% -> 1.
// - orphanText: `keyboardTextWithoutKeydown` (inserciones sin keydown previo).
// - textRhythm: `formulaRhythm` sobre intervalos de mutaciones de texto (>= 8).
//
// Privacidad: igual que el resto de la librería. Nunca se guarda ni se lee el
// contenido de las teclas o del texto; solo tiempos, coordenadas, botones y
// categorías numéricas.

import { keyboardTextWithoutKeydown } from "../features/keyboard";
import type { ClickSample, InputSample, KeySample, PointerSample, ScrollSample } from "../types";
import { clamp, distance, linear, mean, median, stddev } from "../utils/math";
import { formulaRhythm } from "./noise";

/** Riesgo a partir del cual una firma se considera DECISIVA (opt-in). */
export const AGENT_SIGNATURE_THRESHOLD = 0.8;
/** Riesgo a partir del cual una firma se considera "sospechosa" (solo lectura). */
export const AGENT_SUSPECT_THRESHOLD = 0.5;
/** Un patrón individual cuenta como fuerte a partir de este valor. */
const STRONG_SIGNAL = 0.6;
const MOUSE_POINTER = 0;
const PRIMARY_BUTTON = 0;
/** Ventana (ms) para medir la ráfaga de clics más densa. */
const BURST_WINDOW_MS = 2000;
/** Ventana (ms) en la que un humano ya está cerca del objetivo antes del clic. */
const APPROACH_WINDOW_MS = 200;
const APPROACH_RADIUS_PX = 40;
const APPROACH_MIN_SAMPLES = 3;
const HOVER_WINDOW_MS = 500;
const HOVER_RADIUS_PX = 16;
/** Dos clics separados por menos de esto son "el mismo objetivo". */
const NAVIGATION_MIN_PX = 24;
const WARP_MIN_PX = 180;
const WARP_MAX_DT_MS = 24;
const MAX_HOLD_MS = 10_000;
const ZERO_HOLD_MS = 5;

/** Identificadores estables de las firmas conocidas. */
export type AgentSignatureId =
  | "openai-skydive"
  | "os-computer-use"
  | "cdp-automation"
  | "cloud-browser-agent"
  | "llm-text-agent";

/** Familia técnica de la firma, para agrupar en interfaces. */
export type AgentSignatureFamily = "computer-use" | "browser-automation" | "text-agent";

/** Entrada de las firmas: las mismas muestras numéricas del detector. */
export interface AgentSignatureInput {
  points?: readonly PointerSample[];
  clicks?: readonly ClickSample[];
  scrolls?: readonly ScrollSample[];
  keys?: readonly KeySample[];
  inputs?: readonly InputSample[];
}

/** Resultado de una firma: riesgo, confianza y señales que la activaron. */
export interface AgentSignatureMatch {
  id: AgentSignatureId;
  /** Etiqueta legible en español (el idioma canónico de la librería). */
  label: string;
  family: AgentSignatureFamily;
  /** Riesgo en [0,1]; 0 = sin patrón, 1 = coincide con la firma. */
  risk: number;
  /** Confianza por volumen de evidencia en [0,1]. */
  confidence: number;
  /** Valor de cada señal usada (0 cuando la señal no tenía evidencia). */
  signals: Record<string, number>;
}

/** Metadatos públicos del catálogo (documentación y UI). */
export interface AgentSignatureInfo {
  id: AgentSignatureId;
  label: string;
  family: AgentSignatureFamily;
  /** Qué agente o herramienta cubre y con qué señales, en una frase. */
  description: string;
}

/**
 * Catálogo congelado en runtime. El orden es estable y se usa como desempate
 * cuando dos firmas empatan en riesgo.
 */
export const AGENT_SIGNATURE_CATALOG: readonly AgentSignatureInfo[] = Object.freeze([
  Object.freeze({
    id: "openai-skydive" as const,
    label: "Skydive (OpenAI, computer use)",
    family: "computer-use" as const,
    description:
      "Computer use de OpenAI sobre el escritorio: clics reales a 3-6/s, cursor que salta al objetivo, sin hover y clic casi instantáneo.",
  }),
  Object.freeze({
    id: "os-computer-use" as const,
    label: "Computer use del sistema operativo",
    family: "computer-use" as const,
    description:
      "Agentes de escritorio genéricos: warp de puntero, clic sin aproximación ni hover, o teclas con hold nulo.",
  }),
  Object.freeze({
    id: "cdp-automation" as const,
    label: "Automatización CDP (Playwright/Puppeteer/Selenium)",
    family: "browser-automation" as const,
    description: "Eventos no confiables con ritmo de fórmula, clics de 0 ms y pulsaciones nulas.",
  }),
  Object.freeze({
    id: "cloud-browser-agent" as const,
    label: "Navegador en la nube (Operator/Comet/Browserbase)",
    family: "browser-automation" as const,
    description:
      "Navegador remoto que rellena por pegado o inserción sin teclas y clica sin aproximar el puntero.",
  }),
  Object.freeze({
    id: "llm-text-agent" as const,
    label: "Agente de texto (LLM)",
    family: "text-agent" as const,
    description:
      "Texto insertado sin keydowns previos, pegado dominante y ritmo de inserciones regular.",
  }),
]);

interface Volume {
  moves: number;
  clicks: number;
  navigation: number;
  keys: number;
  keyDowns: number;
  inputs: number;
  scrolls: number;
  events: number;
}

interface AgentMetrics {
  burstRate: number | null;
  cadence: number | null;
  warp: number | null;
  noApproach: number | null;
  hover: number | null;
  clickHold: number | null;
  pointerDensity: number | null;
  untrusted: number | null;
  trustedShare: number | null;
  exactRhythm: number | null;
  zeroHold: number | null;
  paste: number | null;
  orphanText: number | null;
  textRhythm: number | null;
}

/** Finito en [0,1]; cualquier otra cosa es "sin evidencia". */
function unit(value: unknown): number | null {
  return typeof value === "number" && Number.isFinite(value) ? clamp(value, 0, 1) : null;
}

/** Marca temporal utilizable: NaN/Infinity son datos corruptos, no evidencia. */
function finiteTime(value: { t?: number } | null | undefined): boolean {
  return typeof value?.t === "number" && Number.isFinite(value.t);
}

/** Muestras de movimiento de mouse válidas, ordenadas por tiempo (copia). */
function moveSamples(points: readonly PointerSample[] | undefined): PointerSample[] {
  const out: PointerSample[] = [];
  if (!Array.isArray(points)) return out;
  for (const sample of points) {
    if (sample?.kind !== 0 || sample.pointerType !== MOUSE_POINTER) continue;
    if (!finiteTime(sample)) continue;
    if (!Number.isFinite(sample.x) || !Number.isFinite(sample.y)) continue;
    out.push(sample);
  }
  out.sort((a, b) => a.t - b.t);
  return out;
}

/** Downs de botón principal válidos, ordenados por tiempo (copia). */
function clickDowns(clicks: readonly ClickSample[] | undefined): ClickSample[] {
  const out: ClickSample[] = [];
  if (!Array.isArray(clicks)) return out;
  for (const click of clicks) {
    if (click?.kind !== 0 || click.button !== PRIMARY_BUTTON) continue;
    if (!finiteTime(click)) continue;
    if (!Number.isFinite(click.x) || !Number.isFinite(click.y)) continue;
    out.push(click);
  }
  out.sort((a, b) => a.t - b.t);
  return out;
}

/** Duraciones down->up válidas (en el orden en que llegaron los eventos). */
function holdDurations(clicks: readonly ClickSample[] | undefined): number[] {
  const out: number[] = [];
  if (!Array.isArray(clicks)) return out;
  for (let i = 0; i + 1 < clicks.length; i += 1) {
    const down = clicks[i];
    const up = clicks[i + 1];
    if (!down || !up || down.kind !== 0 || up.kind !== 1) continue;
    if (down.button !== PRIMARY_BUTTON) continue;
    const duration = up.t - down.t;
    if (Number.isFinite(duration) && duration >= 0 && duration <= MAX_HOLD_MS) out.push(duration);
  }
  return out;
}

function keyDownsOf(keys: readonly KeySample[] | undefined): KeySample[] {
  const out: KeySample[] = [];
  if (!Array.isArray(keys)) return out;
  for (const key of keys) {
    if (key && key.kind === 0 && finiteTime(key)) out.push(key);
  }
  out.sort((a, b) => a.t - b.t);
  return out;
}

/** Intervalos positivos entre marcas ordenadas. */
function intervalsOf(times: readonly number[]): number[] {
  const sorted = times
    .filter((value) => typeof value === "number" && Number.isFinite(value))
    .slice()
    .sort((a, b) => a - b);
  const out: number[] = [];
  for (let i = 1; i < sorted.length; i += 1) {
    const gap = sorted[i] - sorted[i - 1];
    if (gap > 0) out.push(gap);
  }
  return out;
}

/** Clics que cambiaron de objetivo: los repetidos en el mismo punto se ignoran. */
function navigationDowns(downs: readonly ClickSample[]): ClickSample[] {
  const out: ClickSample[] = [];
  for (let i = 0; i < downs.length; i += 1) {
    if (i === 0) {
      out.push(downs[i]);
      continue;
    }
    const previous = downs[i - 1];
    const step = distance(downs[i].x - previous.x, downs[i].y - previous.y);
    if (step >= NAVIGATION_MIN_PX) out.push(downs[i]);
  }
  return out;
}

/** Clics/s en la ventana más densa de 2 s; null con menos de 8 clics. */
function burstRateOf(downs: readonly ClickSample[]): number | null {
  if (downs.length < 8) return null;
  let best = 0;
  let end = 0;
  for (let start = 0; start < downs.length; start += 1) {
    if (end < start) end = start;
    while (end < downs.length && downs[end].t - downs[start].t <= BURST_WINDOW_MS) end += 1;
    const rate = (end - start) / (BURST_WINDOW_MS / 1000);
    if (rate > best) best = rate;
  }
  return linear(best, 2.5, 5);
}

/** Regularidad de la cadencia rápida; null si la interacción es lenta. */
function cadenceOf(downs: readonly ClickSample[]): number | null {
  if (downs.length < 10) return null;
  const intervals = intervalsOf(downs.map((click) => click.t));
  if (intervals.length < 8) return null;
  const average = mean(intervals);
  if (average <= 0 || average > 600) return null;
  const cv = stddev(intervals) / average;
  return 1 - linear(cv, 0.08, 0.35);
}

/** Saltos de cursor imposibles para un movimiento humano continuo. */
function warpOf(moves: readonly PointerSample[]): number | null {
  if (moves.length < 6) return null;
  let pairs = 0;
  let jumps = 0;
  for (let i = 1; i < moves.length; i += 1) {
    const dt = moves[i].t - moves[i - 1].t;
    if (!(dt > 0) || dt > WARP_MAX_DT_MS) continue;
    pairs += 1;
    if (distance(moves[i].x - moves[i - 1].x, moves[i].y - moves[i - 1].y) >= WARP_MIN_PX) {
      jumps += 1;
    }
  }
  if (pairs < 5) return null;
  return linear(jumps / pairs, 0.15, 0.6);
}

/**
 * Clics de navegación sin aproximación de puntero. Sin ninguna muestra de
 * puntero, el propio flujo de clics lejanos es la evidencia.
 */
function noApproachOf(
  downs: readonly ClickSample[],
  moves: readonly PointerSample[],
): number | null {
  const navigation = navigationDowns(downs);
  if (navigation.length < 4) return null;
  if (moves.length === 0) return 1;
  let missing = 0;
  for (const click of navigation) {
    let close = 0;
    for (let i = moves.length - 1; i >= 0; i -= 1) {
      const dt = click.t - moves[i].t;
      if (dt < 0) continue;
      if (dt > APPROACH_WINDOW_MS) break;
      if (distance(moves[i].x - click.x, moves[i].y - click.y) <= APPROACH_RADIUS_PX) close += 1;
    }
    if (close < APPROACH_MIN_SAMPLES) missing += 1;
  }
  return linear(missing / navigation.length, 0.3, 0.8);
}

/** Tiempo desde que el puntero llegó al objetivo hasta el clic (invertido). */
function hoverOf(downs: readonly ClickSample[], moves: readonly PointerSample[]): number | null {
  const navigation = navigationDowns(downs);
  if (navigation.length < 4 || moves.length === 0) return null;
  const dwells: number[] = [];
  // Búsqueda binaria del primer movimiento dentro de la ventana: evita O(n²).
  const firstInWindow = (click: ClickSample): number => {
    let low = 0;
    let high = moves.length;
    const from = click.t - HOVER_WINDOW_MS;
    while (low < high) {
      const mid = (low + high) >> 1;
      if (moves[mid].t < from) low = mid + 1;
      else high = mid;
    }
    return low;
  };
  for (const click of navigation) {
    // Primera muestra dentro del radio (la más antigua de la ventana): es el
    // instante en que el puntero "llegó" al objetivo. Un humano que aproxima
    // de forma continua acumula varios frames dentro del radio; un warp de
    // agente solo tiene la muestra teletransportada.
    let arrival: number | null = null;
    for (let i = firstInWindow(click); i < moves.length; i += 1) {
      const move = moves[i];
      const dt = click.t - move.t;
      if (dt < 0) break;
      if (distance(move.x - click.x, move.y - click.y) <= HOVER_RADIUS_PX) {
        arrival = arrival === null ? dt : Math.max(arrival, dt);
      }
    }
    if (arrival !== null) dwells.push(arrival);
  }
  if (dwells.length < 3) return null;
  return 1 - linear(median(dwells), 40, 140);
}

/** Duración del clic: un agente del SO suelta en el mismo frame (invertido). */
function clickHoldOf(holds: readonly number[]): number | null {
  if (holds.length < 5) return null;
  return 1 - linear(median(holds.slice()), 8, 45);
}

/** Muestras de puntero por clic de navegación (invertido). */
function pointerDensityOf(
  downs: readonly ClickSample[],
  moves: readonly PointerSample[],
): number | null {
  const navigation = navigationDowns(downs);
  if (navigation.length < 4 || moves.length === 0) return null;
  return 1 - linear(moves.length / navigation.length, 3, 12);
}

/** Share de eventos no confiables; null con menos de 8 eventos. */
function untrustedOf(
  moves: readonly PointerSample[],
  clicks: readonly ClickSample[],
  keys: readonly KeySample[],
  inputs: readonly InputSample[],
): { untrusted: number | null; trustedShare: number | null } {
  let total = 0;
  let trusted = 0;
  const count = (value: unknown): void => {
    const item = value as { t?: number; trusted?: number } | null;
    if (!item || typeof item.t !== "number" || !Number.isFinite(item.t)) return;
    total += 1;
    if (item.trusted === 1) trusted += 1;
  };
  for (const sample of moves) count(sample);
  for (const sample of clicks) count(sample);
  for (const sample of keys) count(sample);
  for (const sample of inputs) count(sample);
  if (total < 8) return { untrusted: null, trustedShare: null };
  const share = trusted / total;
  return { untrusted: linear(1 - share, 0.15, 0.7), trustedShare: share };
}

/** Ritmo de fórmula en clics (preferido) o teclas. */
function exactRhythmOf(downs: readonly ClickSample[], keys: readonly KeySample[]): number | null {
  const clickIntervals = intervalsOf(downs.map((click) => click.t));
  if (clickIntervals.length >= 8) return formulaRhythm(clickIntervals);
  const keyIntervals = intervalsOf(keys.map((key) => key.t));
  if (keyIntervals.length >= 8) return formulaRhythm(keyIntervals);
  return null;
}

/** Share de holds de tecla <= 5 ms (pulsación programática). */
function zeroHoldOf(keys: readonly KeySample[]): number | null {
  const holds: number[] = [];
  for (let i = 0; i + 1 < keys.length; i += 1) {
    if (keys[i].kind !== 0 || keys[i + 1].kind !== 1) continue;
    const duration = keys[i + 1].t - keys[i].t;
    if (Number.isFinite(duration) && duration >= 0) holds.push(duration);
  }
  if (holds.length < 5) return null;
  return linear(holds.filter((hold) => hold <= ZERO_HOLD_MS).length / holds.length, 0.3, 0.85);
}

/** Share de mutaciones que son pegado o arrastre. */
function pasteOf(inputs: readonly InputSample[]): number | null {
  const valid = inputs.filter((input) => finiteTime(input));
  if (valid.length < 3) return null;
  const pastes = valid.filter((input) => input.inputType === 1 || input.inputType === 2).length;
  return linear(pastes / valid.length, 0.5, 0.9);
}

/** Ritmo de fórmula en las mutaciones de texto. */
function textRhythmOf(inputs: readonly InputSample[]): number | null {
  const valid = inputs.filter((input) => finiteTime(input));
  if (valid.length < 8) return null;
  return formulaRhythm(intervalsOf(valid.map((input) => input.t)));
}

function computeMetrics(input: AgentSignatureInput): { metrics: AgentMetrics; volume: Volume } {
  const moves = moveSamples(input?.points);
  const downs = clickDowns(input?.clicks);
  const keys = keyDownsOf(input?.keys);
  const allClicks = Array.isArray(input?.clicks) ? input.clicks : [];
  const allKeys = Array.isArray(input?.keys) ? input.keys : [];
  const validInputs = Array.isArray(input?.inputs)
    ? input.inputs.filter((sample) => finiteTime(sample))
    : [];
  const validScrolls = Array.isArray(input?.scrolls)
    ? input.scrolls.filter((scroll) => finiteTime(scroll))
    : [];
  const holds = holdDurations(allClicks);
  const navigation = navigationDowns(downs);
  const { untrusted, trustedShare } = untrustedOf(moves, allClicks, allKeys, validInputs);
  const volume: Volume = {
    moves: moves.length,
    clicks: downs.length,
    navigation: navigation.length,
    keys: keys.length,
    keyDowns: keys.length,
    inputs: validInputs.length,
    scrolls: validScrolls.length,
    events:
      moves.length + allClicks.length + allKeys.length + validInputs.length + validScrolls.length,
  };
  const metrics: AgentMetrics = {
    burstRate: burstRateOf(downs),
    cadence: cadenceOf(downs),
    warp: warpOf(moves),
    noApproach: noApproachOf(downs, moves),
    hover: hoverOf(downs, moves),
    clickHold: clickHoldOf(holds),
    pointerDensity: pointerDensityOf(downs, moves),
    untrusted,
    trustedShare,
    exactRhythm: exactRhythmOf(downs, keys),
    zeroHold: zeroHoldOf(allKeys),
    paste: pasteOf(validInputs),
    orphanText: validInputs.length >= 3 ? keyboardTextWithoutKeydown(allKeys, validInputs) : null,
    textRhythm: textRhythmOf(validInputs),
  };
  return { metrics, volume };
}

/**
 * Combina señales disponibles. Las ausentes no diluyen: solo se normaliza por
 * el peso de las presentes. Exige `minStrong` señales >= 0.6 para puntuar,
 * de modo que un único indicador (ráfaga de clics, por ejemplo) nunca decide.
 */
function combine(
  weights: Readonly<Record<string, number>>,
  metrics: AgentMetrics,
  minStrong: number,
): { risk: number; strong: number; signals: Record<string, number> } {
  let sum = 0;
  let total = 0;
  let strong = 0;
  const signals: Record<string, number> = {};
  for (const [key, weight] of Object.entries(weights)) {
    const value = unit(metrics[key as keyof AgentMetrics]);
    if (value === null) continue;
    signals[key] = value;
    if (value >= STRONG_SIGNAL) strong += 1;
    sum += weight * value;
    total += weight;
  }
  const base = total > 0 ? sum / total : 0;
  const factor = linear(strong, 1, Math.max(2, minStrong));
  return { risk: clamp(base * factor, 0, 1), strong, signals };
}

function confidenceOf(volume: Volume): number {
  const units = volume.clicks + volume.keys + volume.inputs + Math.floor(volume.moves / 4);
  return clamp(units / 30, 0, 1);
}

function matchOf(
  info: AgentSignatureInfo,
  built: { risk: number; signals: Record<string, number> },
  volume: Volume,
): AgentSignatureMatch {
  return {
    id: info.id,
    label: info.label,
    family: info.family,
    risk: built.risk,
    confidence: confidenceOf(volume),
    signals: { ...built.signals },
  };
}

/** Firmas que pueden dispararse con los datos de esta sesión. */
export function detectAgentSignatures(input: AgentSignatureInput = {}): AgentSignatureMatch[] {
  let computed: { metrics: AgentMetrics; volume: Volume };
  try {
    computed = computeMetrics(input ?? {});
  } catch {
    return [];
  }
  const { metrics, volume } = computed;
  const matches: AgentSignatureMatch[] = [];
  const trusted = metrics.trustedShare;
  const info = (id: AgentSignatureId): AgentSignatureInfo =>
    AGENT_SIGNATURE_CATALOG.find((item) => item.id === id) as AgentSignatureInfo;

  // 1. Skydive: eventos reales, cadencia alta, warp y clic seco. Tres señales
  //    fuertes independientes como mínimo.
  if (trusted !== null && trusted >= 0.8 && volume.clicks >= 10 && volume.navigation >= 4) {
    const built = combine(
      {
        burstRate: 0.2,
        cadence: 0.14,
        warp: 0.18,
        noApproach: 0.14,
        hover: 0.14,
        clickHold: 0.1,
        pointerDensity: 0.1,
      },
      metrics,
      3,
    );
    if (built.risk > 0) matches.push(matchOf(info("openai-skydive"), built, volume));
  }

  // 2. Computer use del SO: puntero (warp + clic seco) o teclado (holds nulos).
  if (trusted !== null && trusted >= 0.8) {
    const pointer = combine(
      { warp: 0.3, noApproach: 0.2, hover: 0.2, clickHold: 0.15, pointerDensity: 0.15 },
      metrics,
      2,
    );
    const keyboard = combine({ zeroHold: 0.5, exactRhythm: 0.3, orphanText: 0.2 }, metrics, 2);
    const risk = Math.max(pointer.risk, keyboard.risk);
    if (risk > 0) {
      matches.push(
        matchOf(
          info("os-computer-use"),
          { risk, signals: { ...keyboard.signals, ...pointer.signals } },
          volume,
        ),
      );
    }
  }

  // 3. CDP: eventos no confiables + ritmo exacto / clics de 0 ms.
  if (trusted !== null && trusted <= 0.6 && volume.events >= 10) {
    const built = combine(
      { untrusted: 0.35, exactRhythm: 0.3, noApproach: 0.2, clickHold: 0.1, zeroHold: 0.05 },
      metrics,
      2,
    );
    if (built.risk > 0) matches.push(matchOf(info("cdp-automation"), built, volume));
  }

  // 4. Navegador en la nube: no confiable + relleno sin teclas.
  if (trusted !== null && trusted <= 0.7 && (volume.inputs >= 3 || volume.navigation >= 4)) {
    const built = combine(
      { untrusted: 0.25, paste: 0.3, orphanText: 0.2, noApproach: 0.15, exactRhythm: 0.1 },
      metrics,
      2,
    );
    if (built.risk > 0) matches.push(matchOf(info("cloud-browser-agent"), built, volume));
  }

  // 5. Agente de texto: inserciones sin keydowns, pegado y ritmo regular.
  if (volume.inputs >= 3 && volume.keyDowns <= volume.inputs * 0.3) {
    const built = combine({ orphanText: 0.5, paste: 0.25, textRhythm: 0.25 }, metrics, 2);
    if (built.risk > 0) matches.push(matchOf(info("llm-text-agent"), built, volume));
  }

  const order = new Map(AGENT_SIGNATURE_CATALOG.map((item, index) => [item.id, index]));
  matches.sort((a, b) => b.risk - a.risk || (order.get(a.id) ?? 0) - (order.get(b.id) ?? 0));
  return matches;
}

/** Riesgo máximo del catálogo (0 sin evidencia). */
export function agentSignatureRisk(input: AgentSignatureInput = {}): number {
  const matches = detectAgentSignatures(input);
  return matches.length > 0 ? matches[0].risk : 0;
}

/** Coincidencia más probable, o null si ninguna firma tiene evidencia. */
export function topAgentSignature(input: AgentSignatureInput = {}): AgentSignatureMatch | null {
  return detectAgentSignatures(input)[0] ?? null;
}

/** `true` solo si el riesgo cruza el umbral decisivo y es finito. */
export function agentSignatureDetectsAI(risk: number): boolean {
  return typeof risk === "number" && Number.isFinite(risk) && risk >= AGENT_SIGNATURE_THRESHOLD;
}
