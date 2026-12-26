#include "launch_at_login.h"

#include <shlobj.h>

#include <filesystem>
#include <string>

namespace {

HRESULT StartupShortcutPath(DWORD flags, std::filesystem::path* shortcut) {
  PWSTR startup = nullptr;
  const HRESULT status =
      SHGetKnownFolderPath(FOLDERID_Startup, flags, nullptr, &startup);
  if (SUCCEEDED(status)) {
    *shortcut = std::filesystem::path(startup) / L"vkssh.lnk";
  }
  CoTaskMemFree(startup);
  return status;
}

bool IsMissing(DWORD error) {
  return error == ERROR_FILE_NOT_FOUND || error == ERROR_PATH_NOT_FOUND;
}

HRESULT CreateStartupShortcut(const std::filesystem::path& shortcut) {
  std::wstring executable(32768, L'\0');
  const DWORD capacity = static_cast<DWORD>(executable.size());
  const DWORD length = GetModuleFileNameW(nullptr, executable.data(), capacity);
  if (length == 0) return HRESULT_FROM_WIN32(GetLastError());
  if (length >= capacity) return HRESULT_FROM_WIN32(ERROR_INSUFFICIENT_BUFFER);
  executable.resize(length);
  const auto directory = std::filesystem::path(executable).parent_path();

  IShellLinkW* shell_link = nullptr;
  HRESULT status = CoCreateInstance(CLSID_ShellLink, nullptr,
                                    CLSCTX_INPROC_SERVER,
                                    IID_PPV_ARGS(&shell_link));
  if (FAILED(status)) return status;

  IPersistFile* file = nullptr;
  status = shell_link->SetPath(executable.c_str());
  if (SUCCEEDED(status)) {
    status = shell_link->SetWorkingDirectory(directory.c_str());
  }
  if (SUCCEEDED(status)) status = shell_link->QueryInterface(IID_PPV_ARGS(&file));
  if (SUCCEEDED(status)) status = file->Save(shortcut.c_str(), TRUE);
  if (file) file->Release();
  shell_link->Release();
  return status;
}

}  // namespace

HRESULT GetLaunchAtLogin(bool* enabled) {
  std::filesystem::path shortcut;
  const HRESULT status = StartupShortcutPath(KF_FLAG_DONT_VERIFY, &shortcut);
  if (FAILED(status)) return status;

  const DWORD attributes = GetFileAttributesW(shortcut.c_str());
  if (attributes == INVALID_FILE_ATTRIBUTES) {
    const DWORD error = GetLastError();
    if (!IsMissing(error)) return HRESULT_FROM_WIN32(error);
    *enabled = false;
    return S_OK;
  }
  if (attributes & FILE_ATTRIBUTE_DIRECTORY) {
    return HRESULT_FROM_WIN32(ERROR_DIRECTORY);
  }
  *enabled = true;
  return S_OK;
}

HRESULT SetLaunchAtLogin(bool enabled) {
  std::filesystem::path shortcut;
  const HRESULT status = StartupShortcutPath(
      enabled ? KF_FLAG_CREATE : KF_FLAG_DONT_VERIFY, &shortcut);
  if (FAILED(status)) return status;

  if (enabled) return CreateStartupShortcut(shortcut);
  if (DeleteFileW(shortcut.c_str())) return S_OK;
  const DWORD error = GetLastError();
  return IsMissing(error) ? S_OK : HRESULT_FROM_WIN32(error);
}
