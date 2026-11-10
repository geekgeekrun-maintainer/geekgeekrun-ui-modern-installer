#pragma once

#include <functional>
#include <string>

// research R8 / T011: NSIS shows a native MB_OK error box (and then aborts) when writing a file fails
// mid-way (disk full, decompression error). On the NSIS worker thread we hook WM_INITDIALOG of that box,
// read its text, hide it, show the message inside our window, then dismiss the native box with IDOK.
namespace dui::native_error {

using ShowFn = std::function<void(const std::wstring& text)>;  // blocking, marshals to the UI thread

void InstallForCurrentThread(ShowFn show);  // idempotent per thread
void RemoveAll();

}  // namespace dui::native_error
