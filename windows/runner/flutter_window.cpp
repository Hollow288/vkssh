#include "flutter_window.h"

#include <optional>
#include <commdlg.h>
#include <shobjidl.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include "utils.h"

#include "flutter/generated_plugin_registrant.h"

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
  flutter::MethodChannel<flutter::EncodableValue> channel(
      flutter_controller_->engine()->messenger(), "dev.vkssh/device",
      &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler([this](const auto& call, auto result) {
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
    if (method == "toggleMaximize" || method == "minimize") {
      const auto command = method == "minimize" ? SC_MINIMIZE :
          (IsZoomed(window) ? SC_RESTORE : SC_MAXIMIZE);
      PostMessage(window, WM_SYSCOMMAND, command, 0);
      result->Success();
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
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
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
    case WM_SIZE:
      if (flutter_controller_ && wparam != SIZE_MINIMIZED &&
          maximized_ != (wparam == SIZE_MAXIMIZED)) {
        maximized_ = wparam == SIZE_MAXIMIZED;
        flutter::MethodChannel<flutter::EncodableValue> channel(
            flutter_controller_->engine()->messenger(), "dev.vkssh/device",
            &flutter::StandardMethodCodec::GetInstance());
        channel.InvokeMethod("maximized",
            std::make_unique<flutter::EncodableValue>(maximized_));
      }
      break;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
