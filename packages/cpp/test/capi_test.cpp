// Pruebas de la ABI C: dos instancias independientes, rechazo seguro de
// entradas inválidas, firmas estáticas y acotado de configuración.

#include "isthatanai_c.h"

#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <limits>
#include <string>

namespace {

int failures = 0;

void check(bool condition, const char* name) {
  if (condition) {
    std::printf("PASS %s\n", name);
  } else {
    std::printf("FAIL %s\n", name);
    ++failures;
  }
}

void checkClose(double actual, double expected, const char* name) {
  if (std::fabs(actual - expected) <= 1e-9) {
    std::printf("PASS %s\n", name);
  } else {
    std::printf("FAIL %s (actual=%.17g expected=%.17g)\n", name, actual, expected);
    ++failures;
  }
}

constexpr double kNan = std::numeric_limits<double>::quiet_NaN();
constexpr double kInf = std::numeric_limits<double>::infinity();

bool feedSkydive(ist_handle* handle) {
  bool ok = true;
  for (int index = 0; index < 14; ++index) {
    const double x = 120.0 + (index % 5) * 180.0;
    const double y = 140.0 + (index % 4) * 160.0;
    const double clickT = 200.0 + index * 200.0 + (index % 3) * 4.0;
    ok = (ist_feed_pointer(handle, x + 300.0, y, clickT - 24.0, 0, 0, 1) == IST_OK) && ok;
    ok = (ist_feed_pointer(handle, x, y, clickT - 10.0, 0, 0, 1) == IST_OK) && ok;
    ok = (ist_feed_click(handle, x, y, clickT, 0, 0, 1) == IST_OK) && ok;
    ok = (ist_feed_click(handle, x, y, clickT + 2.0, 1, 0, 1) == IST_OK) && ok;
  }
  return ok;
}

bool feedBot(ist_handle* handle) {
  bool ok = true;
  for (int index = 0; index < 20; ++index) {
    const double x = 100.0 + (index % 4) * 200.0;
    const double y = 200.0;
    const double clickT = 200.0 + index * 200.0;
    for (int step = 0; step < 8; ++step) {
      const double offset = 300.0 * (1.0 - static_cast<double>(step) / 7.0);
      ok = (ist_feed_pointer(handle, x + offset, y,
                             clickT - 200.0 + step * 25.0, 0, 0, 1) == IST_OK) &&
           ok;
    }
    ok = (ist_feed_click(handle, x, y, clickT, 0, 0, 1) == IST_OK) && ok;
    ok = (ist_feed_click(handle, x, y, clickT + 15.0, 1, 0, 1) == IST_OK) && ok;
  }
  double keyT = 1000.0;
  for (int index = 0; index < 40; ++index) {
    ok = (ist_feed_key(handle, keyT, 0, 0, 1) == IST_OK) && ok;
    ok = (ist_feed_input(handle, keyT + 10.0, 0, 1) == IST_OK) && ok;
    ok = (ist_feed_key(handle, keyT + 15.0, 1, 0, 1) == IST_OK) && ok;
    keyT += 80.0;
  }
  for (int index = 0; index < 20; ++index) {
    ok = (ist_feed_scroll(handle, 0.0, 100.0, 5000.0 + index * 100.0, 1, 0) ==
          IST_OK) &&
         ok;
  }
  return ok;
}

ist_handle* createHandle(double maxAgeMs, int32_t confirmations,
                         int32_t decisive) {
  ist_config config;
  config.max_age_ms = maxAgeMs;
  config.confirmations = confirmations;
  config.decisive_signatures = decisive;
  return ist_create(&config);
}

void testMetadataAndNull() {
  check(ist_abi_version() == ISTHATANAI_ABI_VERSION, "capi.abi.version");
  check(ist_abi_version() == 1u, "capi.abi.version.value");
  const char* version = ist_version();
  check(version != nullptr && std::strcmp(version, "0.1.0") == 0,
        "capi.library.version");

  check(ist_feed_pointer(nullptr, 0.0, 0.0, 0.0, 0, 0, 1) == IST_INVALID_HANDLE,
        "capi.null.feed.pointer");
  check(ist_feed_click(nullptr, 0.0, 0.0, 0.0, 0, 0, 1) == IST_INVALID_HANDLE,
        "capi.null.feed.click");
  check(ist_feed_key(nullptr, 0.0, 0, 0, 1) == IST_INVALID_HANDLE,
        "capi.null.feed.key");
  check(ist_feed_scroll(nullptr, 0.0, 0.0, 0.0, 1, 0) == IST_INVALID_HANDLE,
        "capi.null.feed.scroll");
  check(ist_feed_input(nullptr, 0.0, 0, 1) == IST_INVALID_HANDLE,
        "capi.null.feed.input");
  const ist_verdict verdict = ist_evaluate(nullptr, 0.0);
  check(verdict.state == IST_STATE_MEASURING && verdict.score == 0.0 &&
            verdict.confidence == 0.0 && verdict.span_ms == 0.0 &&
            verdict.signature == nullptr && verdict.signature_risk == 0.0 &&
            verdict.signature_count == 0 && verdict.rejected == 0,
        "capi.null.evaluate");
  check(ist_signatures(nullptr, nullptr, 0) == -1, "capi.null.signatures");
  ist_reset(nullptr);
  ist_destroy(nullptr);
  check(true, "capi.null.lifecycle.noCrash");

  ist_handle* handle = ist_create(nullptr);
  check(handle != nullptr, "capi.create.nullConfig");
  const ist_verdict empty = ist_evaluate(handle, kNan);
  check(empty.state == IST_STATE_MEASURING && empty.score == 0.0 &&
            empty.confidence == 0.0 && empty.signature_count == 0 &&
            empty.rejected == 0,
        "capi.empty.measuring");
  check(ist_signatures(handle, nullptr, 0) == 0, "capi.empty.signatures");
  ist_destroy(handle);
}

void testTwoInstances() {
  ist_handle* skydive = createHandle(15000.0, 1, 1);
  ist_handle* bot = createHandle(15000.0, 1, 0);
  check(skydive != nullptr && bot != nullptr, "capi.instances.create");
  if (skydive == nullptr || bot == nullptr) {
    ist_destroy(skydive);
    ist_destroy(bot);
    return;
  }

  check(feedSkydive(skydive), "capi.instances.skydive.feed");
  check(feedBot(bot), "capi.instances.bot.feed");

  const ist_verdict botVerdict = ist_evaluate(bot, kNan);
  check(botVerdict.state == IST_STATE_AI, "capi.bot.state");
  checkClose(botVerdict.score, 0.5820143052143052, "capi.bot.score");
  checkClose(botVerdict.confidence, 1.0, "capi.bot.confidence");
  checkClose(botVerdict.span_ms, 6900.0, "capi.bot.span");
  check(botVerdict.signature != nullptr &&
            std::strcmp(botVerdict.signature, "os-computer-use") == 0,
        "capi.bot.signature");
  checkClose(botVerdict.signature_risk, 0.5546975546975547,
             "capi.bot.signatureRisk");
  check(botVerdict.signature_count == 1, "capi.bot.signatureCount");
  check(botVerdict.rejected == 0, "capi.bot.rejected");

  const ist_verdict skyVerdict = ist_evaluate(skydive, kNan);
  check(skyVerdict.state == IST_STATE_AI, "capi.skydive.state");
  checkClose(skyVerdict.score, 0.8787878787878789, "capi.skydive.score");
  checkClose(skyVerdict.confidence, 0.7766666666666667, "capi.skydive.confidence");
  checkClose(skyVerdict.span_ms, 2630.0, "capi.skydive.span");
  check(skyVerdict.signature != nullptr &&
            std::strcmp(skyVerdict.signature, "openai-skydive") == 0,
        "capi.skydive.signature");
  checkClose(skyVerdict.signature_risk, 1.0, "capi.skydive.signatureRisk");
  check(skyVerdict.signature_count == 2, "capi.skydive.signatureCount");
  check(skyVerdict.rejected == 0, "capi.skydive.rejected");

  ist_signature signatures[4];
  std::memset(signatures, 0, sizeof(signatures));
  check(ist_signatures(skydive, nullptr, 0) == 2, "capi.signatures.nullOut");
  check(ist_signatures(skydive, signatures, 4) == 2, "capi.signatures.total");
  check(signatures[0].id != nullptr &&
            std::strcmp(signatures[0].id, "openai-skydive") == 0,
        "capi.signatures[0].id");
  checkClose(signatures[0].risk, 1.0, "capi.signatures[0].risk");
  checkClose(signatures[0].confidence, 0.7, "capi.signatures[0].confidence");
  check(signatures[1].id != nullptr &&
            std::strcmp(signatures[1].id, "os-computer-use") == 0,
        "capi.signatures[1].id");
  checkClose(signatures[1].risk, 1.0, "capi.signatures[1].risk");
  checkClose(signatures[1].confidence, 0.7, "capi.signatures[1].confidence");

  ist_signature truncated[1];
  std::memset(truncated, 0, sizeof(truncated));
  check(ist_signatures(skydive, truncated, 1) == 2,
        "capi.signatures.truncated.total");
  check(truncated[0].id != nullptr &&
            std::strcmp(truncated[0].id, "openai-skydive") == 0 &&
            truncated[0].id == signatures[0].id,
        "capi.signatures.staticId");

  check(ist_signatures(bot, signatures, 4) == 1, "capi.bot.signatures.total");
  check(signatures[0].id != nullptr &&
            std::strcmp(signatures[0].id, "os-computer-use") == 0,
        "capi.bot.signatures[0].id");
  checkClose(signatures[0].risk, 0.5546975546975547,
             "capi.bot.signatures[0].risk");
  checkClose(signatures[0].confidence, 1.0, "capi.bot.signatures[0].confidence");

  // Evaluar una instancia no altera la otra.
  const ist_verdict skyAgain = ist_evaluate(skydive, kNan);
  check(skyAgain.state == IST_STATE_AI &&
            skyAgain.signature_count == 2 &&
            skyAgain.signature != nullptr &&
            std::strcmp(skyAgain.signature, "openai-skydive") == 0,
        "capi.instances.independent.skydive");
  const ist_verdict botAgain = ist_evaluate(bot, kNan);
  check(botAgain.state == IST_STATE_AI &&
            botAgain.signature_count == 1 &&
            botAgain.signature != nullptr &&
            std::strcmp(botAgain.signature, "os-computer-use") == 0,
        "capi.instances.independent.bot");

  // now < lastTime - 5 bloquea measuring de forma pegajosa.
  const ist_verdict locked = ist_evaluate(skydive, 0.0);
  check(locked.state == IST_STATE_MEASURING && locked.score == 0.0 &&
            locked.confidence == 0.0 && locked.signature_count == 0 &&
            locked.signature == nullptr,
        "capi.rollback.measuring");
  const ist_verdict stillLocked = ist_evaluate(skydive, kNan);
  check(stillLocked.state == IST_STATE_MEASURING &&
            stillLocked.signature_count == 0,
        "capi.rollback.sticky");
  ist_reset(skydive);
  const ist_verdict resetVerdict = ist_evaluate(skydive, kNan);
  check(resetVerdict.state == IST_STATE_MEASURING &&
            resetVerdict.rejected == 0,
        "capi.reset.clears");

  ist_destroy(skydive);
  ist_destroy(bot);
}

void testRejectsAndConfig() {
  ist_handle* handle = createHandle(kNan, 0, 0);
  check(handle != nullptr, "capi.config.hostile.create");
  if (handle == nullptr) return;

  int expectedRejects = 0;
  auto expectRejected = [&](int32_t code, const char* name) {
    ++expectedRejects;
    check(code == IST_REJECTED, name);
  };

  expectRejected(ist_feed_pointer(handle, kNan, 0.0, 10.0, 0, 0, 1),
                 "capi.reject.pointer.nan");
  expectRejected(ist_feed_pointer(handle, 0.0, kInf, 10.0, 0, 0, 1),
                 "capi.reject.pointer.inf");
  expectRejected(ist_feed_pointer(handle, 0.0, -kInf, 10.0, 0, 0, 1),
                 "capi.reject.pointer.ninf");
  expectRejected(ist_feed_pointer(handle, 0.0, 0.0, -5.0, 0, 0, 1),
                 "capi.reject.pointer.negativeT");
  expectRejected(ist_feed_pointer(handle, 0.0, 0.0, 10.0, 3, 0, 1),
                 "capi.reject.pointer.kind");
  expectRejected(ist_feed_pointer(handle, 0.0, 0.0, 10.0, 0, 4, 1),
                 "capi.reject.pointer.type");
  expectRejected(ist_feed_click(handle, kNan, 0.0, 10.0, 0, 0, 1),
                 "capi.reject.click.nan");
  expectRejected(ist_feed_click(handle, 0.0, 0.0, kInf, 0, 0, 1),
                 "capi.reject.click.infT");
  expectRejected(ist_feed_click(handle, 0.0, 0.0, 10.0, 2, 0, 1),
                 "capi.reject.click.kind");
  expectRejected(ist_feed_key(handle, -1.0, 0, 0, 1),
                 "capi.reject.key.negativeT");
  expectRejected(ist_feed_key(handle, 10.0, 2, 0, 1), "capi.reject.key.kind");
  expectRejected(ist_feed_key(handle, 10.0, 0, 8, 1),
                 "capi.reject.key.category");
  expectRejected(ist_feed_scroll(handle, 0.0, 0.0, -3.0, 1, 0),
                 "capi.reject.scroll.negativeT");
  expectRejected(ist_feed_scroll(handle, kNan, 0.0, 10.0, 1, 0),
                 "capi.reject.scroll.nan");
  expectRejected(ist_feed_scroll(handle, 0.0, 0.0, 10.0, 1, 2),
                 "capi.reject.scroll.source");
  expectRejected(ist_feed_input(handle, kNan, 0, 1),
                 "capi.reject.input.nan");
  expectRejected(ist_feed_input(handle, 10.0, 6, 1), "capi.reject.input.type");

  check(ist_feed_pointer(handle, 1.0, 2.0, 10.0, 0, 0, 7) == IST_OK,
        "capi.feed.trustedNonzero");
  const ist_verdict verdict = ist_evaluate(handle, kNan);
  check(verdict.state == IST_STATE_MEASURING, "capi.hostile.measuring");
  check(verdict.score == 0.0 && verdict.confidence == 0.0,
        "capi.hostile.zeroScores");
  check(verdict.rejected == static_cast<std::uint64_t>(expectedRejects),
        "capi.hostile.rejectedCount");
  check(verdict.signature_count == 0 && verdict.signature == nullptr,
        "capi.hostile.noSignatures");

  ist_reset(handle);
  const ist_verdict cleared = ist_evaluate(handle, kNan);
  check(cleared.state == IST_STATE_MEASURING && cleared.rejected == 0,
        "capi.hostile.reset");
  ist_destroy(handle);

  // Confirmaciones por defecto 3 y firma decisiva solo con opt-in.
  ist_handle* slow = createHandle(15000.0, 3, 0);
  check(slow != nullptr && feedSkydive(slow), "capi.confirmations.feed");
  if (slow != nullptr) {
    check(ist_evaluate(slow, kNan).state == IST_STATE_MEASURING,
          "capi.confirmations.first.measuring");
    check(ist_evaluate(slow, kNan).state == IST_STATE_MEASURING,
          "capi.confirmations.second.measuring");
    check(ist_evaluate(slow, kNan).state == IST_STATE_AI,
          "capi.confirmations.third.ai");
    ist_destroy(slow);
  }

  ist_handle* decisive = createHandle(15000.0, 3, 1);
  check(decisive != nullptr && feedSkydive(decisive), "capi.decisive.feed");
  if (decisive != nullptr) {
    const ist_verdict immediate = ist_evaluate(decisive, kNan);
    check(immediate.state == IST_STATE_AI, "capi.decisive.immediate.ai");
    check(immediate.signature != nullptr &&
              std::strcmp(immediate.signature, "openai-skydive") == 0,
          "capi.decisive.signature");
    ist_destroy(decisive);
  }

  // Configuración hostil: NaN -> 15000, confirmations 0 -> 3, sin crash.
  ist_handle* hostileConfig = createHandle(kNan, 0, 0);
  check(hostileConfig != nullptr, "capi.config.nan.create");
  if (hostileConfig != nullptr) {
    check(feedSkydive(hostileConfig), "capi.config.nan.feed");
    check(ist_evaluate(hostileConfig, kNan).state == IST_STATE_MEASURING,
          "capi.config.nan.confirmations.default3");
    ist_destroy(hostileConfig);
  }
}

}  // namespace

void testV11Feeds() {
  check(ist_feed_button(nullptr, 0.0, 0, 0, 1) == IST_INVALID_HANDLE,
        "capi.v11.null.button");
  check(ist_feed_axis(nullptr, 0.0, 0, 0.0, 1) == IST_INVALID_HANDLE,
        "capi.v11.null.axis");
  check(ist_feed_discrete(nullptr, 0.0, 0, 1) == IST_INVALID_HANDLE,
        "capi.v11.null.discrete");

  ist_handle* handle = createHandle(15000.0, 1, 0);
  check(handle != nullptr, "capi.v11.create");
  if (handle == nullptr) return;
  check(ist_feed_button(handle, 10.0, 0, 256, 1) == IST_REJECTED, "capi.v11.button.range");
  check(ist_feed_axis(handle, 20.0, 9, 0.5, 1) == IST_REJECTED, "capi.v11.axis.range");
  check(ist_feed_axis(handle, 30.0, 0, kNan, 1) == IST_REJECTED, "capi.v11.axis.nan");
  check(ist_feed_discrete(handle, 40.0, 16, 1) == IST_REJECTED, "capi.v11.discrete.range");

  bool ok = true;
  for (int index = 0; index < 30; ++index) {
    const double downT = 1000.0 + index * 150.0;
    ok = (ist_feed_button(handle, downT, 0, 0, 1) == IST_OK) && ok;
    ok = (ist_feed_button(handle, downT + 3.0, 1, 0, 1) == IST_OK) && ok;
  }
  for (int index = 0; index < 200; ++index) {
    ok = (ist_feed_axis(handle, 1000.0 + index * 16.0, 0, index * 0.01, 1) == IST_OK) &&
         ok;
  }
  check(ok, "capi.v11.gamepad.feed");
  const ist_verdict verdict = ist_evaluate(handle, 6000.0);
  check(verdict.state == IST_STATE_AI, "capi.v11.gamepad.ai");
  check(std::fabs(verdict.score - 0.7142857142857143) < 1e-9, "capi.v11.gamepad.score");
  check(verdict.signature != nullptr &&
            std::strcmp(verdict.signature, "headless-input-agent") == 0,
        "capi.v11.gamepad.signature");
  ist_destroy(handle);
}
void testV12Antitamper() {
  check(ist_feed_challenge(nullptr, 0.0, 0, 1) == IST_INVALID_HANDLE, "capi.v12.null.challenge");
  check(ist_stream_hash(nullptr) == 0, "capi.v12.null.hash");
  check(ist_set_max_mode(nullptr, 1, 1) == 0, "capi.v12.null.setmax");
  check(ist_debug_report(nullptr, nullptr, 0) == -1, "capi.v12.null.report");

  ist_handle* handle = createHandle(15000.0, 1, 0);
  check(handle != nullptr, "capi.v12.create");
  if (handle == nullptr) return;
  check(ist_set_max_mode(handle, 1, 0) == 0, "capi.v12.max.deniedWithoutAck");
  check(ist_set_max_mode(handle, 1, 1) == 1, "capi.v12.max.withAck");
  check(ist_feed_challenge(handle, 5000.0, 16, 1) == IST_REJECTED, "capi.v12.challenge.range");
  check(ist_feed_challenge(handle, 1000.0, 0, 1) == IST_OK, "capi.v12.challenge.ok");
  check(ist_feed_key_exact(handle, 1100.0, 0, 42, 0, 1, 0) == IST_OK, "capi.v12.keyExact.ok");
  check(ist_feed_key_exact(handle, 1200.0, 0, 999, 7, 1, 1) == IST_OK, "capi.v12.keyExact.sensitive");
  const std::uint64_t hashA = ist_stream_hash(handle);
  check(hashA != 0, "capi.v12.hash.nonzero");
  check(ist_stream_hash(handle) == hashA, "capi.v12.hash.stable");

  char buffer[65536];
  const std::int32_t needed = ist_debug_report(handle, buffer, sizeof(buffer));
  check(needed > 0, "capi.v12.report.length");
  const std::string report(buffer, static_cast<std::size_t>(needed < 65536 ? needed : 65535));
  check(report.find("\"maxMode\":true") != std::string::npos, "capi.v12.report.maxMode");
  check(report.find("\"key\":42") != std::string::npos, "capi.v12.report.key42");
  check(report.find("\"key\":999") == std::string::npos, "capi.v12.report.noSensitiveKey");
  ist_destroy(handle);
}
int main() {
  testMetadataAndNull();
  testTwoInstances();
  testRejectsAndConfig();
  testV11Feeds();
  testV12Antitamper();
  if (failures == 0) {
    std::printf("ALL C API TESTS PASSED\n");
    return 0;
  }
  std::printf("%d C API TEST(S) FAILED\n", failures);
  return 1;
}
