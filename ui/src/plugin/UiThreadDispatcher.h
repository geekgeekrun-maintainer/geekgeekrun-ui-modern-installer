#pragma once

#include <windows.h>

#include <functional>

// Marshals work from NSIS's install (worker) thread to the UI thread (Constitution II, research R3).
namespace dui {

class UiThreadDispatcher {
public:
    bool Create(HINSTANCE instance);  // on the UI thread
    void Shutdown();

    bool IsUiThread() const { return GetCurrentThreadId() == uiThreadId_; }
    HWND Hwnd() const { return hwnd_; }
    // Fire-and-forget; runs inline when already on the UI thread.
    void Post(std::function<void()> fn);
    // Blocks the caller until fn has run on the UI thread (the UI thread keeps pumping messages).
    void Send(const std::function<void()>& fn);
    // Always queued, even from the UI thread (runs after the current message has been handled).
    void Defer(std::function<void()> fn);

private:
    static LRESULT CALLBACK WndProc(HWND, UINT, WPARAM, LPARAM);
    HWND hwnd_ = nullptr;
    HINSTANCE instance_ = nullptr;
    DWORD uiThreadId_ = 0;
};

}  // namespace dui
