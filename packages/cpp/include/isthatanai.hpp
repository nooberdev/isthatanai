#ifndef ISTHATANAI_HPP
#define ISTHATANAI_HPP

// is-that-an-ai native — port C++20 de spec/SPEC.md.
// Solo números: nunca texto, teclas, ventanas ni contenido. Sin red, disco,
// aleatoriedad ni reloj del sistema. Memoria acotada y fail closed.

#include <cstddef>
#include <cstdint>
#include <deque>
#include <optional>
#include <string>
#include <unordered_set>
#include <vector>

namespace isthatanai {

inline constexpr const char* kSpec = "is-that-an-ai native v1";
inline constexpr double kMaxAgeMs = 15000.0;
inline constexpr int kDefaultConfirmations = 3;
inline constexpr double kHumanMax = 0.22;
inline constexpr double kAiMin = 0.45;
inline constexpr double kEvidenceMin = 0.35;
inline constexpr double kHumanEvidenceMin = 0.50;
inline constexpr double kHumanSpanMs = 1500.0;
inline constexpr double kDecisive = 0.80;
inline constexpr double kStrong = 0.60;
inline constexpr std::size_t kCapPointer = 4096;
inline constexpr std::size_t kCapEvent = 2048;
inline constexpr int kMousePointer = 0;
inline constexpr int kPrimaryButton = 0;
inline constexpr double kMaxHoldMs = 10000.0;

// Catálogo canónico de firmas; el índice define el desempate por orden.
inline constexpr const char* kSignatureIds[8] = {
    "openai-skydive",
    "os-computer-use",
    "cdp-automation",
    "cloud-browser-agent",
    "llm-text-agent",
    "headless-input-agent",
    "challenge-evader",
    "replay-attack",
};

enum class State : std::int32_t {
  Measuring = 0,
  Human = 1,
  Ai = 2,
};

inline const char* stateName(State state) noexcept {
  switch (state) {
    case State::Human:
      return "human";
    case State::Ai:
      return "ai";
    case State::Measuring:
      return "measuring";
  }
  return "measuring";
}

struct Signature {
  std::string id;
  double risk = 0.0;
  double confidence = 0.0;
};

struct Verdict {
  State state = State::Measuring;
  double score = 0.0;
  double confidence = 0.0;
  double spanMs = 0.0;
  std::optional<std::string> signature;
  double signatureRisk = 0.0;
  std::vector<Signature> signatures;
  std::uint64_t rejected = 0;
};

// Configuración hostil: los valores se acotan en el constructor.
// confirmations es double para poder recibir NaN/Inf como en la referencia;
// el valor efectivo se trunca y acota a 1..10 (no finito -> 3).
struct Config {
  double maxAgeMs = kMaxAgeMs;
  double confirmations = static_cast<double>(kDefaultConfirmations);
  bool decisiveSignatures = false;
  // MAX MODE (diagnóstico extremo). Requiere maxModeEthicsAck.
  bool maxMode = false;
  bool maxModeEthicsAck = false;
};

// Muestras normalizadas internamente (solo números).
struct Point {
  double x = 0.0;
  double y = 0.0;
  double t = 0.0;
  int kind = 0;
  int pointerType = 0;
  int trusted = 0;
};

struct Click {
  double x = 0.0;
  double y = 0.0;
  double t = 0.0;
  int kind = 0;
  int button = 0;
  int trusted = 0;
};

struct Key {
  double t = 0.0;
  int kind = 0;
  int category = 0;
  int trusted = 0;
};

struct Scroll {
  double dx = 0.0;
  double dy = 0.0;
  double t = 0.0;
  int trusted = 0;
  int source = 0;
};

struct Input {
  double t = 0.0;
  int inputType = 0;
  int trusted = 0;
};
struct Button {
  double t = 0.0;
  int kind = 0;
  int button = 0;
  int trusted = 0;
};

struct Axis {
  double t = 0.0;
  int axis = 0;
  double value = 0.0;
  int trusted = 0;
};

struct Discrete {
  double t = 0.0;
  int category = 0;
  int trusted = 0;
};
struct Challenge {
  double t = 0.0;
  int category = 0;
  int trusted = 0;
};

struct ExactKey {
  double t = 0.0;
  int kind = 0;
  int keyId = 0;
  int trusted = 0;
};

struct ExactClick {
  double x = 0.0;
  double y = 0.0;
  double t = 0.0;
  int kind = 0;
  int button = 0;
  int trusted = 0;
};

class Detector {
 public:
  explicit Detector(const Config& config = Config{});

  // Cada feed devuelve true si la muestra fue aceptada y false si se rechazó.
  bool feedPointer(double x, double y, double t, int kind, int pointerType,
                   int trusted);
  bool feedClick(double x, double y, double t, int kind, int button,
                 int trusted);
  bool feedKey(double t, int kind, int category, int trusted);
  bool feedScroll(double dx, double dy, double t, int trusted, int source);
  bool feedInput(double t, int inputType, int trusted);
  // v1.1: canales sin interfaz (mando, interruptor, sensor, CLI).
  bool feedButton(double t, int kind, int button, int trusted);
  bool feedAxis(double t, int axis, double value, int trusted);
  bool feedDiscrete(double t, int category, int trusted);
  // v1.2: desafío-respuesta + integridad (sin cambios de score por sí mismos).
  bool feedChallenge(double t, int category, int trusted);
  // MAX MODE: captura exacta con ética mínima (ver SPEC §3.7).
  bool feedKeyExact(double t, int kind, int keyId, int category, int trusted,
                    bool sensitive = false);
  bool feedClickExact(double x, double y, double t, int kind, int button,
                      int trusted, bool sensitive = false);
  bool setMaxMode(bool enabled, bool ack);
  void clearMaxTrace();
  std::uint64_t streamHash() const noexcept { return streamHash_; }
  bool maxMode() const noexcept { return maxMode_; }
  bool replaySuspected() const noexcept { return replaySuspected_; }
  std::string debugReport();

  // Si now no se pasa (o no es finito) se usa el último timestamp conocido.
  Verdict evaluate(std::optional<double> now = std::nullopt);

  void reset() noexcept;
  std::uint64_t rejectedCount() const noexcept { return rejected_; }

  int maxAgeMs() const noexcept { return maxAgeMs_; }
  int confirmations() const noexcept { return confirmations_; }
  bool decisiveSignatures() const noexcept { return decisiveSignatures_; }

  const std::vector<Point>& recentPoints() const noexcept { return points_; }
  const std::vector<Click>& recentClicks() const noexcept { return clicks_; }
  const std::vector<Key>& recentKeys() const noexcept { return keys_; }
  const std::vector<Scroll>& recentScrolls() const noexcept { return scrolls_; }
  const std::vector<Input>& recentInputs() const noexcept { return inputs_; }
  const std::vector<Button>& recentButtons() const noexcept { return buttons_; }
  const std::vector<Axis>& recentAxes() const noexcept { return axes_; }
  const std::vector<Discrete>& recentDiscretes() const noexcept { return discretes_; }
  const std::vector<Challenge>& recentChallenges() const noexcept { return challenges_; }
  const std::vector<ExactKey>& recentExactKeys() const noexcept { return exactKeys_; }
  const std::vector<ExactClick>& recentExactClicks() const noexcept { return exactClicks_; }

 private:
  struct Metrics {
    std::optional<double> burst;
    std::optional<double> cadence;
    std::optional<double> clickHold;
    std::optional<double> warp;
    std::optional<double> noApproach;
    std::optional<double> hover;
    std::optional<double> density;
    std::optional<double> untrusted;
    std::optional<double> clickRhythm;
    std::optional<double> keyRhythm;
    std::optional<double> zeroHold;
    std::optional<double> keyHold;
    std::optional<double> paste;
    std::optional<double> orphanText;
    std::optional<double> textRhythm;
    std::optional<double> exactRhythm;
    std::optional<double> scrollUniformity;
    std::optional<double> buttonRhythm;
    std::optional<double> buttonHold;
    std::optional<double> zeroButtonHold;
    std::optional<double> discreteRhythm;
    std::optional<double> discreteBurst;
    std::optional<double> axisUniformity;
    std::optional<double> challengeRisk;
  };

  struct Volume {
    double moves = 0.0;
    double downs = 0.0;
    double keyDowns = 0.0;
    double inputs = 0.0;
    double wheelScrolls = 0.0;
    double clicks = 0.0;
    double keys = 0.0;
    double globalEvents = 0.0;
    double clickIntervals = 0.0;
    double navigation = 0.0;
    double trustedShare = -1.0;
    double buttonDowns = 0.0;
    double discreteEvents = 0.0;
    double axisSamples = 0.0;
    double challenges = 0.0;
    double answered = 0.0;
  };

  struct Analysis {
    Metrics metrics;
    Volume volume;
  };

  enum class Buffer {
    Points,
    Clicks,
    Keys,
    Scrolls,
    Inputs,
    Buttons,
    Axes,
    Discretes,
    Challenges
  };

  struct FeedEntry {
    std::uint64_t seq = 0;
    int buffer = 0;
    double t = 0.0;
  };

  void rejectSample() noexcept;
  void auditEvent(const char* name);
  std::size_t capFor(Buffer buffer) const noexcept;
  void afterAccept(Buffer buffer, const std::vector<std::int64_t>& quantizedBase,
                   double t);
  double& lastFor(Buffer buffer) noexcept;
  bool acceptSample(Buffer buffer, double t) noexcept;
  void prune(double cutoff);
  Analysis analyze() const;
  std::vector<Signature> buildSignatures(const Analysis& analysis) const;

  int maxAgeMs_ = static_cast<int>(kMaxAgeMs);
  int confirmations_ = kDefaultConfirmations;
  bool decisiveSignatures_ = false;

  std::vector<Point> points_;
  std::vector<Click> clicks_;
  std::vector<Key> keys_;
  std::vector<Scroll> scrolls_;
  std::vector<Input> inputs_;
  std::vector<Button> buttons_;
  std::vector<Axis> axes_;
  std::vector<Discrete> discretes_;
  std::vector<Challenge> challenges_;
  std::vector<ExactKey> exactKeys_;
  std::vector<ExactClick> exactClicks_;
  std::vector<FeedEntry> feedLog_;
  std::vector<std::string> audit_;
  std::unordered_set<std::uint64_t> fingerprints_;
  std::deque<std::uint64_t> fingerprintOrder_;
  std::uint64_t streamHash_ = 14695981039346656037ULL;
  std::uint64_t windowHash_ = 14695981039346656037ULL;
  std::size_t windowCount_ = 0;
  std::optional<std::vector<std::int64_t>> windowFirst_;
  bool windowVaried_ = false;
  bool replaySuspected_ = false;
  bool seenBuffers_[9] = {};
  std::int64_t pendingDtMs_ = 0;
  std::uint64_t seq_ = 0;
  std::uint64_t sensitiveOmitted_ = 0;
  bool maxMode_ = false;

  double lastTime_ = 0.0;
  double lastPoints_ = 0.0;
  double lastClicks_ = 0.0;
  double lastKeys_ = 0.0;
  double lastScrolls_ = 0.0;
  double lastInputs_ = 0.0;
  double lastButtons_ = 0.0;
  double lastAxes_ = 0.0;
  double lastDiscretes_ = 0.0;
  double lastChallenges_ = 0.0;

  std::uint64_t accepted_ = 0;
  std::uint64_t rejected_ = 0;
  int rollbacks_ = 0;
  bool integrityFailed_ = false;

  int aiCounter_ = 0;
  int humanCounter_ = 0;
  State state_ = State::Measuring;
};

}  // namespace isthatanai

#endif  // ISTHATANAI_HPP
