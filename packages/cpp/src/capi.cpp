// Frontera C del port C++: ABI común de spec/include/isthatanai.h.
// Handle opaco, ids estáticos, sin estado global mutable y sin excepciones
// que crucen la frontera (todas las funciones se definen noexcept y capturan
// cualquier fallo interno).

#include "isthatanai.hpp"

#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <optional>
#include <string>
#include <vector>

// La cabecera C común declara las funciones en lenguaje C (sin noexcept).
// Para poder definirlas aquí con noexcept sin conflicto de especificación de
// excepciones, se incluye con los nombres de función renombrados; los tipos
// (ist_config, ist_verdict, ist_signature, ist_handle) son los de la cabecera.
#define ist_create ist_decl_only_create
#define ist_destroy ist_decl_only_destroy
#define ist_reset ist_decl_only_reset
#define ist_feed_pointer ist_decl_only_feed_pointer
#define ist_feed_click ist_decl_only_feed_click
#define ist_feed_key ist_decl_only_feed_key
#define ist_feed_scroll ist_decl_only_feed_scroll
#define ist_feed_input ist_decl_only_feed_input
#define ist_feed_button ist_decl_only_feed_button
#define ist_feed_axis ist_decl_only_feed_axis
#define ist_feed_discrete ist_decl_only_feed_discrete
#define ist_feed_challenge ist_decl_only_feed_challenge
#define ist_feed_key_exact ist_decl_only_feed_key_exact
#define ist_feed_click_exact ist_decl_only_feed_click_exact
#define ist_stream_hash ist_decl_only_stream_hash
#define ist_set_max_mode ist_decl_only_set_max_mode
#define ist_debug_report ist_decl_only_debug_report
#define ist_evaluate ist_decl_only_evaluate
#define ist_signatures ist_decl_only_signatures
#define ist_abi_version ist_decl_only_abi_version
#define ist_version ist_decl_only_version
#include "../../../spec/include/isthatanai.h"
#undef ist_create
#undef ist_destroy
#undef ist_reset
#undef ist_feed_pointer
#undef ist_feed_click
#undef ist_feed_key
#undef ist_feed_scroll
#undef ist_feed_input
#undef ist_feed_button
#undef ist_feed_axis
#undef ist_feed_discrete
#undef ist_feed_challenge
#undef ist_feed_key_exact
#undef ist_feed_click_exact
#undef ist_stream_hash
#undef ist_set_max_mode
#undef ist_debug_report
#undef ist_evaluate
#undef ist_signatures
#undef ist_abi_version
#undef ist_version

// Definición C++ del handle opaco declarado en la cabecera común.
struct ist_handle {
  explicit ist_handle(const isthatanai::Config& config) : detector(config) {}

  isthatanai::Detector detector;
  // Últimas firmas evaluadas, en orden de riesgo descendente.
  std::vector<ist_signature> signatures;
  std::string debugBuffer;
};

namespace {

constexpr const char kUnknownSignatureId[] = "unknown";
constexpr const char kLibraryVersion[] = "0.1.0";

const char* staticSignatureId(const std::string& id) noexcept {
  for (int index = 0; index < 8; ++index) {
    if (std::strcmp(id.c_str(), isthatanai::kSignatureIds[index]) == 0) {
      return isthatanai::kSignatureIds[index];
    }
  }
  return kUnknownSignatureId;
}

ist_verdict zeroVerdict() noexcept {
  ist_verdict verdict{};
  verdict.state = IST_STATE_MEASURING;
  verdict.signature = nullptr;
  return verdict;
}

void storeSignatures(ist_handle* handle, const isthatanai::Verdict& verdict) {
  handle->signatures.clear();
  handle->signatures.reserve(verdict.signatures.size());
  for (const auto& item : verdict.signatures) {
    ist_signature signature{};
    signature.id = staticSignatureId(item.id);
    signature.risk = item.risk;
    signature.confidence = item.confidence;
    handle->signatures.push_back(signature);
  }
}

}  // namespace

extern "C" {

ist_handle* ist_create(const ist_config* config) noexcept {
  try {
    isthatanai::Config cfg;
    if (config != nullptr) {
      cfg.maxAgeMs = config->max_age_ms;
      // En la ABI C, 0 significa "usar el valor por defecto" (3).
      cfg.confirmations = config->confirmations == 0
                              ? static_cast<double>(isthatanai::kDefaultConfirmations)
                              : static_cast<double>(config->confirmations);
      cfg.decisiveSignatures = config->decisive_signatures != 0;
    }
    return new ist_handle(cfg);
  } catch (...) {
    return nullptr;
  }
}

void ist_destroy(ist_handle* handle) noexcept {
  try {
    delete handle;
  } catch (...) {
    // delete no debe lanzar; se mantiene la frontera libre de excepciones.
  }
}

void ist_reset(ist_handle* handle) noexcept {
  if (handle == nullptr) return;
  handle->detector.reset();
  handle->signatures.clear();
}

int32_t ist_feed_pointer(ist_handle* handle, double x, double y, double t,
                         int32_t kind, int32_t pointer_type,
                         int32_t trusted) noexcept {
  if (handle == nullptr) return IST_INVALID_HANDLE;
  try {
    const bool accepted = handle->detector.feedPointer(
        x, y, t, static_cast<int>(kind), static_cast<int>(pointer_type),
        static_cast<int>(trusted));
    return accepted ? IST_OK : IST_REJECTED;
  } catch (...) {
    return IST_REJECTED;
  }
}

int32_t ist_feed_click(ist_handle* handle, double x, double y, double t,
                       int32_t kind, int32_t button, int32_t trusted) noexcept {
  if (handle == nullptr) return IST_INVALID_HANDLE;
  try {
    const bool accepted = handle->detector.feedClick(
        x, y, t, static_cast<int>(kind), static_cast<int>(button),
        static_cast<int>(trusted));
    return accepted ? IST_OK : IST_REJECTED;
  } catch (...) {
    return IST_REJECTED;
  }
}

int32_t ist_feed_key(ist_handle* handle, double t, int32_t kind,
                     int32_t category, int32_t trusted) noexcept {
  if (handle == nullptr) return IST_INVALID_HANDLE;
  try {
    const bool accepted = handle->detector.feedKey(
        t, static_cast<int>(kind), static_cast<int>(category),
        static_cast<int>(trusted));
    return accepted ? IST_OK : IST_REJECTED;
  } catch (...) {
    return IST_REJECTED;
  }
}

int32_t ist_feed_scroll(ist_handle* handle, double dx, double dy, double t,
                        int32_t trusted, int32_t source) noexcept {
  if (handle == nullptr) return IST_INVALID_HANDLE;
  try {
    const bool accepted = handle->detector.feedScroll(
        dx, dy, t, static_cast<int>(trusted), static_cast<int>(source));
    return accepted ? IST_OK : IST_REJECTED;
  } catch (...) {
    return IST_REJECTED;
  }
}

int32_t ist_feed_input(ist_handle* handle, double t, int32_t input_type,
                       int32_t trusted) noexcept {
  if (handle == nullptr) return IST_INVALID_HANDLE;
  try {
    const bool accepted = handle->detector.feedInput(
        t, static_cast<int>(input_type), static_cast<int>(trusted));
    return accepted ? IST_OK : IST_REJECTED;
  } catch (...) {
    return IST_REJECTED;
  }
}

int32_t ist_feed_button(ist_handle* handle, double t, int32_t kind,
                        int32_t button, int32_t trusted) noexcept {
  if (handle == nullptr) return IST_INVALID_HANDLE;
  try {
    const bool accepted = handle->detector.feedButton(
        t, static_cast<int>(kind), static_cast<int>(button),
        static_cast<int>(trusted));
    return accepted ? IST_OK : IST_REJECTED;
  } catch (...) {
    return IST_REJECTED;
  }
}

int32_t ist_feed_axis(ist_handle* handle, double t, int32_t axis, double value,
                      int32_t trusted) noexcept {
  if (handle == nullptr) return IST_INVALID_HANDLE;
  try {
    const bool accepted = handle->detector.feedAxis(
        t, static_cast<int>(axis), value, static_cast<int>(trusted));
    return accepted ? IST_OK : IST_REJECTED;
  } catch (...) {
    return IST_REJECTED;
  }
}

int32_t ist_feed_discrete(ist_handle* handle, double t, int32_t category,
                          int32_t trusted) noexcept {
  if (handle == nullptr) return IST_INVALID_HANDLE;
  try {
    const bool accepted = handle->detector.feedDiscrete(
        t, static_cast<int>(category), static_cast<int>(trusted));
    return accepted ? IST_OK : IST_REJECTED;
  } catch (...) {
    return IST_REJECTED;
  }
}
int32_t ist_feed_challenge(ist_handle* handle, double t, int32_t category,
                           int32_t trusted) noexcept {
  if (handle == nullptr) return IST_INVALID_HANDLE;
  try {
    const bool accepted = handle->detector.feedChallenge(
        t, static_cast<int>(category), static_cast<int>(trusted));
    return accepted ? IST_OK : IST_REJECTED;
  } catch (...) {
    return IST_REJECTED;
  }
}

int32_t ist_feed_key_exact(ist_handle* handle, double t, int32_t kind,
                           int32_t key_id, int32_t category, int32_t trusted,
                           int32_t sensitive) noexcept {
  if (handle == nullptr) return IST_INVALID_HANDLE;
  try {
    const bool accepted = handle->detector.feedKeyExact(
        t, static_cast<int>(kind), static_cast<int>(key_id),
        static_cast<int>(category), static_cast<int>(trusted), sensitive != 0);
    return accepted ? IST_OK : IST_REJECTED;
  } catch (...) {
    return IST_REJECTED;
  }
}

int32_t ist_feed_click_exact(ist_handle* handle, double x, double y, double t,
                             int32_t kind, int32_t button, int32_t trusted,
                             int32_t sensitive) noexcept {
  if (handle == nullptr) return IST_INVALID_HANDLE;
  try {
    const bool accepted = handle->detector.feedClickExact(
        x, y, t, static_cast<int>(kind), static_cast<int>(button),
        static_cast<int>(trusted), sensitive != 0);
    return accepted ? IST_OK : IST_REJECTED;
  } catch (...) {
    return IST_REJECTED;
  }
}

uint64_t ist_stream_hash(ist_handle* handle) noexcept {
  if (handle == nullptr) return 0;
  return handle->detector.streamHash();
}

int32_t ist_set_max_mode(ist_handle* handle, int32_t enabled,
                         int32_t acknowledge) noexcept {
  if (handle == nullptr) return 0;
  try {
    return handle->detector.setMaxMode(enabled != 0, acknowledge != 0) ? 1 : 0;
  } catch (...) {
    return 0;
  }
}

int32_t ist_debug_report(ist_handle* handle, char* out, int32_t capacity) noexcept {
  if (handle == nullptr) return -1;
  try {
    handle->debugBuffer = handle->detector.debugReport();
    const std::int32_t needed = static_cast<std::int32_t>(handle->debugBuffer.size());
    if (out != nullptr && capacity > 0) {
      const std::size_t copied = std::min<std::size_t>(
          static_cast<std::size_t>(needed), static_cast<std::size_t>(capacity - 1));
      handle->debugBuffer.copy(out, copied);
      out[copied] = '\0';
    }
    return needed;
  } catch (...) {
    return -1;
  }
}
ist_verdict ist_evaluate(ist_handle* handle, double now) noexcept {
  if (handle == nullptr) return zeroVerdict();
  try {
    const isthatanai::Verdict verdict =
        handle->detector.evaluate(std::optional<double>(now));
    storeSignatures(handle, verdict);
    ist_verdict out{};
    out.state = static_cast<int32_t>(verdict.state);
    out.score = verdict.score;
    out.confidence = verdict.confidence;
    out.span_ms = verdict.spanMs;
    out.signature = nullptr;
    out.signature_risk = 0.0;
    out.signature_count =
        static_cast<int32_t>(handle->signatures.size());
    out.rejected = verdict.rejected;
    if (!handle->signatures.empty()) {
      out.signature = handle->signatures.front().id;
      out.signature_risk = handle->signatures.front().risk;
    }
    return out;
  } catch (...) {
    return zeroVerdict();
  }
}

int32_t ist_signatures(ist_handle* handle, ist_signature* out,
                       int32_t capacity) noexcept {
  if (handle == nullptr) return -1;
  const int32_t total = static_cast<int32_t>(handle->signatures.size());
  if (out == nullptr || capacity <= 0) return total;
  const int32_t count = std::min(total, capacity);
  for (int32_t index = 0; index < count; ++index) {
    out[index] = handle->signatures[static_cast<std::size_t>(index)];
  }
  return total;
}

uint32_t ist_abi_version(void) noexcept { return ISTHATANAI_ABI_VERSION; }

const char* ist_version(void) noexcept { return kLibraryVersion; }

}  // extern "C"
