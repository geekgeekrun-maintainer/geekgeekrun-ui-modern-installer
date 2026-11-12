#include "dpi/DpiController.h"

#include <shellscalingapi.h>

#include "app/Log.h"
#include "core/Scale.h"

namespace dui::dpi {

int InitialDpi(HMONITOR* monitorOut) {
    POINT pt{};
    GetCursorPos(&pt);
    HMONITOR monitor = MonitorFromPoint(pt, MONITOR_DEFAULTTOPRIMARY);
    if (monitorOut) *monitorOut = monitor;
    if (UiState::forcedScale > 0) return core::ScaleToDpi(UiState::forcedScale);
    UINT x = 96, y = 96;
    if (FAILED(GetDpiForMonitor(monitor, MDT_EFFECTIVE_DPI, &x, &y)) || x == 0) x = 96;
    return static_cast<int>(x);
}

int WindowDpi(HWND hwnd) {
    using Fn = UINT(WINAPI*)(HWND);
    static const auto getDpiForWindow =
        reinterpret_cast<Fn>(GetProcAddress(GetModuleHandleW(L"user32.dll"), "GetDpiForWindow"));
    if (getDpiForWindow) {
        if (const UINT dpi = getDpiForWindow(hwnd)) return static_cast<int>(dpi);
    }
    UINT x = 96, y = 96;
    if (FAILED(GetDpiForMonitor(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), MDT_EFFECTIVE_DPI, &x, &y)) || x == 0) x = 96;
    return static_cast<int>(x);
}

int SystemDpi() {
    using Fn = UINT(WINAPI*)();
    static const auto getDpiForSystem =
        reinterpret_cast<Fn>(GetProcAddress(GetModuleHandleW(L"user32.dll"), "GetDpiForSystem"));
    if (getDpiForSystem) return static_cast<int>(getDpiForSystem());
    HDC dc = GetDC(nullptr);
    const int dpi = dc ? GetDeviceCaps(dc, LOGPIXELSX) : 96;
    if (dc) ReleaseDC(nullptr, dc);
    return dpi > 0 ? dpi : 96;
}

void Apply(CPaintManagerUI& pm, int dpi) {
    if (static_cast<int>(pm.GetDPIObj()->GetDPI()) == dpi && pm.GetDPIObj()->GetScale() == static_cast<UINT>(core::DpiToScale(dpi)))
        return;
    pm.SetDPI(dpi);  // resizes the window by the scale ratio and rebuilds fonts / images
    Log(L"dpi applied: %d (scale %u%%)", dpi, pm.GetDPIObj()->GetScale());
}

LRESULT OnDpiChanged(CPaintManagerUI& pm, HWND hwnd, WPARAM wParam, LPARAM lParam) {
    const int dpi = LOWORD(wParam);
    if (UiState::forcedScale > 0) {
        Log(L"WM_DPICHANGED %d ignored (DUI_FORCE_SCALE)", dpi);
        return 0;
    }
    Log(L"WM_DPICHANGED -> %d", dpi);
    // A focused DuiLib edit owns a native window whose font was created for the old DPI: re-create it.
    CControlUI* focus = pm.GetFocus();
    const bool refocusEdit = focus && focus->GetInterface(DUI_CTR_EDIT);
    if (refocusEdit) pm.SetFocus(nullptr);
    pm.SetDPI(dpi);
    const RECT* suggested = reinterpret_cast<const RECT*>(lParam);
    SetWindowPos(hwnd, nullptr, suggested->left, suggested->top, suggested->right - suggested->left,
                 suggested->bottom - suggested->top, SWP_NOZORDER | SWP_NOACTIVATE);
    if (refocusEdit) pm.SetFocus(focus);
    pm.Invalidate();
    return 0;
}

}  // namespace dui::dpi
