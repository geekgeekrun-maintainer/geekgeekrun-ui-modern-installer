#include "app/ModalLoop.h"

#include "app/Dui.h"

namespace dui::modal {
namespace {
HHOOK g_hook = nullptr;

LRESULT CALLBACK GetMessageProc(int code, WPARAM wParam, LPARAM lParam) {
    if (code >= 0 && wParam == PM_REMOVE) {
        MSG* msg = reinterpret_cast<MSG*>(lParam);
        // Tab navigation, Alt shortcuts and default keys of DuiLib windows; consumed messages become WM_NULL.
        if (CPaintManagerUI::TranslateMessage(msg)) msg->message = WM_NULL;
    }
    return CallNextHookEx(g_hook, code, wParam, lParam);
}
}  // namespace

bool Run(const std::function<bool()>& done) {
    MSG msg;
    while (!done()) {
        const BOOL r = GetMessageW(&msg, nullptr, 0, 0);
        if (r == 0) {
            PostQuitMessage(static_cast<int>(msg.wParam));
            return false;
        }
        if (r < 0) return false;
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
    return true;
}

void RunFor(DWORD ms, const std::function<bool()>& done) {
    const DWORD end = GetTickCount() + ms;
    MSG msg;
    while (static_cast<LONG>(end - GetTickCount()) > 0) {
        if (done && done()) return;
        const DWORD left = end - GetTickCount();
        MsgWaitForMultipleObjectsEx(0, nullptr, (std::min)(left, 15UL), QS_ALLINPUT, MWMO_INPUTAVAILABLE);
        while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
            if (msg.message == WM_QUIT) {
                PostQuitMessage(static_cast<int>(msg.wParam));
                return;
            }
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    }
}

void InstallGetMessageHook() {
    if (!g_hook) g_hook = SetWindowsHookExW(WH_GETMESSAGE, GetMessageProc, nullptr, GetCurrentThreadId());
}

void RemoveGetMessageHook() {
    if (g_hook) UnhookWindowsHookEx(g_hook);
    g_hook = nullptr;
}

}  // namespace dui::modal
