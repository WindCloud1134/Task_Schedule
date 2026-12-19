#ifndef RUNNER_FILE_DROP_TARGET_H_
#define RUNNER_FILE_DROP_TARGET_H_

#include <windows.h>
#include <ole2.h>
#include <shellapi.h>
#include <wrl/implements.h>

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include "utils.h"

// Coordinates are physical pixels relative to the Flutter view. Dart owns
// hit testing so it can exclude the menu, tabs and modal dialogs.
class FileDropTarget final
    : public Microsoft::WRL::RuntimeClass<
          Microsoft::WRL::RuntimeClassFlags<Microsoft::WRL::ClassicCom>,
          IDropTarget> {
 public:
  FileDropTarget(HWND view, flutter::BinaryMessenger* messenger)
      : view_(view),
        channel_(messenger, "task_schedule/file_drop",
                 &flutter::StandardMethodCodec::GetInstance()) {}

  HRESULT STDMETHODCALLTYPE DragEnter(IDataObject* data, DWORD keys,
                                      POINTL point, DWORD* effect) override {
    has_files_ = data->QueryGetData(&format_) == S_OK;
    return DragOver(keys, point, effect);
  }

  HRESULT STDMETHODCALLTYPE DragOver(DWORD, POINTL point,
                                     DWORD* effect) override {
    *effect = has_files_ ? (*effect & DROPEFFECT_COPY) : DROPEFFECT_NONE;
    if (*effect) {
      Send("hover", point, {});
    }
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DragLeave() override {
    has_files_ = false;
    channel_.InvokeMethod("leave", nullptr);
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE Drop(IDataObject* data, DWORD, POINTL point,
                                 DWORD* effect) override {
    // Never grant MOVE: opening a document must leave the source intact.
    *effect &= DROPEFFECT_COPY;
    STGMEDIUM medium{};
    if (!has_files_ || !*effect || FAILED(data->GetData(&format_, &medium))) {
      *effect = DROPEFFECT_NONE;
      return DragLeave();
    }
    const auto drop = static_cast<HDROP>(medium.hGlobal);
    const UINT count = ::DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
    flutter::EncodableList paths;
    for (UINT i = 0; i < count; ++i) {
      const UINT length = ::DragQueryFileW(drop, i, nullptr, 0);
      std::wstring path(length + 1, L'\0');
      if (length && ::DragQueryFileW(drop, i, path.data(), length + 1) == length) {
        paths.emplace_back(Utf8FromUtf16(path.c_str()));
      }
    }
    ::ReleaseStgMedium(&medium);
    has_files_ = false;
    Send("drop", point, std::move(paths));
    return S_OK;
  }

 private:
  void Send(const char* method, POINTL position, flutter::EncodableList paths) {
    POINT point{position.x, position.y};
    ::ScreenToClient(view_, &point);
    flutter::EncodableList args{
        flutter::EncodableValue(static_cast<int>(point.x)),
        flutter::EncodableValue(static_cast<int>(point.y)),
        flutter::EncodableValue(std::move(paths))};
    channel_.InvokeMethod(method,
                          std::make_unique<flutter::EncodableValue>(std::move(args)));
  }

  HWND view_;
  flutter::MethodChannel<flutter::EncodableValue> channel_;
  FORMATETC format_{CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
  bool has_files_ = false;
};

#endif  // RUNNER_FILE_DROP_TARGET_H_
