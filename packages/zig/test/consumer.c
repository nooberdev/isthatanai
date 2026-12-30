/* Consumidor externo C de la ABI v1 de is-that-an-ai native (port Zig).
 * Compila contra spec/include/isthatanai.h y enlaza la librería estática.
 * Valida el perfil skydive (ai + openai-skydive) y los contratos básicos de la ABI.
 */
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#include "isthatanai.h"

static int failures = 0;

static void check(int condition, const char *message) {
  if (!condition) {
    fprintf(stderr, "FAIL: %s\n", message);
    failures += 1;
  }
}

static int close_enough(double actual, double expected, double tolerance) {
  double diff = actual - expected;
  if (diff < 0.0) diff = -diff;
  return diff <= tolerance;
}

int main(void) {
  const double tolerance = 1e-9;
  check(ist_abi_version() == ISTHATANAI_ABI_VERSION, "abi version");
  const char *version = ist_version();
  check(version != NULL && strlen(version) > 0, "version string");

  /* Handle nulo: códigos numéricos, sin crash ni memoria que liberar. */
  check(ist_feed_pointer(NULL, 0.0, 0.0, 0.0, 0, 0, 1) == IST_INVALID_HANDLE, "null pointer");
  check(ist_feed_click(NULL, 0.0, 0.0, 0.0, 0, 0, 1) == IST_INVALID_HANDLE, "null click");
  check(ist_feed_key(NULL, 0.0, 0, 0, 1) == IST_INVALID_HANDLE, "null key");
  check(ist_feed_scroll(NULL, 0.0, 0.0, 0.0, 1, 0) == IST_INVALID_HANDLE, "null scroll");
  check(ist_feed_input(NULL, 0.0, 0, 1) == IST_INVALID_HANDLE, "null input");
  ist_verdict null_verdict = ist_evaluate(NULL, NAN);
  check(null_verdict.state == IST_STATE_MEASURING, "null evaluate -> measuring");
  check(ist_signatures(NULL, NULL, 0) == -1, "null signatures -> -1");
  ist_destroy(NULL);
  ist_reset(NULL);

  /* Perfil skydive por la ABI C (mismos números que profiles.py). */
  ist_config cfg;
  cfg.max_age_ms = 15000.0;
  cfg.confirmations = 1;
  cfg.decisive_signatures = 1;
  ist_handle *h = ist_create(&cfg);
  check(h != NULL, "ist_create");
  if (h == NULL) return 1;

  for (int index = 0; index < 14; index++) {
    double x = 120.0 + (index % 5) * 180.0;
    double y = 140.0 + (index % 4) * 160.0;
    double click_t = 200.0 + index * 200.0 + (index % 3) * 4.0;
    check(ist_feed_pointer(h, x + 300.0, y, click_t - 24.0, 0, 0, 1) == IST_OK, "pointer 1");
    check(ist_feed_pointer(h, x, y, click_t - 10.0, 0, 0, 1) == IST_OK, "pointer 2");
    check(ist_feed_click(h, x, y, click_t, 0, 0, 1) == IST_OK, "click down");
    check(ist_feed_click(h, x, y, click_t + 2.0, 1, 0, 1) == IST_OK, "click up");
  }

  ist_verdict verdict = ist_evaluate(h, NAN);
  check(verdict.state == IST_STATE_AI, "skydive state == AI");
  check(close_enough(verdict.score, 0.8787878787878789, tolerance), "skydive score");
  check(close_enough(verdict.confidence, 0.7766666666666667, tolerance), "skydive confidence");
  check(close_enough(verdict.span_ms, 2630.0, tolerance), "skydive spanMs");
  check(verdict.signature != NULL && strcmp(verdict.signature, "openai-skydive") == 0,
        "skydive signature");
  check(close_enough(verdict.signature_risk, 1.0, tolerance), "skydive signatureRisk");
  check(verdict.signature_count == 2, "skydive signatureCount == 2");
  check(verdict.rejected == 0, "skydive rejected == 0");

  check(ist_signatures(h, NULL, 0) == 2, "ist_signatures out NULL returns total");
  ist_signature sigs[8];
  memset(sigs, 0, sizeof(sigs));
  check(ist_signatures(h, sigs, 8) == 2, "ist_signatures count");
  check(sigs[0].id != NULL && strcmp(sigs[0].id, "openai-skydive") == 0, "sig[0] id");
  check(sigs[1].id != NULL && strcmp(sigs[1].id, "os-computer-use") == 0, "sig[1] id");
  check(close_enough(sigs[0].risk, 1.0, tolerance), "sig[0] risk");
  check(close_enough(sigs[1].risk, 1.0, tolerance), "sig[1] risk");
  check(close_enough(sigs[0].confidence, 0.7, tolerance), "sig[0] confidence");
  check(close_enough(sigs[1].confidence, 0.7, tolerance), "sig[1] confidence");

  ist_signature one;
  memset(&one, 0, sizeof(one));
  check(ist_signatures(h, &one, 1) == 2, "ist_signatures partial returns total");
  check(one.id != NULL && strcmp(one.id, "openai-skydive") == 0, "partial copies first");

  /* Reset limpia el veredicto y las firmas retenidas. */
  ist_reset(h);
  check(ist_signatures(h, NULL, 0) == 0, "reset clears signatures");
  ist_verdict after_reset = ist_evaluate(h, NAN);
  check(after_reset.state == IST_STATE_MEASURING, "reset -> measuring");
  check(after_reset.rejected == 0, "reset rejected 0");
  ist_destroy(h);

  if (failures == 0) {
    printf("consumer C OK: skydive state=ai signature=openai-skydive score=%.16f confidence=%.16f\n",
           verdict.score, verdict.confidence);
    printf("ABI version=%u version=%s\n", ISTHATANAI_ABI_VERSION, version);
    return 0;
  }
  fprintf(stderr, "%d check(s) failed\n", failures);
  return 1;
}
