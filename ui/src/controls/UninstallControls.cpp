#include "controls/UninstallControls.h"

#include <algorithm>
#include <cmath>

namespace dui {
namespace {
constexpr float kPi = 3.14159265358979f;

void AddArcBand(Gdiplus::GraphicsPath& path, float cx, float cy, float outer, float inner, float startDeg,
                float sweepDeg) {
    const Gdiplus::RectF o(cx - outer, cy - outer, outer * 2, outer * 2);
    const Gdiplus::RectF i(cx - inner, cy - inner, inner * 2, inner * 2);
    path.StartFigure();
    path.AddArc(o, startDeg, sweepDeg);
    path.AddArc(i, startDeg + sweepDeg, -sweepDeg);
    path.CloseFigure();
}

Gdiplus::PointF OnCircle(float cx, float cy, float radius, float deg) {
    const float a = deg * kPi / 180.0f;
    return Gdiplus::PointF(cx + radius * std::cos(a), cy + radius * std::sin(a));
}
}  // namespace

// ---------------------------------------------------------------- GradientBarUI

LPVOID GradientBarUI::GetInterface(LPCTSTR name) {
    if (_tcsicmp(name, L"GradientBar") == 0) return this;
    return CControlUI::GetInterface(name);
}

void GradientBarUI::SetAttribute(LPCTSTR name, LPCTSTR value) {
    if (_tcsicmp(name, L"colors") != 0) {
        CControlUI::SetAttribute(name, value);
        return;
    }
    const std::wstring list = value;
    int n = 0;
    size_t pos = 0;
    while (n < 3 && pos < list.size()) {
        const size_t comma = list.find(L',', pos);
        const std::wstring token = list.substr(pos, comma == std::wstring::npos ? std::wstring::npos : comma - pos);
        stops_[n] = gfx::ParseColor(token.c_str(), stops_[n]);
        ++n;
        if (comma == std::wstring::npos) break;
        pos = comma + 1;
    }
    if (n >= 2) count_ = n;
    Invalidate();
}

bool GradientBarUI::DoPaint(HDC hDC, const RECT&, CControlUI*) {
    Gdiplus::Graphics g(hDC);
    const Gdiplus::RectF r = gfx::ToRectF(m_rcItem);
    Gdiplus::LinearGradientBrush brush(Gdiplus::PointF(r.X, r.Y), Gdiplus::PointF(r.GetRight(), r.Y), stops_[0],
                                       stops_[count_ - 1]);
    if (count_ == 3) {
        const Gdiplus::Color colors[3] = {stops_[0], stops_[1], stops_[2]};
        const Gdiplus::REAL positions[3] = {0.0f, 0.5f, 1.0f};
        brush.SetInterpolationColors(colors, positions, 3);
    }
    g.FillRectangle(&brush, r);
    return true;
}

// ---------------------------------------------------------------- RecycleIconUI

LPVOID RecycleIconUI::GetInterface(LPCTSTR name) {
    if (_tcsicmp(name, L"RecycleIcon") == 0) return this;
    return CControlUI::GetInterface(name);
}

void RecycleIconUI::SetAttribute(LPCTSTR name, LPCTSTR value) {
    if (_tcsicmp(name, L"color") == 0) {
        color_ = gfx::ParseColor(value, color_);
        Invalidate();
    } else {
        CControlUI::SetAttribute(name, value);
    }
}

bool RecycleIconUI::DoPaint(HDC hDC, const RECT&, CControlUI*) {
    Gdiplus::Graphics g(hDC);
    gfx::Prepare(g);
    const Gdiplus::RectF box = gfx::ToRectF(m_rcItem);
    const float size = (std::min)(box.Width, box.Height);
    const float cx = box.X + box.Width / 2, cy = box.Y + box.Height / 2;
    const float outer = size * 0.40f, inner = size * 0.24f, mid = (outer + inner) / 2;
    Gdiplus::SolidBrush brush(color_);
    for (int i = 0; i < 3; ++i) {
        const float start = -90.0f + 120.0f * i + 8.0f;  // each arrow owns a third of the circle
        const float sweep = 76.0f;
        Gdiplus::GraphicsPath path;
        path.SetFillMode(Gdiplus::FillModeWinding);
        AddArcBand(path, cx, cy, outer, inner, start, sweep);
        // Arrow head at the end of the band: a triangle pointing along the circle (clockwise).
        const float end = start + sweep;
        const float half = (outer - inner) * 0.95f;
        const Gdiplus::PointF tip = OnCircle(cx, cy, mid, end + 26.0f);
        const Gdiplus::PointF a = OnCircle(cx, cy, mid + half, end - 2.0f);
        const Gdiplus::PointF b = OnCircle(cx, cy, mid - half, end - 2.0f);
        const Gdiplus::PointF tri[3] = {a, tip, b};
        path.StartFigure();
        path.AddPolygon(tri, 3);
        g.FillPath(&brush, &path);
    }
    return true;
}

// ---------------------------------------------------------------- DropDownUI

// ---------------------------------------------------------------- MenuItemUI

LPVOID MenuItemUI::GetInterface(LPCTSTR name) {
    if (_tcsicmp(name, L"MenuItem") == 0) return this;
    return CButtonUI::GetInterface(name);
}

void MenuItemUI::SetAttribute(LPCTSTR name, LPCTSTR value) {
    if (_tcsicmp(name, L"menuhot") == 0) hot_ = gfx::ParseColor(value, hot_);
    else CButtonUI::SetAttribute(name, value);
}

void MenuItemUI::SetActive(bool active) {
    if (active_ == active) return;
    active_ = active;
    Invalidate();
}

bool MenuItemUI::DoPaint(HDC hDC, const RECT&, CControlUI*) {
    Gdiplus::Graphics g(hDC);
    const Gdiplus::RectF r = gfx::ToRectF(m_rcItem);
    if (active_ || (m_uButtonState & UISTATE_HOT)) {
        Gdiplus::SolidBrush wash(hot_);
        g.FillRectangle(&wash, r);
    }
    RECT rc = m_rcItem;
    const RECT pad = GetTextPadding();  // already DPI-scaled
    rc.left += pad.left;
    rc.right -= pad.right;
    gfx::TextOptions opt;
    opt.align = DT_LEFT | DT_VCENTER;
    opt.prefix = false;
    gfx::DrawText(hDC, m_pManager, m_iFont, GetText().GetData(), gfx::ToRectF(rc),
                  gfx::FromDuiColor(m_dwTextColor ? m_dwTextColor : 0xFF000000), opt);
    return true;
}

// ---------------------------------------------------------------- DropDownUI

LPVOID DropDownUI::GetInterface(LPCTSTR name) {
    if (_tcsicmp(name, L"DropDown") == 0) return this;
    return CComboUI::GetInterface(name);
}

void DropDownUI::SetAttribute(LPCTSTR name, LPCTSTR value) {
    if (_tcsicmp(name, L"chevroncolor") == 0) chevron_ = gfx::ParseColor(value, chevron_);
    else CComboUI::SetAttribute(name, value);
}

SIZE DropDownUI::EstimateSize(SIZE szAvailable) { return CControlUI::EstimateSize(szAvailable); }

bool DropDownUI::Activate() {
    if (!IsEnabled() || !m_pManager) return false;
    m_pManager->SendNotify(this, L"dropdown");
    return true;
}

void DropDownUI::DoEvent(TEventUI& event) {
    if (event.Type == UIEVENT_SETFOCUS || event.Type == UIEVENT_KILLFOCUS) Invalidate();
    CComboUI::DoEvent(event);
}

void DropDownUI::PaintStatusImage(HDC hDC) {
    Gdiplus::Graphics g(hDC);
    gfx::Prepare(g);
    const Gdiplus::RectF r = gfx::ToRectF(m_rcItem);
    const float half = gfx::S(this, 6.0f), drop = gfx::S(this, 3.5f);
    const float cx = r.GetRight() - gfx::S(this, 14.0f), cy = r.Y + r.Height / 2;
    Gdiplus::Pen pen(IsEnabled() ? chevron_ : gfx::WithAlpha(chevron_, 100), gfx::S(this, 2.0f));
    pen.SetLineJoin(Gdiplus::LineJoinMiter);
    const Gdiplus::PointF pts[3] = {{cx - half, cy - drop}, {cx, cy + drop}, {cx + half, cy - drop}};
    g.DrawLines(&pen, pts, 3);
    if (IsFocused()) gfx::DrawFocusRing(g, this, r, 0.0f, false);
}

}  // namespace dui
