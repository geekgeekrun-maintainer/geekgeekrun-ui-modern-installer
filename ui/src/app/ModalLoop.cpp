#include "app/ModalLoop.h"

#include "app/Dui.h"

namespace dui::modal {
namespace {
HHOOK g_hook = nullptr;

// Only messages for our own windows (and their children). DuiLib's TranslateMessage walks GetParent(),
// which returns the *owner* of a popup: keys typed into the folder picker (owned by the installer
// window) would otherwise reach the installer's key handling, e.g. Esc opening "退出安装".
bool IsForDuiWindow(HWND hwnd) {
    if (!hwnd) return false;
    HWND root = GetAncestor(hwnd, GA_ROOT);
    wchar_t cls[64] = {};
    return root && GetClassNameW(root, cls, 64) &&
           (wcscmp(cls, L"DuiInstallerWindow") == 0 || wcscmp(cls, L"DuiAgreementWindow") == 0);
}

LRESULT CALLBACK GetMessageProc(int code, WPARAM wParam, LPARAM lParam) {
    if (code >= 0 && wParam == PM_REMOVE && IsForDuiWindow(reinterpret_cast<MSG*>(lParam)->hwnd)) {
        MSG* msg = reinterpret_cast<MSG*>(lParam);
        // Tab navigation, Alt shortcuts and default keys of DuiLib windows; consumed messages become WM_NULL.
        if (CPaintManagerUI::TranslateMessage(msg)) msg->message = WM_NULL;
    }
    return CallNextHookEx(g_hook, code, wParam, lParam);
}
}  // namespace

bool Run(const std::function<bool()>& done, const std::function<bool(const MSG&)>& filter) {
    MSG msg;
    while (!done()) {
        const BOOL r = GetMessageW(&msg, nullptr, 0, 0);
        if (r == 0) {
            PostQuitMessage(static_cast<int>(msg.wParam));
            return false;
        }
        if (r < 0) return false;
        if (filter && !filter(msg)) continue;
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
            // The budget also has to hold inside the drain. PeekMessage only fails once the queue has
            // run empty, so a producer that (re-)posts while its message is being handled - a COM call
            // flood on the OLE main-thread window did exactly that (2026-11-28) - would keep this loop
            // going forever. The callers here are page fades: not returning leaves ShowPage() /
            // ShowFinish() stuck inside the plugin call and NSIS waiting on a UI that never repaints.
            if (static_cast<LONG>(end - GetTickCount()) <= 0) return;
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
