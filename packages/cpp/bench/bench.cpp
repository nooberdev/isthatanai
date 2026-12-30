// Benchmark de evaluate() con buffers saturados: 4096 moves + 2048 clics.
// Mismo escenario que Rust y Zig; no forma parte de la libreria.

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <vector>

#include "isthatanai.hpp"

int main() {
  isthatanai::Config config;
  config.maxAgeMs = 120000.0;
  isthatanai::Detector detector(config);

  for (std::int64_t index = 0; index < 4096; ++index) {
    const double x = static_cast<double>(index % 5) * 180.0;
    const double y = static_cast<double>(index % 4) * 160.0;
    detector.feedPointer(x, y, static_cast<double>(index) * 3.0, 0, 0, 1);
  }
  for (std::int64_t index = 0; index < 1024; ++index) {
    const double x = static_cast<double>(index % 5) * 180.0;
    const double y = static_cast<double>(index % 4) * 160.0;
    const double t = 13000.0 + static_cast<double>(index) * 100.0;
    detector.feedClick(x, y, t, 0, 0, 1);
    detector.feedClick(x, y, t + 40.0, 1, 0, 1);
  }

  const auto warm = detector.evaluate(120000.0);
  if (warm.rejected != 0 || detector.recentPoints().size() != 4096 ||
      detector.recentClicks().size() != 2048) {
    std::fprintf(stderr, "estado inesperado\n");
    return 1;
  }

  constexpr int kIterations = 100;
  std::vector<double> samples;
  samples.reserve(kIterations);
  for (int iteration = 0; iteration < kIterations; ++iteration) {
    const auto start = std::chrono::steady_clock::now();
    const auto verdict = detector.evaluate(120000.0);
    const auto end = std::chrono::steady_clock::now();
    std::printf("%.9f\n", verdict.score);
    samples.push_back(std::chrono::duration<double, std::milli>(end - start).count());
  }
  std::sort(samples.begin(), samples.end());
  double total = 0.0;
  for (const double value : samples) total += value;
  std::printf("cpp   moves=4096 clicks=2048 n=%d mean=%.3fms median=%.3fms p95=%.3fms\n",
              kIterations, total / kIterations, samples[kIterations / 2],
              samples[(kIterations * 95) / 100]);
  return 0;
}