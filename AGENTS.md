# AGENTS.md

Single Bun workspace monorepo for **is that an ai?**.

```text
is-that-an-ai/
├── apps/demo/                  SvelteKit static demo: hero home + /docs, 12-locale UI
├── packages/
│   ├── typescript/             Canonical JS/TS library (npm: is-that-an-ai, v0.1.0, MIT)
│   ├── python/                 Language implementation of spec/
│   ├── rust/                   Language implementation of spec/
│   ├── cpp/                    Language implementation of spec/
│   ├── zig/                    Language implementation of spec/
│   ├── csharp/                 Language implementation of spec/
│   ├── kotlin/                 Language implementation of spec/
│   └── swift/                  Language implementation of spec/
├── spec/                       SPEC.md, vectors.json, include/isthatanai.h, run-all.ps1 (Windows)
├── examples/script-tag.html    Plain HTML integration example
├── tools/                      Bundle check and lab-report generator
├── README.md                   Product documentation (English)
├── LAB_REPORT.md               Honest detection table and limitations
└── SECURITY.md                 Threat model and accepted limits
```

This is a finished product, not a scaffold. Do not reintroduce TODO stubs or
"in development" language. The only root-level documents are `README.md`,
`AGENTS.md`, `SECURITY.md` and `LAB_REPORT.md`; do not add new root-level docs.

## Commands (run from root)

- `bun install` — installs all workspaces. Workspace deps are linked into each
  package's own `node_modules` (e.g. `apps/demo/node_modules/is-that-an-ai` →
  `packages/typescript`), not only hoisted.
- `bun run dev` → `bun run --filter=demo dev` (Vite on `http://localhost:5173/`).
- `bun run build` → library only: ESM `dist/index.js`, minified IIFE
  `dist/index.iife.js`, global installer `dist/global.iife.js` and `.d.ts`.
- `bun run build:all` → library, then the static demo (no pages-index step).
- `bun run typecheck` → library `tsc --noEmit` then demo `svelte-check`.
- `bun run test` → `bun test` (867 tests across 51 files).
- `bun run lint` → `biome check .` (0 errors; a few long-standing demo warnings).
- `bun run check` → typecheck + lint + test.
- `bun run verify` → `build:all` + check + package/bundle verification.
- `bun run check:package` → verifies globals, exports and bundle size limits.
- `powershell -ExecutionPolicy Bypass -File spec/run-all.ps1` — native
  conformance suite for all language packages (Windows).
- Filter syntax: `bun run --filter=<name> <script>` (names: `is-that-an-ai`, `demo`).

## Boundaries and non-obvious wiring

- Library entrypoint: `packages/typescript/src/index.ts`. Its `exports` point to
  `./dist`, so the demo and any consumer need `bun run build` first. The demo
  declares `"is-that-an-ai": "workspace:*"` and imports it in the hero home
  (`apps/demo/src/routes/+page.svelte`), where a single detector instance is
  created in `onMount` (never at module scope). The demo's only routes are the
  hero home and `/docs`; the former content sections and calibration route are
  gone — do not re-add them.
- Spec rule (binding): each `packages/<lang>` implements `spec/SPEC.md` against
  `spec/vectors.json` with tolerance `1e-9`. The JS/TS canonical library is
  `packages/typescript`.
- Docs rule: only `README.md`, `AGENTS.md`, `SECURITY.md` and `LAB_REPORT.md`
  live at the root. Do not add new root-level documentation files.
- Library `tsconfig.json` includes only `src/**/*.ts`; `tests/` is excluded on
  purpose so `bun:test` types never reach `tsc`. Tests import
  `{ describe, expect, it } from "bun:test"` explicitly.
- SSR rule (binding): no `window`/`document`/`navigator` at module scope or in
  the constructor; DOM access happens inside `start()` and is cleaned up in
  `stop()`. Runtime hints are captured inside `start()` only.
- Privacy rules (binding): no network, no persistent storage, no
  cookies/fingerprinting, never key identities or text — only timings,
  coordinates and numeric categories. Password fields are skipped without
  reading their value.
- Fail closed (binding): no evidence, hostile config or failed integrity →
  `measuring`, never `human`. Integrity exceptions are fail-closed
  (`ok: false`): if integrity fails or cannot be verified
  (integridad fallida o imposible de verificar => `measuring`), no confidence
  is granted.
- New measures must be added to a frozen, zero-weight additive table and exposed
  through `advancedMeasures: true`, preserving the validated default scores. The
  eight pinned laboratory scores are an effective regression contract.

## Demo / CLI quirks (hard-won)

- Demo is Tailwind v4 + Svelte 5; global CSS is `src/routes/layout.css`.
- The demo's shadcn-svelte `ui/` components were removed (unused; no remaining
  imports), and the `$lib/components/ui` / `$lib/utils` tsconfig aliases went
  with them. If UI components are ever regenerated, re-add those aliases
  explicitly in `apps/demo/tsconfig.json` first (the CLI fails with "does not
  use an existing path alias" otherwise) and use `bunx --bun
  shadcn-svelte@latest ...` from `apps/demo`.
- `biome.json` ignores `*.svelte` and enables `css.parser.tailwindDirectives`;
  run `bunx biome check --write .` before `bun run lint` after editing generated
  or config files.
- TypeScript versions differ by package: root/library `^5.9.3`, sv-generated
  demo `^6.0.3`; npm `latest` is 7.x — do not bump wholesale.
- Bun 1.4 ignores `--global-name` for IIFE output. The `index.iife.js` and
  `global.iife.js` bundles are built from explicit entry files that assign the
  globals; do not "simplify" those scripts back to `--global-name`.
- Deployment to GitHub Pages and `npm publish` require user credentials; they are
  deliberately not scripted here.
