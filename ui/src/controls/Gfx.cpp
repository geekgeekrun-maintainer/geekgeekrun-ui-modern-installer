#include "controls/Gfx.h"

#include <cwctype>

#include "core/Scale.h"

namespace dui::gfx {

Gdiplus::Color ParseColor(LPCTSTR s, Gdiplus::Color fallback) {
    if (!s) return fallback;
    while (*s == L' ') ++s;
    if (*s == L'#') ++s;
    const size_t len = wcslen(s);
    wchar_t* end = nullptr;
    const unsigned long v = wcstoul(s, &end, 16);
    const size_t digits = static_cast<size_t>(end - s);
    if (digits == 8 && len >= 8) {
        return Gdiplus::Color(static_cast<BYTE>(v >> 24), static_cast<BYTE>(v >> 16), static_cast<BYTE>(v >> 8),
                              static_cast<BYTE>(v));
    }
    if (digits == 6 && len >= 6) {
        return Gdiplus::Color(255, static_cast<BYTE>(v >> 16), static_cast<BYTE>(v >> 8), static_cast<BYTE>(v));
    }
    return fallback;
}

bool ParseColorPair(LPCTSTR s, Gdiplus::Color& a, Gdiplus::Color& b) {
    if (!s) return false;
    const wchar_t* comma = wcschr(s, L',');
    if (!comma) {
        a = b = ParseColor(s);
        return true;
    }
    std::wstring first(s, comma);
    a = ParseColor(first.c_str());
    b = ParseColor(comma + 1);
    return true;
}

Gdiplus::Color FromDuiColor(DWORD argb) {
    return Gdiplus::Color(static_cast<BYTE>(argb >> 24), static_cast<BYTE>(argb >> 16), static_cast<BYTE>(argb >> 8),
                          static_cast<BYTE>(argb));
}

Gdiplus::Color WithAlpha(Gdiplus::Color c, BYTE alpha) {
    return Gdiplus::Color(static_cast<BYTE>(c.GetA() * alpha / 255), c.GetR(), c.GetG(), c.GetB());
}

Gdiplus::Color Mix(Gdiplus::Color c, Gdiplus::Color with, float t) {
    auto lerp = [t](BYTE x, BYTE y) { return static_cast<BYTE>(x + (y - x) * t + 0.5f); };
    return Gdiplus::Color(lerp(c.GetA(), with.GetA()), lerp(c.GetR(), with.GetR()), lerp(c.GetG(), with.GetG()),
                          lerp(c.GetB(), with.GetB()));
}

Gdiplus::RectF ToRectF(const RECT& rc) {
    return Gdiplus::RectF(static_cast<float>(rc.left), static_cast<float>(rc.top),
                          static_cast<float>(rc.right - rc.left), static_cast<float>(rc.bottom - rc.top));
}

void AddRoundRect(Gdiplus::GraphicsPath& path, const Gdiplus::RectF& r, float radius, int corners) {
    const float d = radius * 2.0f;
    if (radius <= 0.0f || d > r.Width || d > r.Height) {
        path.AddRectangle(r);
        return;
    }
    const float x = r.X, y = r.Y, w = r.Width, h = r.Height;
    if (corners & kTL) path.AddArc(x, y, d, d, 180, 90); else path.AddLine(x, y, x, y);
    if (corners & kTR) path.AddArc(x + w - d, y, d, d, 270, 90); else path.AddLine(x + w, y, x + w, y);
    if (corners & kBR) path.AddArc(x + w - d, y + h - d, d, d, 0, 90); else path.AddLine(x + w, y + h, x + w, y + h);
    if (corners & kBL) path.AddArc(x, y + h - d, d, d, 90, 90); else path.AddLine(x, y + h, x, y + h);
    path.CloseFigure();
}

void Prepare(Gdiplus::Graphics& g) {
    g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
    g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHalf);
    g.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);
    g.SetCompositingQuality(Gdiplus::CompositingQualityHighQuality);
}

// Text: ClearType (grid-fitted), like GDI / the web page. GDI+'s grey-scale anti-aliasing renders
// Microsoft YaHei UI Regular so thin that it reads as Light. Every text is drawn on an opaque background
// (pages, cards, buttons), which ClearType needs.
void PrepareText(Gdiplus::Graphics& g) {
    g.SetTextRenderingHint(Gdiplus::TextRenderingHintClearTypeGridFit);
}

int ScalePercent(CControlUI* c) {
    if (!c || !c->GetManager()) return 100;
    return static_cast<int>(c->GetManager()->GetDPIObj()->GetScale());
}

float S(CControlUI* c, float px96) { return core::ScaleF(px96, ScalePercent(c)); }
int SI(CControlUI* c, int px96) { return core::ScalePx(px96, ScalePercent(c)); }

namespace {
void ConfigureFormat(Gdiplus::StringFormat& fmt, const TextOptions& opt) {
    if (opt.align & DT_CENTER) fmt.SetAlignment(Gdiplus::StringAlignmentCenter);
    else if (opt.align & DT_RIGHT) fmt.SetAlignment(Gdiplus::StringAlignmentFar);
    else fmt.SetAlignment(Gdiplus::StringAlignmentNear);
    if (opt.align & DT_VCENTER) fmt.SetLineAlignment(Gdiplus::StringAlignmentCenter);
    else if (opt.align & DT_BOTTOM) fmt.SetLineAlignment(Gdiplus::StringAlignmentFar);
    else fmt.SetLineAlignment(Gdiplus::StringAlignmentNear);
    INT flags = Gdiplus::StringFormatFlagsNoClip;
    if (!opt.wordBreak) flags |= Gdiplus::StringFormatFlagsNoWrap;
    fmt.SetFormatFlags(flags);
    fmt.SetTrimming(opt.ellipsis ? Gdiplus::StringTrimmingEllipsisCharacter : Gdiplus::StringTrimmingNone);
    fmt.SetHotkeyPrefix(opt.prefix ? Gdiplus::HotkeyPrefixShow : Gdiplus::HotkeyPrefixNone);
}
}  // namespace

void DrawText(HDC hdc, CPaintManagerUI* pm, int font, const std::wstring& text, const Gdiplus::RectF& rc,
              Gdiplus::Color color, const TextOptions& opt) {
    if (text.empty() || !pm) return;
    Gdiplus::Graphics g(hdc);
    Prepare(g);
    PrepareText(g);
    Gdiplus::Font base(hdc, pm->GetFont(font));
    Gdiplus::StringFormat fmt;
    ConfigureFormat(fmt, opt);
    Gdiplus::SolidBrush brush(color);
    if (opt.underline) {
        Gdiplus::FontFamily family;
        base.GetFamily(&family);
        Gdiplus::Font ul(&family, base.GetSize(), base.GetStyle() | Gdiplus::FontStyleUnderline, base.GetUnit());
        g.DrawString(text.c_str(), -1, &ul, rc, &fmt, &brush);
    } else {
        g.DrawString(text.c_str(), -1, &base, rc, &fmt, &brush);
    }
}

Gdiplus::SizeF MeasureText(HDC hdc, CPaintManagerUI* pm, int font, const std::wstring& text, float maxWidth,
                           const TextOptions& opt) {
    if (text.empty() || !pm) return Gdiplus::SizeF(0, 0);
    Gdiplus::Graphics g(hdc);
    Prepare(g);
    PrepareText(g);
    Gdiplus::Font f(hdc, pm->GetFont(font));
    Gdiplus::StringFormat fmt;
    ConfigureFormat(fmt, opt);
    Gdiplus::RectF layout(0, 0, maxWidth > 0 ? maxWidth : 100000.0f, 100000.0f);
    Gdiplus::RectF out;
    g.MeasureString(text.c_str(), -1, &f, layout, &fmt, &out);
    return Gdiplus::SizeF(out.Width, out.Height);
}

std::wstring StripPrefix(const std::wstring& text) {
    std::wstring out;
    for (size_t i = 0; i < text.size(); ++i) {
        if (text[i] == L'&') {
            if (i + 1 < text.size() && text[i + 1] == L'&') {
                out.push_back(L'&');
                ++i;
            }
            continue;
        }
        out.push_back(text[i]);
    }
    return out;
}

wchar_t PrefixChar(const std::wstring& text) {
    for (size_t i = 0; i + 1 < text.size(); ++i) {
        if (text[i] == L'&') {
            if (text[i + 1] == L'&') {
                ++i;
                continue;
            }
            return static_cast<wchar_t>(std::towupper(text[i + 1]));
        }
    }
    return 0;
}

void DrawFocusRing(Gdiplus::Graphics& g, CControlUI* c, const Gdiplus::RectF& rc, float radius96, bool onDark) {
    if (!UiState::focusCues) return;
    const float w = S(c, 2.0f);
    Gdiplus::RectF r = rc;
    r.Inflate(w * 1.5f, w * 1.5f);
    Gdiplus::GraphicsPath path;
    AddRoundRect(path, r, S(c, radius96) + w, kAll);
    Gdiplus::Pen pen(onDark ? Gdiplus::Color(255, 255, 255, 255) : Gdiplus::Color(255, 0x1F, 0x6F, 0xD6), w);
    g.DrawPath(&pen, &path);
}

HBITMAP CreateDib(int w, int h, void** bits) {
    BITMAPINFO bi{};
    bi.bmiHeader.biSize = sizeof(bi.bmiHeader);
    bi.bmiHeader.biWidth = w;
    bi.bmiHeader.biHeight = -h;  // top-down
    bi.bmiHeader.biPlanes = 1;
    bi.bmiHeader.biBitCount = 32;
    bi.bmiHeader.biCompression = BI_RGB;
    return CreateDIBSection(nullptr, &bi, DIB_RGB_COLORS, bits, nullptr, 0);
}

}  // namespace dui::gfx
