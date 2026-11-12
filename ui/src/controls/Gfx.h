#pragma once

#include "app/Dui.h"

// GDI+ helpers shared by the custom controls. All geometry inputs are 96-DPI values scaled through
// the owning CPaintManagerUI (Constitution VI). Colors use DuiLib's #AARRGGBB notation.
namespace dui::gfx {

Gdiplus::Color ParseColor(LPCTSTR s, Gdiplus::Color fallback = Gdiplus::Color(0, 0, 0, 0));
bool ParseColorPair(LPCTSTR s, Gdiplus::Color& a, Gdiplus::Color& b);
Gdiplus::Color FromDuiColor(DWORD argb);
Gdiplus::Color WithAlpha(Gdiplus::Color c, BYTE alpha);
Gdiplus::Color Mix(Gdiplus::Color c, Gdiplus::Color with, float t);  // t=0 -> c, t=1 -> with

Gdiplus::RectF ToRectF(const RECT& rc);

// Corners: bit 0 TL, 1 TR, 2 BR, 3 BL.
enum Corner { kTL = 1, kTR = 2, kBR = 4, kBL = 8, kAll = 15 };
void AddRoundRect(Gdiplus::GraphicsPath& path, const Gdiplus::RectF& r, float radius, int corners = kAll);

void Prepare(Gdiplus::Graphics& g);  // AA, half-pixel offset, AA text
void PrepareText(Gdiplus::Graphics& g);  // ClearType text rendering (DrawText / MeasureText)

int ScalePercent(CControlUI* c);
float S(CControlUI* c, float px96);  // exact scaled float
int SI(CControlUI* c, int px96);     // rounded scaled int (never collapses to 0)

struct TextOptions {
    UINT align = DT_LEFT | DT_VCENTER;  // DT_LEFT/DT_CENTER/DT_RIGHT + DT_TOP/DT_VCENTER/DT_BOTTOM
    bool wordBreak = false;
    bool ellipsis = false;
    bool prefix = true;      // render "&X" as underlined X (mnemonics)
    bool underline = false;  // whole-text underline (links)
};
void DrawText(HDC hdc, CPaintManagerUI* pm, int font, const std::wstring& text, const Gdiplus::RectF& rc,
              Gdiplus::Color color, const TextOptions& opt);
Gdiplus::SizeF MeasureText(HDC hdc, CPaintManagerUI* pm, int font, const std::wstring& text, float maxWidth,
                           const TextOptions& opt);
std::wstring StripPrefix(const std::wstring& text);  // "浏览(&B)" -> "浏览(B)"
wchar_t PrefixChar(const std::wstring& text);        // "浏览(&B)" -> 'B'

// 2 px keyboard focus ring (T074); drawn only while UiState::focusCues is set.
void DrawFocusRing(Gdiplus::Graphics& g, CControlUI* c, const Gdiplus::RectF& rc, float radius96, bool onDark);

// Premultiplied 32bpp top-down DIB section helper.
HBITMAP CreateDib(int w, int h, void** bits);

}  // namespace dui::gfx
