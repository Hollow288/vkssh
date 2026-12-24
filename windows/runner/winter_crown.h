#ifndef RUNNER_WINTER_CROWN_H_
#define RUNNER_WINTER_CROWN_H_

#include <windows.h>

#include <cstdint>
#include <string>
#include <vector>

struct WinterCrownConfig {
  bool enabled = false;
  bool snowfall = true;
  bool snowdrift = true;
  bool dark = true;
  int intensity = 1;  // 0 = light, 1 = normal, 2 = heavy

  bool Active() const { return enabled && (snowfall || snowdrift); }
};

// Owned Win32 layered companion window floating transparently right above the
// top edge of the main vkssh window. Renders anti-aliased falling snowflakes
// and upward-piling snowdrift onto the window's outer top edge with zero
// Flutter GPU overhead and full click-through passthrough.
class WinterCrown {
 public:
  explicit WinterCrown(HWND owner);
  ~WinterCrown();

  void UpdateConfig(const WinterCrownConfig& config);
  void SyncBounds();
  void Destroy();

 private:
  struct Flake {
    float x;
    float y;
    float radius;
    float vy;
    float drift_amp;
    float drift_freq;
    float phase;
    float depth;
    float alpha;
    float spin;
    float spin_speed;
    bool crystal;
  };

  struct Impact {
    float x;
    float y;
    float radius;
    float age;
  };

  struct Glint {
    float x_frac;
    float y_frac;
    float phase;
    float size;
  };

  static LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wp,
                                  LPARAM lp) noexcept;
  static const wchar_t* EnsureWindowClass();

  bool EnsureWindow();
  void EnsureSurface(int width, int height);
  void ReleaseSurface();
  void RebuildProfiles();
  void SyncFlakeCount();
  Flake SpawnFlake(bool random_y);
  float DriftHeightAt(float x) const;
  void AddDeposit(float x, float amount);
  void RelaxDeposit(float dt);
  void StepAnimation();
  void RenderAndPresent();
  void UpdateTimerState();
  void HideCrown();

  float NextRand();
  float RandRange(float lo, float hi);

  HWND owner_ = nullptr;
  HWND hwnd_ = nullptr;
  HDC mem_dc_ = nullptr;
  HBITMAP dib_ = nullptr;
  HGDIOBJ old_bmp_ = nullptr;
  uint32_t* pixels_ = nullptr;

  int surface_w_ = 0;
  int surface_h_ = 0;
  int pos_x_ = 0;
  int pos_y_ = 0;
  UINT dpi_ = 96;
  bool visible_ = false;
  bool timer_active_ = false;

  WinterCrownConfig config_{};
  uint32_t rng_state_ = 0x20261224u;
  uint64_t last_tick_ms_ = 0;
  float sim_time_ = 0.0f;
  bool profile_dirty_ = true;

  std::vector<float> base_profile_;
  std::vector<float> back_profile_;
  std::vector<float> deposit_;
  std::vector<Flake> flakes_;
  std::vector<Impact> impacts_;
  std::vector<Glint> glints_;
};

#endif  // RUNNER_WINTER_CROWN_H_
