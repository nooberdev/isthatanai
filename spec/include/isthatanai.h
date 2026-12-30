/* is-that-an-ai native — ABI C estable (v1)
 *
 * Esta cabecera es la frontera común de todos los ports (Rust, C++, Zig,
 * Swift y cualquier otro lenguaje que pueda exportar C). Permite enlazar la
 * librería desde C, C++, C#, Python (ctypes), Node (koffi), Go, Java (Panama),
 * Godot (GDExtension), Unreal, Unity, Flutter FFI o cualquier framework.
 *
 * Reglas de la ABI:
 *  - Solo tipos primitivos: sin structs anidados, sin callbacks, sin ownership
 *    de memoria compartida.
 *  - El handle es opaco; cada instancia es independiente (nada de estado global).
 *  - Ninguna función lanza excepciones ni aborta: los errores se devuelven como
 *    códigos numéricos.
 *  - Los punteros devueltos (ids, versión) apuntan a memoria estática de solo
 *    lectura propiedad de la librería y viven hasta el final del proceso.
 *  - Los buffers de salida son del llamador: la librería nunca asigna memoria
 *    que el llamador deba liberar.
 *  - Hilos: una instancia puede usarse desde cualquier hilo, pero no
 *    simultáneamente desde varios sin sincronización externa.
 */
#ifndef ISTHATANAI_H
#define ISTHATANAI_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define ISTHATANAI_ABI_VERSION 1u

/* Estados del veredicto. */
#define IST_STATE_MEASURING 0
#define IST_STATE_HUMAN 1
#define IST_STATE_AI 2

/* Códigos de retorno. */
#define IST_OK 0
#define IST_REJECTED 1
#define IST_INVALID_HANDLE 2
#define IST_BUFFER_TOO_SMALL 3

/* Configuración opcional; NULL usa los valores por defecto. */
typedef struct ist_config {
  double max_age_ms;        /* 1000..120000, fuera de rango se acota; NaN -> 15000 */
  int32_t confirmations;    /* 1..10; 0/NULL -> 3 */
  int32_t decisive_signatures; /* 0/1; opt-in para decidir por firma */
} ist_config;

/* Firma de agente detectada. */
typedef struct ist_signature {
  const char *id;   /* cadena estática, p. ej. "openai-skydive" */
  double risk;      /* 0..1 */
  double confidence;/* 0..1 */
} ist_signature;

/* Resultado de una evaluación. */
typedef struct ist_verdict {
  int32_t state;             /* IST_STATE_* */
  double score;              /* 0..1 */
  double confidence;         /* 0..1 */
  double span_ms;            /* último - primer evento retenido */
  const char *signature;     /* id de la firma principal o NULL */
  double signature_risk;     /* riesgo de la firma principal */
  int32_t signature_count;   /* firmas retenidas (0..) */
  uint64_t rejected;         /* muestras rechazadas acumuladas */
} ist_verdict;

typedef struct ist_handle ist_handle;

/* Ciclo de vida. ist_create devuelve NULL solo si no hay memoria. */
ist_handle *ist_create(const ist_config *config);
void ist_destroy(ist_handle *handle);
void ist_reset(ist_handle *handle);

/* Ingesta. Devuelven IST_OK o IST_REJECTED; NULL -> IST_INVALID_HANDLE.
 * kind: pointer 0 move | 1 enter | 2 leave
 * pointer_type: 0 mouse | 1 pen | 2 touch | 3 other
 * click kind: 0 down | 1 up
 * key kind: 0 down | 1 up, category 0..7
 * scroll source: 0 wheel | 1 document
 * input_type: 0..5
 * trusted: 0 = no confiable, cualquier otro = confiable
 */
int32_t ist_feed_pointer(ist_handle *handle, double x, double y, double t,
                         int32_t kind, int32_t pointer_type, int32_t trusted);
int32_t ist_feed_click(ist_handle *handle, double x, double y, double t,
                       int32_t kind, int32_t button, int32_t trusted);
int32_t ist_feed_key(ist_handle *handle, double t, int32_t kind,
                     int32_t category, int32_t trusted);
int32_t ist_feed_scroll(ist_handle *handle, double dx, double dy, double t,
                        int32_t trusted, int32_t source);
int32_t ist_feed_input(ist_handle *handle, double t, int32_t input_type,
                       int32_t trusted);

/* Canales v1.1 aditivos: sin interfaz, sin raton, sin teclado fisico.
 * button kind: 0 down | 1 up, button 0..255 (mando, interruptor, sensor).
 * axis: 0..3, value finito (stick, dial, mirada, sensor continuo).
 * discrete category: 0..15 (suceso categorico: CLI, sesion, sensor). */
int32_t ist_feed_button(ist_handle *handle, double t, int32_t kind,
                        int32_t button, int32_t trusted);
int32_t ist_feed_axis(ist_handle *handle, double t, int32_t axis,
                      double value, int32_t trusted);
int32_t ist_feed_discrete(ist_handle *handle, double t, int32_t category,
                          int32_t trusted);

/* v1.2 antimanipulación + MAX MODE (diagnóstico).
 * ist_stream_hash: hash de cadena FNV-1a del stream (0 si handle NULL).
 * ist_set_max_mode: 1 activa retención x4, registro de orden y debug
 * (diagnóstico; no usar en producción hostil). Devuelve 1 si se aplicó.
 * ist_debug_report: escribe el informe JSON (propiedad del handle, válido
 * hasta la siguiente llamada) en out[0..capacity); devuelve la longitud
 * necesaria, o -1 si el handle es NULL. */
int32_t ist_feed_challenge(ist_handle *handle, double t, int32_t category,
                           int32_t trusted);
uint64_t ist_stream_hash(ist_handle *handle);
int32_t ist_set_max_mode(ist_handle *handle, int32_t enabled, int32_t acknowledge);
int32_t ist_feed_key_exact(ist_handle *handle, double t, int32_t kind,
                           int32_t key_id, int32_t category, int32_t trusted,
                           int32_t sensitive);
int32_t ist_feed_click_exact(ist_handle *handle, double x, double y, double t,
                             int32_t kind, int32_t button, int32_t trusted,
                             int32_t sensitive);
int32_t ist_debug_report(ist_handle *handle, char *out, int32_t capacity);

/* Evalúa. now NaN o -infinito usa el último timestamp conocido. */
ist_verdict ist_evaluate(ist_handle *handle, double now);

/* Copia hasta capacity firmas ordenadas por riesgo descendente.
 * Devuelve el total disponible (puede ser mayor que capacity) o -1 si el
 * handle es NULL; con out NULL devuelve solo el total. */
int32_t ist_signatures(ist_handle *handle, ist_signature *out, int32_t capacity);

/* Metadatos de la ABI. */
uint32_t ist_abi_version(void);
const char *ist_version(void);

#ifdef __cplusplus
}
#endif

#endif /* ISTHATANAI_H */
