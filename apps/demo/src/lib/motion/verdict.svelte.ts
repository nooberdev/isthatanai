/**
 * Estado visual del veredicto en la demo: la palabra en pantalla y el color
 * del hero. El detector real decide el estado; +page.svelte lo traduce aquí.
 */
export type VerdictState = "midiendo" | "humano" | "ia";
