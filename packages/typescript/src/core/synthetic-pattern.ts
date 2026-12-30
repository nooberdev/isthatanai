// Detección sintética DECISIVA (opt-in). Numeric-only, sin DOM/red/storage.
//
// Las guardarraíles históricas son ADITIVAS: nunca cambian score ni veredicto.
// Este módulo ofrece una señal distinta, explícitamente activable con
// decisiveSyntheticDetection: true, para patrones que la calibración
// original no puntúa: ciclos cortos de fórmula en clic/scroll/teclado y
// replay idéntico de una grabación dentro de la misma sesión.
//
// Todas las medidas están en [0,1]; 0 = sin evidencia (NUNCA "humano").
// Umbrales documentados:
// - teclado: humanizationRisk o formulaRhythm sobre IKIs >= 0.8 -> decisivo.
// - puntero: se exigen AL MENOS DOS patrones independientes entre
//   formulaRhythm/cycleRisk de intervalos de clic, formulaRhythm de gaps de
//   scroll y cycleRisk de deltas de scroll, cada uno >= 0.7. Un usuario que
//   hace clics repetidos en un mismo botón NO basta por sí solo.
// - replay: max(repeatedPath, repeatedTiming, identicalSequence) >= 0.8.
//   Solo compara instantáneas que el detector ya guardó en memoria; no hay
//   persistencia ni servidor, así que no detecta replay tras recargar la página.
// - agentes: `agentSignatureRisk` sobre las mismas muestras. Cubre firmas
//   concretas (Skydive, computer use del SO, CDP, navegador en la nube y
//   agentes de texto) y exige varias señales fuertes independientes; una
//   ráfaga de clics por sí sola NO basta. Ver `agent-signatures.ts`.

import type { ClickSample, InputSample, KeySample, PointerSample, ScrollSample } from "../types";
import { clamp } from "../utils/math";
import { agentSignatureRisk } from "./agent-signatures";
import { cycleRisk, humanizationRisk } from "./injection";
import { formulaRhythm } from "./noise";
import type { ReplaySignals } from "./replay";

/** Umbral único para considerar DECISIVA la señal sintética. */
export const SYNTHETIC_AI_THRESHOLD = 0.8;
/** Umbral por patrón individual dentro del bloque de puntero. */
const POINTER_PATTERN_THRESHOLD = 0.7;
/** Patrones de puntero independientes exigidos antes de decidir. */
const MIN_POINTER_PATTERNS = 2;

export interface SyntheticPatternInput {
  clicks: readonly ClickSample[];
  scrolls: readonly ScrollSample[];
  keys: readonly KeySample[];
  inputs: readonly InputSample[];
  replay: ReplaySignals;
  /**
   * Muestras de puntero de la sesión (opcional, aditivo). Habilita las firmas
   * de agente que comparan el cursor con el objetivo del clic. Sin ellas el
   * comportamiento histórico no cambia.
   */
  points?: readonly PointerSample[];
}

/** Datos finitos en [0,1]: NaN/Infinity nunca generan patrones. */
function finiteValue(value: unknown): number | null {
  return typeof value === "number" && Number.isFinite(value) ? clamp(value, 0, 1) : null;
}

/** Intervalos positivos y finitos entre marcas ordenadas (copia, sin mutar). */
function gapsOf(times: readonly number[]): number[] {
  const sorted = times
    .filter((t): t is number => typeof t === "number" && Number.isFinite(t))
    .slice()
    .sort((a, b) => a - b);
  const out: number[] = [];
  for (let i = 1; i < sorted.length; i += 1) {
    const gap = sorted[i] - sorted[i - 1];
    if (gap > 0) out.push(gap);
  }
  return out;
}

function keyDownTimes(keys: readonly KeySample[]): number[] {
  const out: number[] = [];
  for (const key of keys) if (key.kind === 0) out.push(key.t);
  return out;
}

function clickDownTimes(clicks: readonly ClickSample[]): number[] {
  const out: number[] = [];
  for (const click of clicks) if (click.kind === 0) out.push(click.t);
  return out;
}

function scrollValues(scrolls: readonly ScrollSample[]): number[] {
  const out: number[] = [];
  for (const scroll of scrolls) {
    if (typeof scroll.dy === "number" && Number.isFinite(scroll.dy)) out.push(scroll.dy);
  }
  return out;
}

/** Riesgo de replay de las instantáneas que el detector ya comparó. */
export function replaySignalRisk(signals: ReplaySignals | null | undefined): number {
  if (!signals) return 0;
  const values = [
    finiteValue(signals.repeatedPath),
    finiteValue(signals.repeatedTiming),
    finiteValue(signals.identicalSequence),
  ].filter((value): value is number => value !== null);
  return values.length === 0 ? 0 : Math.max(...values);
}

/**
 * Riesgo sintético combinado. Conservador: el bloque de puntero exige dos
 * patrones independientes para evitar falsos positivos con clics repetidos o
 * scroll involuntario. Nunca lee teclas, texto ni atributos del DOM.
 */
export function syntheticPatternRisk(input: SyntheticPatternInput): number {
  const keys = Array.isArray(input?.keys) ? input.keys : [];
  const clicks = Array.isArray(input?.clicks) ? input.clicks : [];
  const scrolls = Array.isArray(input?.scrolls) ? input.scrolls : [];
  const inputs = Array.isArray(input?.inputs) ? input.inputs : [];

  const keyboard = Math.max(
    finiteValue(humanizationRisk(keys, inputs)) ?? 0,
    finiteValue(formulaRhythm(gapsOf(keyDownTimes(keys)))) ?? 0,
  );

  const clickGaps = gapsOf(clickDownTimes(clicks));
  const pointerPatterns = [
    finiteValue(formulaRhythm(clickGaps)) ?? 0,
    finiteValue(cycleRisk(clickGaps)) ?? 0,
    finiteValue(formulaRhythm(gapsOf(scrolls.map((s) => s.t)))) ?? 0,
    finiteValue(cycleRisk(scrollValues(scrolls))) ?? 0,
  ];
  const strongPatterns = pointerPatterns.filter((value) => value >= POINTER_PATTERN_THRESHOLD);
  const pointer = strongPatterns.length >= MIN_POINTER_PATTERNS ? Math.max(...strongPatterns) : 0;

  const replay = replaySignalRisk(input?.replay);
  const agent = agentSignatureRisk({
    points: input?.points,
    clicks,
    scrolls,
    keys,
    inputs,
  });
  return clamp(Math.max(keyboard, pointer, replay, agent), 0, 1);
}

/** `true` solo cuando la evidencia sintética cruza el umbral decisivo. */
export function syntheticPatternDetectsAI(risk: number): boolean {
  const value = finiteValue(risk);
  return value !== null && value >= SYNTHETIC_AI_THRESHOLD;
}
