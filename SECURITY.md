# Modelo de amenazas y límites

Este documento describe el modelo de amenazas del proyecto. La librería corre **en el
navegador del cliente**: cualquiera con acceso a la página puede leer su código,
parchearlo o dejar de ejecutarlo. Por eso se diseña para que engañarla sea
**costoso**, no para que sea imposible.

## Qué se defiende

- **Coherencia entre señales:**mouse, teclado, clics y scroll deben contar historias
  compatibles; una combinación implausible se puntúa como riesgo.
- **Inyección y humanización falsa:** eventos no confiables, cadencias de fórmula,
  jitter uniforme y bucles cortos de delays se detectan con medidas numéricas.
- **Replay dentro de la sesión:** una trayectoria idéntica repetida se marca como
  riesgo; con `decisiveSyntheticDetection: true` también decide el veredicto.
  No se comparan grabaciones de sesiones distintas tras recargar la página.
- **Firmas de agentes conocidos:** computer use (Skydive, agentes del sistema
  operativo), automatización CDP, navegadores en la nube y agentes de texto. Son
  reglas numéricas con compuertas de evidencia y varias señales fuertes por
  familia; explican a qué familia se parece la traza y solo el modo decisivo
  (opt-in) puede convertirlas en veredicto `ai`.
- **Fail-closed:** sin evidencia suficiente el veredicto es `measuring`. Nunca
  `human`. Si la comprobación de integridad falla o no puede verificarse, las
  excepciones de integridad se tratan como fail-closed (`ok: false`): tampoco se
  otorga confianza ni veredicto `human`.
- **Liveness:** la página puede observar si el detector sigue latiendo, sin que
  ese estado cambie el veredicto.

## Límites aceptados (no promesas)

1. Un agente que controla el navegador de verdad genera **eventos reales**; no hay
   una señal mágica que lo distinga solo por `isTrusted`.
2. Sin servidor ni persistencia **no se puede detectar la misma grabación tras
   recargar la página** ni comparar dispositivos entre visitantes. La repetición
   de una grabación dentro de la memoria del detector sí se marca en modo
   decisivo (opt-in).
3. Si el usuario parchea o desactiva la librería, lo importante debe verificarse
   **en el servidor** de la web que la integra.
4. El código es público: no hay secretos ni ofuscación. Se priorizan medidas
   estadísticas y coherencia, no reglas fijas fáciles de esquivar.
5. Los perfiles simulados del laboratorio (`LAB_REPORT.md`) no son agentes reales;
   muestran qué detecta hoy la librería, no cuánto aguanta un adversario real.
   Esto incluye el perfil de Skydive: se construyó con sus cifras públicas, no
   con una captura del producto.
6. Una firma de agente solo ve los eventos que llegan a la página. Si un agente
   de computer use opera aplicaciones nativas del escritorio, no hay señal que
   observar; y si fabrica eventos confiables con trayecto, hover y holds de
   humano, puede evadir la firma. Las firmas son heurísticas explicables, no
   atestación criptográfica.

## Implementaciones y especificación compartida

- La librería JS/TS canónica es `packages/typescript` (nombre npm:
  `is-that-an-ai`).
- Los paquetes de otros lenguajes en `packages/<lenguaje>/` (Python, Rust,
  C++, Zig, C#, Kotlin, Swift) implementan la misma especificación de
  `spec/SPEC.md` contra `spec/vectors.json` (tolerancia `1e-9`); en Windows la
  suite de conformidad se ejecuta con `spec/run-all.ps1`. Las mismas reglas
  de privacidad y fail-closed se aplican a cada implementación.
- No hay extensión de navegador en el repositorio; este modelo de amenazas
  cubre la librería y sus implementaciones por lenguaje.

## Privacidad

Cero red, cero almacenamiento persistente, cero cookies/fingerprinting. Nunca se
guarda qué tecla se pulsó ni el texto escrito: solo tiempos, posiciones y
categorías numéricas. Todo vive en memoria y se descarta al parar la librería.
