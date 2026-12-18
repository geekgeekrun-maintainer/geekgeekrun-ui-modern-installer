#pragma once

#include "a11y/AccTypes.h"
#include "app/Dui.h"
#include "controls/Gfx.h"

namespace dui {

// Rounded GDI+ button (FR-014, FR-041). style:
//   fill    - angled two-stop gradient (gradient="#14E2F0,#4A62B2" angle="20")
//   outline - transparent with a 1px border (bordercolor via textcolor), white hover wash
//   flat    - transparent; light grey hover (the "浏览(B)" button inside the path box)
// Attributes: style, gradient, angle, radius, hotlight (hover brightness factor), focusondark.
class GradientButtonUI : public CButtonUI {
public:
    enum class Style { Fill, Outline, Flat };
    LPCTSTR GetClass() const override { return L"GradientButtonUI"; }
    LPVOID GetInterface(LPCTSTR name) override;
    void SetAttribute(LPCTSTR name, LPCTSTR value) override;
    bool DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) override;
    void SetText(LPCTSTR text) override;

private:
    Style style_ = Style::Fill;
    Gdiplus::Color c1_{255, 0x14, 0xE2, 0xF0}, c2_{255, 0x4A, 0x62, 0xB2};
    float angle_ = 20.0f;
    float radius_ = 6.0f;
    float hotlight_ = 1.08f;
    bool focusOnDark_ = false;
};

// Window caption button (FR-002/003/004, design figure 2): white vector glyph; on hover a vertical
// gradient from `hovercolor` to transparent. The wash is a plain rectangle: the window / card clips it.
// Also used for the dialog card's close button (black glyph, white on hover).
// Options: glyphcolor, hoverglyphcolor, glyphsize, hoverfade="false".
class CaptionButtonUI : public CButtonUI {
public:
    LPCTSTR GetClass() const override { return L"CaptionButtonUI"; }
    LPVOID GetInterface(LPCTSTR name) override;
    void SetAttribute(LPCTSTR name, LPCTSTR value) override;
    bool DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) override;

private:
    bool close_ = false;
    Gdiplus::Color hover_{255, 0x3A, 0xA8, 0xE0};
    Gdiplus::Color glyph_{255, 255, 255, 255};  // glyphcolor
    Gdiplus::Color hoverGlyph_{0, 0, 0, 0};       // hoverglyphcolor (alpha 0 = same as glyphcolor)
    float glyphSize_ = 18.0f;                    // glyphsize (96-DPI px)
    bool hoverFade_ = true;                      // hoverfade="false": solid hover fill
};

// Check box with a vector box/tick (FR-013, FR-042). theme="light" (white box, dark border) or "dark"
// (translucent box, white border). Attributes: boxsize, checkcolor, theme, gap.
class VectorCheckBoxUI : public COptionUI {
public:
    LPCTSTR GetClass() const override { return L"VectorCheckBoxUI"; }
    LPVOID GetInterface(LPCTSTR name) override;
    void SetAttribute(LPCTSTR name, LPCTSTR value) override;
    bool DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) override;
    SIZE EstimateSize(SIZE szAvailable) override;
    void SetText(LPCTSTR text) override;
    void Flash();  // brief highlight used by "please accept the agreement" (FR-015)
    void DoEvent(TEventUI& event) override;

private:
    float boxSize_ = 22.0f;
    float gap_ = 10.0f;
    bool dark_ = false;
    Gdiplus::Color check_{255, 0x14, 0xA8, 0xE0};
    Gdiplus::Color borderColor_{0, 0, 0, 0};  // optional bordercolor override; alpha 0 keeps theme default
    DWORD flashUntil_ = 0;
};

// Radio button: one choice in a group. Drawn round, in the same visual language as VectorCheckBoxUI.
// The skin says VectorOption; Duilib's own COptionUI is registered as "Option" and draws no vector art.
class VectorOptionUI : public COptionUI {
public:
    LPCTSTR GetClass() const override { return L"VectorOptionUI"; }
    LPVOID GetInterface(LPCTSTR name) override;
    void SetAttribute(LPCTSTR name, LPCTSTR value) override;
    bool DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) override;
    SIZE EstimateSize(SIZE szAvailable) override;
    void SetText(LPCTSTR text) override;

private:
    float boxSize_ = 22.0f;
    float gap_ = 10.0f;
    bool dark_ = false;
    Gdiplus::Color accent_{255, 0x14, 0xA8, 0xE0};
};

// Hyperlink text (FR-013): link colour, underline + hand cursor on hover, focusable, Enter/Space/click
// send DUI_MSGTYPE_LINK.
class LinkTextUI : public CLabelUI {
public:
    LPCTSTR GetClass() const override { return L"LinkTextUI"; }
    LPVOID GetInterface(LPCTSTR name) override;
    UINT GetControlFlags() const override;
    void DoEvent(TEventUI& event) override;
    bool Activate() override;
    void PaintText(HDC hDC) override;
    void PaintStatusImage(HDC hDC) override;
    SIZE EstimateSize(SIZE szAvailable) override;

private:
    bool hot_ = false;
};

}  // namespace dui
