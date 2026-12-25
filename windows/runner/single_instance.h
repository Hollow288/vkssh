#ifndef RUNNER_SINGLE_INSTANCE_H_
#define RUNNER_SINGLE_INSTANCE_H_

#include <windows.h>

// Unique Win32 class name for vkssh's top-level window so a duplicate launch
// can reliably locate the primary instance without colliding with other
// Flutter apps or depending on the window title.
inline constexpr wchar_t kMainWindowClassName[] = L"VKSSH_MAIN_WINDOW";

// LRESULT codes returned by the primary window for ActivateInstanceMessage().
inline constexpr LRESULT kActivateHandled = 1;
inline constexpr LRESULT kActivateDeferred = 2;

// Returns the registered window message used to ask an existing vkssh instance
// to restore and focus its window.
UINT ActivateInstanceMessage();

// Allows ActivateInstanceMessage() across UIPI so a normal-privilege relaunch
// can still activate an elevated primary instance.
void AllowActivateMessageForWindow(HWND hwnd);

// Restores (if minimized) or shows (if hidden) |hwnd| and brings it or its
// active modal popup to the foreground, preserving maximized state.
void BringWindowToForeground(HWND hwnd);

// Holds the per-session named mutex that enforces a single running vkssh
// window. When another instance is already running, AcquireOrActivateExisting()
// activates that instance's window and returns false.
class SingleInstanceGuard {
 public:
  SingleInstanceGuard() = default;
  ~SingleInstanceGuard();

  SingleInstanceGuard(const SingleInstanceGuard&) = delete;
  SingleInstanceGuard& operator=(const SingleInstanceGuard&) = delete;

  bool AcquireOrActivateExisting();
  void Release();

 private:
  HANDLE mutex_ = nullptr;
};

#endif  // RUNNER_SINGLE_INSTANCE_H_
