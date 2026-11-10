#pragma once

#include <windows.h>

// Makes NSIS's own main window invisible and inert while the DuiLib window presents the UI
// (research R3): off-screen, fully transparent, no taskbar button, disabled.
namespace dui {

class NsisWindowHider {
public:
    void Hide(HWND hwnd);
    void Restore();

private:
    HWND hwnd_ = nullptr;
    LONG_PTR exStyle_ = 0;
    RECT rect_{};
    bool hidden_ = false;
};

}  // namespace dui
