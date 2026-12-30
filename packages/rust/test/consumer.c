/* Consumidor externo mínimo de la ABI C de is-that-an-ai (perfil skydive).
 * Compila contra packages/rust/target/release/isthatanai.lib (staticlib).
 */
#include <math.h>
#include <stdio.h>
#include <string.h>

#include "isthatanai.h"

static int check_close(double actual, double expected, const char *label) {
  if (fabs(actual - expected) > 1e-9) {
    fprintf(stderr, "FAIL %s: actual=%.17g expected=%.17g\n", label, actual, expected);
    return 0;
  }
  return 1;
}

int main(void) {
  ist_config config;
  config.max_age_ms = 15000.0;
  config.confirmations = 1;
  config.decisive_signatures = 1;

  ist_handle *handle = ist_create(&config);
  if (handle == NULL) {
    fprintf(stderr, "FAIL ist_create devolvio NULL\n");
    return 1;
  }

  for (int index = 0; index < 14; index++) {
    double x = 120.0 + (index % 5) * 180.0;
    double y = 140.0 + (index % 4) * 160.0;
    double click_t = 200.0 + index * 200.0 + (index % 3) * 4.0;
    if (ist_feed_pointer(handle, x + 300.0, y, click_t - 24.0, 0, 0, 1) != IST_OK ||
        ist_feed_pointer(handle, x, y, click_t - 10.0, 0, 0, 1) != IST_OK ||
        ist_feed_click(handle, x, y, click_t, 0, 0, 1) != IST_OK ||
        ist_feed_click(handle, x, y, click_t + 2.0, 1, 0, 1) != IST_OK) {
      fprintf(stderr, "FAIL ingest en indice %d\n", index);
      ist_destroy(handle);
      return 2;
    }
  }

  const double now = __builtin_nan("");
  ist_verdict verdict = ist_evaluate(handle, now);
  printf("verdict: state=%d score=%.17g confidence=%.17g span_ms=%.17g signature=%s signature_risk=%.17g signature_count=%d rejected=%llu\n",
         verdict.state, verdict.score, verdict.confidence, verdict.span_ms,
         verdict.signature != NULL ? verdict.signature : "(null)",
         verdict.signature_risk, verdict.signature_count,
         (unsigned long long)verdict.rejected);

  int ok = 1;
  ok = ok && verdict.state == IST_STATE_AI;
  ok = ok && verdict.signature != NULL && strcmp(verdict.signature, "openai-skydive") == 0;
  ok = ok && check_close(verdict.score, 0.8787878787878789, "score");
  ok = ok && check_close(verdict.confidence, 0.7766666666666667, "confidence");
  ok = ok && check_close(verdict.span_ms, 2630.0, "span_ms");
  ok = ok && check_close(verdict.signature_risk, 1.0, "signature_risk");
  ok = ok && verdict.signature_count == 2;
  ok = ok && verdict.rejected == 0;
  ok = ok && ist_abi_version() == ISTHATANAI_ABI_VERSION;
  ok = ok && ist_version() != NULL && strcmp(ist_version(), "0.1.0") == 0;

  int32_t total = ist_signatures(handle, NULL, 0);
  ist_signature signatures[4];
  int32_t copied = ist_signatures(handle, signatures, 4);
  printf("signatures: total=%d copied=%d first=%s (risk=%.17g conf=%.17g) second=%s (risk=%.17g conf=%.17g)\n",
         total, copied,
         copied > 0 && signatures[0].id != NULL ? signatures[0].id : "(null)",
         copied > 0 ? signatures[0].risk : 0.0,
         copied > 0 ? signatures[0].confidence : 0.0,
         copied > 1 && signatures[1].id != NULL ? signatures[1].id : "(null)",
         copied > 1 ? signatures[1].risk : 0.0,
         copied > 1 ? signatures[1].confidence : 0.0);

  ok = ok && total == 2 && copied == 2;
  ok = ok && signatures[0].id != NULL && strcmp(signatures[0].id, "openai-skydive") == 0;
  ok = ok && check_close(signatures[0].risk, 1.0, "sig0.risk");
  ok = ok && check_close(signatures[0].confidence, 0.7, "sig0.confidence");
  ok = ok && signatures[1].id != NULL && strcmp(signatures[1].id, "os-computer-use") == 0;
  ok = ok && check_close(signatures[1].risk, 1.0, "sig1.risk");
  ok = ok && check_close(signatures[1].confidence, 0.7, "sig1.confidence");

  ok = ok && ist_feed_key(NULL, 0.0, 0, 0, 1) == IST_INVALID_HANDLE;
  ok = ok && ist_signatures(NULL, NULL, 0) == -1;

  ist_reset(handle);
  ist_verdict after_reset = ist_evaluate(handle, now);
  ok = ok && after_reset.state == IST_STATE_MEASURING && after_reset.confidence == 0.0;

  ist_destroy(handle);
  if (!ok) {
    fprintf(stderr, "FAIL validacion del consumidor\n");
    return 3;
  }
  printf("consumer OK\n");
  return 0;
}
