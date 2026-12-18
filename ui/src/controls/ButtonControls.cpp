#include "controls/ButtonControls.h"

#include <cmath>

namespace dui {
namespace {

Gdiplus::Color Brighten(Gdiplus::Color c, float f) {
    auto ch = [f](BYTE v) { return static_cast<BYTE>((std::min)(255.0f, v * f)); };
    return Gdiplus::Color(c.GetA(), ch(c.GetR()), ch(c.GetG()), ch(c.GetB()));
}

std::wstring ButtonText(CControlUI* c) { return std::wstring(c->GetText().GetData()); }

void ApplyMnemonic(CControlUI* c, LPCTSTR text) {
    // Also clears a previous mnemonic: dialog buttons are reused with different labels.
    c->SetShortcut(gfx::PrefixChar(text ? text : L""));
}

}  // namespace

// ---------------------------------------------------------------- GradientButtonUI

LPVOID GradientButtonUI::GetInterface(LPCTSTR name) {
    if (_tcsicmp(name, L"GradientButton") == 0) return this;
    return CButtonUI::GetInterface(name);
}

void GradientButtonUI::SetText(LPCTSTR text) {
    CButtonUI::SetText(text);
    ApplyMnemonic(this, GetText());
}

void GradientButtonUI::SetAttribute(LPCTSTR name, LPCTSTR value) {
    if (_tcsicmp(name, L"style") == 0) {
        style_ = _tcsicmp(value, L"outline") == 0 ? Style::Outline : _tcsicmp(value, L"flat") == 0 ? Style::Flat : Style::Fill;
    } else if (_tcsicmp(name, L"gradient") == 0) {
        gfx::ParseColorPair(value, c1_, c2_);
    } else if (_tcsicmp(name, L"angle") == 0) {
        angle_ = static_cast<float>(_wtof(value));
    } else if (_tcsicmp(name, L"radius") == 0) {
        radius_ = static_cast<float>(_wtof(value));
    } else if (_tcsicmp(name, L"hotlight") == 0) {
        hotlight_ = static_cast<float>(_wtof(value));
    } else if (_tcsicmp(name, L"focusondark") == 0) {
        focusOnDark_ = _tcsicmp(value, L"true") == 0;
    } else {
        CButtonUI::SetAttribute(name, value);
        if (_tcsicmp(name, L"text") == 0) ApplyMnemonic(this, GetText());
    }
}

bool GradientButtonUI::DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) {
    const bool enabled = IsEnabled();
    const bool hot = enabled && (m_uButtonState & UISTATE_HOT);
    const bool pushed = enabled && (m_uButtonState & UISTATE_PUSHED);
    Gdiplus::RectF r = gfx::ToRectF(m_rcItem);
    {
        Gdiplus::Graphics g(hDC);
        gfx::Prepare(g);
        Gdiplus::GraphicsPath path;
        const float radius = gfx::S(this, radius_);
        switch (style_) {
        case Style::Fill: {
            Gdiplus::Color a = c1_, b = c2_;
            if (pushed) {
                a = Brighten(a, 0.88f);
                b = Brighten(b, 0.88f);
            } else if (hot) {
                a = Brighten(a, hotlight_);
                b = Brighten(b, hotlight_);
            }
            if (!enabled) {
                a = gfx::WithAlpha(a, 110);
                b = gfx::WithAlpha(b, 110);
            }
            gfx::AddRoundRect(path, r, radius);
            Gdiplus::LinearGradientBrush brush(r, a, b, angle_, TRUE);
            g.FillPath(&brush, &path);
            break;
        }
        case Style::Outline: {
            const float bw = gfx::S(this, 1.0f);
            Gdiplus::RectF rr = r;
            rr.Inflate(-bw / 2, -bw / 2);
            gfx::AddRoundRect(path, rr, radius);
            Gdiplus::Color border = gfx::FromDuiColor(m_dwTextColor ? m_dwTextColor : 0xFFFFFFFF);
            if (hot || pushed) {
                // Wash in the border colour: visible on the dark finish page and on white dialog cards.
                Gdiplus::SolidBrush wash(gfx::WithAlpha(border, static_cast<BYTE>(pushed ? 48 : 22)));
                g.FillPath(&wash, &path);
            }
            if (!enabled) border = gfx::WithAlpha(border, 110);
            Gdiplus::Pen pen(border, bw);
            g.DrawPath(&pen, &path);
            break;
        }
        case Style::Flat: {
            path.AddRectangle(r);  // the RoundBox around it clips the corners
            if (hot || pushed) {
                Gdiplus::SolidBrush wash(pushed ? Gdiplus::Color(255, 0xE2, 0xE6, 0xEA) : Gdiplus::Color(255, 0xEE, 0xF1, 0xF4));
                g.FillPath(&wash, &path);
            }
            break;
        }
        }
        if (IsFocused()) gfx::DrawFocusRing(g, this, r, radius_, focusOnDark_);
    }
    DWORD color = m_dwTextColor ? m_dwTextColor : 0xFFFFFFFF;
    if (!enabled) color = m_dwDisabledTextColor ? m_dwDisabledTextColor : ((color & 0x00FFFFFF) | 0x99000000);
    gfx::TextOptions opt;
    opt.align = DT_CENTER | DT_VCENTER;
    gfx::DrawText(hDC, m_pManager, m_iFont, ButtonText(this), r, gfx::FromDuiColor(color), opt);
    return true;
}

// ---------------------------------------------------------------- CaptionButtonUI

LPVOID CaptionButtonUI::GetInterface(LPCTSTR name) {
    if (_tcsicmp(name, L"CaptionButton") == 0) return this;
    return CButtonUI::GetInterface(name);
}

void CaptionButtonUI::SetAttribute(LPCTSTR name, LPCTSTR value) {
    if (_tcsicmp(name, L"glyph") == 0) close_ = _tcsicmp(value, L"close") == 0;
    else if (_tcsicmp(name, L"hovercolor") == 0) hover_ = gfx::ParseColor(value, hover_);
    else if (_tcsicmp(name, L"glyphcolor") == 0) glyph_ = gfx::ParseColor(value, glyph_);
    else if (_tcsicmp(name, L"hoverglyphcolor") == 0) hoverGlyph_ = gfx::ParseColor(value, hoverGlyph_);
    else if (_tcsicmp(name, L"glyphsize") == 0) glyphSize_ = static_cast<float>(_wtof(value));
    else if (_tcsicmp(name, L"hoverfade") == 0) hoverFade_ = _tcsicmp(value, L"false") != 0;
    else CButtonUI::SetAttribute(name, value);
}

bool CaptionButtonUI::DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) {
    const bool enabled = IsEnabled();
    // DUI_FORCE_HOVER=<name>: review screenshots of the hover state (design figure 2) without moving the mouse.
    static const std::wstring forcedHover = GetEnv(L"DUI_FORCE_HOVER");
    const bool forced = !forcedHover.empty() && forcedHover == GetName().GetData();
    const bool hot = enabled && ((m_uButtonState & (UISTATE_HOT | UISTATE_PUSHED)) || forced);
    const bool pushed = enabled && (m_uButtonState & UISTATE_PUSHED);
    const Gdiplus::RectF r = gfx::ToRectF(m_rcItem);
    Gdiplus::Graphics g(hDC);
    gfx::Prepare(g);
    if (hot) {
        Gdiplus::Color top = pushed ? gfx::Mix(hover_, Gdiplus::Color(255, 0, 0, 0), 0.15f) : hover_;
        // Always a plain rectangle: the window / card it sits in clips it to its own (rounded or square) frame
        // (RootUI corner mask, BoxUI clip, DWM corners), so no blank corner is left on a square frame.
        Gdiplus::GraphicsPath path;
        path.AddRectangle(r);
        if (hoverFade_) {
            Gdiplus::LinearGradientBrush brush(Gdiplus::PointF(r.X, r.Y - 1), Gdiplus::PointF(r.X, r.GetBottom()), top,
                                               gfx::WithAlpha(top, 0));
            g.FillPath(&brush, &path);
        } else {
            Gdiplus::SolidBrush brush(top);
            g.FillPath(&brush, &path);
        }
    }
    const float cx = r.X + r.Width / 2, cy = r.Y + r.Height / 2;
    const float half = gfx::S(this, glyphSize_ / 2);  // 18 px glyphs by default, like the design (figure 1)
    const float stroke = gfx::S(this, (std::max)(1.5f, 2.2f * glyphSize_ / 18.0f));
    const Gdiplus::Color glyph = hot && hoverGlyph_.GetA() ? hoverGlyph_ : glyph_;
    Gdiplus::Pen pen(enabled ? glyph : gfx::WithAlpha(glyph, 100), stroke);
    pen.SetStartCap(Gdiplus::LineCapFlat);
    pen.SetEndCap(Gdiplus::LineCapFlat);
    if (close_) {
        g.DrawLine(&pen, cx - half, cy - half, cx + half, cy + half);
        g.DrawLine(&pen, cx - half, cy + half, cx + half, cy - half);
    } else {
        pen.SetWidth(gfx::S(this, 3.0f));
        g.DrawLine(&pen, cx - half, cy + gfx::S(this, 5.0f), cx + half, cy + gfx::S(this, 5.0f));
    }
    if (IsFocused()) gfx::DrawFocusRing(g, this, r, 2.0f, true);
    return true;
}

// ---------------------------------------------------------------- VectorCheckBoxUI

LPVOID VectorCheckBoxUI::GetInterface(LPCTSTR name) {
    if (_tcsicmp(name, L"VectorCheckBox") == 0) return this;
    return COptionUI::GetInterface(name);
}

void VectorCheckBoxUI::SetText(LPCTSTR text) {
    COptionUI::SetText(text);
    ApplyMnemonic(this, GetText());
}

void VectorCheckBoxUI::SetAttribute(LPCTSTR name, LPCTSTR value) {
    if (_tcsicmp(name, L"boxsize") == 0) boxSize_ = static_cast<float>(_wtof(value));
    else if (_tcsicmp(name, L"gap") == 0) gap_ = static_cast<float>(_wtof(value));
    else if (_tcsicmp(name, L"theme") == 0) dark_ = _tcsicmp(value, L"dark") == 0;
    else if (_tcsicmp(name, L"checkcolor") == 0) check_ = gfx::ParseColor(value, check_);
    else if (_tcsicmp(name, L"bordercolor") == 0) borderColor_ = gfx::ParseColor(value, borderColor_);
    else {
        COptionUI::SetAttribute(name, value);
        if (_tcsicmp(name, L"text") == 0) ApplyMnemonic(this, GetText());
    }
}

void VectorCheckBoxUI::Flash() {
    flashUntil_ = GetTickCount() + 900;
    if (m_pManager) m_pManager->SetTimer(this, 7, 30);
    Invalidate();
}

void VectorCheckBoxUI::DoEvent(TEventUI& event) {
    if (event.Type == UIEVENT_TIMER && event.wParam == 7) {
        if (GetTickCount() >= flashUntil_) m_pManager->KillTimer(this, 7);
        Invalidate();
        return;
    }
    COptionUI::DoEvent(event);
}

SIZE VectorCheckBoxUI::EstimateSize(SIZE szAvailable) {
    SIZE sz = CControlUI::EstimateSize(szAvailable);
    if (GetFixedWidth() == 0) {
        const auto text = gfx::MeasureText(m_pManager->GetPaintDC(), m_pManager, m_iFont, GetText().GetData(), 0, {});
        sz.cx = gfx::SI(this, static_cast<int>(boxSize_ + gap_)) + static_cast<LONG>(std::ceil(text.Width)) + 2;
    }
    return sz;
}

bool VectorCheckBoxUI::DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) {
    const bool checked = IsSelected();
    const bool hot = IsEnabled() && (m_uButtonState & UISTATE_HOT);
    const float box = gfx::S(this, boxSize_);
    const Gdiplus::RectF all = gfx::ToRectF(m_rcItem);
    Gdiplus::RectF b(all.X + gfx::S(this, 1.0f), all.Y + (all.Height - box) / 2, box, box);
    {
        Gdiplus::Graphics g(hDC);
        gfx::Prepare(g);
        Gdiplus::GraphicsPath path;
        gfx::AddRoundRect(path, b, gfx::S(this, 2.0f));
        const float bw = gfx::S(this, 1.5f);
        // Flash: blend the border towards an attention colour (agreement not accepted, FR-015).
        float flash = 0.0f;
        const DWORD now = GetTickCount();
        if (now < flashUntil_) flash = 0.5f + 0.5f * std::sin((flashUntil_ - now) / 900.0f * 6.2832f * 3);
        Gdiplus::Color border = dark_ ? Gdiplus::Color(255, 255, 255, 255) : Gdiplus::Color(255, 0x22, 0x22, 0x22);
        const bool customBorder = borderColor_.GetA() != 0;
        if (customBorder) border = borderColor_;
        if (hot && !customBorder) border = dark_ ? border : Gdiplus::Color(255, 0x1F, 0x6F, 0xD6);
        if (flash > 0.0f) border = gfx::Mix(border, Gdiplus::Color(255, 0xE8, 0x3A, 0x3A), flash);
        if (checked) {
            Gdiplus::LinearGradientBrush fill(b, check_, gfx::Mix(check_, Gdiplus::Color(255, 0x4A, 0x62, 0xB2), 0.6f),
                                              45.0f, TRUE);
            g.FillPath(&fill, &path);
        } else {
            Gdiplus::SolidBrush fill(dark_ ? Gdiplus::Color(40, 255, 255, 255) : Gdiplus::Color(255, 255, 255, 255));
            g.FillPath(&fill, &path);
        }
        Gdiplus::Pen pen(checked && !dark_ && !customBorder ? check_ : border, flash > 0.0f ? bw * 1.6f : bw);
        g.DrawPath(&pen, &path);
        if (checked) {
            Gdiplus::Pen tick(Gdiplus::Color(255, 255, 255, 255), gfx::S(this, 2.0f));
            tick.SetLineJoin(Gdiplus::LineJoinRound);
            tick.SetStartCap(Gdiplus::LineCapRound);
            tick.SetEndCap(Gdiplus::LineCapRound);
            const Gdiplus::PointF pts[3] = {{b.X + box * 0.22f, b.Y + box * 0.52f},
                                            {b.X + box * 0.42f, b.Y + box * 0.72f},
                                            {b.X + box * 0.80f, b.Y + box * 0.28f}};
            g.DrawLines(&tick, pts, 3);
        }
        if (IsFocused()) gfx::DrawFocusRing(g, this, b, 2.0f, dark_);
    }
    const std::wstring text = GetText().GetData();
    if (!text.empty()) {
        Gdiplus::RectF tr(b.GetRight() + gfx::S(this, gap_), all.Y, all.GetRight() - b.GetRight() - gfx::S(this, gap_),
                          all.Height);
        gfx::TextOptions opt;
        opt.align = DT_LEFT | DT_VCENTER;
        gfx::DrawText(hDC, m_pManager, m_iFont, text, tr, gfx::FromDuiColor(m_dwTextColor ? m_dwTextColor : 0xFF222222), opt);
    }
    return true;
}

// ---------------------------------------------------------------- VectorOptionUI

LPVOID VectorOptionUI::GetInterface(LPCTSTR name) {
    if (_tcsicmp(name, L"VectorOption") == 0) return this;
    return COptionUI::GetInterface(name);  // still answers to DUI_CTR_OPTION, so MSAA sees a radio
}

void VectorOptionUI::SetText(LPCTSTR text) {
    COptionUI::SetText(text);
    ApplyMnemonic(this, GetText());
}

void VectorOptionUI::SetAttribute(LPCTSTR name, LPCTSTR value) {
    if (_tcsicmp(name, L"boxsize") == 0) boxSize_ = static_cast<float>(_wtof(value));
    else if (_tcsicmp(name, L"gap") == 0) gap_ = static_cast<float>(_wtof(value));
    else if (_tcsicmp(name, L"theme") == 0) dark_ = _tcsicmp(value, L"dark") == 0;
    else if (_tcsicmp(name, L"checkcolor") == 0) accent_ = gfx::ParseColor(value, accent_);
    else {
        COptionUI::SetAttribute(name, value);
        if (_tcsicmp(name, L"text") == 0) ApplyMnemonic(this, GetText());
    }
}

SIZE VectorOptionUI::EstimateSize(SIZE szAvailable) {
    SIZE sz = CControlUI::EstimateSize(szAvailable);
    if (GetFixedWidth() == 0) {
        const auto text = gfx::MeasureText(m_pManager->GetPaintDC(), m_pManager, m_iFont, GetText().GetData(), 0, {});
        sz.cx = gfx::SI(this, static_cast<int>(boxSize_ + gap_)) + static_cast<LONG>(std::ceil(text.Width)) + 2;
    }
    return sz;
}

bool VectorOptionUI::DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) {
    const bool checked = IsSelected();
    const bool hot = IsEnabled() && (m_uButtonState & UISTATE_HOT);
    const float box = gfx::S(this, boxSize_);
    const Gdiplus::RectF all = gfx::ToRectF(m_rcItem);
    const Gdiplus::RectF b(all.X + gfx::S(this, 1.0f), all.Y + (all.Height - box) / 2, box, box);
    {
        Gdiplus::Graphics g(hDC);
        gfx::Prepare(g);
        Gdiplus::GraphicsPath path;
        path.AddEllipse(b);
        const float bw = gfx::S(this, 1.5f);
        Gdiplus::Color border = dark_ ? Gdiplus::Color(255, 255, 255, 255) : Gdiplus::Color(255, 0x22, 0x22, 0x22);
        if (hot) border = dark_ ? border : Gdiplus::Color(255, 0x1F, 0x6F, 0xD6);
        Gdiplus::SolidBrush fill(dark_ ? Gdiplus::Color(40, 255, 255, 255) : Gdiplus::Color(255, 255, 255, 255));
        g.FillPath(&fill, &path);
        Gdiplus::Pen pen(checked && !dark_ ? accent_ : border, bw);
        g.DrawPath(&pen, &path);
        if (checked) {
            const float dot = box * 0.42f;
            const Gdiplus::RectF inner(b.X + (box - dot) / 2, b.Y + (box - dot) / 2, dot, dot);
            Gdiplus::SolidBrush dotBrush(accent_);
            g.FillEllipse(&dotBrush, inner);
        }
        if (IsFocused()) gfx::DrawFocusRing(g, this, b, 2.0f, dark_);
    }
    const std::wstring text = GetText().GetData();
    if (!text.empty()) {
        Gdiplus::RectF tr(b.GetRight() + gfx::S(this, gap_), all.Y, all.GetRight() - b.GetRight() - gfx::S(this, gap_),
                          all.Height);
        gfx::TextOptions opt;
        opt.align = DT_LEFT | DT_VCENTER;
        gfx::DrawText(hDC, m_pManager, m_iFont, text, tr, gfx::FromDuiColor(m_dwTextColor ? m_dwTextColor : 0xFF222222), opt);
    }
    return true;
}

// ---------------------------------------------------------------- LinkTextUI

LPVOID LinkTextUI::GetInterface(LPCTSTR name) {
    if (_tcsicmp(name, L"LinkText") == 0) return this;
    return CLabelUI::GetInterface(name);
}

UINT LinkTextUI::GetControlFlags() const {
    return IsEnabled() ? (UIFLAG_TABSTOP | UIFLAG_SETCURSOR) : 0;
}

bool LinkTextUI::Activate() {
    if (!CControlUI::Activate()) return false;
    if (m_pManager) m_pManager->SendNotify(this, DUI_MSGTYPE_LINK);
    return true;
}

void LinkTextUI::DoEvent(TEventUI& event) {
    switch (event.Type) {
    case UIEVENT_SETCURSOR:
        ::SetCursor(::LoadCursor(nullptr, IDC_HAND));
        return;
    case UIEVENT_MOUSEENTER:
        hot_ = true;
        Invalidate();
        return;
    case UIEVENT_MOUSELEAVE:
        hot_ = false;
        Invalidate();
        return;
    case UIEVENT_BUTTONDOWN:
        return;
    case UIEVENT_BUTTONUP:
        if (::PtInRect(&m_rcItem, event.ptMouse)) Activate();
        return;
    case UIEVENT_KEYDOWN:
        if (event.chKey == VK_RETURN || event.chKey == VK_SPACE) {
            Activate();
            return;
        }
        break;
    case UIEVENT_SETFOCUS:
    case UIEVENT_KILLFOCUS:
        Invalidate();
        break;
    default:
        break;
    }
    CLabelUI::DoEvent(event);
}

void LinkTextUI::PaintStatusImage(HDC hDC) {
    if (!IsFocused()) return;
    Gdiplus::Graphics g(hDC);
    gfx::Prepare(g);
    gfx::DrawFocusRing(g, this, gfx::ToRectF(m_rcItem), 2.0f, false);
}

void LinkTextUI::PaintText(HDC hDC) {
    gfx::TextOptions opt;
    opt.align = DT_LEFT | DT_VCENTER;
    opt.underline = hot_ || IsFocused();
    const DWORD color = m_dwTextColor ? m_dwTextColor : 0xFF00B4E6;
    gfx::DrawText(hDC, m_pManager, m_iFont, GetText().GetData(), gfx::ToRectF(m_rcItem),
                  gfx::FromDuiColor(hot_ ? (color & 0x00FFFFFF) | 0xFF000000 : color), opt);
}

SIZE LinkTextUI::EstimateSize(SIZE szAvailable) {
    SIZE sz = CControlUI::EstimateSize(szAvailable);
    if (GetFixedWidth() == 0) {
        const auto text = gfx::MeasureText(m_pManager->GetPaintDC(), m_pManager, m_iFont, GetText().GetData(), 0, {});
        sz.cx = static_cast<LONG>(std::ceil(text.Width)) + 2;
    }
    return sz;
}

}  // namespace dui
