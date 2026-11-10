#include "app/NsisWindowHider.h"

namespace dui {

void NsisWindowHider::Hide(HWND hwnd) {
    if (!hwnd || hidden_) return;
    hwnd_ = hwnd;
    exStyle_ = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
    GetWindowRect(hwnd, &rect_);
    SetWindowLongPtrW(hwnd, GWL_EXSTYLE, (exStyle_ | WS_EX_LAYERED | WS_EX_TOOLWINDOW) & ~WS_EX_APPWINDOW);
    SetLayeredWindowAttributes(hwnd, 0, 0, LWA_ALPHA);
    SetWindowPos(hwnd, HWND_BOTTOM, -32000, -32000, 0, 0, SWP_NOSIZE | SWP_NOACTIVATE);
    EnableWindow(hwnd, FALSE);
    hidden_ = true;
}

void NsisWindowHider::Restore() {
    if (!hidden_ || !IsWindow(hwnd_)) {
        hidden_ = false;
        return;
    }
    EnableWindow(hwnd_, TRUE);
    SetWindowLongPtrW(hwnd_, GWL_EXSTYLE, exStyle_);
    SetWindowPos(hwnd_, nullptr, rect_.left, rect_.top, 0, 0,
                 SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
    hidden_ = false;
}

}  // namespace dui
