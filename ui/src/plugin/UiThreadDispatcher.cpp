#include "plugin/UiThreadDispatcher.h"

namespace dui {
namespace {
constexpr UINT kMsgPost = WM_APP + 1;
constexpr UINT kMsgSend = WM_APP + 2;
constexpr wchar_t kClass[] = L"DuiInstallerDispatcher";
}  // namespace

bool UiThreadDispatcher::Create(HINSTANCE instance) {
    if (hwnd_) return true;
    instance_ = instance;
    WNDCLASSEXW wc{sizeof(wc)};
    wc.lpfnWndProc = WndProc;
    wc.hInstance = instance;
    wc.lpszClassName = kClass;
    RegisterClassExW(&wc);
    hwnd_ = CreateWindowExW(0, kClass, L"", 0, 0, 0, 0, 0, HWND_MESSAGE, nullptr, instance, nullptr);
    uiThreadId_ = GetCurrentThreadId();
    return hwnd_ != nullptr;
}

void UiThreadDispatcher::Shutdown() {
    if (hwnd_) {
        // Run anything still queued so no std::function leaks.
        MSG msg;
        while (PeekMessageW(&msg, hwnd_, kMsgPost, kMsgPost, PM_REMOVE)) DispatchMessageW(&msg);
        DestroyWindow(hwnd_);
        hwnd_ = nullptr;
    }
    if (instance_) UnregisterClassW(kClass, instance_);
    instance_ = nullptr;
}

void UiThreadDispatcher::Post(std::function<void()> fn) {
    if (!hwnd_ || IsUiThread()) {
        fn();
        return;
    }
    auto* heap = new std::function<void()>(std::move(fn));
    if (!PostMessageW(hwnd_, kMsgPost, 0, reinterpret_cast<LPARAM>(heap))) delete heap;
}

void UiThreadDispatcher::Defer(std::function<void()> fn) {
    if (!hwnd_) return;
    auto* heap = new std::function<void()>(std::move(fn));
    if (!PostMessageW(hwnd_, kMsgPost, 0, reinterpret_cast<LPARAM>(heap))) delete heap;
}

void UiThreadDispatcher::Send(const std::function<void()>& fn) {
    if (!hwnd_ || IsUiThread()) {
        fn();
        return;
    }
    SendMessageW(hwnd_, kMsgSend, 0, reinterpret_cast<LPARAM>(&fn));
}

LRESULT CALLBACK UiThreadDispatcher::WndProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam) {
    if (msg == kMsgPost) {
        auto* fn = reinterpret_cast<std::function<void()>*>(lParam);
        (*fn)();
        delete fn;
        return 0;
    }
    if (msg == kMsgSend) {
        (*reinterpret_cast<const std::function<void()>*>(lParam))();
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wParam, lParam);
}

}  // namespace dui
