// Pruebas de conformidad y seguridad del port C++ contra spec/vectors.json
// y la referencia packages/python/isthatanai/detector.py.

#include "isthatanai.hpp"

#include <cmath>
#include <cstdint>
#include <cstdio>
#include <limits>
#include <optional>
#include <string>
#include <vector>

using isthatanai::Config;
using isthatanai::Detector;
using isthatanai::State;
using isthatanai::Verdict;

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

void checkState(State actual, State expected, const char* name) {
  if (actual == expected) {
    std::printf("PASS %s\n", name);
  } else {
    std::printf("FAIL %s (actual=%s expected=%s)\n", name,
                isthatanai::stateName(actual), isthatanai::stateName(expected));
    ++failures;
  }
}

// --------------------------------------------------------------- perfiles
constexpr double kHumanJitter[12] = {0.0, 90.0, -40.0, 120.0, -70.0, 40.0,
                                     150.0, -30.0, 80.0, 10.0, -90.0, 60.0};

void feedHuman(Detector& detector, int pointerType = 0) {
  for (int index = 0; index < 12; ++index) {
    const double x = 100.0 + (index % 5) * 150.0;
    const double y = 120.0 + (index % 4) * 140.0;
    const double clickT = 900.0 + index * 700.0 + kHumanJitter[index];
    for (int step = 0; step < 80; ++step) {
      double offset = 0.0;
      double t = 0.0;
      if (step < 50) {
        offset = 500.0 - step * 9.8;
        t = clickT - 320.0 + step * 4.0;
      } else {
        offset = 16.0 - (step - 50) * 0.55;
        t = clickT - 120.0 + (step - 50) * 3.4;
      }
      detector.feedPointer(x + offset, y, t, 0, pointerType, 1);
    }
    detector.feedClick(x, y, clickT, 0, 0, 1);
    detector.feedClick(x, y, clickT + 70.0 + (index % 4) * 15.0, 1, 0, 1);
  }

  double keyT = 2500.0;
  for (int index = 0; index < 40; ++index) {
    detector.feedKey(keyT, 0, 0, 1);
    if (index < 20) detector.feedInput(keyT + 10.0, 0, 1);
    detector.feedKey(keyT + 70.0 + (index % 5) * 12.0, 1, 0, 1);
    keyT += 120.0 + (index * 23) % 80;
  }

  const double scrollT = 6000.0;
  for (int index = 0; index < 20; ++index) {
    const double dy = (index % 2 == 0) ? 40.0 + (index * 31) % 20
                                       : 400.0 + (index * 97) % 200;
    detector.feedScroll(0.0, dy, scrollT + index * 300.0, 1, 0);
  }
}

Detector humanProfile() {
  Config config;
  config.confirmations = 1;
  Detector detector(config);
  feedHuman(detector);
  return detector;
}

void feedBot(Detector& detector) {
  for (int index = 0; index < 20; ++index) {
    const double x = 100.0 + (index % 4) * 200.0;
    const double y = 200.0;
    const double clickT = 200.0 + index * 200.0;
    for (int step = 0; step < 8; ++step) {
      const double offset = 300.0 * (1.0 - static_cast<double>(step) / 7.0);
      detector.feedPointer(x + offset, y, clickT - 200.0 + step * 25.0, 0, 0, 1);
    }
    detector.feedClick(x, y, clickT, 0, 0, 1);
    detector.feedClick(x, y, clickT + 15.0, 1, 0, 1);
  }

  double keyT = 1000.0;
  for (int index = 0; index < 40; ++index) {
    detector.feedKey(keyT, 0, 0, 1);
    detector.feedInput(keyT + 10.0, 0, 1);
    detector.feedKey(keyT + 15.0, 1, 0, 1);
    keyT += 80.0;
  }

  for (int index = 0; index < 20; ++index) {
    detector.feedScroll(0.0, 100.0, 5000.0 + index * 100.0, 1, 0);
  }
}

Detector botProfile(int confirmations = 1) {
  Config config;
  config.confirmations = static_cast<double>(confirmations);
  Detector detector(config);
  feedBot(detector);
  return detector;
}

void feedSkydive(Detector& detector) {
  for (int index = 0; index < 14; ++index) {
    const double x = 120.0 + (index % 5) * 180.0;
    const double y = 140.0 + (index % 4) * 160.0;
    const double clickT = 200.0 + index * 200.0 + (index % 3) * 4.0;
    detector.feedPointer(x + 300.0, y, clickT - 24.0, 0, 0, 1);
    detector.feedPointer(x, y, clickT - 10.0, 0, 0, 1);
    detector.feedClick(x, y, clickT, 0, 0, 1);
    detector.feedClick(x, y, clickT + 2.0, 1, 0, 1);
  }
}

Detector skydiveProfile(int confirmations = 1, bool decisive = true) {
  Config config;
  config.confirmations = static_cast<double>(confirmations);
  config.decisiveSignatures = decisive;
  Detector detector(config);
  feedSkydive(detector);
  return detector;
}

Detector hostileProfile() {
  Config config;
  config.confirmations = 1;
  Detector detector(config);
  const double nan = std::numeric_limits<double>::quiet_NaN();
  const double inf = std::numeric_limits<double>::infinity();
  detector.feedPointer(nan, 0.0, 10.0, 0, 0, 1);
  detector.feedPointer(0.0, inf, 10.0, 0, 0, 1);
  detector.feedPointer(0.0, 0.0, -5.0, 0, 0, 1);
  detector.feedClick(nan, 0.0, 10.0, 0, 0, 1);
  detector.feedClick(0.0, 0.0, inf, 0, 0, 1);
  detector.feedKey(-1.0, 0, 0, 1);
  detector.feedScroll(0.0, 0.0, -3.0, 1, 0);
  for (int index = 0; index < 3; ++index) {
    detector.feedKey(1000.0 - index * 20.0, 0, 0, 1);
    detector.feedKey(2000.0 - index * 50.0, 1, 0, 1);
  }
  return detector;
}

// ------------------------------------------------------------ conformidad
Detector touchHumanProfile() {
  Config config;
  config.confirmations = 1;
  Detector detector(config);
  feedHuman(detector, 2);
  return detector;
}

Detector touchBotProfile() {
  Config config;
  config.confirmations = 1;
  Detector detector(config);
  for (int index = 0; index < 20; ++index) {
    const double x = 100.0 + (index % 4) * 200.0;
    const double clickT = 200.0 + index * 200.0;
    detector.feedPointer(x + 300.0, 200.0, clickT - 24.0, 0, 2, 1);
    detector.feedPointer(x, 200.0, clickT - 10.0, 0, 2, 1);
    detector.feedClick(x, 200.0, clickT, 0, 0, 1);
    detector.feedClick(x, 200.0, clickT + 15.0, 1, 0, 1);
  }
  return detector;
}

Detector cliAgentProfile() {
  Config config;
  config.confirmations = 1;
  Detector detector(config);
  for (int index = 0; index < 40; ++index) {
    detector.feedInput(1000.0 + index * 50.0, 0, 1);
  }
  return detector;
}

Detector gamepadBotProfile() {
  Config config;
  config.confirmations = 1;
  Detector detector(config);
  for (int index = 0; index < 30; ++index) {
    const double downT = 1000.0 + index * 150.0;
    detector.feedButton(downT, 0, 0, 1);
    detector.feedButton(downT + 3.0, 1, 0, 1);
  }
  for (int index = 0; index < 200; ++index) {
    detector.feedAxis(1000.0 + index * 16.0, 0, index * 0.01, 1);
  }
  return detector;
}

Detector sensorHumanProfile() {
  Config config;
  config.confirmations = 1;
  Detector detector(config);
  double t = 1000.0;
  for (int index = 0; index < 30; ++index) {
    detector.feedDiscrete(t, index % 4, 1);
    t += 90.0 + ((index * 37 + 11) % 430);
  }
  t = 1200.0;
  for (int index = 0; index < 12; ++index) {
    detector.feedButton(t, 0, 0, 1);
    detector.feedButton(t + 70.0 + (index * 13) % 50, 1, 0, 1);
    t += 260.0 + ((index * 41) % 300);
  }
  for (int index = 0; index < 120; ++index) {
    const double wobble = ((index * 7) % 9) * 0.11 + ((index * 3) % 5) * 0.17;
    detector.feedAxis(1000.0 + index * 40.0, 0, wobble, 1);
  }
  return detector;
}

Detector fastHumanKeysProfile() {
  Config config;
  config.confirmations = 1;
  Detector detector(config);
  double t = 1000.0;
  for (int index = 0; index < 80; ++index) {
    const double gap = 12.0 + ((index * 29 + 7) % 39);
    const double hold = 35.0 + ((index * 13 + 3) % 31);
    detector.feedKey(t, 0, 0, 1);
    if (index % 2 == 0) detector.feedInput(t + 8.0, 0, 1);
    detector.feedKey(t + hold, 1, 0, 1);
    t += gap + hold;
  }
  return detector;
}

Detector proGamerButtonsProfile() {
  Config config;
  config.confirmations = 1;
  Detector detector(config);
  double t = 1000.0;
  for (int index = 0; index < 30; ++index) {
    const double gap = 110.0 + ((index * 37 + 5) % 81);
    const double hold = 45.0 + ((index * 17 + 9) % 46);
    detector.feedButton(t, 0, 0, 1);
    detector.feedButton(t + hold, 1, 0, 1);
    t += gap + hold;
  }
  for (int index = 0; index < 160; ++index) {
    const double wobble = ((index * 11) % 13) * 0.09 + ((index * 5) % 7) * 0.13;
    detector.feedAxis(1000.0 + index * 24.0, 0, wobble, 1);
  }
  return detector;
}

Detector slowSwitchHumanProfile() {
  Config config;
  config.confirmations = 1;
  Detector detector(config);
  double t = 1000.0;
  for (int index = 0; index < 16; ++index) {
    detector.feedDiscrete(t, index % 3, 1);
    detector.feedButton(t + 120.0, 0, 0, 1);
    detector.feedButton(t + 270.0 + (index * 31) % 200, 1, 0, 1);
    t += 650.0 + ((index * 53 + 17) % 300);
  }
  for (int index = 0; index < 64; ++index) {
    const double drift = ((index * 3) % 11) * 0.07 + ((index * 7) % 5) * 0.19;
    detector.feedAxis(1000.0 + index * 200.0, 0, drift, 1);
  }
  return detector;
}

Detector pollBotExtremeProfile() {
  Config config;
  config.confirmations = 1;
  Detector detector(config);
  for (int index = 0; index < 300; ++index) {
    detector.feedAxis(1000.0 + index * 1.0, 0, index * 0.001, 1);
  }
  for (int index = 0; index < 40; ++index) {
    const double downT = 2000.0 + index * 8.0;
    detector.feedButton(downT, 0, 0, 1);
    detector.feedButton(downT + 1.0, 1, 0, 1);
  }
  for (int index = 0; index < 40; ++index) {
    detector.feedDiscrete(3000.0 + index * 16.0, index % 4, 1);
  }
  return detector;
}
Detector challengeHumanProfile() {
  Config config;
  config.confirmations = 1;
  Detector detector(config);
  const double rts[8] = {210.0, 260.0, 190.0, 240.0, 205.0, 275.0, 225.0, 195.0};
  for (int index = 0; index < 8; ++index) {
    const double start = 1000.0 + index * 1800.0;
    detector.feedChallenge(start, index % 4, 1);
    detector.feedButton(start + rts[index], 0, 0, 1);
    detector.feedButton(start + rts[index] + 90.0, 1, 0, 1);
  }
  double t = 1200.0;
  for (int index = 0; index < 30; ++index) {
    detector.feedDiscrete(t, index % 4, 1);
    t += 90.0 + ((index * 37 + 11) % 430);
  }
  for (int index = 0; index < 120; ++index) {
    const double wobble = ((index * 7) % 9) * 0.11 + ((index * 3) % 5) * 0.17;
    detector.feedAxis(1000.0 + index * 100.0, 0, wobble, 1);
  }
  return detector;
}

Detector challengeIgnoredProfile() {
  Config config;
  config.confirmations = 1;
  Detector detector(config);
  for (int index = 0; index < 8; ++index) {
    detector.feedChallenge(1000.0 + index * 1800.0, index % 4, 1);
  }
  double t = 1200.0;
  for (int index = 0; index < 30; ++index) {
    detector.feedDiscrete(t, index % 4, 1);
    t += 90.0 + ((index * 37 + 11) % 430);
  }
  for (int index = 0; index < 120; ++index) {
    const double wobble = ((index * 7) % 9) * 0.11 + ((index * 3) % 5) * 0.17;
    detector.feedAxis(1000.0 + index * 100.0, 0, wobble, 1);
  }
  return detector;
}

Detector replayAttackProfile() {
  Config config;
  config.confirmations = 1;
  config.maxAgeMs = 120000.0;
  Detector detector(config);
  const double offsets[3] = {1000.0, 11000.0, 21000.0};
  for (double offset : offsets) {
    for (int index = 0; index < 16; ++index) {
      const double t = offset + index * 300.0;
      const double x = 100.0 + (index * 10) % 300;
      detector.feedClick(x, 200.0, t, 0, 0, 1);
      detector.feedClick(x, 200.0, t + 12.0, 1, 0, 1);
      detector.feedKey(t + 120.0, 0, index % 8, 1);
      detector.feedButton(t + 180.0, 0, index % 5, 1);
      detector.feedButton(t + 240.0, 1, index % 5, 1);
    }
  }
  return detector;
}

Detector maxExactKeysProfile() {
  Config config;
  config.confirmations = 1;
  config.maxMode = true;
  config.maxModeEthicsAck = true;
  Detector detector(config);
  double t = 1000.0;
  for (int index = 0; index < 40; ++index) {
    const double gap = 120.0 + ((index * 23) % 80);
    const double hold = 70.0 + (index % 5) * 12.0;
    detector.feedKeyExact(t, 0, 30 + (index % 40), 0, 1, false);
    if (index % 2 == 0) detector.feedInput(t + 10.0, 0, 1);
    detector.feedKeyExact(t + hold, 1, 30 + (index % 40), 0, 1, false);
    t += gap;
  }
  for (int index = 0; index < 4; ++index) {
    detector.feedKeyExact(t, 0, 999, 7, 1, true);
    detector.feedKeyExact(t + 80.0, 1, 999, 7, 1, true);
    t += 300.0;
  }
  return detector;
}

Detector maxModeLongProfile() {
  Config config;
  config.confirmations = 1;
  config.maxMode = true;
  config.maxModeEthicsAck = true;
  Detector detector(config);
  double t = 1000.0;
  for (int index = 0; index < 6000; ++index) {
    detector.feedPointer(100.0 + ((index * 37) % 401), 200.0, t, 0, 0, 1);
    t += 2.0 + (index % 3);
  }
  for (int index = 0; index < 12; ++index) {
    const double clickT = 2000.0 + index * 900.0 + (index * 37) % 200;
    detector.feedClick(300.0, 200.0, clickT, 0, 0, 1);
    detector.feedClick(300.0, 200.0, clickT + 85.0, 1, 0, 1);
  }
  return detector;
}
void testVectors() {
  {
    Detector detector = humanProfile();
    const Verdict verdict = detector.evaluate();
    checkState(verdict.state, State::Human, "human.state");
    checkClose(verdict.score, 0.05024937404049376, "human.score");
    checkClose(verdict.confidence, 1.0, "human.confidence");
    checkClose(verdict.spanMs, 11120.0, "human.spanMs");
    check(verdict.signatures.empty(), "human.signatures.empty");
    check(!verdict.signature.has_value(), "human.signature.none");
    checkClose(verdict.signatureRisk, 0.0, "human.signatureRisk");
    check(verdict.rejected == 0, "human.rejected");
  }
  {
    Detector detector = botProfile();
    const Verdict verdict = detector.evaluate();
    checkState(verdict.state, State::Ai, "bot.state");
    checkClose(verdict.score, 0.5820143052143052, "bot.score");
    checkClose(verdict.confidence, 1.0, "bot.confidence");
    checkClose(verdict.spanMs, 6900.0, "bot.spanMs");
    check(verdict.signature.has_value() && *verdict.signature == "os-computer-use",
          "bot.signature");
    checkClose(verdict.signatureRisk, 0.5546975546975547, "bot.signatureRisk");
    check(verdict.signatures.size() == 1, "bot.signatures.size");
    if (verdict.signatures.size() == 1) {
      check(verdict.signatures[0].id == "os-computer-use", "bot.signatures[0].id");
      checkClose(verdict.signatures[0].risk, 0.5546975546975547,
                 "bot.signatures[0].risk");
      checkClose(verdict.signatures[0].confidence, 1.0,
                 "bot.signatures[0].confidence");
    }
    check(verdict.rejected == 0, "bot.rejected");
  }
  {
    Detector detector = skydiveProfile();
    const Verdict verdict = detector.evaluate();
    checkState(verdict.state, State::Ai, "skydive.state");
    checkClose(verdict.score, 0.8787878787878789, "skydive.score");
    checkClose(verdict.confidence, 0.7766666666666667, "skydive.confidence");
    checkClose(verdict.spanMs, 2630.0, "skydive.spanMs");
    check(verdict.signature.has_value() && *verdict.signature == "openai-skydive",
          "skydive.signature");
    checkClose(verdict.signatureRisk, 1.0, "skydive.signatureRisk");
    check(verdict.signatures.size() == 2, "skydive.signatures.size");
    if (verdict.signatures.size() == 2) {
      check(verdict.signatures[0].id == "openai-skydive", "skydive.signatures[0].id");
      checkClose(verdict.signatures[0].risk, 1.0, "skydive.signatures[0].risk");
      checkClose(verdict.signatures[0].confidence, 0.7,
                 "skydive.signatures[0].confidence");
      check(verdict.signatures[1].id == "os-computer-use", "skydive.signatures[1].id");
      checkClose(verdict.signatures[1].risk, 1.0, "skydive.signatures[1].risk");
      checkClose(verdict.signatures[1].confidence, 0.7,
                 "skydive.signatures[1].confidence");
    }
    check(verdict.rejected == 0, "skydive.rejected");
  }
  {
    Detector detector = hostileProfile();
    const Verdict verdict = detector.evaluate();
    checkState(verdict.state, State::Measuring, "hostile.state");
    checkClose(verdict.score, 0.0, "hostile.score");
    checkClose(verdict.confidence, 0.0, "hostile.confidence");
    checkClose(verdict.spanMs, 0.0, "hostile.spanMs");
    check(verdict.signatures.empty(), "hostile.signatures.empty");
    check(!verdict.signature.has_value(), "hostile.signature.none");
    check(verdict.rejected == 11, "hostile.rejected");
  }
  {
    Config config;
    config.confirmations = 1;
    Detector detector(config);
    const Verdict verdict = detector.evaluate();
    checkState(verdict.state, State::Measuring, "insufficient.state");
    checkClose(verdict.score, 0.0, "insufficient.score");
    checkClose(verdict.confidence, 0.0, "insufficient.confidence");
    check(verdict.signatures.empty(), "insufficient.signatures.empty");
    check(verdict.rejected == 0, "insufficient.rejected");
  }
  {
    const Verdict verdict = touchHumanProfile().evaluate();
    checkState(verdict.state, State::Human, "touchHuman.state");
    checkClose(verdict.score, 0.05024937404049376, "touchHuman.score");
    checkClose(verdict.confidence, 1.0, "touchHuman.confidence");
    checkClose(verdict.spanMs, 11120.0, "touchHuman.spanMs");
    check(verdict.signatures.empty(), "touchHuman.signatures.empty");
  }
  {
    const Verdict verdict = touchBotProfile().evaluate();
    checkState(verdict.state, State::Ai, "touchBot.state");
    checkClose(verdict.score, 0.8615888615888615, "touchBot.score");
    check(verdict.signature.has_value() && verdict.signature.value() == "openai-skydive",
          "touchBot.signature");
    checkClose(verdict.signatureRisk, 0.9810810810810812, "touchBot.signatureRisk");
  }
  {
    const Verdict verdict = cliAgentProfile().evaluate();
    checkState(verdict.state, State::Ai, "cliAgent.state");
    checkClose(verdict.score, 0.5357142857142857, "cliAgent.score");
    checkClose(verdict.confidence, 0.6666666666666666, "cliAgent.confidence");
    check(verdict.signature.has_value() && verdict.signature.value() == "llm-text-agent",
          "cliAgent.signature");
    checkClose(verdict.signatureRisk, 0.75, "cliAgent.signatureRisk");
  }
  {
    const Verdict verdict = gamepadBotProfile().evaluate();
    checkState(verdict.state, State::Ai, "gamepadBot.state");
    checkClose(verdict.score, 0.7142857142857143, "gamepadBot.score");
    checkClose(verdict.confidence, 0.8333333333333334, "gamepadBot.confidence");
    check(verdict.signature.has_value() &&
              verdict.signature.value() == "headless-input-agent",
          "gamepadBot.signature");
    checkClose(verdict.signatureRisk, 1.0, "gamepadBot.signatureRisk");
  }
  {
    const Verdict verdict = sensorHumanProfile().evaluate();
    checkState(verdict.state, State::Human, "sensorHuman.state");
    checkClose(verdict.score, 0.04677347183584429, "sensorHuman.score");
    checkClose(verdict.confidence, 0.9, "sensorHuman.confidence");
    check(verdict.signatures.empty(), "sensorHuman.signatures.empty");
  }
  {
    const Verdict verdict = fastHumanKeysProfile().evaluate();
    checkState(verdict.state, State::Human, "fastHumanKeys.state");
    checkClose(verdict.score, 0.17768425567191762, "fastHumanKeys.score");
    checkClose(verdict.confidence, 1.0, "fastHumanKeys.confidence");
  }
  {
    const Verdict verdict = proGamerButtonsProfile().evaluate();
    checkState(verdict.state, State::Human, "proGamerButtons.state");
    checkClose(verdict.score, 0.10836247192900547, "proGamerButtons.score");
    checkClose(verdict.confidence, 0.7666666666666667, "proGamerButtons.confidence");
  }
  {
    const Verdict verdict = slowSwitchHumanProfile().evaluate();
    checkState(verdict.state, State::Human, "slowSwitchHuman.state");
    checkClose(verdict.score, 0.0, "slowSwitchHuman.score");
    checkClose(verdict.confidence, 0.64, "slowSwitchHuman.confidence");
    check(verdict.signatures.empty(), "slowSwitchHuman.signatures.empty");
  }
  {
    const Verdict verdict = pollBotExtremeProfile().evaluate();
    checkState(verdict.state, State::Ai, "pollBotExtreme.state");
    checkClose(verdict.score, 0.7142857142857143, "pollBotExtreme.score");
    check(verdict.signature.has_value() &&
              verdict.signature.value() == "headless-input-agent",
          "pollBotExtreme.signature");
    checkClose(verdict.signatureRisk, 1.0, "pollBotExtreme.signatureRisk");
  }
  {
    Config config;
    config.confirmations = 1;
    Detector detector(config);
    detector.feedButton(10.0, 0, 0, 1);
    detector.feedButton(20.0, 0, 256, 1);
    detector.feedAxis(30.0, 9, 0.5, 1);
    detector.feedAxis(40.0, 0, std::numeric_limits<double>::quiet_NaN(), 1);
    detector.feedDiscrete(50.0, 16, 1);
    detector.feedDiscrete(60.0, 3, 1);
    check(detector.rejectedCount() == 4, "v11.rejected");
    for (int index = 0; index < 3000; ++index) {
      detector.feedDiscrete(100.0 + index * 80.0, 0, 1);
    }
    check(detector.recentDiscretes().size() == 2048, "v11.discreteBounded");
  }
  {
    const Verdict verdict = challengeHumanProfile().evaluate();
    checkState(verdict.state, State::Human, "challengeHuman.state");
    checkClose(verdict.score, 0.08202031293442746, "challengeHuman.score");
    check(verdict.signature.has_value() &&
              verdict.signature.value() == "challenge-evader",
          "challengeHuman.signature");
    checkClose(verdict.signatureRisk, 0.16398488145851667, "challengeHuman.signatureRisk");
  }
  {
    const Verdict verdict = challengeIgnoredProfile().evaluate();
    check(verdict.signature.has_value() &&
              verdict.signature.value() == "challenge-evader",
          "challengeIgnored.signature");
    checkClose(verdict.signatureRisk, 0.5, "challengeIgnored.signatureRisk");
  }
  {
    const Verdict verdict = replayAttackProfile().evaluate();
    checkState(verdict.state, State::Measuring, "replayAttack.state");
    check(verdict.signature.has_value() && verdict.signature.value() == "replay-attack",
          "replayAttack.signature");
    checkClose(verdict.signatureRisk, 1.0, "replayAttack.signatureRisk");
    checkClose(verdict.score, 0.5666910153396639, "replayAttack.score");
  }
  {
    Detector detector = maxExactKeysProfile();
    const Verdict verdict = detector.evaluate();
    checkState(verdict.state, State::Human, "maxExactKeys.state");
    checkClose(verdict.score, 0.05114177093410451, "maxExactKeys.score");
    const std::string report = detector.debugReport();
    check(report.find("\"maxMode\":true") != std::string::npos, "maxExactKeys.report.maxMode");
    check(report.find("\"key\":999") == std::string::npos, "maxExactKeys.report.noSensitiveKey");
    check(report.find("\"sensitiveOmitted\":8") != std::string::npos,
          "maxExactKeys.report.sensitiveOmitted");
    check(report.find("max_mode_enabled") != std::string::npos, "maxExactKeys.report.auditEnabled");
    check(report.find("report_exported") != std::string::npos, "maxExactKeys.report.auditExported");
    detector.clearMaxTrace();
    check(detector.debugReport().find("\"exactKeys\":[]") != std::string::npos,
          "maxExactKeys.cleared");
  }
  {
    Detector detector = maxModeLongProfile();
    const Verdict verdict = detector.evaluate();
    checkState(verdict.state, State::Human, "maxModeLong.state");
    checkClose(verdict.score, 0.0, "maxModeLong.score");
    check(detector.recentPoints().size() > 4096, "maxModeLong.retainsBeyondRegular");
  }
  {
    Config config;
    config.confirmations = 1;
    config.maxMode = true;
    Detector denied(config);
    check(!denied.maxMode(), "maxEthics.deniedByDefault");
    check(!denied.setMaxMode(true, false), "maxEthics.setDeniedWithoutAck");
    denied.feedKeyExact(1000.0, 0, 42, 0, 1, false);
    const std::string deniedReport = denied.debugReport();
    check(deniedReport.find("\"maxMode\":false") != std::string::npos, "maxEthics.reportOff");
    check(deniedReport.find("\"exactKeys\":[]") != std::string::npos, "maxEthics.exactEmpty");
    check(deniedReport.find("max_mode_denied") != std::string::npos, "maxEthics.auditDenied");
    check(denied.setMaxMode(true, true), "maxEthics.setWithAck");
    denied.feedKeyExact(1100.0, 0, 42, 0, 1, false);
    check(denied.debugReport().find("\"key\":42") != std::string::npos, "maxEthics.exactAfterAck");
  }}

// --------------------------------------------------------------- seguridad
void testConfirmationsAndDecisive() {
  {
    Detector detector = botProfile(3);
    const Verdict first = detector.evaluate();
    checkState(first.state, State::Measuring, "confirmations.bot.first");
    const Verdict second = detector.evaluate();
    checkState(second.state, State::Measuring, "confirmations.bot.second");
    const Verdict third = detector.evaluate();
    checkState(third.state, State::Ai, "confirmations.bot.third");
  }
  {
    Config config;
    config.confirmations = 3;
    config.decisiveSignatures = false;
    Detector detector(config);
    feedSkydive(detector);
    checkState(detector.evaluate().state, State::Measuring,
               "decisive.off.first.measuring");
    checkState(detector.evaluate().state, State::Measuring,
               "decisive.off.second.measuring");
    checkState(detector.evaluate().state, State::Ai, "decisive.off.third.ai");
  }
  {
    Config config;
    config.confirmations = 3;
    config.decisiveSignatures = true;
    Detector detector(config);
    feedSkydive(detector);
    const Verdict verdict = detector.evaluate();
    checkState(verdict.state, State::Ai, "decisive.on.immediate.ai");
    check(verdict.signature.has_value() && *verdict.signature == "openai-skydive",
          "decisive.on.signature");
    checkClose(verdict.signatureRisk, 1.0, "decisive.on.risk");
  }
  {
    Detector detector;
    check(detector.confirmations() == 3, "config.default.confirmations");
    check(detector.maxAgeMs() == 15000, "config.default.maxAgeMs");
    check(!detector.decisiveSignatures(), "config.default.decisive");
  }
}

void testClockRollback() {
  Detector detector = humanProfile();
  checkState(detector.evaluate().state, State::Human, "rollback.human.first");
  const Verdict locked = detector.evaluate(0.0);
  checkState(locked.state, State::Measuring, "rollback.locked.measuring");
  checkClose(locked.score, 0.0, "rollback.locked.score");
  checkClose(locked.confidence, 0.0, "rollback.locked.confidence");
  checkState(detector.evaluate(20000.0).state, State::Measuring,
             "rollback.locked.sticky");
  detector.reset();
  checkState(detector.evaluate().state, State::Measuring,
             "rollback.reset.measuring");
}

void testBoundedBuffers() {
  Config config;
  config.confirmations = 1;
  Detector detector(config);
  for (int index = 0; index < 6000; ++index) {
    detector.feedPointer(0.0, 0.0, static_cast<double>(index), 0, 0, 1);
  }
  check(detector.recentPoints().size() == 4096, "bounded.pointer.capacity");
  checkClose(detector.recentPoints().front().t, 1904.0, "bounded.pointer.oldest");
  const Verdict verdict = detector.evaluate();
  check(verdict.rejected == 0, "bounded.evaluate.rejected");
  check(!detector.recentPoints().empty(), "bounded.evaluate.nonempty");

  for (int index = 0; index < 2500; ++index) {
    const double t = static_cast<double>(index);
    detector.feedClick(0.0, 0.0, t, 0, 0, 1);
    detector.feedKey(t, 0, 0, 1);
    detector.feedScroll(0.0, 1.0, t, 1, 0);
    detector.feedInput(t, 0, 1);
  }
  check(detector.recentClicks().size() == 2048, "bounded.click.capacity");
  check(detector.recentKeys().size() == 2048, "bounded.key.capacity");
  check(detector.recentScrolls().size() == 2048, "bounded.scroll.capacity");
  check(detector.recentInputs().size() == 2048, "bounded.input.capacity");
  checkClose(detector.recentClicks().front().t, 452.0, "bounded.click.oldest");
}

void testConfigClamps() {
  {
    Config config;
    config.maxAgeMs = -100.0;
    config.confirmations = 999.0;
    Detector detector(config);
    check(detector.maxAgeMs() == 1000, "config.clamp.maxAge.low");
    check(detector.confirmations() == 10, "config.clamp.confirmations.high");
  }
  {
    Config config;
    config.maxAgeMs = std::numeric_limits<double>::quiet_NaN();
    config.confirmations = std::numeric_limits<double>::infinity();
    Detector detector(config);
    check(detector.maxAgeMs() == 15000, "config.clamp.maxAge.nan");
    check(detector.confirmations() == 3, "config.clamp.confirmations.inf");
  }
  {
    Config config;
    config.maxAgeMs = 1.0e12;
    config.confirmations = -3.0;
    config.decisiveSignatures = true;
    Detector detector(config);
    check(detector.maxAgeMs() == 120000, "config.clamp.maxAge.high");
    check(detector.confirmations() == 1, "config.clamp.confirmations.low");
    check(detector.decisiveSignatures(), "config.decisive.preserved");
  }
}

void testPerBufferRollback() {
  Config config;
  config.confirmations = 1;
  Detector detector(config);
  check(detector.feedKey(100.0, 0, 0, 1), "ingest.key.accepted");
  check(detector.feedClick(80.0, 80.0, 80.0, 0, 0, 1),
        "ingest.otherBuffer.independent");
  check(detector.feedKey(95.0, 1, 0, 1), "ingest.rollback.tolerance5");
  check(!detector.feedKey(94.9, 0, 0, 1), "ingest.rollback.rejected");
  check(detector.rejectedCount() == 1, "ingest.rollback.rejectedCount");
  check(!detector.feedKey(80.0, 0, 0, 1), "ingest.rollback.second");
  check(!detector.feedKey(80.0, 0, 0, 1), "ingest.rollback.third");
  check(detector.rejectedCount() == 3, "ingest.rollback.totalRejected");
  check(detector.feedKey(200.0, 0, 0, 1), "ingest.rollback.laterAccepted");
  const Verdict sticky = detector.evaluate();
  checkState(sticky.state, State::Measuring, "ingest.rollback.sticky.measuring");
  checkClose(sticky.score, 0.0, "ingest.rollback.sticky.score");
  checkClose(sticky.confidence, 0.0, "ingest.rollback.sticky.confidence");
  check(detector.rejectedCount() == 3, "ingest.rollback.sticky.rejected");
  detector.reset();
  check(detector.rejectedCount() == 0, "ingest.rollback.reset.rejected");
  checkState(detector.evaluate().state, State::Measuring,
             "ingest.rollback.reset.measuring");
}

void testInputValidation() {
  Config config;
  config.confirmations = 1;
  Detector detector(config);
  const double nan = std::numeric_limits<double>::quiet_NaN();
  const double inf = std::numeric_limits<double>::infinity();
  const double ninf = -std::numeric_limits<double>::infinity();

  check(!detector.feedPointer(nan, 0.0, 10.0, 0, 0, 1), "reject.pointer.nan.x");
  check(!detector.feedPointer(0.0, inf, 10.0, 0, 0, 1), "reject.pointer.inf.y");
  check(!detector.feedPointer(0.0, 0.0, nan, 0, 0, 1), "reject.pointer.nan.t");
  check(!detector.feedPointer(0.0, 0.0, -5.0, 0, 0, 1), "reject.pointer.negative.t");
  check(!detector.feedPointer(0.0, 0.0, 10.0, 3, 0, 1), "reject.pointer.kind");
  check(!detector.feedPointer(0.0, 0.0, 10.0, 0, 4, 1), "reject.pointer.type");
  check(!detector.feedClick(nan, 0.0, 10.0, 0, 0, 1), "reject.click.nan.x");
  check(!detector.feedClick(0.0, 0.0, inf, 0, 0, 1), "reject.click.inf.t");
  check(!detector.feedClick(0.0, 0.0, 10.0, 2, 0, 1), "reject.click.kind");
  check(!detector.feedKey(-1.0, 0, 0, 1), "reject.key.negative.t");
  check(!detector.feedKey(10.0, 2, 0, 1), "reject.key.kind");
  check(!detector.feedKey(10.0, 0, 8, 1), "reject.key.category");
  check(!detector.feedKey(10.0, 0, -1, 1), "reject.key.category.negative");
  check(!detector.feedScroll(0.0, 0.0, -3.0, 1, 0), "reject.scroll.negative.t");
  check(!detector.feedScroll(nan, 0.0, 10.0, 1, 0), "reject.scroll.nan.dx");
  check(!detector.feedScroll(0.0, 0.0, 10.0, 1, 2), "reject.scroll.source");
  check(!detector.feedInput(nan, 0, 1), "reject.input.nan.t");
  check(!detector.feedInput(10.0, 6, 1), "reject.input.type");
  check(!detector.feedInput(10.0, -1, 1), "reject.input.type.negative");
  check(detector.rejectedCount() == 19, "reject.count");

  check(detector.feedPointer(1.0, 2.0, 10.0, 0, 0, 7), "trusted.accept");
  check(detector.recentPoints().size() == 1 &&
            detector.recentPoints().back().trusted == 1,
        "trusted.normalize.nonzero");
  check(detector.feedPointer(1.0, 2.0, 20.0, 0, 0, -3), "trusted.accept.negative");
  check(detector.recentPoints().back().trusted == 1, "trusted.normalize.negative");
  check(detector.feedPointer(1.0, 2.0, 30.0, 0, 0, 0), "trusted.accept.zero");
  check(detector.recentPoints().back().trusted == 0, "trusted.normalize.zero");
  check(detector.feedPointer(0.0, 0.0, 40.0, 0, 0, 1), "trusted.sanity.accepted");
  check(!detector.feedPointer(0.0, ninf, 40.0, 0, 0, 1), "reject.pointer.ninf.y");
}

void testIntegrityRatioAndFailClosed() {
  {
    Config config;
    config.confirmations = 1;
    Detector detector(config);
    check(detector.feedPointer(0.0, 0.0, 10.0, 0, 0, 1), "integrity.accept");
    check(detector.feedPointer(0.0, 0.0, 11.0, 0, 0, 1),
          "integrity.sanity.valid");
    // Rechazo por categoría inválida para no tocar el lastTime del buffer.
    check(!detector.feedKey(12.0, 0, 99, 1), "integrity.reject.1");
    check(!detector.feedKey(13.0, 0, 99, 1), "integrity.reject.2");
    const Verdict below = detector.evaluate();
    checkState(below.state, State::Measuring, "integrity.below.measuring");
    check(below.rejected == 2, "integrity.below.rejected");
    check(!detector.feedKey(14.0, 0, 99, 1), "integrity.reject.3");
    const Verdict failed = detector.evaluate();
    checkState(failed.state, State::Measuring, "integrity.ratio.measuring");
    checkClose(failed.score, 0.0, "integrity.ratio.score");
    check(failed.rejected == 3, "integrity.ratio.rejected");
    bool allAccepted = true;
    for (int index = 0; index < 20; ++index) {
      allAccepted = detector.feedKey(100.0 + index, 0, 0, 1) && allAccepted;
    }
    check(allAccepted, "integrity.recovery.feedsAccepted");
    const Verdict sticky = detector.evaluate();
    checkState(sticky.state, State::Measuring, "integrity.ratio.sticky");
    checkClose(sticky.score, 0.0, "integrity.ratio.sticky.score");
    check(sticky.rejected == 3, "integrity.ratio.sticky.rejected");
    detector.reset();
    check(detector.rejectedCount() == 0, "integrity.reset.rejected");
  }
  {
    Config config;
    config.confirmations = 1;
    Detector detector(config);
    for (int index = 0; index < 10; ++index) {
      detector.feedPointer(0.0, 0.0, index * 200.0, 0, 0, 1);
    }
    const Verdict verdict = detector.evaluate();
    check(verdict.confidence < 0.35, "failclosed.lowConfidence");
    checkState(verdict.state, State::Measuring, "failclosed.lowConfidence.measuring");
  }
}

void testIndependentInstances() {
  Config fastConfig;
  fastConfig.confirmations = 1;
  Detector fast(fastConfig);
  feedBot(fast);

  Config slowConfig;
  slowConfig.confirmations = 3;
  Detector slow(slowConfig);
  feedBot(slow);

  const Verdict fastFirst = fast.evaluate();
  checkState(fastFirst.state, State::Ai, "instances.fast.ai");
  const Verdict slowFirst = slow.evaluate();
  checkState(slowFirst.state, State::Measuring, "instances.slow.first.measuring");
  checkClose(fastFirst.score, slowFirst.score, "instances.same.score");
  const Verdict fastSecond = fast.evaluate();
  checkState(fastSecond.state, State::Ai, "instances.fast.still.ai");
  const Verdict slowSecond = slow.evaluate();
  checkState(slowSecond.state, State::Measuring, "instances.slow.second.measuring");
  const Verdict slowThird = slow.evaluate();
  checkState(slowThird.state, State::Ai, "instances.slow.third.ai");
  checkClose(slowThird.score, 0.5820143052143052, "instances.slow.score");
  check(slowThird.signature.has_value() && *slowThird.signature == "os-computer-use",
        "instances.slow.signature");
}

}  // namespace

int main() {
  testVectors();
  testConfirmationsAndDecisive();
  testClockRollback();
  testBoundedBuffers();
  testConfigClamps();
  testPerBufferRollback();
  testInputValidation();
  testIntegrityRatioAndFailClosed();
  testIndependentInstances();
  if (failures == 0) {
    std::printf("ALL TESTS PASSED\n");
    return 0;
  }
  std::printf("%d TEST(S) FAILED\n", failures);
  return 1;
}
