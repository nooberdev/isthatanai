#include "isthatanai.hpp"

#include <algorithm>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <iomanip>
#include <initializer_list>
#include <optional>
#include <sstream>
#include <string>
#include <utility>
#include <vector>

namespace isthatanai {
namespace {

using Opt = std::optional<double>;
using WeightEntry = std::pair<Opt, double>;

bool isFiniteNumber(double value) noexcept { return std::isfinite(value) != 0; }

double clampValue(double value, double low, double high) noexcept {
  if (std::isnan(value)) return low;
  if (value < low) return low;
  if (value > high) return high;
  return value;
}

double linear(double value, double low, double high) noexcept {
  if (high <= low) return 0.0;
  return clampValue((value - low) / (high - low), 0.0, 1.0);
}

double mean(const std::vector<double>& values) noexcept {
  if (values.empty()) return 0.0;
  double total = 0.0;
  for (double value : values) total += value;
  return total / static_cast<double>(values.size());
}

double median(const std::vector<double>& values) {
  if (values.empty()) return 0.0;
  std::vector<double> ordered = values;
  std::sort(ordered.begin(), ordered.end());
  const std::size_t middle = ordered.size() / 2;
  if (ordered.size() % 2 == 1) return ordered[middle];
  return (ordered[middle - 1] + ordered[middle]) / 2.0;
}

double stddev(const std::vector<double>& values) noexcept {
  if (values.empty()) return 0.0;
  const double mu = mean(values);
  double total = 0.0;
  for (double value : values) {
    const double delta = value - mu;
    total += delta * delta;
  }
  return std::sqrt(total / static_cast<double>(values.size()));
}

double coefficientOfVariation(const std::vector<double>& values) noexcept {
  const double mu = mean(values);
  if (mu <= 0.0) return 0.0;
  return stddev(values) / mu;
}

double distanceBetween(double dx, double dy) noexcept {
  return std::sqrt(dx * dx + dy * dy);
}

// Intervalos positivos entre timestamps ordenados (ignora no finitos).
std::vector<double> intervals(const std::vector<double>& times) {
  std::vector<double> ordered;
  ordered.reserve(times.size());
  for (double value : times) {
    if (isFiniteNumber(value)) ordered.push_back(value);
  }
  std::sort(ordered.begin(), ordered.end());
  std::vector<double> out;
  for (std::size_t index = 1; index < ordered.size(); ++index) {
    const double gap = ordered[index] - ordered[index - 1];
    if (gap > 0.0) out.push_back(gap);
  }
  return out;
}

Opt formulaRhythm(const std::vector<double>& values) {
  if (values.size() < 8) return std::nullopt;
  const double mu = mean(values);
  const double deviation = stddev(values);
  const double variation = mu > 0.0 ? deviation / mu : 1.0;
  const double center = median(values);
  std::size_t exact = 0;
  for (double value : values) {
    if (std::fabs(value - center) <= 0.5) ++exact;
  }
  const double exactShare = static_cast<double>(exact) / static_cast<double>(values.size());
  // Guarda de calibración: ritmo lento regular (escaneo ~1 s) no puntúa por CV.
  const double cvTerm =
      mu > 600.0 ? 0.0 : 1.0 - linear(variation, 0.02, 0.25);
  return std::max(cvTerm, linear(exactShare, 0.5, 0.9));
}

// Media ponderada solo sobre métricas presentes; ausentes no diluyen.
std::uint64_t fnvUpdate(std::uint64_t hash, const std::vector<std::int64_t>& ints) noexcept {
  for (std::int64_t number : ints) {
    const std::uint64_t bits = static_cast<std::uint64_t>(number);
    for (int index = 0; index < 8; ++index) {
      hash ^= static_cast<std::uint8_t>((bits >> (8 * index)) & 0xffULL);
      hash *= 1099511628211ULL;
    }
  }
  return hash;
}

std::int64_t round100(double value) noexcept {
  return static_cast<std::int64_t>(std::floor(value * 100.0 + 0.5));
}

std::int64_t round1000(double value) noexcept {
  return static_cast<std::int64_t>(std::floor(value * 1000.0 + 0.5));
}

std::vector<std::int64_t> quantizedOf(const Point& s) {
  return {0, round100(s.x), round100(s.y), s.kind, s.pointerType};
}
std::vector<std::int64_t> quantizedOf(const Click& s) {
  return {1, round100(s.x), round100(s.y), s.kind, s.button};
}
std::vector<std::int64_t> quantizedOf(const Key& s) {
  return {2, s.kind, s.category};
}
std::vector<std::int64_t> quantizedOf(const Scroll& s) {
  return {3, round100(s.dx), round100(s.dy), s.source};
}
std::vector<std::int64_t> quantizedOf(const Input& s) {
  return {4, s.inputType};
}
std::vector<std::int64_t> quantizedOf(const Button& s) {
  return {5, s.kind, s.button};
}
std::vector<std::int64_t> quantizedOf(const Axis& s) {
  return {6, s.axis, round1000(s.value)};
}
std::vector<std::int64_t> quantizedOf(const Discrete& s) {
  return {7, s.category};
}
std::vector<std::int64_t> quantizedOf(const Challenge& s) {
  return {8, s.category};
}

std::vector<std::pair<double, std::optional<double>>> challengePairing(
    const std::vector<Challenge>& challenges, const std::vector<double>& responses) {
  std::vector<std::pair<double, std::optional<double>>> out;
  std::size_t index = 0;
  for (const auto& item : challenges) {
    while (index < responses.size() && responses[index] < item.t) ++index;
    if (index < responses.size() && responses[index] <= item.t + 2000.0) {
      out.emplace_back(item.t, responses[index] - item.t);
      ++index;
    } else {
      out.emplace_back(item.t, std::nullopt);
    }
  }
  return out;
}
Opt weighted(std::initializer_list<WeightEntry> weights) {
  double total = 0.0;
  double accumulated = 0.0;
  for (const auto& entry : weights) {
    if (!entry.first.has_value()) continue;
    total += entry.second;
    accumulated += entry.second * *entry.first;
  }
  if (total <= 0.0) return std::nullopt;
  return clampValue(accumulated / total, 0.0, 1.0);
}

// Combinador de firmas con factor de valores fuertes (>= 0.60).
double combine(std::initializer_list<WeightEntry> weights, int minStrong) {
  double total = 0.0;
  double accumulated = 0.0;
  int strong = 0;
  for (const auto& entry : weights) {
    if (!entry.first.has_value()) continue;
    total += entry.second;
    accumulated += entry.second * *entry.first;
    if (*entry.first >= kStrong) ++strong;
  }
  if (total <= 0.0) return 0.0;
  const double base = accumulated / total;
  const double factor = linear(static_cast<double>(strong), 1.0,
                               static_cast<double>(std::max(2, minStrong)));
  return clampValue(base * factor, 0.0, 1.0);
}

}  // namespace

Detector::Detector(const Config& config)
    : decisiveSignatures_(config.decisiveSignatures) {
  maxAgeMs_ = isFiniteNumber(config.maxAgeMs)
                  ? static_cast<int>(clampValue(config.maxAgeMs, 1000.0, 120000.0))
                  : static_cast<int>(kMaxAgeMs);
  confirmations_ = isFiniteNumber(config.confirmations)
                       ? static_cast<int>(clampValue(config.confirmations, 1.0, 10.0))
                       : kDefaultConfirmations;
  if (config.maxMode && config.maxModeEthicsAck) {
    maxMode_ = true;
    auditEvent("max_mode_enabled");
  } else if (config.maxMode) {
    auditEvent("max_mode_denied");
  }
}

void Detector::auditEvent(const char* name) {
  audit_.emplace_back(name);
  if (audit_.size() > 1024) audit_.erase(audit_.begin(), audit_.end() - 1024);
}

bool Detector::setMaxMode(bool enabled, bool ack) {
  if (enabled && !ack) {
    auditEvent("max_mode_denied");
    return false;
  }
  maxMode_ = enabled;
  auditEvent(enabled ? "max_mode_enabled" : "max_mode_disabled");
  return true;
}

void Detector::clearMaxTrace() {
  exactKeys_.clear();
  exactClicks_.clear();
  feedLog_.clear();
  auditEvent("trace_cleared");
}

std::size_t Detector::capFor(Buffer buffer) const noexcept {
  const bool points = buffer == Buffer::Points;
  if (maxMode_) return points ? 16384 : 8192;
  return points ? kCapPointer : kCapEvent;
}

void Detector::afterAccept(Buffer buffer,
                           const std::vector<std::int64_t>& quantizedBase, double t) {
  std::vector<std::int64_t> streamTuple = quantizedBase;
  streamTuple.push_back(static_cast<std::int64_t>(std::floor(t + 0.5)));
  streamHash_ = fnvUpdate(streamHash_, streamTuple);

  std::vector<std::int64_t> windowTuple = quantizedBase;
  windowTuple.push_back(pendingDtMs_);
  windowHash_ = fnvUpdate(windowHash_, windowTuple);
  if (!windowFirst_.has_value()) {
    windowFirst_ = windowTuple;
  } else if (*windowFirst_ != windowTuple) {
    windowVaried_ = true;
  }
  ++windowCount_;
  if (windowCount_ == 32) {
    if (windowVaried_) {
      if (fingerprints_.count(windowHash_) > 0) {
        replaySuspected_ = true;
      } else {
        fingerprints_.insert(windowHash_);
        fingerprintOrder_.push_back(windowHash_);
        while (fingerprintOrder_.size() > 1024) {
          fingerprints_.erase(fingerprintOrder_.front());
          fingerprintOrder_.pop_front();
        }
      }
    }
    windowHash_ = 14695981039346656037ULL;
    windowCount_ = 0;
    windowFirst_.reset();
    windowVaried_ = false;
  }
  seenBuffers_[static_cast<std::size_t>(buffer)] = true;
  if (maxMode_) {
    feedLog_.push_back(FeedEntry{seq_++, static_cast<int>(buffer), t});
    if (feedLog_.size() > 8192) feedLog_.erase(feedLog_.begin(), feedLog_.end() - 8192);
  }
}

void Detector::rejectSample() noexcept { ++rejected_; }

double& Detector::lastFor(Buffer buffer) noexcept {
  switch (buffer) {
    case Buffer::Points:
      return lastPoints_;
    case Buffer::Clicks:
      return lastClicks_;
    case Buffer::Keys:
      return lastKeys_;
    case Buffer::Scrolls:
      return lastScrolls_;
    case Buffer::Inputs:
      return lastInputs_;
    case Buffer::Buttons:
      return lastButtons_;
    case Buffer::Axes:
      return lastAxes_;
    case Buffer::Discretes:
      return lastDiscretes_;
    case Buffer::Challenges:
      return lastChallenges_;
  }
  return lastPoints_;
}

bool Detector::acceptSample(Buffer buffer, double t) noexcept {
  double& last = lastFor(buffer);
  if (t < last - 5.0) {
    ++rollbacks_;
    rejectSample();
    if (rollbacks_ >= 3) integrityFailed_ = true;
    return false;
  }
  pendingDtMs_ = seenBuffers_[static_cast<std::size_t>(buffer)]
                       ? static_cast<std::int64_t>(std::floor(t - last + 0.5))
                       : 0;
  last = std::max(last, t);
  lastTime_ = std::max(lastTime_, t);
  ++accepted_;
  return true;
}

// ------------------------------------------------------------------ ingesta
bool Detector::feedPointer(double x, double y, double t, int kind,
                           int pointerType, int trusted) {
  if (!(isFiniteNumber(x) && isFiniteNumber(y) && isFiniteNumber(t)) || t < 0.0) {
    rejectSample();
    return false;
  }
  if (kind != 0 && kind != 1 && kind != 2) {
    rejectSample();
    return false;
  }
  if (pointerType < 0 || pointerType > 3) {
    rejectSample();
    return false;
  }
  if (!acceptSample(Buffer::Points, t)) return false;
  points_.push_back(Point{x, y, t, kind, pointerType, trusted != 0 ? 1 : 0});
  while (points_.size() > capFor(Buffer::Points)) points_.erase(points_.begin());
  if (!points_.empty()) afterAccept(Buffer::Points, quantizedOf(points_.back()), t);
  return true;
}

bool Detector::feedClick(double x, double y, double t, int kind, int button,
                         int trusted) {
  if (!(isFiniteNumber(x) && isFiniteNumber(y) && isFiniteNumber(t)) || t < 0.0) {
    rejectSample();
    return false;
  }
  if (kind != 0 && kind != 1) {
    rejectSample();
    return false;
  }
  if (!acceptSample(Buffer::Clicks, t)) return false;
  clicks_.push_back(Click{x, y, t, kind, button, trusted != 0 ? 1 : 0});
  while (clicks_.size() > capFor(Buffer::Clicks)) clicks_.erase(clicks_.begin());
  if (!clicks_.empty()) afterAccept(Buffer::Clicks, quantizedOf(clicks_.back()), t);
  return true;
}

bool Detector::feedKey(double t, int kind, int category, int trusted) {
  if (!isFiniteNumber(t) || t < 0.0 || (kind != 0 && kind != 1) ||
      category < 0 || category > 7) {
    rejectSample();
    return false;
  }
  if (!acceptSample(Buffer::Keys, t)) return false;
  keys_.push_back(Key{t, kind, category, trusted != 0 ? 1 : 0});
  while (keys_.size() > capFor(Buffer::Keys)) keys_.erase(keys_.begin());
  if (!keys_.empty()) afterAccept(Buffer::Keys, quantizedOf(keys_.back()), t);
  return true;
}

bool Detector::feedScroll(double dx, double dy, double t, int trusted,
                          int source) {
  if (!(isFiniteNumber(dx) && isFiniteNumber(dy) && isFiniteNumber(t)) ||
      t < 0.0 || (source != 0 && source != 1)) {
    rejectSample();
    return false;
  }
  if (!acceptSample(Buffer::Scrolls, t)) return false;
  scrolls_.push_back(Scroll{dx, dy, t, trusted != 0 ? 1 : 0, source});
  while (scrolls_.size() > capFor(Buffer::Scrolls)) scrolls_.erase(scrolls_.begin());
  if (!scrolls_.empty()) afterAccept(Buffer::Scrolls, quantizedOf(scrolls_.back()), t);
  return true;
}

bool Detector::feedInput(double t, int inputType, int trusted) {
  if (!isFiniteNumber(t) || t < 0.0 || inputType < 0 || inputType > 5) {
    rejectSample();
    return false;
  }
  if (!acceptSample(Buffer::Inputs, t)) return false;
  inputs_.push_back(Input{t, inputType, trusted != 0 ? 1 : 0});
  while (inputs_.size() > capFor(Buffer::Inputs)) inputs_.erase(inputs_.begin());
  if (!inputs_.empty()) afterAccept(Buffer::Inputs, quantizedOf(inputs_.back()), t);
  return true;
}
bool Detector::feedButton(double t, int kind, int button, int trusted) {
  if (!isFiniteNumber(t) || t < 0.0 || (kind != 0 && kind != 1) || button < 0 ||
      button > 255) {
    rejectSample();
    return false;
  }
  if (!acceptSample(Buffer::Buttons, t)) return false;
  buttons_.push_back(Button{t, kind, button, trusted != 0 ? 1 : 0});
  while (buttons_.size() > capFor(Buffer::Buttons)) buttons_.erase(buttons_.begin());
  if (!buttons_.empty()) afterAccept(Buffer::Buttons, quantizedOf(buttons_.back()), t);
  return true;
}

bool Detector::feedAxis(double t, int axis, double value, int trusted) {
  if (!isFiniteNumber(t) || !isFiniteNumber(value) || t < 0.0 || axis < 0 ||
      axis > 3) {
    rejectSample();
    return false;
  }
  if (!acceptSample(Buffer::Axes, t)) return false;
  axes_.push_back(Axis{t, axis, value, trusted != 0 ? 1 : 0});
  while (axes_.size() > capFor(Buffer::Axes)) axes_.erase(axes_.begin());
  if (!axes_.empty()) afterAccept(Buffer::Axes, quantizedOf(axes_.back()), t);
  return true;
}

bool Detector::feedDiscrete(double t, int category, int trusted) {
  if (!isFiniteNumber(t) || t < 0.0 || category < 0 || category > 15) {
    rejectSample();
    return false;
  }
  if (!acceptSample(Buffer::Discretes, t)) return false;
  discretes_.push_back(Discrete{t, category, trusted != 0 ? 1 : 0});
  while (discretes_.size() > capFor(Buffer::Discretes)) discretes_.erase(discretes_.begin());
  if (!discretes_.empty()) afterAccept(Buffer::Discretes, quantizedOf(discretes_.back()), t);
  return true;
}

bool Detector::feedChallenge(double t, int category, int trusted) {
  if (!isFiniteNumber(t) || t < 0.0 || category < 0 || category > 15) {
    rejectSample();
    return false;
  }
  if (!acceptSample(Buffer::Challenges, t)) return false;
  challenges_.push_back(Challenge{t, category, trusted != 0 ? 1 : 0});
  while (challenges_.size() > capFor(Buffer::Challenges)) challenges_.erase(challenges_.begin());
  if (!challenges_.empty()) {
    afterAccept(Buffer::Challenges, quantizedOf(challenges_.back()), t);
  }
  return true;
}

bool Detector::feedKeyExact(double t, int kind, int keyId, int category, int trusted,
                            bool sensitive) {
  if (!isFiniteNumber(t) || t < 0.0 || (kind != 0 && kind != 1) || keyId < 0 ||
      keyId > 1023 || category < 0 || category > 7) {
    rejectSample();
    return false;
  }
  const std::uint64_t before = accepted_;
  if (!acceptSample(Buffer::Keys, t)) return false;
  keys_.push_back(Key{t, kind, category, trusted != 0 ? 1 : 0});
  while (keys_.size() > capFor(Buffer::Keys)) keys_.erase(keys_.begin());
  if (!keys_.empty()) afterAccept(Buffer::Keys, quantizedOf(keys_.back()), t);
  if (accepted_ == before) return false;
  if (sensitive) {
    ++sensitiveOmitted_;
  } else if (maxMode_) {
    exactKeys_.push_back(ExactKey{t, kind, keyId, trusted != 0 ? 1 : 0});
    if (exactKeys_.size() > 8192) exactKeys_.erase(exactKeys_.begin(), exactKeys_.end() - 8192);
  }
  return true;
}

bool Detector::feedClickExact(double x, double y, double t, int kind, int button,
                              int trusted, bool sensitive) {
  if (!(isFiniteNumber(x) && isFiniteNumber(y) && isFiniteNumber(t)) || t < 0.0 ||
      (kind != 0 && kind != 1)) {
    rejectSample();
    return false;
  }
  const std::uint64_t before = accepted_;
  if (!acceptSample(Buffer::Clicks, t)) return false;
  clicks_.push_back(Click{x, y, t, kind, button, trusted != 0 ? 1 : 0});
  while (clicks_.size() > capFor(Buffer::Clicks)) clicks_.erase(clicks_.begin());
  if (!clicks_.empty()) afterAccept(Buffer::Clicks, quantizedOf(clicks_.back()), t);
  if (accepted_ == before) return false;
  if (sensitive) {
    ++sensitiveOmitted_;
  } else if (maxMode_) {
    exactClicks_.push_back(ExactClick{x, y, t, kind, button, trusted != 0 ? 1 : 0});
    if (exactClicks_.size() > 8192) {
      exactClicks_.erase(exactClicks_.begin(), exactClicks_.end() - 8192);
    }
  }
  return true;
}
// ------------------------------------------------------------------ análisis
void Detector::prune(double cutoff) {
  points_.erase(std::remove_if(points_.begin(), points_.end(),
                               [cutoff](const Point& item) { return item.t < cutoff; }),
                points_.end());
  clicks_.erase(std::remove_if(clicks_.begin(), clicks_.end(),
                               [cutoff](const Click& item) { return item.t < cutoff; }),
                clicks_.end());
  keys_.erase(std::remove_if(keys_.begin(), keys_.end(),
                             [cutoff](const Key& item) { return item.t < cutoff; }),
              keys_.end());
  scrolls_.erase(std::remove_if(scrolls_.begin(), scrolls_.end(),
                                [cutoff](const Scroll& item) { return item.t < cutoff; }),
                 scrolls_.end());
  inputs_.erase(std::remove_if(inputs_.begin(), inputs_.end(),
                               [cutoff](const Input& item) { return item.t < cutoff; }),
                inputs_.end());
  buttons_.erase(std::remove_if(buttons_.begin(), buttons_.end(),
                                [cutoff](const Button& item) { return item.t < cutoff; }),
                 buttons_.end());
  axes_.erase(std::remove_if(axes_.begin(), axes_.end(),
                             [cutoff](const Axis& item) { return item.t < cutoff; }),
              axes_.end());
  discretes_.erase(
      std::remove_if(discretes_.begin(), discretes_.end(),
                     [cutoff](const Discrete& item) { return item.t < cutoff; }),
      discretes_.end());
  challenges_.erase(
      std::remove_if(challenges_.begin(), challenges_.end(),
                     [cutoff](const Challenge& item) { return item.t < cutoff; }),
      challenges_.end());
}

Detector::Analysis Detector::analyze() const {
  std::vector<Point> moves;
  moves.reserve(points_.size());
  for (const auto& item : points_) {
    if (item.kind == 0 && item.pointerType != 3) moves.push_back(item);
  }
  std::stable_sort(moves.begin(), moves.end(),
                   [](const Point& a, const Point& b) { return a.t < b.t; });

  std::vector<Click> clicks = clicks_;
  std::stable_sort(clicks.begin(), clicks.end(),
                   [](const Click& a, const Click& b) { return a.t < b.t; });

  std::vector<Key> keys = keys_;
  std::stable_sort(keys.begin(), keys.end(),
                   [](const Key& a, const Key& b) { return a.t < b.t; });

  std::vector<Scroll> scrolls = scrolls_;
  std::stable_sort(scrolls.begin(), scrolls.end(),
                   [](const Scroll& a, const Scroll& b) { return a.t < b.t; });

  std::vector<Input> inputs = inputs_;
  std::stable_sort(inputs.begin(), inputs.end(),
                   [](const Input& a, const Input& b) { return a.t < b.t; });

  std::vector<Button> buttons = buttons_;
  std::stable_sort(buttons.begin(), buttons.end(),
                   [](const Button& a, const Button& b) { return a.t < b.t; });

  std::vector<Axis> axes = axes_;
  std::stable_sort(axes.begin(), axes.end(),
                   [](const Axis& a, const Axis& b) { return a.t < b.t; });

  std::vector<Discrete> discretes = discretes_;
  std::stable_sort(discretes.begin(), discretes.end(),
                   [](const Discrete& a, const Discrete& b) { return a.t < b.t; });

  std::vector<Challenge> challenges = challenges_;
  std::stable_sort(challenges.begin(), challenges.end(),
                   [](const Challenge& a, const Challenge& b) { return a.t < b.t; });

  std::vector<Click> downs;
  for (const auto& item : clicks) {
    if (item.kind == 0 && item.button == kPrimaryButton) downs.push_back(item);
  }

  std::vector<Key> keyDowns;
  for (const auto& item : keys) {
    if (item.kind == 0) keyDowns.push_back(item);
  }

  // Holds de clic: down seguido inmediatamente de up del mismo botón.
  std::vector<double> clickHolds;
  for (std::size_t index = 0; index + 1 < clicks.size(); ++index) {
    const Click& down = clicks[index];
    const Click& up = clicks[index + 1];
    if (down.kind != 0 || up.kind != 1 || down.button != up.button) continue;
    const double duration = up.t - down.t;
    if (duration >= 0.0 && duration <= kMaxHoldMs) clickHolds.push_back(duration);
  }

  // Holds de tecla: down seguido inmediatamente de up.
  std::vector<double> keyHolds;
  for (std::size_t index = 0; index + 1 < keys.size(); ++index) {
    const Key& down = keys[index];
    const Key& up = keys[index + 1];
    if (down.kind != 0 || up.kind != 1) continue;
    const double duration = up.t - down.t;
    if (duration >= 0.0 && duration <= kMaxHoldMs) keyHolds.push_back(duration);
  }

  // Clics de navegación: primero o a >= 24 px del down anterior.
  std::vector<Click> navigation;
  for (std::size_t index = 0; index < downs.size(); ++index) {
    if (index == 0 ||
        distanceBetween(downs[index].x - downs[index - 1].x,
                       downs[index].y - downs[index - 1].y) >= 24.0) {
      navigation.push_back(downs[index]);
    }
  }

  // warp: pares de moves con 0 < dt <= 24 y distancia >= 180.
  Opt warp;
  std::size_t pairs = 0;
  std::size_t jumps = 0;
  for (std::size_t index = 1; index < moves.size(); ++index) {
    const double dt = moves[index].t - moves[index - 1].t;
    if (!(dt > 0.0 && dt <= 24.0)) continue;
    ++pairs;
    if (distanceBetween(moves[index].x - moves[index - 1].x,
                        moves[index].y - moves[index - 1].y) >= 180.0) {
      ++jumps;
    }
  }
  if (pairs >= 5) {
    warp = linear(static_cast<double>(jumps) / static_cast<double>(pairs), 0.15, 0.6);
  }

  // noApproach: clics de navegación sin 3 muestras cercanas en 200 ms previos.
  Opt noApproach;
  if (navigation.size() >= 4) {
    if (moves.empty()) {
      noApproach = 1.0;
    } else {
      std::size_t missing = 0;
      for (const auto& click : navigation) {
        int close = 0;
        for (const auto& move : moves) {
          const double dt = click.t - move.t;
          if (dt < 0.0) break;
          if (dt > 200.0) continue;
          if (distanceBetween(move.x - click.x, move.y - click.y) <= 40.0) ++close;
        }
        if (close < 3) ++missing;
      }
      noApproach = linear(static_cast<double>(missing) /
                              static_cast<double>(navigation.size()),
                          0.3, 0.8);
    }
  }

  // hover: dwell hasta la primera muestra a <= 16 px en los 500 ms previos.
  Opt hover;
  if (navigation.size() >= 4 && !moves.empty()) {
    std::vector<double> dwells;
    for (const auto& click : navigation) {
      for (const auto& move : moves) {
        const double dt = click.t - move.t;
        if (dt < 0.0) break;
        if (dt > 500.0) continue;
        if (distanceBetween(move.x - click.x, move.y - click.y) <= 16.0) {
          dwells.push_back(dt);
          break;
        }
      }
    }
    if (dwells.size() >= 3) hover = 1.0 - linear(median(dwells), 40.0, 140.0);
  }

  Opt density;
  if (navigation.size() >= 4 && !moves.empty()) {
    density = 1.0 - linear(static_cast<double>(moves.size()) /
                               static_cast<double>(navigation.size()),
                           3.0, 12.0);
  }

  // burst: máximo de downs en una ventana de 2000 ms.
  Opt burst;
  if (downs.size() >= 8) {
    double best = 0.0;
    std::size_t end = 0;
    for (std::size_t start = 0; start < downs.size(); ++start) {
      if (end < start) end = start;
      while (end < downs.size() && downs[end].t - downs[start].t <= 2000.0) ++end;
      const double window = static_cast<double>(end - start);
      if (window > best) best = window;
    }
    burst = linear(best / 2.0, 2.5, 5.0);
  }

  // cadence: intervalos down -> down.
  std::vector<double> downTimes;
  downTimes.reserve(downs.size());
  for (const auto& item : downs) downTimes.push_back(item.t);
  const std::vector<double> clickIntervals = intervals(downTimes);

  Opt cadence;
  if (clickIntervals.size() >= 8) {
    const double mu = mean(clickIntervals);
    if (mu > 0.0 && mu <= 600.0) {
      cadence = 1.0 - linear(coefficientOfVariation(clickIntervals), 0.08, 0.35);
    }
  }

  Opt clickHold;
  if (clickHolds.size() >= 5) {
    clickHold = 1.0 - linear(median(clickHolds), 8.0, 45.0);
  }

  const Opt clickRhythm = formulaRhythm(clickIntervals);

  std::vector<double> keyDownTimes;
  keyDownTimes.reserve(keyDowns.size());
  for (const auto& item : keyDowns) keyDownTimes.push_back(item.t);
  const std::vector<double> keyIntervals = intervals(keyDownTimes);
  const Opt keyRhythm = formulaRhythm(keyIntervals);

  Opt zeroHold;
  if (keyHolds.size() >= 5) {
    std::size_t zero = 0;
    for (double hold : keyHolds) {
      if (hold <= 5.0) ++zero;
    }
    zeroHold = linear(static_cast<double>(zero) / static_cast<double>(keyHolds.size()),
                      0.3, 0.85);
  }

  Opt keyHold;
  if (keyHolds.size() >= 5) {
    keyHold = 1.0 - linear(median(keyHolds), 30.0, 70.0);
  }

  Opt paste;
  if (inputs.size() >= 3) {
    std::size_t pasted = 0;
    for (const auto& item : inputs) {
      if (item.inputType == 1 || item.inputType == 2) ++pasted;
    }
    paste = linear(static_cast<double>(pasted) / static_cast<double>(inputs.size()),
                   0.5, 0.9);
  }

  // orphanText: inserts sin keydown en los 1000 ms previos.
  std::vector<Input> inserts;
  for (const auto& item : inputs) {
    if (item.inputType == 0 || item.inputType == 3) inserts.push_back(item);
  }
  Opt orphanText;
  if (inserts.size() >= 3) {
    std::size_t orphan = 0;
    for (const auto& item : inserts) {
      bool preceded = false;
      for (auto it = keyDownTimes.rbegin(); it != keyDownTimes.rend(); ++it) {
        const double dt = item.t - *it;
        if (dt < 0.0) continue;
        preceded = dt <= 1000.0;
        break;
      }
      if (!preceded) ++orphan;
    }
    orphanText = linear(static_cast<double>(orphan) / static_cast<double>(inserts.size()),
                        0.15, 0.7);
  }

  std::vector<double> inputTimes;
  inputTimes.reserve(inputs.size());
  for (const auto& item : inputs) inputTimes.push_back(item.t);
  const Opt textRhythm = formulaRhythm(intervals(inputTimes));
  const Opt exactRhythm = clickRhythm.has_value() ? clickRhythm : keyRhythm;

  Opt scrollUniformity;
  std::vector<double> deltas;
  for (const auto& item : scrolls) {
    if (item.source == 0) deltas.push_back(std::fabs(item.dy));
  }
  std::vector<double> uniformityDeltas = deltas;
  if (uniformityDeltas.size() < 8) {
    // v1.1: sin wheel suficiente (arrastre táctil) manda document.
    uniformityDeltas.clear();
    for (const auto& item : scrolls) {
      if (item.source == 1) uniformityDeltas.push_back(std::fabs(item.dy));
    }
  }
  if (uniformityDeltas.size() >= 8 && mean(uniformityDeltas) > 0.0) {
    scrollUniformity =
        1.0 - linear(coefficientOfVariation(uniformityDeltas), 0.08, 0.50);
  }

// --- canales v1.1: botones, discretos y ejes ---
  std::vector<double> buttonDownTimes;
  for (const auto& item : buttons) {
    if (item.kind == 0) buttonDownTimes.push_back(item.t);
  }
  const Opt buttonRhythm = formulaRhythm(intervals(buttonDownTimes));

  std::vector<double> buttonHolds;
  for (std::size_t index = 0; index + 1 < buttons.size(); ++index) {
    const Button& down = buttons[index];
    const Button& up = buttons[index + 1];
    if (down.kind != 0 || up.kind != 1) continue;
    const double duration = up.t - down.t;
    if (duration >= 0.0 && duration <= kMaxHoldMs) buttonHolds.push_back(duration);
  }
  Opt buttonHold;
  Opt zeroButtonHold;
  if (buttonHolds.size() >= 5) {
    buttonHold = 1.0 - linear(median(buttonHolds), 8.0, 45.0);
    std::size_t zeroButtons = 0;
    for (double hold : buttonHolds) {
      if (hold <= 5.0) ++zeroButtons;
    }
    zeroButtonHold = linear(static_cast<double>(zeroButtons) /
                                static_cast<double>(buttonHolds.size()),
                            0.3, 0.85);
  }

  std::vector<double> discreteTimes;
  discreteTimes.reserve(discretes.size());
  for (const auto& item : discretes) discreteTimes.push_back(item.t);
  const Opt discreteRhythm = formulaRhythm(intervals(discreteTimes));

  Opt discreteBurst;
  if (discreteTimes.size() >= 8) {
    std::size_t best = 0;
    std::size_t end = 0;
    for (std::size_t start = 0; start < discreteTimes.size(); ++start) {
      if (end < start) end = start;
      while (end < discreteTimes.size() &&
             discreteTimes[end] - discreteTimes[start] <= 2000.0) {
        ++end;
      }
      if (end - start > best) best = end - start;
    }
    discreteBurst = linear(static_cast<double>(best) / 2.0, 2.5, 5.0);
  }

  std::vector<double> axisDiffs;
  for (int axisId = 0; axisId < 4; ++axisId) {
    double previous = 0.0;
    bool hasPrevious = false;
    for (const auto& item : axes) {
      if (item.axis != axisId) continue;
      if (hasPrevious) axisDiffs.push_back(std::fabs(item.value - previous));
      previous = item.value;
      hasPrevious = true;
    }
  }
  Opt axisUniformity;
  if (axisDiffs.size() >= 8 && mean(axisDiffs) > 0.0) {
    axisUniformity = 1.0 - linear(coefficientOfVariation(axisDiffs), 0.08, 0.50);
  }
  // --- desafío-respuesta v1.2 ---
  std::vector<double> responseTimes = buttonDownTimes;
  for (const auto& item : downs) responseTimes.push_back(item.t);
  for (const auto& item : keyDowns) responseTimes.push_back(item.t);
  std::stable_sort(responseTimes.begin(), responseTimes.end());
  const auto pairing = challengePairing(challenges, responseTimes);
  std::vector<double> answeredRts;
  for (const auto& entry : pairing) {
    if (entry.second.has_value()) answeredRts.push_back(*entry.second);
  }
  Opt challengeRisk;
  if (challenges.size() >= 4) {
    const double unanswered =
        1.0 - static_cast<double>(answeredRts.size()) / static_cast<double>(challenges.size());
    double tooFast = 0.0;
    if (!answeredRts.empty()) {
      std::size_t fast = 0;
      for (double rt : answeredRts) {
        if (rt < 80.0) ++fast;
      }
      tooFast = static_cast<double>(fast) / static_cast<double>(answeredRts.size());
    }
    const double cvComponent =
        answeredRts.size() >= 4 ? 1.0 - linear(coefficientOfVariation(answeredRts), 0.08, 0.35)
                                : 0.0;
    challengeRisk = clampValue(0.5 * linear(unanswered, 0.1, 0.6) +
                                   0.3 * linear(tooFast, 0.05, 0.5) + 0.2 * cvComponent,
                               0.0, 1.0);
  }
  const double globalEvents = static_cast<double>(moves.size() + clicks.size() +
                                                   keys.size() + inputs.size() +
                                                   buttons.size() + discretes.size() +
                                                   challenges.size());
  Opt untrusted;
  Opt trustedShare;
  if (globalEvents >= 8.0) {
    long long trustedSum = 0;
    for (const auto& item : moves) trustedSum += item.trusted;
    for (const auto& item : clicks) trustedSum += item.trusted;
    for (const auto& item : keys) trustedSum += item.trusted;
    for (const auto& item : inputs) trustedSum += item.trusted;
    for (const auto& item : buttons) trustedSum += item.trusted;
    for (const auto& item : discretes) trustedSum += item.trusted;
    for (const auto& item : challenges) trustedSum += item.trusted;
    const double share = static_cast<double>(trustedSum) / globalEvents;
    trustedShare = share;
    untrusted = linear(1.0 - share, 0.15, 0.7);
  }

  Analysis analysis;
  Metrics& m = analysis.metrics;
  m.burst = burst;
  m.cadence = cadence;
  m.clickHold = clickHold;
  m.warp = warp;
  m.noApproach = noApproach;
  m.hover = hover;
  m.density = density;
  m.untrusted = untrusted;
  m.clickRhythm = clickRhythm;
  m.keyRhythm = keyRhythm;
  m.zeroHold = zeroHold;
  m.keyHold = keyHold;
  m.paste = paste;
  m.orphanText = orphanText;
  m.textRhythm = textRhythm;
  m.exactRhythm = exactRhythm;
  m.scrollUniformity = scrollUniformity;
  m.buttonRhythm = buttonRhythm;
  m.buttonHold = buttonHold;
  m.zeroButtonHold = zeroButtonHold;
  m.discreteRhythm = discreteRhythm;
  m.discreteBurst = discreteBurst;
  m.axisUniformity = axisUniformity;
  m.challengeRisk = challengeRisk;

  Volume& v = analysis.volume;
  v.moves = static_cast<double>(moves.size());
  v.downs = static_cast<double>(downs.size());
  v.keyDowns = static_cast<double>(keyDowns.size());
  v.inputs = static_cast<double>(inputs.size());
  v.wheelScrolls = static_cast<double>(deltas.size());
  v.clicks = static_cast<double>(clicks.size());
  v.keys = static_cast<double>(keys.size());
  v.globalEvents = globalEvents;
  v.clickIntervals = static_cast<double>(clickIntervals.size());
  v.navigation = static_cast<double>(navigation.size());
  v.trustedShare = trustedShare.has_value() ? *trustedShare : -1.0;
  v.buttonDowns = static_cast<double>(buttonDownTimes.size());
  v.discreteEvents = static_cast<double>(discretes.size());
  v.axisSamples = static_cast<double>(axes.size());
  v.challenges = static_cast<double>(challenges.size());
  v.answered = static_cast<double>(answeredRts.size());
  return analysis;
}

std::vector<Signature> Detector::buildSignatures(const Analysis& analysis) const {
  const Metrics& metrics = analysis.metrics;
  const Volume& volume = analysis.volume;

  const double trusted = volume.trustedShare;
  const double downs = volume.downs;
  const double navigation = volume.navigation;

  std::vector<Signature> found;
  const double units = downs + volume.keyDowns + volume.inputs +
                       std::floor(volume.moves / 4.0) + volume.buttonDowns +
                       volume.discreteEvents;
  const double confidence = clampValue(units / 30.0, 0.0, 1.0);

  // Catálogo en orden: skydive, os, cdp, cloud, text.
  if (trusted >= 0.0 && trusted >= 0.8 && downs >= 10.0 && navigation >= 4.0 &&
      metrics.warp.has_value()) {
    const double risk = combine({{metrics.burst, 0.20},
                                 {metrics.cadence, 0.14},
                                 {metrics.warp, 0.18},
                                 {metrics.noApproach, 0.14},
                                 {metrics.hover, 0.14},
                                 {metrics.clickHold, 0.10},
                                 {metrics.density, 0.10}},
                                3);
    if (risk > 0.0) found.push_back(Signature{"openai-skydive", risk, confidence});
  }

  if (trusted >= 0.0 && trusted >= 0.8) {
    const double pointer = combine({{metrics.warp, 0.30},
                                    {metrics.noApproach, 0.20},
                                    {metrics.hover, 0.20},
                                    {metrics.clickHold, 0.15},
                                    {metrics.density, 0.15}},
                                   2);
    const double keyboard = combine({{metrics.zeroHold, 0.50},
                                     {metrics.exactRhythm, 0.30},
                                     {metrics.orphanText, 0.20}},
                                    2);
    const double risk = std::max(pointer, keyboard);
    if (risk > 0.0) found.push_back(Signature{"os-computer-use", risk, confidence});
  }

  if (trusted >= 0.0 && trusted <= 0.6 && volume.globalEvents >= 10.0) {
    const double risk = combine({{metrics.untrusted, 0.35},
                                 {metrics.exactRhythm, 0.30},
                                 {metrics.noApproach, 0.20},
                                 {metrics.clickHold, 0.10},
                                 {metrics.zeroHold, 0.05}},
                                2);
    if (risk > 0.0) found.push_back(Signature{"cdp-automation", risk, confidence});
  }

  if (trusted >= 0.0 && trusted <= 0.7 &&
      (volume.inputs >= 3.0 || navigation >= 4.0)) {
    const double risk = combine({{metrics.untrusted, 0.25},
                                 {metrics.paste, 0.30},
                                 {metrics.orphanText, 0.20},
                                 {metrics.noApproach, 0.15},
                                 {metrics.exactRhythm, 0.10}},
                                2);
    if (risk > 0.0) found.push_back(Signature{"cloud-browser-agent", risk, confidence});
  }

  if (volume.inputs >= 3.0 && volume.keyDowns <= volume.inputs * 0.3) {
    const double risk = combine({{metrics.orphanText, 0.50},
                                 {metrics.paste, 0.25},
                                 {metrics.textRhythm, 0.25}},
                                2);
    if (risk > 0.0) found.push_back(Signature{"llm-text-agent", risk, confidence});
  }

  if (volume.buttonDowns + volume.discreteEvents >= 8.0) {
    const double risk = combine({{metrics.buttonRhythm, 0.30},
                                 {metrics.zeroButtonHold, 0.25},
                                 {metrics.discreteRhythm, 0.25},
                                 {metrics.axisUniformity, 0.20}},
                                2);
    if (risk > 0.0) {
      found.push_back(Signature{"headless-input-agent", risk, confidence});
    }
  }

  if (volume.challenges >= 4.0 && metrics.challengeRisk.has_value()) {
    const double risk = *metrics.challengeRisk;
    if (risk > 0.0) found.push_back(Signature{"challenge-evader", risk, confidence});
  }

  auto catalogIndex = [](const std::string& id) -> int {
    for (int index = 0; index < 8; ++index) {
      if (id == kSignatureIds[index]) return index;
    }
    return 8;
  };
  std::stable_sort(found.begin(), found.end(),
                   [&](const Signature& a, const Signature& b) {
                     if (a.risk != b.risk) return a.risk > b.risk;
                     return catalogIndex(a.id) < catalogIndex(b.id);
                   });
  return found;
}

Verdict Detector::evaluate(std::optional<double> now) {
  auto baseVerdict = [this]() {
    Verdict verdict;
    verdict.rejected = rejected_;
    return verdict;
  };

  if (integrityFailed_) {
    aiCounter_ = 0;
    humanCounter_ = 0;
    state_ = State::Measuring;
    return baseVerdict();
  }

  const std::uint64_t totalSeen = accepted_ + rejected_;
  if (rejected_ >= 3 && rejected_ * 2 > totalSeen) {
    integrityFailed_ = true;
    aiCounter_ = 0;
    humanCounter_ = 0;
    state_ = State::Measuring;
    return baseVerdict();
  }

  if (totalSeen == 0 || (points_.empty() && clicks_.empty() && keys_.empty() &&
                         scrolls_.empty() && inputs_.empty() && buttons_.empty() &&
                         axes_.empty() && discretes_.empty() && challenges_.empty())) {
    return baseVerdict();
  }

  const bool hasNow = now.has_value() && isFiniteNumber(*now);
  if (hasNow && *now < lastTime_ - 5.0) {
    integrityFailed_ = true;
    state_ = State::Measuring;
    return baseVerdict();
  }

  const double current = hasNow ? *now : lastTime_;
  const double cutoff = std::max(current, lastTime_) - static_cast<double>(maxAgeMs_);
  prune(cutoff);

  bool any = false;
  double first = 0.0;
  double last = 0.0;
  auto consider = [&](double t) {
    if (!any) {
      first = t;
      last = t;
      any = true;
      return;
    }
    if (t < first) first = t;
    if (t > last) last = t;
  };
  for (const auto& item : points_) consider(item.t);
  for (const auto& item : clicks_) consider(item.t);
  for (const auto& item : keys_) consider(item.t);
  for (const auto& item : scrolls_) consider(item.t);
  for (const auto& item : inputs_) consider(item.t);
  for (const auto& item : buttons_) consider(item.t);
  for (const auto& item : axes_) consider(item.t);
  for (const auto& item : discretes_) consider(item.t);
  for (const auto& item : challenges_) consider(item.t);
  if (!any) return baseVerdict();
  const double span = last - first;

  const Analysis analysis = analyze();
  const Metrics& m = analysis.metrics;
  const Volume& v = analysis.volume;

  const Opt mouse = weighted({{m.warp, 0.45}, {m.hover, 0.30}, {m.density, 0.25}});
  const Opt click = weighted({{m.burst, 0.30},
                              {m.cadence, 0.25},
                              {m.clickHold, 0.20},
                              {m.noApproach, 0.25}});
  const Opt keyboard = weighted({{m.keyRhythm, 0.22},
                                 {m.zeroHold, 0.18},
                                 {m.keyHold, 0.25},
                                 {m.orphanText, 0.15},
                                 {m.paste, 0.10},
                                 {m.textRhythm, 0.10}});
  const Opt scroll = weighted({{m.scrollUniformity, 1.0}});
  const Opt guardrail = weighted({{m.untrusted, 1.0}});
  const Opt discrete = weighted({{m.buttonRhythm, 0.35},
                                 {m.buttonHold, 0.20},
                                 {m.zeroButtonHold, 0.15},
                                 {m.discreteRhythm, 0.20},
                                 {m.discreteBurst, 0.10}});
  const Opt analog = weighted({{m.axisUniformity, 1.0}});
  const Opt challenge = weighted({{m.challengeRisk, 1.0}});

  // Acumulación exacta en orden: mouse .28, click .30, keyboard .24,
  // scroll .10, guardrail .08.
  double totalWeight = 0.0;
  double accumulated = 0.0;
  auto addSignal = [&](const Opt& value, double weight) {
    if (!value.has_value()) return;
    totalWeight += weight;
    accumulated += weight * *value;
  };
  addSignal(mouse, 0.28);
  addSignal(click, 0.30);
  addSignal(keyboard, 0.24);
  addSignal(scroll, 0.10);
  addSignal(guardrail, 0.08);
  addSignal(discrete, 0.12);
  addSignal(analog, 0.08);
  addSignal(challenge, 0.10);
  const double score =
      totalWeight > 0.0 ? clampValue(accumulated / totalWeight, 0.0, 1.0) : 0.0;

  const double units = 2.0 * v.downs + v.clickIntervals + v.keyDowns + v.inputs +
                       v.wheelScrolls + v.moves / 5.0 + v.buttonDowns +
                       v.discreteEvents + v.axisSamples / 10.0 + v.answered;
  const double confidence = clampValue(units / 60.0, 0.0, 1.0);
  std::vector<Signature> signatures = buildSignatures(analysis);
  if (replaySuspected_) {
    signatures.insert(signatures.begin(),
                      Signature{"replay-attack", 1.0, 1.0});
  }
  const Signature* top = signatures.empty() ? nullptr : &signatures.front();

  if (replaySuspected_) {
    aiCounter_ = 0;
    humanCounter_ = 0;
    state_ = State::Measuring;
  } else if (confidence < kEvidenceMin) {
    aiCounter_ = 0;
    humanCounter_ = 0;
    state_ = State::Measuring;
  } else if (decisiveSignatures_ && top != nullptr && top->risk >= kDecisive) {
    state_ = State::Ai;
    aiCounter_ = confirmations_;
    humanCounter_ = 0;
  } else {
    if (score >= kAiMin) {
      ++aiCounter_;
      humanCounter_ = 0;
    } else if (score <= kHumanMax && confidence >= kHumanEvidenceMin &&
               span >= kHumanSpanMs) {
      ++humanCounter_;
      aiCounter_ = 0;
    } else {
      aiCounter_ = 0;
      humanCounter_ = 0;
    }
    if (aiCounter_ >= confirmations_) {
      state_ = State::Ai;
    } else if (humanCounter_ >= confirmations_) {
      state_ = State::Human;
    } else if (state_ != State::Ai && state_ != State::Human) {
      state_ = State::Measuring;
    }
  }

  Verdict verdict;
  verdict.state = state_;
  verdict.score = score;
  verdict.confidence = confidence;
  verdict.spanMs = span;
  if (top != nullptr) {
    verdict.signature = top->id;
    verdict.signatureRisk = top->risk;
  }
  verdict.signatures = std::move(signatures);
  verdict.rejected = rejected_;
  return verdict;
}

std::string Detector::debugReport() {
  auditEvent("report_exported");
  const Analysis analysis = analyze();
  const Metrics& m = analysis.metrics;

  auto num = [](double value) {
    std::ostringstream out;
    out << std::setprecision(17) << value;
    return out.str();
  };
  auto boolean = [](bool value) { return value ? "true" : "false"; };

  const std::pair<const char*, Opt> metricList[] = {
      {"burst", m.burst},           {"cadence", m.cadence},
      {"clickHold", m.clickHold},   {"warp", m.warp},
      {"noApproach", m.noApproach}, {"hover", m.hover},
      {"density", m.density},       {"untrusted", m.untrusted},
      {"clickRhythm", m.clickRhythm}, {"keyRhythm", m.keyRhythm},
      {"zeroHold", m.zeroHold},     {"keyHold", m.keyHold},
      {"paste", m.paste},           {"orphanText", m.orphanText},
      {"textRhythm", m.textRhythm}, {"exactRhythm", m.exactRhythm},
      {"scrollUniformity", m.scrollUniformity},
      {"buttonRhythm", m.buttonRhythm}, {"buttonHold", m.buttonHold},
      {"zeroButtonHold", m.zeroButtonHold},
      {"discreteRhythm", m.discreteRhythm},
      {"discreteBurst", m.discreteBurst},
      {"axisUniformity", m.axisUniformity},
      {"challengeRisk", m.challengeRisk},
  };
  std::string metricsJson = "{";
  bool firstMetric = true;
  for (const auto& entry : metricList) {
    if (!entry.second.has_value()) continue;
    if (!firstMetric) metricsJson += ",";
    firstMetric = false;
    metricsJson += "\"";
    metricsJson += entry.first;
    metricsJson += "\":";
    metricsJson += num(*entry.second);
  }
  metricsJson += "}";

  const std::pair<const char*, Opt> signalList[] = {
      {"mouse", weighted({{m.warp, 0.45}, {m.hover, 0.30}, {m.density, 0.25}})},
      {"click", weighted({{m.burst, 0.30}, {m.cadence, 0.25}, {m.clickHold, 0.20}, {m.noApproach, 0.25}})},
      {"keyboard", weighted({{m.keyRhythm, 0.22}, {m.zeroHold, 0.18}, {m.keyHold, 0.25}, {m.orphanText, 0.15}, {m.paste, 0.10}, {m.textRhythm, 0.10}})},
      {"scroll", weighted({{m.scrollUniformity, 1.0}})},
      {"guardrail", weighted({{m.untrusted, 1.0}})},
      {"discrete", weighted({{m.buttonRhythm, 0.35}, {m.buttonHold, 0.20}, {m.zeroButtonHold, 0.15}, {m.discreteRhythm, 0.20}, {m.discreteBurst, 0.10}})},
      {"analog", weighted({{m.axisUniformity, 1.0}})},
      {"challenge", weighted({{m.challengeRisk, 1.0}})},
  };
  std::string signalsJson = "{";
  bool firstSignal = true;
  for (const auto& entry : signalList) {
    if (!entry.second.has_value()) continue;
    if (!firstSignal) signalsJson += ",";
    firstSignal = false;
    signalsJson += "\"";
    signalsJson += entry.first;
    signalsJson += "\":";
    signalsJson += num(*entry.second);
  }
  signalsJson += "}";

  std::size_t maxRun = 0;
  std::size_t run = 0;
  int previousBuffer = -1;
  for (const auto& entry : feedLog_) {
    if (entry.buffer == previousBuffer) {
      ++run;
    } else {
      previousBuffer = entry.buffer;
      run = 1;
    }
    if (run > maxRun) maxRun = run;
  }

  std::size_t totalTimes = 0;
  std::size_t quantized = 0;
  auto countQuantized = [&](double t) {
    ++totalTimes;
    if (static_cast<std::int64_t>(std::floor(t + 0.5)) % 4 == 0) ++quantized;
  };
  for (const auto& item : points_) countQuantized(item.t);
  for (const auto& item : clicks_) countQuantized(item.t);
  for (const auto& item : keys_) countQuantized(item.t);
  for (const auto& item : scrolls_) countQuantized(item.t);
  for (const auto& item : inputs_) countQuantized(item.t);
  for (const auto& item : buttons_) countQuantized(item.t);
  for (const auto& item : axes_) countQuantized(item.t);
  for (const auto& item : discretes_) countQuantized(item.t);
  for (const auto& item : challenges_) countQuantized(item.t);
  const double quantizedShare =
      totalTimes > 0 ? static_cast<double>(quantized) / static_cast<double>(totalTimes) : 0.0;

  std::vector<double> responses;
  for (const auto& item : buttons_) {
    if (item.kind == 0) responses.push_back(item.t);
  }
  for (const auto& item : clicks_) {
    if (item.kind == 0 && item.button == kPrimaryButton) responses.push_back(item.t);
  }
  for (const auto& item : keys_) {
    if (item.kind == 0) responses.push_back(item.t);
  }
  std::stable_sort(responses.begin(), responses.end());
  std::vector<Challenge> sortedChallenges = challenges_;
  std::stable_sort(sortedChallenges.begin(), sortedChallenges.end(),
                   [](const Challenge& a, const Challenge& b) { return a.t < b.t; });
  const auto pairing = challengePairing(sortedChallenges, responses);
  std::string challengesJson = "[";
  bool firstChallenge = true;
  for (const auto& entry : pairing) {
    if (!firstChallenge) challengesJson += ",";
    firstChallenge = false;
    challengesJson += "{\"t\":";
    challengesJson += num(entry.first);
    challengesJson += ",\"rt\":";
    challengesJson += entry.second.has_value() ? num(*entry.second) : "null";
    challengesJson += "}";
  }
  challengesJson += "]";

  std::string auditJson = "[";
  bool firstAudit = true;
  for (const auto& name : audit_) {
    if (!firstAudit) auditJson += ",";
    firstAudit = false;
    auditJson += "\"";
    auditJson += name;
    auditJson += "\"";
  }
  auditJson += "]";

  std::string exactKeysJson = "[";
  std::string exactClicksJson = "[";
  if (maxMode_) {
    bool firstKey = true;
    for (const auto& item : exactKeys_) {
      if (!firstKey) exactKeysJson += ",";
      firstKey = false;
      exactKeysJson += "{\"t\":" + num(item.t) + ",\"kind\":" + std::to_string(item.kind) +
                       ",\"key\":" + std::to_string(item.keyId) + "}";
    }
    bool firstClick = true;
    for (const auto& item : exactClicks_) {
      if (!firstClick) exactClicksJson += ",";
      firstClick = false;
      exactClicksJson += "{\"x\":" + num(item.x) + ",\"y\":" + num(item.y) +
                         ",\"t\":" + num(item.t) +
                         ",\"kind\":" + std::to_string(item.kind) +
                         ",\"button\":" + std::to_string(item.button) + "}";
    }
  }
  exactKeysJson += "]";
  exactClicksJson += "]";

  std::ostringstream out;
  out << "{\"maxMode\":" << boolean(maxMode_)
      << ",\"ethicsAck\":" << boolean(maxMode_)
      << ",\"streamHash\":" << streamHash_
      << ",\"replaySuspected\":" << boolean(replaySuspected_)
      << ",\"fingerprints\":" << fingerprints_.size()
      << ",\"feedLog\":" << feedLog_.size()
      << ",\"maxFeedRun\":" << maxRun
      << ",\"quantizedShare4ms\":" << num(quantizedShare)
      << ",\"sensitiveOmitted\":" << sensitiveOmitted_
      << ",\"buffers\":{\"points\":" << points_.size()
      << ",\"clicks\":" << clicks_.size()
      << ",\"keys\":" << keys_.size()
      << ",\"scrolls\":" << scrolls_.size()
      << ",\"inputs\":" << inputs_.size()
      << ",\"buttons\":" << buttons_.size()
      << ",\"axes\":" << axes_.size()
      << ",\"discretes\":" << discretes_.size()
      << ",\"challenges\":" << challenges_.size() << "}"
      << ",\"metrics\":" << metricsJson
      << ",\"signals\":" << signalsJson
      << ",\"challenges\":" << challengesJson
      << ",\"audit\":" << auditJson
      << ",\"exactKeys\":" << exactKeysJson
      << ",\"exactClicks\":" << exactClicksJson << "}";
  return out.str();
}
void Detector::reset() noexcept {
  points_.clear();
  clicks_.clear();
  keys_.clear();
  scrolls_.clear();
  inputs_.clear();
  buttons_.clear();
  axes_.clear();
  discretes_.clear();
  challenges_.clear();
  exactKeys_.clear();
  exactClicks_.clear();
  feedLog_.clear();
  streamHash_ = 14695981039346656037ULL;
  windowHash_ = 14695981039346656037ULL;
  windowCount_ = 0;
  windowFirst_.reset();
  windowVaried_ = false;
  replaySuspected_ = false;
  for (bool& seen : seenBuffers_) seen = false;
  pendingDtMs_ = 0;
  seq_ = 0;
  sensitiveOmitted_ = 0;
  // Las huellas de replay SOBREVIVEN al reset (anti-replay).
  lastTime_ = 0.0;
  lastPoints_ = 0.0;
  lastClicks_ = 0.0;
  lastKeys_ = 0.0;
  lastScrolls_ = 0.0;
  lastInputs_ = 0.0;
  lastButtons_ = 0.0;
  lastAxes_ = 0.0;
  lastDiscretes_ = 0.0;
  lastChallenges_ = 0.0;
  accepted_ = 0;
  rejected_ = 0;
  rollbacks_ = 0;
  integrityFailed_ = false;
  aiCounter_ = 0;
  humanCounter_ = 0;
  state_ = State::Measuring;
}

}  // namespace isthatanai
