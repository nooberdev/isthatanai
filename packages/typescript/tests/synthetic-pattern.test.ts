import { describe, expect, it } from "bun:test";
import {
  AI_MIN,
  detectReplay,
  IsThatAnAI,
  SYNTHETIC_AI_THRESHOLD,
  type SyntheticPatternInput,
  syntheticPatternDetectsAI,
  syntheticPatternRisk,
} from "../src/index";
import { profileById } from "./lab-profiles";

const EMPTY_REPLAY = { repeatedPath: 0, repeatedTiming: 0, identicalSequence: 0 };

/** Misma partición en dos mitades que usa el laboratorio para medir replay. */
function riskFor(id: string): number {
  const profile = profileById(id);
  const half = Math.floor(profile.keys.length / 2);
  const replay =
    profile.keys.length >= 6
      ? detectReplay(
          { points: [], clicks: [], scrolls: [], keys: profile.keys.slice(0, half), inputs: [] },
          { points: [], clicks: [], scrolls: [], keys: profile.keys.slice(half), inputs: [] },
        )
      : EMPTY_REPLAY;
  const input: SyntheticPatternInput = {
    clicks: profile.clicks,
    scrolls: profile.scrolls,
    keys: profile.keys,
    inputs: profile.inputs,
    replay,
  };
  return syntheticPatternRisk(input);
}

function fakeEvent(type: string, props: Record<string, unknown>): Event {
  const event = new Event(type);
  for (const [key, value] of Object.entries(props)) {
    const descriptor = Object.getOwnPropertyDescriptor(event, key);
    if (descriptor && !descriptor.configurable) continue;
    Object.defineProperty(event, key, { value, configurable: true });
  }
  return event;
}

/** Ejecuta un perfil de teclado por el detector real con reloj inyectado. */
function runDetector(id: string, decisiveSyntheticDetection: boolean) {
  const globals = globalThis as unknown as { window?: unknown; document?: unknown };
  const previousWindow = globals.window;
  const previousDocument = globals.document;
  const target = new EventTarget();
  globals.window = target;
  globals.document = target;
  let clock = 0;
  const detector = new IsThatAnAI({
    now: () => clock,
    locale: "es",
    decisiveSyntheticDetection,
  });
  try {
    detector.start();
    for (const sample of profileById(id).keys) {
      clock = sample.t;
      target.dispatchEvent(
        fakeEvent(sample.kind === 0 ? "keydown" : "keyup", {
          key: "a",
          code: "KeyA",
          timeStamp: sample.t,
          isTrusted: sample.trusted === 1,
        }),
      );
      detector.evaluate();
    }
    clock += 800;
    detector.evaluate();
    return {
      verdict: detector.getVerdict(),
      risk: detector.getSyntheticPatternRisk(),
      enabled: detector.isDecisiveSyntheticDetection(),
    };
  } finally {
    detector.stop();
    if (previousWindow === undefined) delete globals.window;
    else globals.window = previousWindow;
    if (previousDocument === undefined) delete globals.document;
    else globals.document = previousDocument;
  }
}

describe("detección sintética decisiva (opt-in)", () => {
  it("no marca a ningún perfil humano con la calibración intacta", () => {
    for (const id of ["human-mouse", "human-clicks-scrolls", "human-keyboard-recorded"]) {
      expect(riskFor(id)).toBeLessThan(SYNTHETIC_AI_THRESHOLD);
      expect(syntheticPatternDetectsAI(riskFor(id))).toBe(false);
    }
  });

  it("detecta los dos agentes humanizados y el replay en modo decisivo", () => {
    for (const id of [
      "humanized-agent-combined",
      "humanized-agent-keyboard",
      "human-keyboard-replay",
    ]) {
      expect(riskFor(id)).toBeGreaterThanOrEqual(SYNTHETIC_AI_THRESHOLD);
      expect(syntheticPatternDetectsAI(riskFor(id))).toBe(true);
    }
  });

  it("falla cerrado con muestras vacías u hostiles", () => {
    const empty = syntheticPatternRisk({
      clicks: [],
      scrolls: [],
      keys: [],
      inputs: [],
      replay: EMPTY_REPLAY,
    });
    expect(empty).toBe(0);
    const hostile = syntheticPatternRisk({
      clicks: [{ seq: 1, x: NaN, y: 0, t: Infinity, kind: 0, button: 0, trusted: 0 }],
      scrolls: [{ seq: 1, dx: NaN, dy: Infinity, t: NaN, trusted: 0, source: 0 }],
      keys: [{ seq: 1, t: NaN, kind: 0, category: 0, trusted: 0 }],
      inputs: [],
      replay: { repeatedPath: NaN, repeatedTiming: Infinity, identicalSequence: NaN },
    });
    expect(hostile).toBe(0);
    expect(syntheticPatternDetectsAI(Number.NaN)).toBe(false);
  });

  it("el detector respeta el opt-in: sin bandera el veredicto calibrado no cambia", () => {
    const off = runDetector("humanized-agent-keyboard", false);
    expect(off.enabled).toBe(false);
    expect(off.risk).toBe(0);
    expect(off.verdict.state).toBe("human");
    expect(off.verdict.score as number).toBeLessThan(AI_MIN);
  });

  it("con la bandera el veredicto pasa a ai SIN tocar el score calibrado", () => {
    const on = runDetector("humanized-agent-keyboard", true);
    expect(on.enabled).toBe(true);
    expect(on.risk).toBeGreaterThanOrEqual(SYNTHETIC_AI_THRESHOLD);
    expect(on.verdict.state).toBe("ai");
    expect(on.verdict.score as number).toBeLessThan(AI_MIN);
    expect(on.verdict.reasons).toContain("Patrón sintético decisivo detectado");
  });
});
