#pragma once

#include "app/Dui.h"

// Per-Monitor-v2 DPI handling for the installer window (Constitution VI, research R2).
namespace dui::dpi {

// DPI the window should start with: DUI_FORCE_SCALE if set, else the monitor under the cursor
// (where the user launched the installer, FR-001 / analyze F2).
int InitialDpi(HMONITOR* monitor = nullptr);

// Applies a DPI to the paint manager (rescales fonts, sizes, images).
void Apply(CPaintManagerUI& pm, int dpi);

// WM_DPICHANGED: rescale, move to the suggested rectangle, refresh native child windows.
LRESULT OnDpiChanged(CPaintManagerUI& pm, HWND hwnd, WPARAM wParam, LPARAM lParam);

}  // namespace dui::dpi
