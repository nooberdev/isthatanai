import { describe, expect, it } from "bun:test";
import {
  AGENT_SIGNATURE_CATALOG,
  AGENT_SIGNATURE_THRESHOLD,
  agentSignatureDetectsAI,
  agentSignatureRisk,
  type ClickSample,
  detectAgentSignatures,
  IsThatAnAI,
  type PointerSample,
  type SyntheticPatternInput,
  syntheticPatternDetectsAI,
  syntheticPatternRisk,
  topAgentSignature,
} from "../src/index";
import { LAB_PROFILES } from "./lab-profiles";

const EMPTY_REPLAY = { repeatedPath: 0, repeatedTiming: 0, identicalSequence: 0 };

/**
 * [SIMULATED] Skydive: computer use del escritorio con eventos REALES
 * (trusted). Cursor que salta 300 px y clica 10 ms después, clic de 2 ms,
 * cadencia de 5/s. No es una traza real de Skydive: es un perfil determinista
 * construido a partir de las cifras públicas (300 clics/min, clic casi nulo).
 */
function skydiveProfile(clicks = 14): { points: PointerSample[]; clicks: ClickSample[] } {
  const points: PointerSample[] = [];
  const out: ClickSample[] = [];
  let seq = 1;
  for (let i = 0; i < clicks; i += 1) {
    const t = i * 200 + (i % 3) * 4;
    const x = 120 + (i % 5) * 180;
    const y = 140 + (i % 4) * 160;
    points.push({
      seq: seq++,
      x: x + 300,
      y,
      t: t - 24,
      kind: 0,
      pointerType: 0,
      trusted: 1,
    });
    points.push({
      seq: seq++,
      x,
      y,
      t: t - 10,
      kind: 0,
      pointerType: 0,
      trusted: 1,
    });
    out.push({ seq: seq++, x, y, t, kind: 0, button: 0, trusted: 1 });
    out.push({ seq: seq++, x, y, t: t + 2, kind: 1, button: 0, trusted: 1 });
  }
  return { points, clicks: out };
}

/**
 * [SIMULATED] Humano rápido: 4 clics/s, pero con trayecto continuo, 100 ms de
 * hover y clic de 70 ms. No debe activar la firma de Skydive.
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
      // Aproximación continua (125 Hz): el puntero entra en 16 px unos 100 ms
      // antes del clic, como en un trayecto humano real.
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

/** Input sintético de un solo clic para las pruebas de replay/synthetic. */
function syntheticInput(profile: {
  points: PointerSample[];
  clicks: ClickSample[];
}): SyntheticPatternInput {
  return {
    points: profile.points,
    clicks: profile.clicks,
    scrolls: [],
    keys: [],
    inputs: [],
    replay: EMPTY_REPLAY,
  };
}

/** EventTarget mínimo que entrega objetos planos (permite fijar isTrusted). */
class TestTarget implements EventTarget {
  private readonly listeners = new Map<string, Set<EventListenerOrEventListenerObject>>();

  addEventListener(
    type: string,
    listener: EventListenerOrEventListenerObject | null,
    _options?: boolean | AddEventListenerOptions,
  ): void {
    if (typeof listener !== "function" && (listener === null || typeof listener !== "object")) {
      return;
    }
    let set = this.listeners.get(type);
    if (!set) {
      set = new Set();
      this.listeners.set(type, set);
    }
    set.add(listener as EventListenerOrEventListenerObject);
  }

  removeEventListener(
    type: string,
    listener: EventListenerOrEventListenerObject | null,
    _options?: boolean | EventListenerOptions,
  ): void {
    this.listeners.get(type)?.delete(listener as EventListenerOrEventListenerObject);
  }

  dispatchEvent(event: Event): boolean {
    for (const listener of [...(this.listeners.get(event.type) ?? [])]) {
      if (typeof listener === "function") listener(event);
      else listener.handleEvent(event);
    }
    return true;
  }

  emit(type: string, props: Record<string, unknown>): void {
    this.dispatchEvent({ type, ...props } as unknown as Event);
  }
}

function runDetector(
  profile: { points: PointerSample[]; clicks: ClickSample[] },
  decisiveSyntheticDetection: boolean,
) {
  const target = new TestTarget();
  let clock = 0;
  const detector = new IsThatAnAI({
    now: () => clock,
    locale: "es",
    decisiveSyntheticDetection,
  });
  try {
    detector.attachTo(target);
    detector.start();
    const events = [
      ...profile.points.map((sample) => ({
        type: "pointermove",
        t: sample.t,
        props: {
          clientX: sample.x,
          clientY: sample.y,
          pointerType: "mouse",
          isTrusted: sample.trusted === 1,
        },
      })),
      ...profile.clicks.map((sample) => ({
        type: sample.kind === 0 ? "pointerdown" : "pointerup",
        t: sample.t,
        props: {
          clientX: sample.x,
          clientY: sample.y,
          pointerType: "mouse",
          button: sample.button,
          isTrusted: sample.trusted === 1,
        },
      })),
    ].sort((a, b) => a.t - b.t);
    for (const event of events) {
      clock = Math.max(clock, event.t);
      target.emit(event.type, { ...event.props, timeStamp: event.t });
      detector.evaluate();
    }
    clock += 120;
    detector.evaluate();
    return {
      verdict: detector.getVerdict(),
      signatures: detector.getAgentSignatures(),
      risk: detector.getAgentRisk(),
      top: detector.getTopAgentSignature(),
      breakdown: detector.getScoreBreakdown(),
    };
  } finally {
    detector.stop();
  }
}

describe("firmas de agentes de IA", () => {
  it("expone un catálogo estable con Skydive en primer lugar", () => {
    expect(AGENT_SIGNATURE_CATALOG).toHaveLength(5);
    expect(AGENT_SIGNATURE_CATALOG[0].id).toBe("openai-skydive");
    expect(AGENT_SIGNATURE_CATALOG[0].label).toContain("Skydive");
    for (const item of AGENT_SIGNATURE_CATALOG) {
      expect(item.description.length).toBeGreaterThan(20);
    }
  });

  it("detecta el perfil simulado de Skydive con riesgo decisivo", () => {
    const profile = skydiveProfile();
    const matches = detectAgentSignatures(profile);
    expect(matches.length).toBeGreaterThan(0);
    expect(matches[0].id).toBe("openai-skydive");
    expect(matches[0].risk).toBeGreaterThanOrEqual(AGENT_SIGNATURE_THRESHOLD);
    expect(matches[0].confidence).toBeGreaterThan(0);
    expect(agentSignatureDetectsAI(matches[0].risk)).toBe(true);
    expect(topAgentSignature(profile)?.id).toBe("openai-skydive");
    expect(agentSignatureRisk(profile)).toBe(matches[0].risk);
  });

  it("el mismo perfil activa la evidencia sintética decisiva (opt-in)", () => {
    const risk = syntheticPatternRisk(syntheticInput(skydiveProfile()));
    expect(risk).toBeGreaterThanOrEqual(AGENT_SIGNATURE_THRESHOLD);
    expect(syntheticPatternDetectsAI(risk)).toBe(true);
  });

  it("no marca a un humano rápido con trayecto, hover y clic normales", () => {
    const profile = fastHumanProfile();
    const matches = detectAgentSignatures(profile);
    const skydive = matches.find((match) => match.id === "openai-skydive");
    expect(skydive?.risk ?? 0).toBeLessThan(0.5);
    expect(agentSignatureRisk(profile)).toBeLessThan(AGENT_SIGNATURE_THRESHOLD);
  });

  it("no marca clics rápidos repetidos en el mismo botón", () => {
    const clicks: ClickSample[] = [];
    for (let i = 0; i < 14; i += 1) {
      clicks.push({ seq: i * 2 + 1, x: 400, y: 300, t: i * 200, kind: 0, button: 0, trusted: 1 });
      clicks.push({
        seq: i * 2 + 2,
        x: 400,
        y: 300,
        t: i * 200 + 80,
        kind: 1,
        button: 0,
        trusted: 1,
      });
    }
    const matches = detectAgentSignatures({ clicks });
    expect(matches.find((match) => match.id === "openai-skydive")).toBeUndefined();
    expect(agentSignatureRisk({ clicks })).toBeLessThan(AGENT_SIGNATURE_THRESHOLD);
  });

  it("mantiene a todos los perfiles humanos del laboratorio por debajo del umbral", () => {
    for (const profile of LAB_PROFILES) {
      if (profile.truth !== "human") continue;
      const risk = agentSignatureRisk({
        points: profile.mouse,
        clicks: profile.clicks,
        scrolls: profile.scrolls,
        keys: profile.keys,
        inputs: profile.inputs,
      });
      expect(risk, profile.id).toBeLessThan(AGENT_SIGNATURE_THRESHOLD);
    }
  });

  it("falla cerrado con entradas vacías u hostiles", () => {
    expect(detectAgentSignatures({})).toEqual([]);
    expect(agentSignatureRisk({})).toBe(0);
    expect(agentSignatureDetectsAI(Number.NaN)).toBe(false);
    const hostile = detectAgentSignatures({
      points: [{ seq: 1, x: Number.NaN, y: 0, t: Infinity, kind: 0, pointerType: 0, trusted: 1 }],
      clicks: [{ seq: 1, x: Infinity, y: 0, t: Number.NaN, kind: 0, button: 0, trusted: 0 }],
      keys: [{ seq: 1, t: Number.NaN, kind: 0, category: 0, trusted: 0 }],
      inputs: [{ seq: 1, t: Infinity, kind: 0, inputType: 1, trusted: 0 }],
    });
    expect(hostile).toEqual([]);
  });

  it("expone las firmas en el detector y usa una razón específica", () => {
    const result = runDetector(skydiveProfile(), true);
    expect(result.signatures.length).toBeGreaterThan(0);
    expect(result.signatures[0].id).toBe("openai-skydive");
    expect(result.risk).toBeGreaterThanOrEqual(AGENT_SIGNATURE_THRESHOLD);
    expect(result.top?.id).toBe("openai-skydive");
    expect(result.verdict.state).toBe("ai");
    expect(result.verdict.reasons).toContain("Firma de agente de IA detectada");
    const breakdown = result.breakdown as unknown as {
      agentRisk?: number;
      agentSignatures?: unknown[];
    };
    expect(breakdown.agentRisk).toBeGreaterThanOrEqual(AGENT_SIGNATURE_THRESHOLD);
    expect(breakdown.agentSignatures?.length).toBeGreaterThan(0);
  });
});
