# is that an ai? — demo

Static SvelteKit demo for the `is-that-an-ai` library. The library is consumed
as a workspace dependency (`"is-that-an-ai": "workspace:*"` in `package.json`);
build it from the repo root (`bun run build`) before building this demo, since
the package `exports` point at its `dist`.

## Routes

- `/` — hero home. A single detector instance is created in `onMount` (never
  at module scope) and stopped on unmount. It shows the verdict word, score
  and reason over the pointer trail and a custom cursor. The top-right
  controls (`PageControls`) toggle the trail, the custom cursor and the theme,
  reset the session, and select the language. `?estado=midiendo|humano|ia`
  forces a cosmetic state for captures.
- `/docs` — English documentation (install, API, signals, privacy), hardcoded
  in `src/routes/docs/+page.svelte`.

## i18n

12 locales (auto-detected from the system, overridable in the `PageControls`
language selector). Session-only: nothing is persisted to storage, cookies or
the network.

## Commands

Run from the repo root (after `bun install` at the root):

```sh
bun run --filter=demo dev        # Vite dev server
bun run --filter=demo build      # static build (adapter-static)
bun run --filter=demo typecheck  # svelte-kit sync + svelte-check
```
