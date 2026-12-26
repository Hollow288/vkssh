#include "flutter_window.h"

#include <algorithm>
#include <optional>
#include <commdlg.h>
#include <shobjidl.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include "file_drag.h"
#include "launch_at_login.h"
#include "single_instance.h"
#include "utils.h"

#include "flutter/generated_plugin_registrant.h"

namespace {

std::wstring ToWide(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  int needed = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1, nullptr, 0);
  if (needed <= 1) return std::wstring();
  std::wstring out(static_cast<size_t>(needed - 1), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1, out.data(), needed);
  return out;
}

std::string ReadString(const flutter::EncodableMap& map, const char* key) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) return std::string();
  if (auto v = std::get_if<std::string>(&it->second)) return *v;
  return std::string();
}

int64_t ReadInt64(const flutter::EncodableMap& map, const char* key) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) return 0;
  if (auto v = std::get_if<int64_t>(&it->second)) return *v;
  if (auto v = std::get_if<int32_t>(&it->second)) {
    return static_cast<int64_t>(*v);
  }
  return 0;
}

bool ReadBool(const flutter::EncodableMap& map, const char* key) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) return false;
  if (auto v = std::get_if<bool>(&it->second)) return *v;
  return false;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "dev.vkssh/device",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    const auto& method = call.method_name();
    const HWND window = GetHandle();
    if (method == "dragWindow") {
      POINT cursor{};
      if (!GetCursorPos(&cursor)) {
        result->Success();
        return;
      }
      ReleaseCapture();
      PostMessage(window, WM_NCLBUTTONDOWN, HTCAPTION, MAKELPARAM(cursor.x, cursor.y));
      result->Success();
      return;
    }
    if (method == "startDragOut") {
      if (!call.arguments()) {
        result->Success(flutter::EncodableValue("cancelled"));
        return;
      }
      const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
      if (!args) {
        result->Success(flutter::EncodableValue("cancelled"));
        return;
      }
      const std::string kind = ReadString(*args, "kind");
      if (kind == "local") {
        std::vector<std::string> paths;
        auto it = args->find(flutter::EncodableValue("paths"));
        if (it != args->end()) {
          if (const auto* list =
                  std::get_if<flutter::EncodableList>(&it->second)) {
            for (const auto& item : *list) {
              if (const auto* s = std::get_if<std::string>(&item)) {
                paths.push_back(*s);
              }
            }
          }
        }
        result->Success(flutter::EncodableValue(StartLocalFileDrag(
            drop_hwnd_ ? drop_hwnd_ : window, paths, &self_dragging_)));
        return;
      }
      if (kind == "remote") {
        const uint64_t sid = static_cast<uint64_t>(ReadInt64(*args, "sid"));
        const uint64_t drag_id =
            static_cast<uint64_t>(ReadInt64(*args, "dragId"));
        std::vector<RemoteDragEntry> entries;
        auto it = args->find(flutter::EncodableValue("entries"));
        if (it != args->end()) {
          if (const auto* list =
                  std::get_if<flutter::EncodableList>(&it->second)) {
            for (const auto& item : *list) {
              const auto* entry_map =
                  std::get_if<flutter::EncodableMap>(&item);
              if (!entry_map) continue;
              RemoteDragEntry e;
              std::string rel = ReadString(*entry_map, "relPath");
              e.rel_path_win = ToWide(rel);
              std::replace(e.rel_path_win.begin(), e.rel_path_win.end(), L'/',
                           L'\\');
              e.remote_path_utf8 = ReadString(*entry_map, "remotePath");
              e.display_name_utf8 = rel;
              e.is_dir = ReadBool(*entry_map, "folder");
              e.size = static_cast<uint64_t>(ReadInt64(*entry_map, "size"));
              e.mtime = ReadInt64(*entry_map, "time");
              if (!e.rel_path_win.empty() && !e.remote_path_utf8.empty()) {
                entries.push_back(std::move(e));
              }
            }
          }
        }
        result->Success(flutter::EncodableValue(StartRemoteFileDrag(
            drop_hwnd_ ? drop_hwnd_ : window, sid, drag_id, std::move(entries),
            &self_dragging_)));
        return;
      }
      result->Success(flutter::EncodableValue("cancelled"));
      return;
    }
    if (method == "toggleMaximize" || method == "minimize") {
      const auto command = method == "minimize" ? SC_MINIMIZE :
          (IsZoomed(window) ? SC_RESTORE : SC_MAXIMIZE);
      PostMessage(window, WM_SYSCOMMAND, command, 0);
      result->Success();
      return;
    }
    if (method == "setWinterCrown") {
      WinterCrownConfig cfg{};
      if (call.arguments()) {
        if (const auto* args =
                std::get_if<flutter::EncodableMap>(call.arguments())) {
          cfg.enabled = ReadBool(*args, "enabled");
          cfg.snowfall = ReadBool(*args, "snowfall");
          cfg.snowdrift = ReadBool(*args, "snowdrift");
          cfg.dark = ReadBool(*args, "dark");
          const std::string intensity = ReadString(*args, "intensity");
          cfg.intensity = intensity == "light" ? 0 : (intensity == "heavy" ? 2 : 1);
        }
      }
      if (!winter_crown_) {
        winter_crown_ = std::make_unique<WinterCrown>(window);
      }
      winter_crown_->UpdateConfig(cfg);
      result->Success();
      return;
    }
    if (method == "getLaunchAtLogin" || method == "setLaunchAtLogin") {
      bool enabled = false;
      HRESULT status;
      if (method == "setLaunchAtLogin") {
        const auto* requested = call.arguments()
                                    ? std::get_if<bool>(call.arguments())
                                    : nullptr;
        if (!requested) {
          result->Error("startup", "Expected a boolean launch-at-login value");
          return;
        }
        enabled = *requested;
        status = SetLaunchAtLogin(enabled);
      } else {
        status = GetLaunchAtLogin(&enabled);
      }
      if (SUCCEEDED(status)) {
        result->Success(flutter::EncodableValue(enabled));
      } else {
        result->Error("startup", "Unable to access the startup shortcut",
                      flutter::EncodableValue(static_cast<int32_t>(status)));
      }
      return;
    }
    if (method == "openFolder") {
      IFileOpenDialog* picker = nullptr;
      HRESULT hr = CoCreateInstance(CLSID_FileOpenDialog, nullptr,
          CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&picker));
      FILEOPENDIALOGOPTIONS options = 0;
      if (SUCCEEDED(hr)) hr = picker->GetOptions(&options);
      if (SUCCEEDED(hr)) hr = picker->SetOptions(options | FOS_PICKFOLDERS |
          FOS_FORCEFILESYSTEM | FOS_NOCHANGEDIR | FOS_DONTADDTORECENT);
      if (SUCCEEDED(hr)) hr = picker->Show(GetHandle());
      IShellItem* item = nullptr;
      if (SUCCEEDED(hr)) hr = picker->GetResult(&item);
      PWSTR selected = nullptr;
      if (SUCCEEDED(hr)) hr = item->GetDisplayName(SIGDN_FILESYSPATH, &selected);
      if (SUCCEEDED(hr) && selected) {
        result->Success(flutter::EncodableValue(Utf8FromUtf16(selected)));
      } else if (hr == HRESULT_FROM_WIN32(ERROR_CANCELLED)) {
        result->Success();
      } else {
        result->Error("folder", "Unable to open the selected folder");
      }
      CoTaskMemFree(selected);
      if (item) item->Release();
      if (picker) picker->Release();
      return;
    }
    const bool save = call.method_name() == "saveDocument";
    if (!save && call.method_name() != "openDocument") {
      result->NotImplemented();
      return;
    }
    std::vector<wchar_t> filename(32768, 0);
    if (save && call.arguments()) {
      if (auto name = std::get_if<std::string>(call.arguments())) {
        MultiByteToWideChar(CP_UTF8, 0, name->c_str(), -1, filename.data(),
                            static_cast<int>(filename.size()));
      }
    }
    OPENFILENAMEW dialog{};
    dialog.lStructSize = sizeof(dialog);
    dialog.hwndOwner = GetHandle();
    dialog.lpstrFile = filename.data();
    dialog.nMaxFile = static_cast<DWORD>(filename.size());
    dialog.lpstrFilter = save ? L"JSON\0*.json\0" : L"All files\0*.*\0";
    dialog.lpstrDefExt = save ? L"json" : nullptr;
    dialog.Flags = OFN_EXPLORER | OFN_DONTADDTORECENT | OFN_NOCHANGEDIR |
                   OFN_PATHMUSTEXIST | (save ? OFN_OVERWRITEPROMPT : OFN_FILEMUSTEXIST);
    if (save ? GetSaveFileNameW(&dialog) : GetOpenFileNameW(&dialog)) {
      result->Success(flutter::EncodableValue(Utf8FromUtf16(filename.data())));
    } else if (CommDlgExtendedError()) {
      result->Error("file", "File dialog unavailable");
    } else {
      result->Success();
    }
  });
  HWND view_hwnd = flutter_controller_->view()->GetNativeWindow();
  SetChildContent(view_hwnd);
  drop_hwnd_ = view_hwnd;
  drop_target_ = CreateFileDropTarget(
      drop_hwnd_, &self_dragging_,
      [this](const char* phase, double x, double y,
             const std::vector<std::string>& paths) {
        if (!channel_) return;
        flutter::EncodableMap payload;
        payload[flutter::EncodableValue("phase")] =
            flutter::EncodableValue(phase);
        payload[flutter::EncodableValue("x")] = flutter::EncodableValue(x);
        payload[flutter::EncodableValue("y")] = flutter::EncodableValue(y);
        if (!paths.empty()) {
          flutter::EncodableList list;
          list.reserve(paths.size());
          for (const auto& p : paths) {
            list.emplace_back(p);
          }
          payload[flutter::EncodableValue("paths")] =
              flutter::EncodableValue(std::move(list));
        }
        channel_->InvokeMethod(
            "externalDrag",
            std::make_unique<flutter::EncodableValue>(std::move(payload)));
      });
  if (FAILED(::RegisterDragDrop(drop_hwnd_, drop_target_))) {
    drop_target_->Release();
    drop_target_ = nullptr;
    drop_hwnd_ = nullptr;
  }

  AllowActivateMessageForWindow(GetHandle());

  flutter_controller_->engine()->SetNextFrameCallback([this]() {
    first_frame_shown_ = true;
    this->Show();
    if (pending_activate_) {
      pending_activate_ = false;
      BringWindowToForeground(GetHandle());
    }
    if (this->winter_crown_) {
      this->winter_crown_->SyncBounds();
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (winter_crown_) {
    winter_crown_->Destroy();
    winter_crown_.reset();
  }
  if (drop_target_) {
    if (drop_hwnd_) {
      ::RevokeDragDrop(drop_hwnd_);
    }
    drop_target_->Release();
    drop_target_ = nullptr;
    drop_hwnd_ = nullptr;
  }
  channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  const UINT activate_msg = ActivateInstanceMessage();
  if (activate_msg != 0 && message == activate_msg) {
    if (!first_frame_shown_) {
      pending_activate_ = true;
      return kActivateDeferred;
    }
    BringWindowToForeground(hwnd);
    if (winter_crown_) {
      winter_crown_->SyncBounds();
    }
    return kActivateHandled;
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_SYSCOMMAND: {
      const WPARAM cmd = wparam & 0xFFF0;
      if (winter_crown_ && (cmd == SC_MINIMIZE || cmd == SC_MAXIMIZE)) {
        winter_crown_->HideCrown();
      }
      break;
    }
    case WM_SIZE:
      if (flutter_controller_ && wparam != SIZE_MINIMIZED &&
          maximized_ != (wparam == SIZE_MAXIMIZED)) {
        maximized_ = wparam == SIZE_MAXIMIZED;
        if (channel_) {
          channel_->InvokeMethod(
              "maximized",
              std::make_unique<flutter::EncodableValue>(maximized_));
        }
      }
      break;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  const LRESULT res =
      Win32Window::MessageHandler(hwnd, message, wparam, lparam);
  if (winter_crown_) {
    switch (message) {
      case WM_MOVE:
      case WM_SIZE:
      case WM_WINDOWPOSCHANGED:
      case WM_SHOWWINDOW:
      case WM_DPICHANGED:
      case WM_EXITSIZEMOVE:
        winter_crown_->SyncBounds();
        break;
    }
  }
  return res;
}
