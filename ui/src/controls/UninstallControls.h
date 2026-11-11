#pragma once

#include "a11y/AccTypes.h"
#include "app/Dui.h"
#include "controls/Gfx.h"

// Controls used by the uninstaller pages (specs/002-modern-uninstaller-ui). Everything is drawn with GDI+
// from 96-DPI values, so there are no bitmaps to keep at six scales (Constitution III / VI).
namespace dui {

// Horizontal gradient strip (the caption bar of the survey page, design figure 2).
// Attribute: colors="#FF4C7BB5,#FF7D4285,#FFA1005B" (2-3 colour stops, evenly spaced).
class GradientBarUI : public CControlUI {
public:
    LPCTSTR GetClass() const override { return L"GradientBarUI"; }
    LPVOID GetInterface(LPCTSTR name) override;
    void SetAttribute(LPCTSTR name, LPCTSTR value) override;
    bool DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) override;

private:
    Gdiplus::Color stops_[3] = {Gdiplus::Color(255, 0x4C, 0x7B, 0xB5), Gdiplus::Color(255, 0x7D, 0x42, 0x85),
                                Gdiplus::Color(255, 0xA1, 0x00, 0x5B)};
    int count_ = 3;
};

// The translucent "recycle" mark of the confirmation page (design figure 1): three arrows chasing each
// other around the centre. Attribute: color="#A6FFFFFF". Purely decorative (no mouse, no focus).
class RecycleIconUI : public CControlUI {
public:
    LPCTSTR GetClass() const override { return L"RecycleIconUI"; }
    LPVOID GetInterface(LPCTSTR name) override;
    void SetAttribute(LPCTSTR name, LPCTSTR value) override;
    bool DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) override;

private:
    Gdiplus::Color color_{0xA6, 255, 255, 255};
};

// Item of the in-window drop-down list (InstallerWindow::ShowMenu): left-aligned text, light-blue wash while hot or
// keyboard-active. Attribute: menuhot="#FFE3F2FA".
class MenuItemUI : public CButtonUI {
public:
    LPCTSTR GetClass() const override { return L"MenuItemUI"; }
    LPVOID GetInterface(LPCTSTR name) override;
    void SetAttribute(LPCTSTR name, LPCTSTR value) override;
    bool DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) override;
    void SetActive(bool active);

private:
    Gdiplus::Color hot_{255, 0xE3, 0xF2, 0xFA};
    bool active_ = false;
};

// Drop-down box with a flat square look (design figure 2, contact type): a field with a vector chevron. DuiLib's
// own popup window cannot be used: it is a separate window with its own paint manager, so it ignores the DPI scale
// and the window fonts. Activating the box sends the "dropdown" notification; InstallerWindow answers with an
// in-window list (ShowMenu) drawn by the same manager. The items are the CComboUI list elements.
class DropDownUI : public CComboUI {
public:
    LPCTSTR GetClass() const override { return L"DropDownUI"; }
    LPVOID GetInterface(LPCTSTR name) override;
    void SetAttribute(LPCTSTR name, LPCTSTR value) override;
    void PaintStatusImage(HDC hDC) override;
    void DoEvent(TEventUI& event) override;
    // CComboUI hands its fixed size to the layout unscaled; scale it (Constitution VI).
    SIZE EstimateSize(SIZE szAvailable) override;
    bool Activate() override;

private:
    Gdiplus::Color chevron_{255, 0x11, 0x11, 0x11};
};

}  // namespace dui
