/* Consumidor externo en C puro del port C++.
 * Compila con: clang -O2 -I spec/include packages/cpp/test/consumer.c \
 *              <staticlib> -o packages/cpp/consumer.exe
 * Construye el perfil skydive por la ABI C y valida el veredicto.
 */
#include <isthatanai.h>

#include <math.h>
#include <stdio.h>
#include <string.h>

static int close_to(double actual, double expected) {
  return fabs(actual - expected) <= 1e-9;
}

static void check(int condition, const char *name, int *failures) {
  if (condition) {
    printf("PASS %s\n", name);
  } else {
    printf("FAIL %s\n", name);
    ++(*failures);
  }
}

int main(void) {
  ist_config config;
  ist_handle *handle;
  ist_verdict verdict;
  ist_signature signatures[4];
  int signature_count;
  int failures = 0;
  int index;
  int feeds_ok = 1;

  config.max_age_ms = 15000.0;
  config.confirmations = 1;
  config.decisive_signatures = 1;

  handle = ist_create(&config);
  if (handle == NULL) {
    printf("FAIL consumer.create\n");
    return 1;
  }

  for (index = 0; index < 14; ++index) {
    const double x = 120.0 + (index % 5) * 180.0;
    const double y = 140.0 + (index % 4) * 160.0;
    const double click_t = 200.0 + index * 200.0 + (index % 3) * 4.0;
    feeds_ok &= ist_feed_pointer(handle, x + 300.0, y, click_t - 24.0, 0, 0, 1) == IST_OK;
    feeds_ok &= ist_feed_pointer(handle, x, y, click_t - 10.0, 0, 0, 1) == IST_OK;
    feeds_ok &= ist_feed_click(handle, x, y, click_t, 0, 0, 1) == IST_OK;
    feeds_ok &= ist_feed_click(handle, x, y, click_t + 2.0, 1, 0, 1) == IST_OK;
  }
  check(feeds_ok, "consumer.feeds", &failures);

  verdict = ist_evaluate(handle, NAN);
  check(verdict.state == IST_STATE_AI, "consumer.skydive.state.ai", &failures);
  check(verdict.signature != NULL &&
            strcmp(verdict.signature, "openai-skydive") == 0,
        "consumer.skydive.signature.openai", &failures);
  check(close_to(verdict.score, 0.8787878787878789), "consumer.skydive.score",
        &failures);
  check(close_to(verdict.confidence, 0.7766666666666667),
        "consumer.skydive.confidence", &failures);
  check(close_to(verdict.span_ms, 2630.0), "consumer.skydive.span", &failures);
  check(close_to(verdict.signature_risk, 1.0), "consumer.skydive.signatureRisk",
        &failures);
  check(verdict.signature_count == 2, "consumer.skydive.signatureCount",
        &failures);
  check(verdict.rejected == 0, "consumer.skydive.rejected", &failures);

  signature_count = ist_signatures(handle, signatures, 4);
  check(signature_count == 2, "consumer.signatures.total", &failures);
  check(signature_count == 2 && signatures[0].id != NULL &&
            strcmp(signatures[0].id, "openai-skydive") == 0 &&
            close_to(signatures[0].risk, 1.0),
        "consumer.signatures.first", &failures);
  check(signature_count == 2 && signatures[1].id != NULL &&
            strcmp(signatures[1].id, "os-computer-use") == 0 &&
            close_to(signatures[1].risk, 1.0),
        "consumer.signatures.second", &failures);

  ist_destroy(handle);
  if (failures == 0) {
    printf("ALL CONSUMER CHECKS PASSED\n");
    return 0;
  }
  printf("%d CONSUMER CHECK(S) FAILED\n", failures);
  return 1;
}
