#include "winter_crown.h"

#include <dwmapi.h>
#include <flutter_windows.h>

#include <algorithm>
#include <cmath>
#include <cstring>

namespace {

constexpr const wchar_t kCrownClassName[] = L"VKSSH_WINTER_CROWN_WINDOW";
constexpr UINT_PTR kAnimTimerId = 0x5749;
constexpr UINT kAnimIntervalMs = 33;  // ~30 FPS, ~0.15 ms CPU per frame
constexpr float kPi = 3.14159265358979323846f;
constexpr float kImpactLifetime = 0.34f;

inline float Clamp01(float v) { return v < 0.0f ? 0.0f : (v > 1.0f ? 1.0f : v); }

inline float SmoothStep(float e0, float e1, float x) {
  if (e1 <= e0) return x >= e1 ? 1.0f : 0.0f;
  const float t = Clamp01((x - e0) / (e1 - e0));
  return t * t * (3.0f - 2.0f * t);
}

inline float Hash1D(int n, int seed) {
  uint32_t x = static_cast<uint32_t>(n) * 374761393u +
               static_cast<uint32_t>(seed) * 668265263u;
  x = (x ^ (x >> 13)) * 1274126177u;
  x = x ^ (x >> 16);
  return static_cast<float>(x & 0x7fffffffu) / static_cast<float>(0x7fffffffu);
}

inline float ValueNoise1D(float x, int seed) {
  const int i = static_cast<int>(std::floor(x));
  const float f = x - static_cast<float>(i);
  const float u = f * f * (3.0f - 2.0f * f);
  const float a = Hash1D(i, seed);
  const float b = Hash1D(i + 1, seed);
  return a + (b - a) * u;
}

// Alpha-over blend into a premultiplied BGRA32 pixel.
inline void BlendPremul(uint32_t& dst, float sr, float sg, float sb, float sa) {
  if (sa <= 0.001f) return;
  sa = Clamp01(sa);
  const float inv_a = 1.0f - sa;
  const float db = static_cast<float>(dst & 0xFFu) * (1.0f / 255.0f);
  const float dg = static_cast<float>((dst >> 8) & 0xFFu) * (1.0f / 255.0f);
  const float dr = static_cast<float>((dst >> 16) & 0xFFu) * (1.0f / 255.0f);
  const float da = static_cast<float>((dst >> 24) & 0xFFu) * (1.0f / 255.0f);

  const float out_a = Clamp01(sa + da * inv_a);
  const float out_r = std::min(out_a, std::max(0.0f, sr * sa + dr * inv_a));
  const float out_g = std::min(out_a, std::max(0.0f, sg * sa + dg * inv_a));
  const float out_b = std::min(out_a, std::max(0.0f, sb * sa + db * inv_a));

  const uint32_t ia = static_cast<uint32_t>(out_a * 255.0f + 0.5f);
  const uint32_t ir = static_cast<uint32_t>(out_r * 255.0f + 0.5f);
  const uint32_t ig = static_cast<uint32_t>(out_g * 255.0f + 0.5f);
  const uint32_t ib = static_cast<uint32_t>(out_b * 255.0f + 0.5f);
  dst = (ia << 24) | (ir << 16) | (ig << 8) | ib;
}

inline float IntensityScale(int intensity) {
  if (intensity <= 0) return 0.72f;
  if (intensity >= 2) return 1.26f;
  return 1.0f;
}

inline void DrawSoftDisc(uint32_t* pixels, int w, int h, float cx, float cy,
                         float radius, float r, float g, float b, float alpha,
                         float softness) {
  if (alpha <= 0.004f || radius <= 0.25f) return;
  const float outer = radius + softness;
  const int x0 = std::max(0, static_cast<int>(std::floor(cx - outer)));
  const int x1 = std::min(w - 1, static_cast<int>(std::ceil(cx + outer)));
  const int y0 = std::max(0, static_cast<int>(std::floor(cy - outer)));
  const int y1 = std::min(h - 1, static_cast<int>(std::ceil(cy + outer)));
  for (int y = y0; y <= y1; ++y) {
    const float dy = (static_cast<float>(y) + 0.5f) - cy;
    uint32_t* row = pixels + y * w;
    for (int x = x0; x <= x1; ++x) {
      const float dx = (static_cast<float>(x) + 0.5f) - cx;
      const float d = std::sqrt(dx * dx + dy * dy);
      if (d >= outer) continue;
      float cov = 1.0f;
      if (d > radius) {
        cov = 1.0f - SmoothStep(radius, outer, d);
      }
      BlendPremul(row[x], r, g, b, alpha * cov);
    }
  }
}

inline void DrawThinLine(uint32_t* pixels, int w, int h, float x0, float y0,
                         float x1, float y1, float half_w, float r, float g,
                         float b, float alpha) {
  if (alpha <= 0.004f) return;
  const float pad = half_w + 1.0f;
  const int min_x = std::max(0, static_cast<int>(std::floor(std::min(x0, x1) - pad)));
  const int max_x = std::min(w - 1, static_cast<int>(std::ceil(std::max(x0, x1) + pad)));
  const int min_y = std::max(0, static_cast<int>(std::floor(std::min(y0, y1) - pad)));
  const int max_y = std::min(h - 1, static_cast<int>(std::ceil(std::max(y0, y1) + pad)));
  const float vx = x1 - x0;
  const float vy = y1 - y0;
  const float len2 = vx * vx + vy * vy;
  if (len2 < 1e-4f) return;
  const float inv_len2 = 1.0f / len2;

  for (int y = min_y; y <= max_y; ++y) {
    const float py = static_cast<float>(y) + 0.5f;
    uint32_t* row = pixels + y * w;
    for (int x = min_x; x <= max_x; ++x) {
      const float px = static_cast<float>(x) + 0.5f;
      const float t = Clamp01(((px - x0) * vx + (py - y0) * vy) * inv_len2);
      const float proj_x = x0 + t * vx;
      const float proj_y = y0 + t * vy;
      const float dist = std::hypot(px - proj_x, py - proj_y);
      if (dist >= pad) continue;
      const float cov = 1.0f - SmoothStep(half_w * 0.4f, pad, dist);
      BlendPremul(row[x], r, g, b, alpha * cov);
    }
  }
}

}  // namespace

WinterCrown::WinterCrown(HWND owner) : owner_(owner) {}

WinterCrown::~WinterCrown() { Destroy(); }

const wchar_t* WinterCrown::EnsureWindowClass() {
  static bool registered = false;
  if (!registered) {
    WNDCLASSEXW wc{};
    wc.cbSize = sizeof(wc);
    wc.lpfnWndProc = WinterCrown::WndProc;
    wc.hInstance = GetModuleHandleW(nullptr);
    wc.lpszClassName = kCrownClassName;
    if (RegisterClassExW(&wc) || GetLastError() == ERROR_CLASS_ALREADY_EXISTS) {
      registered = true;
    }
  }
  return kCrownClassName;
}

LRESULT CALLBACK WinterCrown::WndProc(HWND hwnd, UINT msg, WPARAM wp,
                                      LPARAM lp) noexcept {
  if (msg == WM_NCCREATE) {
    auto* cs = reinterpret_cast<CREATESTRUCTW*>(lp);
    SetWindowLongPtrW(hwnd, GWLP_USERDATA,
                      reinterpret_cast<LONG_PTR>(cs->lpCreateParams));
    return DefWindowProcW(hwnd, msg, wp, lp);
  }
  auto* self =
      reinterpret_cast<WinterCrown*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
  switch (msg) {
    case WM_NCHITTEST:
      return HTTRANSPARENT;
    case WM_MOUSEACTIVATE:
      return MA_NOACTIVATE;
    case WM_ERASEBKGND:
      return 1;
    case WM_TIMER:
      if (self && wp == kAnimTimerId) {
        self->StepAnimation();
        return 0;
      }
      break;
    case WM_NCDESTROY:
      if (self) {
        self->hwnd_ = nullptr;
        self->timer_active_ = false;
        self->visible_ = false;
      }
      break;
  }
  return DefWindowProcW(hwnd, msg, wp, lp);
}

bool WinterCrown::EnsureWindow() {
  if (hwnd_ && IsWindow(hwnd_)) return true;
  if (!owner_ || !IsWindow(owner_)) return false;
  const wchar_t* cls = EnsureWindowClass();
  hwnd_ = CreateWindowExW(
      WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
      cls, L"", WS_POPUP, 0, 0, 1, 1, owner_, nullptr,
      GetModuleHandleW(nullptr), this);
  return hwnd_ != nullptr;
}

void WinterCrown::EnsureSurface(int width, int height) {
  if (width <= 0 || height <= 0) return;
  if (width == surface_w_ && height == surface_h_ && mem_dc_ && dib_ && pixels_) {
    return;
  }
  ReleaseSurface();

  HDC screen_dc = GetDC(nullptr);
  mem_dc_ = CreateCompatibleDC(screen_dc);
  ReleaseDC(nullptr, screen_dc);
  if (!mem_dc_) return;

  BITMAPINFO bmi{};
  bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bmi.bmiHeader.biWidth = width;
  bmi.bmiHeader.biHeight = -height;  // Top-down DIB
  bmi.bmiHeader.biPlanes = 1;
  bmi.bmiHeader.biBitCount = 32;
  bmi.bmiHeader.biCompression = BI_RGB;

  void* bits = nullptr;
  dib_ = CreateDIBSection(mem_dc_, &bmi, DIB_RGB_COLORS, &bits, nullptr, 0);
  if (!dib_ || !bits) {
    ReleaseSurface();
    return;
  }
  old_bmp_ = SelectObject(mem_dc_, dib_);
  pixels_ = static_cast<uint32_t*>(bits);
  surface_w_ = width;
  surface_h_ = height;
  profile_dirty_ = true;
}

void WinterCrown::ReleaseSurface() {
  if (mem_dc_) {
    if (old_bmp_) {
      SelectObject(mem_dc_, old_bmp_);
      old_bmp_ = nullptr;
    }
    DeleteDC(mem_dc_);
    mem_dc_ = nullptr;
  }
  if (dib_) {
    DeleteObject(dib_);
    dib_ = nullptr;
  }
  pixels_ = nullptr;
  surface_w_ = 0;
  surface_h_ = 0;
}

void WinterCrown::Destroy() {
  if (hwnd_ && IsWindow(hwnd_)) {
    if (timer_active_) {
      KillTimer(hwnd_, kAnimTimerId);
      timer_active_ = false;
    }
    DestroyWindow(hwnd_);
  }
  hwnd_ = nullptr;
  visible_ = false;
  ReleaseSurface();
}

void WinterCrown::HideCrown() {
  if (hwnd_ && IsWindow(hwnd_)) {
    if (timer_active_) {
      KillTimer(hwnd_, kAnimTimerId);
      timer_active_ = false;
    }
    if (visible_) {
      ShowWindow(hwnd_, SW_HIDE);
      visible_ = false;
    }
  }
}

void WinterCrown::UpdateConfig(const WinterCrownConfig& config) {
  const bool intensity_changed = config_.intensity != config.intensity;
  const bool mode_changed = config_.snowfall != config.snowfall ||
                            config_.snowdrift != config.snowdrift ||
                            config_.dark != config.dark;
  config_ = config;
  if (!config_.Active()) {
    HideCrown();
    return;
  }
  if (intensity_changed) {
    profile_dirty_ = true;
  }
  SyncBounds();
  if (visible_ && (intensity_changed || mode_changed)) {
    if (profile_dirty_) {
      RebuildProfiles();
    }
    SyncFlakeCount();
    RenderAndPresent();
  }
  UpdateTimerState();
}

void WinterCrown::SyncBounds() {
  if (!config_.Active() || !owner_ || !IsWindow(owner_)) {
    HideCrown();
    return;
  }
  if (!IsWindowVisible(owner_) || IsIconic(owner_) || IsZoomed(owner_)) {
    HideCrown();
    return;
  }

  RECT r{};
  if (FAILED(DwmGetWindowAttribute(owner_, DWMWA_EXTENDED_FRAME_BOUNDS, &r,
                                   sizeof(r)))) {
    if (!GetWindowRect(owner_, &r)) {
      HideCrown();
      return;
    }
  }
  const int width = r.right - r.left;
  if (width < 40) {
    HideCrown();
    return;
  }

  const UINT new_dpi = FlutterDesktopGetDpiForHWND(owner_);
  const float scale = static_cast<float>(new_dpi) / 96.0f;
  const int height = std::max(28, static_cast<int>(std::round(58.0f * scale)));
  const bool dpi_changed = new_dpi != dpi_;
  dpi_ = new_dpi;
  if (dpi_changed) profile_dirty_ = true;

  if (!EnsureWindow()) return;

  const int target_x = r.left;
  // Overlap 1 physical pixel into the top window edge so there is never a gap.
  const int target_y = r.top - height + 1;
  const bool size_changed = (width != surface_w_ || height != surface_h_);
  const bool pos_changed = (target_x != pos_x_ || target_y != pos_y_);
  pos_x_ = target_x;
  pos_y_ = target_y;

  if (size_changed) {
    EnsureSurface(width, height);
    if (!pixels_) return;
    RebuildProfiles();
    SyncFlakeCount();
    RenderAndPresent();
  } else if (profile_dirty_) {
    RebuildProfiles();
    SyncFlakeCount();
    RenderAndPresent();
  } else if (pos_changed && visible_) {
    SetWindowPos(hwnd_, nullptr, pos_x_, pos_y_, surface_w_, surface_h_,
                 SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOSIZE | SWP_NOSENDCHANGING);
  }

  if (!visible_) {
    RenderAndPresent();
    ShowWindow(hwnd_, SW_SHOWNOACTIVATE);
    visible_ = true;
  }
  UpdateTimerState();
}

void WinterCrown::UpdateTimerState() {
  const bool want_timer = visible_ && config_.Active() && config_.snowfall;
  if (!hwnd_ || !IsWindow(hwnd_)) {
    timer_active_ = false;
    return;
  }
  if (want_timer && !timer_active_) {
    last_tick_ms_ = GetTickCount64();
    SetTimer(hwnd_, kAnimTimerId, kAnimIntervalMs, nullptr);
    timer_active_ = true;
  } else if (!want_timer && timer_active_) {
    KillTimer(hwnd_, kAnimTimerId);
    timer_active_ = false;
  }
}

float WinterCrown::NextRand() {
  rng_state_ = (rng_state_ * 1103515245u + 12345u) & 0x7fffffffu;
  if (rng_state_ == 0) rng_state_ = 0x51a7f3u;
  return static_cast<float>(rng_state_) / static_cast<float>(0x7fffffffu);
}

float WinterCrown::RandRange(float lo, float hi) {
  return lo + (hi - lo) * NextRand();
}

void WinterCrown::RebuildProfiles() {
  profile_dirty_ = false;
  if (surface_w_ <= 0 || surface_h_ <= 0) return;

  const float scale = static_cast<float>(dpi_) / 96.0f;
  const float iscale = IntensityScale(config_.intensity);
  const float log_w = static_cast<float>(surface_w_) / scale;
  const int bins = std::clamp(static_cast<int>(std::round(log_w / 5.0f)), 72, 360);

  std::vector<float> prev_deposit = deposit_;
  base_profile_.assign(static_cast<size_t>(bins), 0.0f);
  back_profile_.assign(static_cast<size_t>(bins), 0.0f);
  deposit_.assign(static_cast<size_t>(bins), 0.0f);

  // Height in physical pixels (upward from the bottom of the crown window).
  const float min_h = 4.2f * iscale * scale;
  const float span_h = 6.6f * iscale * scale;

  for (int i = 0; i < bins; ++i) {
    const float t = static_cast<float>(i) / static_cast<float>(bins - 1);
    const float lx = t * log_w;  // Logical X coordinate

    // Taper gracefully around Windows 11's rounded top corners (just like Antigravity).
    const float edge_dist = std::min(lx, log_w - lx);
    const float taper = SmoothStep(5.0f, 24.0f, edge_dist);

    const float n =
        0.25f * ValueNoise1D(lx / 185.0f, 17) +
        0.28f * ValueNoise1D(lx / 74.0f, 53) +
        0.24f * ValueNoise1D(lx / 29.0f, 109) +
        0.14f * ValueNoise1D(lx / 13.0f, 211) +
        0.09f * ValueNoise1D(lx / 6.2f, 347);

    const float n_back =
        0.32f * ValueNoise1D((lx + 59.0f) / 158.0f, 79) +
        0.32f * ValueNoise1D((lx + 27.0f) / 60.0f, 163) +
        0.22f * ValueNoise1D((lx + 11.0f) / 23.0f, 271) +
        0.14f * ValueNoise1D((lx + 4.0f) / 10.5f, 419);

    base_profile_[static_cast<size_t>(i)] = (min_h + span_h * n) * taper;
    back_profile_[static_cast<size_t>(i)] =
        (min_h * 0.96f + (span_h + 2.3f * iscale * scale) * n_back) * taper;

    if (!prev_deposit.empty()) {
      const int src_i = std::clamp(
          static_cast<int>(std::round(t * static_cast<float>(prev_deposit.size() - 1))),
          0, static_cast<int>(prev_deposit.size() - 1));
      deposit_[static_cast<size_t>(i)] =
          std::min(prev_deposit[static_cast<size_t>(src_i)], 3.2f * iscale * scale) * taper;
    } else {
      deposit_[static_cast<size_t>(i)] =
          0.6f * iscale * scale * ValueNoise1D(lx / 46.0f, 521) * taper;
    }
  }

  glints_.clear();
  uint32_t saved_rng = rng_state_;
  rng_state_ = 0x88317u;
  const int glint_count = std::clamp(static_cast<int>(std::round(log_w / 56.0f)), 10, 28);
  glints_.reserve(static_cast<size_t>(glint_count));
  for (int i = 0; i < glint_count; ++i) {
    glints_.push_back(Glint{
        RandRange(0.03f, 0.97f),
        RandRange(0.22f, 0.68f),
        RandRange(0.0f, kPi * 2.0f),
        RandRange(0.8f, 1.35f),
    });
  }
  rng_state_ = saved_rng;
}

void WinterCrown::SyncFlakeCount() {
  if (surface_w_ <= 0 || surface_h_ <= 0) return;
  const float scale = static_cast<float>(dpi_) / 96.0f;
  const float log_w = static_cast<float>(surface_w_) / scale;
  const float w_factor = std::clamp(log_w / 1100.0f, 0.55f, 1.5f);
  int target = static_cast<int>(std::round(34.0f * w_factor));
  if (config_.intensity <= 0) {
    target = static_cast<int>(std::round(20.0f * w_factor));
  } else if (config_.intensity >= 2) {
    target = static_cast<int>(std::round(54.0f * w_factor));
  }
  target = std::clamp(target, 14, 80);

  if (static_cast<int>(flakes_.size()) > target) {
    flakes_.resize(static_cast<size_t>(target));
  }
  while (static_cast<int>(flakes_.size()) < target) {
    flakes_.push_back(SpawnFlake(true));
  }
}

WinterCrown::Flake WinterCrown::SpawnFlake(bool random_y) {
  const float scale = static_cast<float>(dpi_) / 96.0f;
  const float depth = NextRand();
  const float radius = (1.05f + depth * 1.75f) * scale;
  const float vy = (14.0f + depth * 22.0f) * scale;
  const float max_y = std::max(8.0f, static_cast<float>(surface_h_) - 8.0f * scale);
  const float y = random_y ? RandRange(0.0f, max_y) : RandRange(-6.0f * scale, 2.0f * scale);

  return Flake{
      RandRange(8.0f * scale, std::max(10.0f * scale, static_cast<float>(surface_w_) - 8.0f * scale)),
      y,
      radius,
      vy,
      RandRange(5.0f, 16.0f) * (0.55f + depth * 0.65f) * scale,
      RandRange(0.6f, 1.4f),
      RandRange(0.0f, kPi * 2.0f),
      depth,
      std::clamp(0.45f + depth * 0.48f, 0.38f, 0.94f),
      RandRange(0.0f, kPi * 2.0f),
      RandRange(-1.0f, 1.0f),
      depth > 0.80f,
  };
}

float WinterCrown::DriftHeightAt(float x) const {
  if (base_profile_.size() < 2 || surface_w_ <= 0) return 0.0f;
  const float pos =
      Clamp01(x / static_cast<float>(surface_w_)) *
      static_cast<float>(base_profile_.size() - 1);
  const size_t i0 = static_cast<size_t>(pos);
  const size_t i1 = std::min(i0 + 1, base_profile_.size() - 1);
  const float f = pos - static_cast<float>(i0);
  const float h0 = base_profile_[i0] + deposit_[i0];
  const float h1 = base_profile_[i1] + deposit_[i1];
  return h0 + (h1 - h0) * f;
}

void WinterCrown::AddDeposit(float x, float amount) {
  if (deposit_.size() < 4 || surface_w_ <= 0) return;
  const float scale = static_cast<float>(dpi_) / 96.0f;
  const float log_w = static_cast<float>(surface_w_) / scale;
  const float cap = 3.2f * IntensityScale(config_.intensity) * scale;
  const int bins = static_cast<int>(deposit_.size());
  const int center = static_cast<int>(
      std::round(Clamp01(x / static_cast<float>(surface_w_)) *
                 static_cast<float>(bins - 1)));
  static constexpr float kKernel[5] = {0.22f, 0.65f, 1.0f, 0.65f, 0.22f};
  for (int k = -2; k <= 2; ++k) {
    const int idx = center + k;
    if (idx <= 0 || idx >= bins - 1) continue;
    const float lx = (static_cast<float>(idx) / static_cast<float>(bins - 1)) * log_w;
    const float taper = SmoothStep(5.0f, 24.0f, std::min(lx, log_w - lx));
    deposit_[static_cast<size_t>(idx)] = std::min(
        cap, deposit_[static_cast<size_t>(idx)] + amount * kKernel[k + 2] * taper);
  }
}

void WinterCrown::RelaxDeposit(float dt) {
  const size_t n = deposit_.size();
  if (n < 4) return;
  const float smooth_rate = std::min(0.22f, dt * 0.95f);
  const float melt_rate = std::min(0.05f, dt * 0.035f);
  for (size_t i = 1; i + 1 < n; ++i) {
    const float avg = (deposit_[i - 1] + deposit_[i] * 2.0f + deposit_[i + 1]) * 0.25f;
    deposit_[i] = (deposit_[i] + (avg - deposit_[i]) * smooth_rate) * (1.0f - melt_rate);
  }
}

void WinterCrown::StepAnimation() {
  if (!visible_ || !pixels_ || surface_w_ <= 0 || surface_h_ <= 0) return;

  const uint64_t now = GetTickCount64();
  float dt = static_cast<float>(now - last_tick_ms_) * 0.001f;
  last_tick_ms_ = now;
  dt = std::clamp(dt, 0.001f, 0.05f);
  sim_time_ += dt;

  const float scale = static_cast<float>(dpi_) / 96.0f;
  const float w = static_cast<float>(surface_w_);
  const float h = static_cast<float>(surface_h_);

  for (size_t i = 0; i < flakes_.size(); ++i) {
    Flake& f = flakes_[i];
    const float sway = std::sin(sim_time_ * f.drift_freq + f.phase) * f.drift_amp;
    f.x += (sway + 4.0f * scale * (0.4f + f.depth * 0.6f)) * dt;
    f.y += f.vy * dt;
    f.spin += f.spin_speed * dt;

    if (f.x < 4.0f * scale) f.x += w - 8.0f * scale;
    if (f.x > w - 4.0f * scale) f.x -= w - 8.0f * scale;

    const float surface_y =
        h - (config_.snowdrift ? DriftHeightAt(f.x) * 0.92f : 0.0f);
    if (f.y >= surface_y) {
      if (config_.snowdrift) {
        AddDeposit(f.x, (0.28f + f.depth * 0.26f) * scale);
        if (impacts_.size() < 18) {
          impacts_.push_back(Impact{f.x, surface_y, f.radius * 1.4f, 0.0f});
        }
      }
      flakes_[i] = SpawnFlake(false);
    }
  }

  if (config_.snowdrift) {
    RelaxDeposit(dt);
  }

  for (size_t i = impacts_.size(); i > 0; --i) {
    impacts_[i - 1].age += dt;
    if (impacts_[i - 1].age >= kImpactLifetime) {
      impacts_.erase(impacts_.begin() + static_cast<ptrdiff_t>(i - 1));
    }
  }

  RenderAndPresent();
}

void WinterCrown::RenderAndPresent() {
  if (!hwnd_ || !mem_dc_ || !pixels_ || surface_w_ <= 0 || surface_h_ <= 0) {
    return;
  }

  const int w = surface_w_;
  const int h = surface_h_;
  const float scale = static_cast<float>(dpi_) / 96.0f;
  const bool dark = config_.dark;

  // Clear transparent background.
  std::memset(pixels_, 0, static_cast<size_t>(w) * static_cast<size_t>(h) * sizeof(uint32_t));

  // Theme-tuned Antigravity glacier/snow colors (normalized 0..1 RGB).
  const float snow_core_r = dark ? 0.95f : 0.98f;
  const float snow_core_g = dark ? 0.98f : 0.99f;
  const float snow_core_b = 1.00f;

  const float snow_mid_r = dark ? 0.80f : 0.84f;
  const float snow_mid_g = dark ? 0.89f : 0.92f;
  const float snow_mid_b = dark ? 0.99f : 0.99f;

  const float snow_base_r = dark ? 0.65f : 0.72f;
  const float snow_base_g = dark ? 0.81f : 0.84f;
  const float snow_base_b = dark ? 0.96f : 0.97f;

  const float rim_r = dark ? 0.56f : 0.49f;
  const float rim_g = dark ? 0.76f : 0.69f;
  const float rim_b = dark ? 0.96f : 0.90f;

  const float back_r = dark ? 0.50f : 0.65f;
  const float back_g = dark ? 0.71f : 0.80f;
  const float back_b = dark ? 0.92f : 0.95f;

  const float halo_r = dark ? 0.44f : 0.46f;
  const float halo_g = dark ? 0.69f : 0.67f;
  const float halo_b = dark ? 0.94f : 0.88f;

  // 1. Falling snowflakes in the transparent sky above the window.
  if (config_.snowfall) {
    const float flake_core_r = dark ? 0.90f : 0.56f;
    const float flake_core_g = dark ? 0.95f : 0.75f;
    const float flake_core_b = dark ? 1.00f : 0.94f;
    const float flake_halo_r = dark ? 0.56f : 0.66f;
    const float flake_halo_g = dark ? 0.78f : 0.82f;
    const float flake_halo_b = dark ? 0.98f : 0.97f;

    const float fade_top_span = 14.0f * scale;
    const float fade_side_span = 18.0f * scale;

    for (const Flake& f : flakes_) {
      if (f.y < -4.0f * scale || f.y > static_cast<float>(h)) continue;
      const float top_fade = SmoothStep(0.0f, fade_top_span, f.y);
      const float side_fade =
          SmoothStep(2.0f * scale, fade_side_span,
                     std::min(f.x, static_cast<float>(w) - f.x));
      const float a = f.alpha * top_fade * side_fade;
      if (a < 0.02f) continue;

      DrawSoftDisc(pixels_, w, h, f.x, f.y, f.radius * 0.95f,
                   flake_halo_r, flake_halo_g, flake_halo_b,
                   a * (dark ? 0.28f : 0.30f), f.radius * 1.15f);
      DrawSoftDisc(pixels_, w, h, f.x, f.y, f.radius * 0.78f,
                   flake_core_r, flake_core_g, flake_core_b,
                   a * (dark ? 0.92f : 0.86f), 0.75f * scale);
      if (dark) {
        DrawSoftDisc(pixels_, w, h, f.x, f.y, f.radius * 0.38f,
                     1.0f, 1.0f, 1.0f, a * 0.90f, 0.45f * scale);
      }
      if (f.crystal && f.radius >= 2.2f * scale) {
        const float arm = f.radius * 1.45f;
        for (int k = 0; k < 3; ++k) {
          const float theta = f.spin + static_cast<float>(k) * (kPi / 3.0f);
          const float dx = std::cos(theta) * arm;
          const float dy = std::sin(theta) * arm;
          DrawThinLine(pixels_, w, h, f.x - dx, f.y - dy, f.x + dx, f.y + dy,
                       0.38f * scale,
                       dark ? 1.0f : flake_core_r,
                       dark ? 1.0f : flake_core_g,
                       dark ? 1.0f : flake_core_b,
                       a * (dark ? 0.50f : 0.44f));
        }
      }
    }
  }

  // 2. Analytical anti-aliased upward-piling snowdrift resting right on top of the window.
  if (config_.snowdrift && base_profile_.size() >= 2) {
    const size_t bins = base_profile_.size();
    const float inv_w = static_cast<float>(bins - 1) / static_cast<float>(std::max(1, w - 1));
    const float rim_half = 1.15f * scale;
    const float glow_span = 2.8f * scale;
    const float hi_offset = 1.55f * scale;
    const float hi_half = 0.85f * scale;

    for (int x = 0; x < w; ++x) {
      const float pos = static_cast<float>(x) * inv_w;
      const size_t i0 = static_cast<size_t>(pos);
      const size_t i1 = std::min(i0 + 1, bins - 1);
      const float frac = pos - static_cast<float>(i0);

      const float hf = (base_profile_[i0] + deposit_[i0]) * (1.0f - frac) +
                       (base_profile_[i1] + deposit_[i1]) * frac;
      if (hf < 0.35f) continue;

      const float hb_raw = (back_profile_[i0] + deposit_[i0] * 0.72f) * (1.0f - frac) +
                           (back_profile_[i1] + deposit_[i1] * 0.72f) * frac;
      const float hb = std::max(hb_raw, hf + 1.0f * scale);

      const float y_front = static_cast<float>(h) - hf;
      const float y_back = static_cast<float>(h) - hb;
      const int y_start =
          std::max(0, static_cast<int>(std::floor(std::min(y_front, y_back) - glow_span - 1.0f)));

      for (int y = y_start; y < h; ++y) {
        const float py = static_cast<float>(y) + 0.5f;
        uint32_t& dst = pixels_[y * w + x];

        // Soft ambient upper ice glow just outside the snow contour.
        const float d_back = y_back - py;
        if (d_back > 0.0f && d_back < glow_span) {
          const float g_a = (1.0f - d_back / glow_span);
          BlendPremul(dst, halo_r, halo_g, halo_b,
                      g_a * g_a * (dark ? 0.18f : 0.20f));
        }

        // Secondary back snowbank ridge.
        const float cov_back = Clamp01(py - y_back + 0.5f);
        if (cov_back > 0.001f) {
          const float depth_b = Clamp01((py - y_back) / std::max(1.0f, hb));
          const float br = snow_mid_r + (back_r - snow_mid_r) * depth_b;
          const float bg = snow_mid_g + (back_g - snow_mid_g) * depth_b;
          const float bb = snow_mid_b + (back_b - snow_mid_b) * depth_b;
          BlendPremul(dst, br, bg, bb, cov_back * (dark ? 0.44f : 0.56f));
        }

        // Primary smooth powdery snowdrift body.
        const float cov_front = Clamp01(py - y_front + 0.5f);
        if (cov_front > 0.001f) {
          const float depth_f = Clamp01((py - y_front) / std::max(1.0f, hf));
          float sr, sg, sb;
          if (depth_f < 0.55f) {
            const float u = depth_f / 0.55f;
            sr = snow_core_r + (snow_mid_r - snow_core_r) * u;
            sg = snow_core_g + (snow_mid_g - snow_core_g) * u;
            sb = snow_core_b + (snow_mid_b - snow_core_b) * u;
          } else {
            const float u = (depth_f - 0.55f) / 0.45f;
            sr = snow_mid_r + (snow_base_r - snow_mid_r) * u;
            sg = snow_mid_g + (snow_base_g - snow_mid_g) * u;
            sb = snow_mid_b + (snow_base_b - snow_mid_b) * u;
          }
          // Subtle base anchor tint right where snow meets the top window border.
          const float base_shade = SmoothStep(static_cast<float>(h) - 2.2f * scale,
                                              static_cast<float>(h), py);
          sr *= (1.0f - 0.05f * base_shade);
          sg *= (1.0f - 0.04f * base_shade);
          BlendPremul(dst, sr, sg, sb, cov_front * (dark ? 0.95f : 0.98f));

          // Delicate white inner snow sheen right below the contour crest.
          const float d_hi = std::fabs(py - (y_front + hi_offset));
          if (d_hi < hi_half) {
            const float hi_cov = 1.0f - d_hi / hi_half;
            BlendPremul(dst, 1.0f, 1.0f, 1.0f,
                        hi_cov * cov_front * (dark ? 0.42f : 0.65f));
          }
        }

        // Signature Antigravity crisp icy-blue outer contour rim.
        const float d_rim = std::fabs(py - y_front);
        if (d_rim < rim_half) {
          const float rim_cov = 1.0f - d_rim / rim_half;
          BlendPremul(dst, rim_r, rim_g, rim_b,
                      rim_cov * (dark ? 0.72f : 0.88f));
        }
      }
    }

    // Subtle snow sparkle glints nestled inside the snow crest.
    for (const Glint& g : glints_) {
      const float gx = g.x_frac * static_cast<float>(w);
      const float gh = DriftHeightAt(gx);
      if (gh < 3.0f * scale) continue;
      const float gy = static_cast<float>(h) - gh * (1.0f - g.y_frac);
      const float twinkle = 0.45f + 0.55f * std::sin(sim_time_ * 1.6f + g.phase);
      DrawSoftDisc(pixels_, w, h, gx, gy, g.size * 0.6f * scale, 1.0f, 1.0f, 1.0f,
                   (dark ? 0.55f : 0.78f) * twinkle, 0.7f * scale);
    }

    // Soft landing shimmer puffs when flakes touch the snow ridge.
    for (const Impact& imp : impacts_) {
      const float t = Clamp01(imp.age / kImpactLifetime);
      const float alpha = (1.0f - t) * (1.0f - t) * (dark ? 0.48f : 0.56f);
      const float r = imp.radius * (0.65f + t * 1.2f);
      DrawSoftDisc(pixels_, w, h, imp.x, imp.y, r * 0.5f, 1.0f, 1.0f, 1.0f, alpha,
                   r * 0.85f);
    }
  }

  POINT dst_pt{pos_x_, pos_y_};
  SIZE win_size{w, h};
  POINT src_pt{0, 0};
  BLENDFUNCTION blend{};
  blend.BlendOp = AC_SRC_OVER;
  blend.BlendFlags = 0;
  blend.SourceConstantAlpha = 255;
  blend.AlphaFormat = AC_SRC_ALPHA;

  UpdateLayeredWindow(hwnd_, nullptr, &dst_pt, &win_size, mem_dc_, &src_pt, 0,
                      &blend, ULW_ALPHA);
}
