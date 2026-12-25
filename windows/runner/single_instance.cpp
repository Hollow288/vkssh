#include "single_instance.h"

#include <cstring>

namespace {

constexpr wchar_t kSingleInstanceMutexName[] =
    L"Local\\vkssh.single_instance.v1";
constexpr wchar_t kActivateInstanceMessageName[] =
    L"dev.vkssh.activate_instance.v1";

// Returns the active modal popup owned by |main_window|, or |main_window|
// itself. Skips non-interactive owned overlays such as WinterCrown.
HWND ResolveActivationTarget(HWND main_window) {
  if (!main_window || !::IsWindow(main_window)) {
    return nullptr;
  }
  HWND popup = ::GetLastActivePopup(main_window);
  if (popup && popup != main_window && ::IsWindow(popup) &&
      ::IsWindowVisible(popup) && ::IsWindowEnabled(popup)) {
    const LONG_PTR ex = ::GetWindowLongPtrW(popup, GWL_EXSTYLE);
    if ((ex & (WS_EX_NOACTIVATE | WS_EX_TRANSPARENT)) == 0) {
      return popup;
    }
  }
  return main_window;
}

void ActivateExistingWindow(HWND existing) {
  if (!existing || !::IsWindow(existing)) {
    return;
  }

  DWORD target_pid = 0;
  ::GetWindowThreadProcessId(existing, &target_pid);
  if (target_pid != 0) {
    ::AllowSetForegroundWindow(target_pid);
  } else {
    ::AllowSetForegroundWindow(ASFW_ANY);
  }

  const UINT activate_msg = ActivateInstanceMessage();
  DWORD_PTR handled = 0;
  const bool sent =
      activate_msg != 0 &&
      ::SendMessageTimeoutW(existing, activate_msg, 0, 0,
                            SMTO_ABORTIFHUNG | SMTO_NORMAL, 2000,
                            &handled) != 0;

  if (sent && handled == static_cast<DWORD_PTR>(kActivateDeferred)) {
    // Primary instance has not shown its first Flutter frame yet and will
    // bring itself to the foreground as soon as the first frame renders.
    return;
  }

  if (!sent || handled != static_cast<DWORD_PTR>(kActivateHandled)) {
    // Fallback if the existing window did not process the activation message.
    if (::IsIconic(existing)) {
      ::ShowWindowAsync(existing, SW_RESTORE);
    }
  }

  // If the primary instance is not yet foreground, use this newly launched
  // process's foreground activation right as a backup.
  HWND target = ResolveActivationTarget(existing);
  if (!target) {
    target = existing;
  }
  HWND fg = ::GetForegroundWindow();
  DWORD fg_pid = 0;
  if (fg != nullptr) {
    ::GetWindowThreadProcessId(fg, &fg_pid);
  }
  if (target_pid == 0 || fg_pid != target_pid) {
    ::BringWindowToTop(target);
    ::SetForegroundWindow(target);
  }
}

}  // namespace

UINT ActivateInstanceMessage() {
  static const UINT msg =
      ::RegisterWindowMessageW(kActivateInstanceMessageName);
  return msg;
}

void AllowActivateMessageForWindow(HWND hwnd) {
  if (!hwnd) {
    return;
  }
  const UINT msg = ActivateInstanceMessage();
  if (msg == 0) {
    return;
  }
  HMODULE user32 = ::GetModuleHandleW(L"user32.dll");
  if (!user32) {
    return;
  }
  using ChangeFilterFn = BOOL(WINAPI*)(HWND, UINT, DWORD, void*);
  FARPROC raw = ::GetProcAddress(user32, "ChangeWindowMessageFilterEx");
  if (!raw) {
    return;
  }
  ChangeFilterFn fn = nullptr;
  static_assert(sizeof(fn) == sizeof(raw), "Function pointer size mismatch");
  std::memcpy(&fn, &raw, sizeof(fn));
  constexpr DWORD kMsgFltAllow = 1;  // MSGFLT_ALLOW
  fn(hwnd, msg, kMsgFltAllow, nullptr);
}

void BringWindowToForeground(HWND hwnd) {
  if (!hwnd || !::IsWindow(hwnd)) {
    return;
  }
  if (::IsIconic(hwnd)) {
    ::ShowWindow(hwnd, SW_RESTORE);
  } else if (!::IsWindowVisible(hwnd)) {
    ::ShowWindow(hwnd, SW_SHOW);
  }
  HWND target = ResolveActivationTarget(hwnd);
  if (!target) {
    target = hwnd;
  }
  ::BringWindowToTop(target);
  ::SetForegroundWindow(target);
}

SingleInstanceGuard::~SingleInstanceGuard() { Release(); }

void SingleInstanceGuard::Release() {
  if (mutex_ != nullptr) {
    ::CloseHandle(mutex_);
    mutex_ = nullptr;
  }
}

bool SingleInstanceGuard::AcquireOrActivateExisting() {
  Release();

  constexpr int kMaxAcquireAttempts = 2;
  for (int attempt = 0; attempt < kMaxAcquireAttempts; ++attempt) {
    ::SetLastError(0);
    HANDLE handle = ::CreateMutexW(nullptr, FALSE, kSingleInstanceMutexName);
    const DWORD err = ::GetLastError();

    if (handle != nullptr && err != ERROR_ALREADY_EXISTS) {
      mutex_ = handle;
      return true;
    }

    // Another instance already owns the mutex (ERROR_ALREADY_EXISTS, or
    // ERROR_ACCESS_DENIED when the primary instance runs elevated). Close our
    // handle right away so we do not keep the kernel object alive if the
    // primary instance exits while we search for its window.
    if (handle != nullptr) {
      ::CloseHandle(handle);
    } else if (err != ERROR_ACCESS_DENIED) {
      // Unexpected kernel error: fail open instead of blocking launch.
      return true;
    }

    HWND existing = nullptr;
    bool mutex_disappeared = false;
    constexpr int kMaxFindAttempts = 40;  // Up to 2 seconds during startup.
    for (int i = 0; i < kMaxFindAttempts; ++i) {
      existing = ::FindWindowW(kMainWindowClassName, nullptr);
      if (existing != nullptr) {
        break;
      }
      HANDLE probe =
          ::OpenMutexW(SYNCHRONIZE, FALSE, kSingleInstanceMutexName);
      if (probe != nullptr) {
        ::CloseHandle(probe);
      } else if (::GetLastError() == ERROR_FILE_NOT_FOUND) {
        mutex_disappeared = true;
        break;
      }
      ::Sleep(50);
    }

    if (existing != nullptr) {
      ActivateExistingWindow(existing);
      return false;
    }

    if (mutex_disappeared) {
      continue;
    }

    return false;
  }

  return false;
}
