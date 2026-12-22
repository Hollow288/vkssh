#ifndef RUNNER_FILE_DRAG_H_
#define RUNNER_FILE_DRAG_H_

#include <ole2.h>
#include <windows.h>

#include <cstdint>
#include <functional>
#include <string>
#include <vector>

struct RemoteDragEntry {
  std::wstring rel_path_win;
  std::string remote_path_utf8;
  std::string display_name_utf8;
  bool is_dir = false;
  uint64_t size = 0;
  int64_t mtime = 0;
};

using ExternalDragCallback =
    std::function<void(const char* phase, double x, double y,
                       const std::vector<std::string>& paths)>;

// Creates a COM IDropTarget that forwards external OS file drag/drop events
// (in physical client pixels relative to |hwnd|) to |callback|.
IDropTarget* CreateFileDropTarget(HWND hwnd, bool* self_dragging,
                                  ExternalDragCallback callback);

// Starts an OLE drag-out operation for local filesystem paths using CF_HDROP.
// Returns "copied", "cancelled", or an error description prefixed with "error:".
std::string StartLocalFileDrag(HWND hwnd,
                               const std::vector<std::string>& paths_utf8,
                               bool* self_dragging);

// Starts an OLE drag-out operation for remote SFTP files/folders using
// CFSTR_FILEDESCRIPTORW + on-demand CFSTR_FILECONTENTS backed by deskcore.dll.
// Returns "copied", "cancelled", or an error description prefixed with "error:".
std::string StartRemoteFileDrag(HWND hwnd, uint64_t sid, uint64_t drag_id,
                                std::vector<RemoteDragEntry> entries,
                                bool* self_dragging);

#endif  // RUNNER_FILE_DRAG_H_
