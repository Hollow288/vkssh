#include "file_drag.h"

#include <shellapi.h>
#include <shldisp.h>
#include <shlobj.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstring>
#include <utility>

#include "utils.h"

namespace {

std::wstring Utf16FromUtf8(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  int needed = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1, nullptr, 0);
  if (needed <= 1) return std::wstring();
  std::wstring out(static_cast<size_t>(needed - 1), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1, out.data(), needed);
  return out;
}

struct ScopedFlag {
  explicit ScopedFlag(bool* flag) : flag_(flag) {
    if (flag_) *flag_ = true;
  }
  ~ScopedFlag() {
    if (flag_) *flag_ = false;
  }
  bool* flag_;
};

// Simple IEnumFORMATETC implementation for our drag-out data objects.
class FormatEtcEnumerator final : public IEnumFORMATETC {
 public:
  FormatEtcEnumerator(std::vector<FORMATETC> formats, size_t index = 0)
      : formats_(std::move(formats)), index_(index) {}

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,
                                           void** ppv) override {
    if (!ppv) return E_POINTER;
    if (IsEqualIID(riid, IID_IUnknown) ||
        IsEqualIID(riid, IID_IEnumFORMATETC)) {
      *ppv = static_cast<IEnumFORMATETC*>(this);
      AddRef();
      return S_OK;
    }
    *ppv = nullptr;
    return E_NOINTERFACE;
  }

  ULONG STDMETHODCALLTYPE AddRef() override { return ++ref_count_; }
  ULONG STDMETHODCALLTYPE Release() override {
    ULONG count = --ref_count_;
    if (count == 0) delete this;
    return count;
  }

  HRESULT STDMETHODCALLTYPE Next(ULONG celt, FORMATETC* rgelt,
                                 ULONG* pceltFetched) override {
    if (!rgelt) return E_POINTER;
    ULONG fetched = 0;
    while (fetched < celt && index_ < formats_.size()) {
      rgelt[fetched++] = formats_[index_++];
    }
    if (pceltFetched) *pceltFetched = fetched;
    return fetched == celt ? S_OK : S_FALSE;
  }

  HRESULT STDMETHODCALLTYPE Skip(ULONG celt) override {
    index_ = (std::min)(formats_.size(), index_ + static_cast<size_t>(celt));
    return index_ < formats_.size() ? S_OK : S_FALSE;
  }

  HRESULT STDMETHODCALLTYPE Reset() override {
    index_ = 0;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE Clone(IEnumFORMATETC** ppenum) override {
    if (!ppenum) return E_POINTER;
    *ppenum = new FormatEtcEnumerator(formats_, index_);
    return S_OK;
  }

 private:
  ~FormatEtcEnumerator() = default;
  std::atomic<ULONG> ref_count_{1};
  std::vector<FORMATETC> formats_;
  size_t index_ = 0;
};

class SimpleDropSource final : public IDropSource {
 public:
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,
                                           void** ppv) override {
    if (!ppv) return E_POINTER;
    if (IsEqualIID(riid, IID_IUnknown) || IsEqualIID(riid, IID_IDropSource)) {
      *ppv = static_cast<IDropSource*>(this);
      AddRef();
      return S_OK;
    }
    *ppv = nullptr;
    return E_NOINTERFACE;
  }

  ULONG STDMETHODCALLTYPE AddRef() override { return ++ref_count_; }
  ULONG STDMETHODCALLTYPE Release() override {
    ULONG count = --ref_count_;
    if (count == 0) delete this;
    return count;
  }

  HRESULT STDMETHODCALLTYPE QueryContinueDrag(BOOL fEscapePressed,
                                              DWORD grfKeyState) override {
    if (fEscapePressed) return DRAGDROP_S_CANCEL;
    if ((grfKeyState & MK_LBUTTON) == 0) return DRAGDROP_S_DROP;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE GiveFeedback(DWORD /*dwEffect*/) override {
    return DRAGDROP_S_USEDEFAULTCURSORS;
  }

 private:
  ~SimpleDropSource() = default;
  std::atomic<ULONG> ref_count_{1};
};

// Read-only IStream backed by a temporary file opened with
// FILE_FLAG_DELETE_ON_CLOSE so Windows automatically removes the temp file
// once the drop target finishes reading and releases the stream.
class DeleteOnCloseFileStream final : public IStream {
 public:
  static IStream* Open(const std::wstring& path) {
    HANDLE handle = CreateFileW(
        path.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_DELETE,
        nullptr, OPEN_EXISTING,
        FILE_FLAG_DELETE_ON_CLOSE | FILE_FLAG_SEQUENTIAL_SCAN, nullptr);
    if (handle == INVALID_HANDLE_VALUE) {
      DeleteFileW(path.c_str());
      return nullptr;
    }
    LARGE_INTEGER size{};
    if (!GetFileSizeEx(handle, &size)) {
      size.QuadPart = 0;
    }
    return new DeleteOnCloseFileStream(handle,
                                       static_cast<uint64_t>(size.QuadPart));
  }

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,
                                           void** ppv) override {
    if (!ppv) return E_POINTER;
    if (IsEqualIID(riid, IID_IUnknown) ||
        IsEqualIID(riid, IID_ISequentialStream) ||
        IsEqualIID(riid, IID_IStream)) {
      *ppv = static_cast<IStream*>(this);
      AddRef();
      return S_OK;
    }
    *ppv = nullptr;
    return E_NOINTERFACE;
  }

  ULONG STDMETHODCALLTYPE AddRef() override { return ++ref_count_; }
  ULONG STDMETHODCALLTYPE Release() override {
    ULONG count = --ref_count_;
    if (count == 0) delete this;
    return count;
  }

  HRESULT STDMETHODCALLTYPE Read(void* pv, ULONG cb,
                                 ULONG* pcbRead) override {
    if (!pv) return STG_E_INVALIDPOINTER;
    DWORD read = 0;
    if (!ReadFile(handle_, pv, cb, &read, nullptr)) {
      if (pcbRead) *pcbRead = 0;
      return HRESULT_FROM_WIN32(GetLastError());
    }
    if (pcbRead) *pcbRead = read;
    return read < cb ? S_FALSE : S_OK;
  }

  HRESULT STDMETHODCALLTYPE Write(const void* /*pv*/, ULONG /*cb*/,
                                  ULONG* /*pcbWritten*/) override {
    return STG_E_ACCESSDENIED;
  }

  HRESULT STDMETHODCALLTYPE Seek(LARGE_INTEGER dlibMove, DWORD dwOrigin,
                                 ULARGE_INTEGER* plibNewPosition) override {
    DWORD method = FILE_BEGIN;
    switch (dwOrigin) {
      case STREAM_SEEK_SET:
        method = FILE_BEGIN;
        break;
      case STREAM_SEEK_CUR:
        method = FILE_CURRENT;
        break;
      case STREAM_SEEK_END:
        method = FILE_END;
        break;
      default:
        return STG_E_INVALIDFUNCTION;
    }
    LARGE_INTEGER pos{};
    if (!SetFilePointerEx(handle_, dlibMove, &pos, method)) {
      return HRESULT_FROM_WIN32(GetLastError());
    }
    if (plibNewPosition) {
      plibNewPosition->QuadPart = static_cast<ULONGLONG>(pos.QuadPart);
    }
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE SetSize(ULARGE_INTEGER /*libNewSize*/) override {
    return STG_E_ACCESSDENIED;
  }

  HRESULT STDMETHODCALLTYPE CopyTo(IStream* pstm, ULARGE_INTEGER cb,
                                   ULARGE_INTEGER* pcbRead,
                                   ULARGE_INTEGER* pcbWritten) override {
    if (!pstm) return STG_E_INVALIDPOINTER;
    BYTE buf[65536];
    ULONGLONG remaining = cb.QuadPart;
    ULONGLONG total_read = 0;
    ULONGLONG total_written = 0;
    while (remaining > 0) {
      ULONG chunk =
          static_cast<ULONG>((std::min<ULONGLONG>)(remaining, sizeof(buf)));
      ULONG got = 0;
      HRESULT hr = Read(buf, chunk, &got);
      if (FAILED(hr)) return hr;
      if (got == 0) break;
      total_read += got;
      ULONG wrote = 0;
      hr = pstm->Write(buf, got, &wrote);
      if (FAILED(hr)) return hr;
      total_written += wrote;
      remaining -= got;
    }
    if (pcbRead) pcbRead->QuadPart = total_read;
    if (pcbWritten) pcbWritten->QuadPart = total_written;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE Commit(DWORD /*grfCommitFlags*/) override {
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE Revert() override { return E_NOTIMPL; }
  HRESULT STDMETHODCALLTYPE LockRegion(ULARGE_INTEGER /*libOffset*/,
                                       ULARGE_INTEGER /*cb*/,
                                       DWORD /*dwLockType*/) override {
    return E_NOTIMPL;
  }
  HRESULT STDMETHODCALLTYPE UnlockRegion(ULARGE_INTEGER /*libOffset*/,
                                         ULARGE_INTEGER /*cb*/,
                                         DWORD /*dwLockType*/) override {
    return E_NOTIMPL;
  }

  HRESULT STDMETHODCALLTYPE Stat(STATSTG* pstatstg,
                                 DWORD /*grfStatFlag*/) override {
    if (!pstatstg) return STG_E_INVALIDPOINTER;
    ZeroMemory(pstatstg, sizeof(STATSTG));
    pstatstg->type = STGTY_STREAM;
    pstatstg->cbSize.QuadPart = size_;
    pstatstg->grfMode = STGM_READ;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE Clone(IStream** /*ppstm*/) override {
    return E_NOTIMPL;
  }

 private:
  DeleteOnCloseFileStream(HANDLE handle, uint64_t size)
      : handle_(handle), size_(size) {}
  ~DeleteOnCloseFileStream() {
    if (handle_ != INVALID_HANDLE_VALUE) {
      CloseHandle(handle_);
      handle_ = INVALID_HANDLE_VALUE;
    }
  }

  std::atomic<ULONG> ref_count_{1};
  HANDLE handle_ = INVALID_HANDLE_VALUE;
  uint64_t size_ = 0;
};

class LocalFilesDataObject final : public IDataObject {
 public:
  explicit LocalFilesDataObject(std::vector<std::wstring> paths)
      : paths_(std::move(paths)) {}

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,
                                           void** ppv) override {
    if (!ppv) return E_POINTER;
    if (IsEqualIID(riid, IID_IUnknown) || IsEqualIID(riid, IID_IDataObject)) {
      *ppv = static_cast<IDataObject*>(this);
      AddRef();
      return S_OK;
    }
    *ppv = nullptr;
    return E_NOINTERFACE;
  }

  ULONG STDMETHODCALLTYPE AddRef() override { return ++ref_count_; }
  ULONG STDMETHODCALLTYPE Release() override {
    ULONG count = --ref_count_;
    if (count == 0) delete this;
    return count;
  }

  HRESULT STDMETHODCALLTYPE GetData(FORMATETC* pformatetcIn,
                                    STGMEDIUM* pmedium) override {
    if (!pformatetcIn || !pmedium) return E_POINTER;
    ZeroMemory(pmedium, sizeof(STGMEDIUM));
    if (pformatetcIn->cfFormat != CF_HDROP ||
        (pformatetcIn->tymed & TYMED_HGLOBAL) == 0 ||
        pformatetcIn->dwAspect != DVASPECT_CONTENT) {
      return DV_E_FORMATETC;
    }
    size_t chars = 1;  // final double-null terminator
    for (const auto& p : paths_) {
      chars += p.size() + 1;
    }
    const size_t total_bytes = sizeof(DROPFILES) + chars * sizeof(wchar_t);
    HGLOBAL mem = GlobalAlloc(GMEM_MOVEABLE | GMEM_ZEROINIT, total_bytes);
    if (!mem) return E_OUTOFMEMORY;
    auto* df = static_cast<DROPFILES*>(GlobalLock(mem));
    if (!df) {
      GlobalFree(mem);
      return E_OUTOFMEMORY;
    }
    df->pFiles = sizeof(DROPFILES);
    df->fWide = TRUE;
    auto* dst = reinterpret_cast<wchar_t*>(
        reinterpret_cast<BYTE*>(df) + sizeof(DROPFILES));
    for (const auto& p : paths_) {
      std::memcpy(dst, p.c_str(), (p.size() + 1) * sizeof(wchar_t));
      dst += p.size() + 1;
    }
    *dst = L'\0';
    GlobalUnlock(mem);
    pmedium->tymed = TYMED_HGLOBAL;
    pmedium->hGlobal = mem;
    pmedium->pUnkForRelease = nullptr;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE GetDataHere(FORMATETC* /*pformatetc*/,
                                        STGMEDIUM* /*pmedium*/) override {
    return E_NOTIMPL;
  }

  HRESULT STDMETHODCALLTYPE QueryGetData(FORMATETC* pformatetc) override {
    if (!pformatetc) return E_POINTER;
    if (pformatetc->cfFormat == CF_HDROP &&
        (pformatetc->tymed & TYMED_HGLOBAL) != 0 &&
        pformatetc->dwAspect == DVASPECT_CONTENT) {
      return S_OK;
    }
    return DV_E_FORMATETC;
  }

  HRESULT STDMETHODCALLTYPE GetCanonicalFormatEtc(
      FORMATETC* /*pformatectIn*/, FORMATETC* pformatetcOut) override {
    if (!pformatetcOut) return E_POINTER;
    pformatetcOut->ptd = nullptr;
    return E_NOTIMPL;
  }

  HRESULT STDMETHODCALLTYPE SetData(FORMATETC* /*pformatetc*/,
                                    STGMEDIUM* /*pmedium*/,
                                    BOOL /*fRelease*/) override {
    return E_NOTIMPL;
  }

  HRESULT STDMETHODCALLTYPE EnumFormatEtc(
      DWORD dwDirection, IEnumFORMATETC** ppenumFormatEtc) override {
    if (!ppenumFormatEtc) return E_POINTER;
    if (dwDirection != DATADIR_GET) {
      *ppenumFormatEtc = nullptr;
      return E_NOTIMPL;
    }
    std::vector<FORMATETC> formats = {
        {CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL},
    };
    *ppenumFormatEtc = new FormatEtcEnumerator(std::move(formats));
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DAdvise(FORMATETC* /*pformatetc*/, DWORD /*advf*/,
                                    IAdviseSink* /*pAdvSink*/,
                                    DWORD* /*pdwConnection*/) override {
    return OLE_E_ADVISENOTSUPPORTED;
  }
  HRESULT STDMETHODCALLTYPE DUnadvise(DWORD /*dwConnection*/) override {
    return OLE_E_ADVISENOTSUPPORTED;
  }
  HRESULT STDMETHODCALLTYPE EnumDAdvise(
      IEnumSTATDATA** /*ppenumAdvise*/) override {
    return OLE_E_ADVISENOTSUPPORTED;
  }

 private:
  ~LocalFilesDataObject() = default;
  std::atomic<ULONG> ref_count_{1};
  std::vector<std::wstring> paths_;
};

using DeskSftpFetchFn = int (*)(uint64_t sid, uint64_t drag_id,
                                const char* remote_path,
                                const char* display_name,
                                const char* local_path, char* err_buf,
                                size_t err_cap);

DeskSftpFetchFn ResolveDeskSftpFetch() {
  HMODULE mod = GetModuleHandleW(L"deskcore.dll");
  if (!mod) mod = LoadLibraryW(L"deskcore.dll");
  if (!mod) return nullptr;
  return reinterpret_cast<DeskSftpFetchFn>(
      reinterpret_cast<void*>(GetProcAddress(mod, "desk_sftp_fetch")));
}

std::wstring MakeUniqueDragTempPath() {
  static std::atomic<uint64_t> serial{0};
  wchar_t base[MAX_PATH] = {};
  DWORD len = GetTempPathW(MAX_PATH, base);
  if (len == 0 || len >= MAX_PATH) return std::wstring();
  std::wstring dir(base, len);
  if (!dir.empty() && dir.back() != L'\\') dir.push_back(L'\\');
  dir += L"vkssh-drag";
  CreateDirectoryW(dir.c_str(), nullptr);
  const uint64_t n = ++serial;
  const DWORD pid = GetCurrentProcessId();
  return dir + L"\\vk-" + std::to_wstring(pid) + L"-" + std::to_wstring(n) +
         L".tmp";
}

class VirtualRemoteDataObject final : public IDataObject,
                                      public IDataObjectAsyncCapability {
 public:
  VirtualRemoteDataObject(uint64_t sid, uint64_t drag_id,
                          std::vector<RemoteDragEntry> entries)
      : sid_(sid),
        drag_id_(drag_id),
        entries_(std::move(entries)),
        cf_descriptor_(RegisterClipboardFormatW(CFSTR_FILEDESCRIPTORW)),
        cf_contents_(RegisterClipboardFormatW(CFSTR_FILECONTENTS)) {}

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,
                                           void** ppv) override {
    if (!ppv) return E_POINTER;
    if (IsEqualIID(riid, IID_IUnknown) || IsEqualIID(riid, IID_IDataObject)) {
      *ppv = static_cast<IDataObject*>(this);
      AddRef();
      return S_OK;
    }
    if (IsEqualIID(riid, IID_IDataObjectAsyncCapability)) {
      *ppv = static_cast<IDataObjectAsyncCapability*>(this);
      AddRef();
      return S_OK;
    }
    *ppv = nullptr;
    return E_NOINTERFACE;
  }

  ULONG STDMETHODCALLTYPE AddRef() override { return ++ref_count_; }
  ULONG STDMETHODCALLTYPE Release() override {
    ULONG count = --ref_count_;
    if (count == 0) delete this;
    return count;
  }

  HRESULT STDMETHODCALLTYPE GetData(FORMATETC* pformatetcIn,
                                    STGMEDIUM* pmedium) override {
    if (!pformatetcIn || !pmedium) return E_POINTER;
    ZeroMemory(pmedium, sizeof(STGMEDIUM));
    if (pformatetcIn->dwAspect != DVASPECT_CONTENT) return DV_E_DVASPECT;

    if (pformatetcIn->cfFormat == cf_descriptor_ &&
        (pformatetcIn->tymed & TYMED_HGLOBAL) != 0) {
      const size_t count = entries_.size();
      const size_t extra =
          count > 1 ? (count - 1) * sizeof(FILEDESCRIPTORW) : 0;
      HGLOBAL mem =
          GlobalAlloc(GMEM_MOVEABLE | GMEM_ZEROINIT,
                      sizeof(FILEGROUPDESCRIPTORW) + extra);
      if (!mem) return E_OUTOFMEMORY;
      auto* fgd = static_cast<FILEGROUPDESCRIPTORW*>(GlobalLock(mem));
      if (!fgd) {
        GlobalFree(mem);
        return E_OUTOFMEMORY;
      }
      fgd->cItems = static_cast<UINT>(count);
      for (size_t i = 0; i < count; ++i) {
        const auto& e = entries_[i];
        FILEDESCRIPTORW& fd = fgd->fgd[i];
        fd.dwFlags = FD_ATTRIBUTES | FD_PROGRESSUI;
        fd.dwFileAttributes =
            e.is_dir ? FILE_ATTRIBUTE_DIRECTORY : FILE_ATTRIBUTE_NORMAL;
        if (!e.is_dir) {
          fd.dwFlags |= FD_FILESIZE;
          fd.nFileSizeHigh = static_cast<DWORD>(e.size >> 32);
          fd.nFileSizeLow = static_cast<DWORD>(e.size & 0xFFFFFFFFULL);
        }
        if (e.mtime > 0) {
          fd.dwFlags |= FD_WRITESTIME;
          const uint64_t ticks =
              (static_cast<uint64_t>(e.mtime) + 11644473600ULL) * 10000000ULL;
          fd.ftLastWriteTime.dwLowDateTime =
              static_cast<DWORD>(ticks & 0xFFFFFFFFULL);
          fd.ftLastWriteTime.dwHighDateTime = static_cast<DWORD>(ticks >> 32);
        }
        const size_t copy_len =
            (std::min)(e.rel_path_win.size(), static_cast<size_t>(MAX_PATH - 1));
        std::memcpy(fd.cFileName, e.rel_path_win.c_str(),
                    copy_len * sizeof(wchar_t));
        fd.cFileName[copy_len] = L'\0';
      }
      GlobalUnlock(mem);
      pmedium->tymed = TYMED_HGLOBAL;
      pmedium->hGlobal = mem;
      pmedium->pUnkForRelease = nullptr;
      return S_OK;
    }

    if (pformatetcIn->cfFormat == cf_contents_ &&
        (pformatetcIn->tymed & TYMED_ISTREAM) != 0) {
      const LONG idx = pformatetcIn->lindex;
      if (idx < 0 || static_cast<size_t>(idx) >= entries_.size()) {
        return DV_E_LINDEX;
      }
      const auto& entry = entries_[static_cast<size_t>(idx)];
      if (entry.is_dir) return E_FAIL;

      DeskSftpFetchFn fetch = ResolveDeskSftpFetch();
      if (!fetch) return E_FAIL;
      const std::wstring temp_w = MakeUniqueDragTempPath();
      if (temp_w.empty()) return E_FAIL;
      const std::string temp_utf8 = Utf8FromUtf16(temp_w.c_str());
      char err_buf[512] = {};
      const int rc = fetch(sid_, drag_id_, entry.remote_path_utf8.c_str(),
                           entry.display_name_utf8.c_str(), temp_utf8.c_str(),
                           err_buf, sizeof(err_buf));
      if (rc != 0) {
        DeleteFileW(temp_w.c_str());
        return E_FAIL;
      }
      IStream* stream = DeleteOnCloseFileStream::Open(temp_w);
      if (!stream) return E_FAIL;
      pmedium->tymed = TYMED_ISTREAM;
      pmedium->pstm = stream;
      pmedium->pUnkForRelease = nullptr;
      return S_OK;
    }

    return DV_E_FORMATETC;
  }

  HRESULT STDMETHODCALLTYPE GetDataHere(FORMATETC* /*pformatetc*/,
                                        STGMEDIUM* /*pmedium*/) override {
    return E_NOTIMPL;
  }

  HRESULT STDMETHODCALLTYPE QueryGetData(FORMATETC* pformatetc) override {
    if (!pformatetc) return E_POINTER;
    if (pformatetc->dwAspect != DVASPECT_CONTENT) return DV_E_DVASPECT;
    if (pformatetc->cfFormat == cf_descriptor_ &&
        (pformatetc->tymed & TYMED_HGLOBAL) != 0) {
      return S_OK;
    }
    if (pformatetc->cfFormat == cf_contents_ &&
        (pformatetc->tymed & TYMED_ISTREAM) != 0) {
      if (pformatetc->lindex == -1 ||
          (pformatetc->lindex >= 0 &&
           static_cast<size_t>(pformatetc->lindex) < entries_.size())) {
        return S_OK;
      }
      return DV_E_LINDEX;
    }
    return DV_E_FORMATETC;
  }

  HRESULT STDMETHODCALLTYPE GetCanonicalFormatEtc(
      FORMATETC* /*pformatectIn*/, FORMATETC* pformatetcOut) override {
    if (!pformatetcOut) return E_POINTER;
    pformatetcOut->ptd = nullptr;
    return E_NOTIMPL;
  }

  HRESULT STDMETHODCALLTYPE SetData(FORMATETC* /*pformatetc*/,
                                    STGMEDIUM* /*pmedium*/,
                                    BOOL /*fRelease*/) override {
    return E_NOTIMPL;
  }

  HRESULT STDMETHODCALLTYPE EnumFormatEtc(
      DWORD dwDirection, IEnumFORMATETC** ppenumFormatEtc) override {
    if (!ppenumFormatEtc) return E_POINTER;
    if (dwDirection != DATADIR_GET) {
      *ppenumFormatEtc = nullptr;
      return E_NOTIMPL;
    }
    std::vector<FORMATETC> formats = {
        {static_cast<CLIPFORMAT>(cf_descriptor_), nullptr, DVASPECT_CONTENT, -1,
         TYMED_HGLOBAL},
        {static_cast<CLIPFORMAT>(cf_contents_), nullptr, DVASPECT_CONTENT, -1,
         TYMED_ISTREAM},
    };
    *ppenumFormatEtc = new FormatEtcEnumerator(std::move(formats));
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DAdvise(FORMATETC* /*pformatetc*/, DWORD /*advf*/,
                                    IAdviseSink* /*pAdvSink*/,
                                    DWORD* /*pdwConnection*/) override {
    return OLE_E_ADVISENOTSUPPORTED;
  }
  HRESULT STDMETHODCALLTYPE DUnadvise(DWORD /*dwConnection*/) override {
    return OLE_E_ADVISENOTSUPPORTED;
  }
  HRESULT STDMETHODCALLTYPE EnumDAdvise(
      IEnumSTATDATA** /*ppenumAdvise*/) override {
    return OLE_E_ADVISENOTSUPPORTED;
  }

  // IDataObjectAsyncCapability
  HRESULT STDMETHODCALLTYPE SetAsyncMode(BOOL fDoOpAsync) override {
    async_mode_.store(fDoOpAsync ? VARIANT_TRUE : VARIANT_FALSE);
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE GetAsyncMode(BOOL* pfIsOpAsync) override {
    if (!pfIsOpAsync) return E_POINTER;
    *pfIsOpAsync = async_mode_.load();
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE StartOperation(IBindCtx* /*pbcReserved*/) override {
    in_operation_.store(VARIANT_TRUE);
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE InOperation(BOOL* pfInAsyncOp) override {
    if (!pfInAsyncOp) return E_POINTER;
    *pfInAsyncOp = in_operation_.load();
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE EndOperation(HRESULT /*hResult*/,
                                         IBindCtx* /*pbcReserved*/,
                                         DWORD /*dwEffects*/) override {
    in_operation_.store(VARIANT_FALSE);
    return S_OK;
  }

 private:
  ~VirtualRemoteDataObject() = default;
  std::atomic<ULONG> ref_count_{1};
  uint64_t sid_ = 0;
  uint64_t drag_id_ = 0;
  std::vector<RemoteDragEntry> entries_;
  UINT cf_descriptor_ = 0;
  UINT cf_contents_ = 0;
  std::atomic<BOOL> async_mode_{VARIANT_TRUE};
  std::atomic<BOOL> in_operation_{VARIANT_FALSE};
};

class FileDropTarget final : public IDropTarget {
 public:
  FileDropTarget(HWND hwnd, bool* self_dragging, ExternalDragCallback callback)
      : hwnd_(hwnd),
        self_dragging_(self_dragging),
        callback_(std::move(callback)) {}

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,
                                           void** ppv) override {
    if (!ppv) return E_POINTER;
    if (IsEqualIID(riid, IID_IUnknown) || IsEqualIID(riid, IID_IDropTarget)) {
      *ppv = static_cast<IDropTarget*>(this);
      AddRef();
      return S_OK;
    }
    *ppv = nullptr;
    return E_NOINTERFACE;
  }

  ULONG STDMETHODCALLTYPE AddRef() override { return ++ref_count_; }
  ULONG STDMETHODCALLTYPE Release() override {
    ULONG count = --ref_count_;
    if (count == 0) delete this;
    return count;
  }

  HRESULT STDMETHODCALLTYPE DragEnter(IDataObject* pDataObj,
                                      DWORD /*grfKeyState*/, POINTL pt,
                                      DWORD* pdwEffect) override {
    if (!pdwEffect) return E_POINTER;
    accept_ = CanAccept(pDataObj);
    if (!accept_) {
      *pdwEffect = DROPEFFECT_NONE;
      return S_OK;
    }
    *pdwEffect &= DROPEFFECT_COPY;
    if (*pdwEffect == DROPEFFECT_NONE) *pdwEffect = DROPEFFECT_COPY;
    POINT client = ToClient(pt);
    last_x_ = static_cast<double>(client.x);
    last_y_ = static_cast<double>(client.y);
    has_last_ = true;
    if (callback_) callback_("over", last_x_, last_y_, {});
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DragOver(DWORD /*grfKeyState*/, POINTL pt,
                                     DWORD* pdwEffect) override {
    if (!pdwEffect) return E_POINTER;
    if (!accept_ || (self_dragging_ && *self_dragging_)) {
      *pdwEffect = DROPEFFECT_NONE;
      return S_OK;
    }
    *pdwEffect &= DROPEFFECT_COPY;
    if (*pdwEffect == DROPEFFECT_NONE) *pdwEffect = DROPEFFECT_COPY;
    POINT client = ToClient(pt);
    const double x = static_cast<double>(client.x);
    const double y = static_cast<double>(client.y);
    if (!has_last_ || std::fabs(x - last_x_) >= 4.0 ||
        std::fabs(y - last_y_) >= 4.0) {
      last_x_ = x;
      last_y_ = y;
      has_last_ = true;
      if (callback_) callback_("over", x, y, {});
    }
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DragLeave() override {
    const bool was_accepting = accept_;
    accept_ = false;
    has_last_ = false;
    if (was_accepting && callback_) {
      callback_("leave", 0.0, 0.0, {});
    }
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE Drop(IDataObject* pDataObj, DWORD /*grfKeyState*/,
                                 POINTL pt, DWORD* pdwEffect) override {
    if (!pdwEffect) return E_POINTER;
    has_last_ = false;
    if (!accept_ || !CanAccept(pDataObj)) {
      accept_ = false;
      *pdwEffect = DROPEFFECT_NONE;
      return S_OK;
    }
    accept_ = false;
    FORMATETC fmt = {CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
    STGMEDIUM stg{};
    if (FAILED(pDataObj->GetData(&fmt, &stg))) {
      *pdwEffect = DROPEFFECT_NONE;
      if (callback_) callback_("leave", 0.0, 0.0, {});
      return S_OK;
    }
    std::vector<std::string> paths;
    auto hdrop = static_cast<HDROP>(stg.hGlobal);
    const UINT count = DragQueryFileW(hdrop, 0xFFFFFFFFu, nullptr, 0);
    paths.reserve(count);
    for (UINT i = 0; i < count; ++i) {
      const UINT len = DragQueryFileW(hdrop, i, nullptr, 0);
      if (len == 0) continue;
      std::wstring buf(static_cast<size_t>(len) + 1, L'\0');
      if (DragQueryFileW(hdrop, i, buf.data(), len + 1) > 0) {
        std::string utf8 = Utf8FromUtf16(buf.c_str());
        if (!utf8.empty()) paths.push_back(std::move(utf8));
      }
    }
    ReleaseStgMedium(&stg);

    POINT client = ToClient(pt);
    *pdwEffect = paths.empty() ? DROPEFFECT_NONE : DROPEFFECT_COPY;
    if (callback_) {
      callback_("drop", static_cast<double>(client.x),
                static_cast<double>(client.y), paths);
    }
    return S_OK;
  }

 private:
  ~FileDropTarget() = default;

  bool CanAccept(IDataObject* pDataObj) const {
    if (!pDataObj) return false;
    if (self_dragging_ && *self_dragging_) return false;
    FORMATETC fmt = {CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
    return SUCCEEDED(pDataObj->QueryGetData(&fmt));
  }

  POINT ToClient(POINTL pt) const {
    POINT p{pt.x, pt.y};
    ScreenToClient(hwnd_, &p);
    return p;
  }

  std::atomic<ULONG> ref_count_{1};
  HWND hwnd_ = nullptr;
  bool* self_dragging_ = nullptr;
  ExternalDragCallback callback_;
  bool accept_ = false;
  bool has_last_ = false;
  double last_x_ = 0.0;
  double last_y_ = 0.0;
};

}  // namespace

IDropTarget* CreateFileDropTarget(HWND hwnd, bool* self_dragging,
                                  ExternalDragCallback callback) {
  return new FileDropTarget(hwnd, self_dragging, std::move(callback));
}

std::string StartLocalFileDrag(HWND hwnd,
                               const std::vector<std::string>& paths_utf8,
                               bool* self_dragging) {
  if (paths_utf8.empty()) return "cancelled";
  if ((GetAsyncKeyState(VK_LBUTTON) & 0x8000) == 0) return "cancelled";
  std::vector<std::wstring> wide;
  wide.reserve(paths_utf8.size());
  for (const auto& p : paths_utf8) {
    std::wstring w = Utf16FromUtf8(p);
    if (!w.empty()) wide.push_back(std::move(w));
  }
  if (wide.empty()) return "cancelled";

  ReleaseCapture();
  ScopedFlag guard(self_dragging);
  auto* data_obj = new LocalFilesDataObject(std::move(wide));
  auto* drop_src = new SimpleDropSource();
  DWORD effect = DROPEFFECT_NONE;
  const HRESULT hr = ::DoDragDrop(data_obj, drop_src, DROPEFFECT_COPY, &effect);
  drop_src->Release();
  data_obj->Release();
  if (hwnd) {
    PostMessageW(hwnd, WM_LBUTTONUP, 0, MAKELPARAM(-1, -1));
  }
  if (hr == DRAGDROP_S_DROP && effect != DROPEFFECT_NONE) return "copied";
  return "cancelled";
}

std::string StartRemoteFileDrag(HWND hwnd, uint64_t sid, uint64_t drag_id,
                                std::vector<RemoteDragEntry> entries,
                                bool* self_dragging) {
  if (entries.empty()) return "cancelled";
  if ((GetAsyncKeyState(VK_LBUTTON) & 0x8000) == 0) return "cancelled";
  if (!ResolveDeskSftpFetch()) return "error:deskcore.dll 不可用";

  ReleaseCapture();
  ScopedFlag guard(self_dragging);
  auto* data_obj =
      new VirtualRemoteDataObject(sid, drag_id, std::move(entries));
  auto* drop_src = new SimpleDropSource();
  DWORD effect = DROPEFFECT_NONE;
  const HRESULT hr = ::DoDragDrop(data_obj, drop_src, DROPEFFECT_COPY, &effect);
  drop_src->Release();
  data_obj->Release();
  if (hwnd) {
    PostMessageW(hwnd, WM_LBUTTONUP, 0, MAKELPARAM(-1, -1));
  }
  if (hr == DRAGDROP_S_DROP && effect != DROPEFFECT_NONE) return "copied";
  return "cancelled";
}
