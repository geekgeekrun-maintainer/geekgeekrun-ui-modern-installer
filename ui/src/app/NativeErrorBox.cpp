#include "app/NativeErrorBox.h"

#include <windows.h>

#include <map>
#include <mutex>

#include "app/Log.h"

namespace dui::native_error {
namespace {
std::mutex g_mutex;
std::map<DWORD, HHOOK> g_hooks;
ShowFn g_show;
thread_local bool t_busy = false;

bool IsMessageBox(HWND hwnd) {
    wchar_t cls[16] = {};
    GetClassNameW(hwnd, cls, ARRAYSIZE(cls));
    return wcscmp(cls, L"#32770") == 0 && GetDlgItem(hwnd, 0xFFFF) != nullptr;  // MessageBox text static
}

LRESULT CALLBACK CallWndRetProc(int code, WPARAM wParam, LPARAM lParam) {
    HHOOK self = nullptr;
    {
        std::lock_guard<std::mutex> lock(g_mutex);
        auto it = g_hooks.find(GetCurrentThreadId());
        if (it != g_hooks.end()) self = it->second;
    }
    if (code == HC_ACTION && !t_busy) {
        const auto* s = reinterpret_cast<const CWPRETSTRUCT*>(lParam);
        if (s->message == WM_INITDIALOG && IsMessageBox(s->hwnd)) {
            t_busy = true;
            HWND box = s->hwnd;
            wchar_t text[2048] = {};
            GetDlgItemTextW(box, 0xFFFF, text, ARRAYSIZE(text));
            Log(L"intercepted native NSIS message box: %s", text);
            // Hide the native box: transparent and off-screen.
            SetWindowLongPtrW(box, GWL_EXSTYLE, GetWindowLongPtrW(box, GWL_EXSTYLE) | WS_EX_LAYERED | WS_EX_TOOLWINDOW);
            SetLayeredWindowAttributes(box, 0, 0, LWA_ALPHA);
            SetWindowPos(box, nullptr, -32000, -32000, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
            if (g_show) g_show(text);  // blocks until the user confirmed in our window
            PostMessageW(box, WM_COMMAND, IDOK, 0);
            t_busy = false;
        }
    }
    return CallNextHookEx(self, code, wParam, lParam);
}
}  // namespace

void InstallForCurrentThread(ShowFn show) {
    std::lock_guard<std::mutex> lock(g_mutex);
    g_show = std::move(show);
    const DWORD tid = GetCurrentThreadId();
    if (g_hooks.count(tid)) return;
    HHOOK hook = SetWindowsHookExW(WH_CALLWNDPROCRET, CallWndRetProc, nullptr, tid);
    if (hook) g_hooks[tid] = hook;
    Log(L"native error box hook installed on thread %lu: %p", tid, hook);
}

void RemoveAll() {
    std::lock_guard<std::mutex> lock(g_mutex);
    for (auto& [tid, hook] : g_hooks) UnhookWindowsHookEx(hook);
    g_hooks.clear();
    g_show = nullptr;
}

}  // namespace dui::native_error
