#include "controls/BasicControls.h"

#include <cmath>

#include "controls/ImageCache.h"

namespace dui {

// ---------------------------------------------------------------- RootUI

LPVOID RootUI::GetInterface(LPCTSTR name) {
    if (_tcsicmp(name, L"Root") == 0) return this;
    return CContainerUI::GetInterface(name);
}

void RootUI::SetAttribute(LPCTSTR name, LPCTSTR value) {
    if (_tcsicmp(name, L"radius") == 0) radius_ = _ttoi(value);
    else CContainerUI::SetAttribute(name, value);
}

void RootUI::SetPos(RECT rc, bool bNeedInvalidate) {
    CContainerUI::SetPos(rc, bNeedInvalidate);  // every child gets the full rect (stacked layers)
}

bool RootUI::DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) {
    const bool result = CContainerUI::DoPaint(hDC, rcPaint, pStopControl);
    ApplyCornerMask(hDC, rcPaint);
    return result;
}

void RootUI::ApplyCornerMask(HDC hDC, const RECT& rcPaint) {
    if (!m_pManager || !m_pManager->IsLayered() || radius_ <= 0) return;
    HBITMAP bmp = static_cast<HBITMAP>(GetCurrentObject(hDC, OBJ_BITMAP));
    DIBSECTION ds{};
    if (!bmp || GetObject(bmp, sizeof(ds), &ds) != sizeof(ds) || !ds.dsBm.bmBits || ds.dsBm.bmBitsPixel != 32) return;
    GdiFlush();
    const int width = ds.dsBm.bmWidth, height = ds.dsBm.bmHeight;
    const bool bottomUp = ds.dsBmih.biHeight > 0;
    auto* base = static_cast<BYTE*>(ds.dsBm.bmBits);
    const float r = gfx::S(this, static_cast<float>(radius_));
    const int R = static_cast<int>(std::ceil(r));
    const RECT rc = m_rcItem;

    // sx / sy: direction (from the arc centre) in which pixels lie outside the rounded rectangle.
    struct CornerSpec { int x0, y0; float cx, cy; int sx, sy; };
    const CornerSpec corners[4] = {
        {rc.left, rc.top, rc.left + r, rc.top + r, -1, -1},
        {rc.right - R, rc.top, rc.right - r, rc.top + r, +1, -1},
        {rc.right - R, rc.bottom - R, rc.right - r, rc.bottom - r, +1, +1},
        {rc.left, rc.bottom - R, rc.left + r, rc.bottom - r, -1, +1},
    };
    for (const auto& c : corners) {
        RECT box{c.x0, c.y0, c.x0 + R, c.y0 + R}, clip{};
        if (!IntersectRect(&clip, &box, &rcPaint)) continue;
        for (int y = clip.top; y < clip.bottom; ++y) {
            if (y < 0 || y >= height) continue;
            BYTE* row = base + static_cast<size_t>(bottomUp ? (height - 1 - y) : y) * ds.dsBm.bmWidthBytes;
            for (int x = clip.left; x < clip.right; ++x) {
                if (x < 0 || x >= width) continue;
                const float dx = ((x + 0.5f) - c.cx) * c.sx;
                const float dy = ((y + 0.5f) - c.cy) * c.sy;
                if (dx <= 0.0f || dy <= 0.0f) continue;  // inside the straight edges: untouched
                const float coverage = r - std::sqrt(dx * dx + dy * dy) + 0.5f;
                if (coverage >= 1.0f) continue;
                BYTE* px = row + x * 4;
                if (coverage <= 0.0f) {
                    px[0] = px[1] = px[2] = px[3] = 0;
                } else {
                    for (int i = 0; i < 4; ++i) px[i] = static_cast<BYTE>(px[i] * coverage + 0.5f);
                }
            }
        }
    }
}

// ---------------------------------------------------------------- GTextUI

LPVOID GTextUI::GetInterface(LPCTSTR name) {
    if (_tcsicmp(name, L"GText") == 0) return this;
    return CLabelUI::GetInterface(name);
}

gfx::TextOptions GTextUI::Options() const {
    gfx::TextOptions opt;
    opt.align = 0;
    if (m_uTextStyle & DT_CENTER) opt.align |= DT_CENTER;
    else if (m_uTextStyle & DT_RIGHT) opt.align |= DT_RIGHT;
    if (m_uTextStyle & DT_VCENTER) opt.align |= DT_VCENTER;
    else if (m_uTextStyle & DT_BOTTOM) opt.align |= DT_BOTTOM;
    opt.wordBreak = (m_uTextStyle & DT_WORDBREAK) != 0;
    opt.ellipsis = (m_uTextStyle & DT_END_ELLIPSIS) != 0;
    opt.prefix = true;
    return opt;
}

void GTextUI::PaintText(HDC hDC) {
    const std::wstring text = GetText().GetData();
    if (text.empty()) return;
    RECT rc = m_rcItem;
    const RECT pad = GetTextPadding();  // already DPI-scaled by DuiLib
    rc.left += pad.left;
    rc.right -= pad.right;
    rc.top += pad.top;
    rc.bottom -= pad.bottom;
    const DWORD color = IsEnabled() ? m_dwTextColor : (m_dwDisabledTextColor ? m_dwDisabledTextColor : m_dwTextColor);
    gfx::DrawText(hDC, m_pManager, m_iFont, text, gfx::ToRectF(rc), gfx::FromDuiColor(color ? color : 0xFF000000),
                  Options());
}

SIZE GTextUI::EstimateSize(SIZE szAvailable) {
    if (!m_bAutoCalcHeight && !m_bAutoCalcWidth) return CControlUI::EstimateSize(szAvailable);
    SIZE sz = CControlUI::EstimateSize(szAvailable);
    const std::wstring text = GetText().GetData();
    const RECT pad = GetTextPadding();  // already DPI-scaled
    const int padX = pad.left + pad.right, padY = pad.top + pad.bottom;
    const float maxW = static_cast<float>((sz.cx > 0 ? sz.cx : szAvailable.cx) - padX);
    const auto measured =
        gfx::MeasureText(m_pManager->GetPaintDC(), m_pManager, m_iFont, text, m_bAutoCalcWidth ? 0.0f : maxW, Options());
    if (m_bAutoCalcWidth) sz.cx = static_cast<LONG>(std::ceil(measured.Width)) + padX;
    if (m_bAutoCalcHeight) sz.cy = static_cast<LONG>(std::ceil(measured.Height)) + padY;
    return sz;
}

// ---------------------------------------------------------------- ScaledImageUI

LPVOID ScaledImageUI::GetInterface(LPCTSTR name) {
    if (_tcsicmp(name, L"ScaledImage") == 0) return this;
    return CControlUI::GetInterface(name);
}

void ScaledImageUI::SetAttribute(LPCTSTR name, LPCTSTR value) {
    if (_tcsicmp(name, L"image") == 0) image_ = value;
    else CControlUI::SetAttribute(name, value);
}

void DrawPlaceholder(HDC hDC, const RECT& rc) {
    Gdiplus::Graphics g(hDC);
    const Gdiplus::RectF r = gfx::ToRectF(rc);
    Gdiplus::LinearGradientBrush brush(Gdiplus::PointF(r.X, r.GetBottom()), Gdiplus::PointF(r.GetRight(), r.Y),
                                       Gdiplus::Color(255, 0x3D, 0x9A, 0xC6), Gdiplus::Color(255, 0xA0, 0x00, 0x5A));
    g.FillRectangle(&brush, r);
}

bool ScaledImageUI::DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) {
    const int w = m_rcItem.right - m_rcItem.left, h = m_rcItem.bottom - m_rcItem.top;
    HBITMAP bmp = images::GetCover(image_, w, h, gfx::ScalePercent(this));
    if (!bmp) {
        DrawPlaceholder(hDC, m_rcItem);
        return true;
    }
    HDC mem = CreateCompatibleDC(hDC);
    HGDIOBJ old = SelectObject(mem, bmp);
    BitBlt(hDC, m_rcItem.left, m_rcItem.top, w, h, mem, 0, 0, SRCCOPY);
    SelectObject(mem, old);
    DeleteDC(mem);
    return true;
}

// ---------------------------------------------------------------- AlphaImageUI

LPVOID AlphaImageUI::GetInterface(LPCTSTR name) {
    if (_tcsicmp(name, L"AlphaImage") == 0) return this;
    return CControlUI::GetInterface(name);
}

void AlphaImageUI::SetAttribute(LPCTSTR name, LPCTSTR value) {
    if (_tcsicmp(name, L"image") == 0) { image_ = value; ClearCache(); }
    else if (_tcsicmp(name, L"mask") == 0) { mask_ = value; ClearCache(); }
    else CControlUI::SetAttribute(name, value);
}

bool AlphaImageUI::BuildCache(int w, int h, int scale) {
    auto rgbSrc = images::Load(image_, scale);
    if (!rgbSrc) return false;
    auto maskSrc = mask_.empty() ? nullptr : images::Load(mask_, scale);
    auto out = std::make_unique<Gdiplus::Bitmap>(w, h, PixelFormat32bppPARGB);
    if (!out || out->GetLastStatus() != Gdiplus::Ok) return false;
    {
        Gdiplus::Graphics g(out.get());
        g.SetCompositingMode(Gdiplus::CompositingModeSourceCopy);
        g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
        g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);
        g.DrawImage(rgbSrc.get(), Gdiplus::RectF(0, 0, static_cast<float>(w), static_cast<float>(h)), 0.0f, 0.0f,
                    static_cast<float>(rgbSrc->GetWidth()), static_cast<float>(rgbSrc->GetHeight()),
                    Gdiplus::UnitPixel);
    }
    if (maskSrc) {
        Gdiplus::Bitmap maskArgb(w, h, PixelFormat32bppARGB);
        if (maskArgb.GetLastStatus() != Gdiplus::Ok) return false;
        {
            Gdiplus::Graphics mg(&maskArgb);
            mg.SetCompositingMode(Gdiplus::CompositingModeSourceCopy);
            mg.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
            mg.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);
            mg.Clear(Gdiplus::Color(255, 0, 0, 0));
            mg.DrawImage(maskSrc.get(), Gdiplus::RectF(0, 0, static_cast<float>(w), static_cast<float>(h)), 0.0f, 0.0f,
                         static_cast<float>(maskSrc->GetWidth()), static_cast<float>(maskSrc->GetHeight()),
                         Gdiplus::UnitPixel);
        }
        Gdiplus::BitmapData outData{}, maskData{};
        const Gdiplus::Rect rc(0, 0, w, h);
        if (out->LockBits(&rc, Gdiplus::ImageLockModeRead | Gdiplus::ImageLockModeWrite, PixelFormat32bppPARGB,
                          &outData) != Gdiplus::Ok ||
            maskArgb.LockBits(&rc, Gdiplus::ImageLockModeRead, PixelFormat32bppARGB, &maskData) != Gdiplus::Ok) {
            return false;
        }
        for (int y = 0; y < h; ++y) {
            auto* dst = reinterpret_cast<DWORD*>(static_cast<BYTE*>(outData.Scan0) + y * outData.Stride);
            const auto* m = reinterpret_cast<const DWORD*>(static_cast<const BYTE*>(maskData.Scan0) +
                                                           y * maskData.Stride);
            for (int x = 0; x < w; ++x) {
                const BYTE a = static_cast<BYTE>((m[x] >> 16) & 0xFF);  // grayscale mask R channel
                if (a == 255) continue;
                const DWORD c = dst[x];
                const BYTE r = static_cast<BYTE>(((c >> 16) & 0xFF) * a / 255);
                const BYTE g = static_cast<BYTE>(((c >> 8) & 0xFF) * a / 255);
                const BYTE b = static_cast<BYTE>((c & 0xFF) * a / 255);
                dst[x] = (static_cast<DWORD>(a) << 24) | (r << 16) | (g << 8) | b;
            }
        }
        out->UnlockBits(&outData);
        maskArgb.UnlockBits(&maskData);
    }
    cache_ = std::move(out);
    cacheScale_ = scale;
    cacheW_ = w;
    cacheH_ = h;
    return true;
}

bool AlphaImageUI::DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) {
    if (image_.empty()) return true;
    const int w = m_rcItem.right - m_rcItem.left, h = m_rcItem.bottom - m_rcItem.top;
    if (w <= 0 || h <= 0) return true;
    const int scale = gfx::ScalePercent(this);
    if (!cache_ || cacheScale_ != scale || cacheW_ != w || cacheH_ != h) {
        ClearCache();
        if (!BuildCache(w, h, scale)) return true;
    }
    Gdiplus::Graphics g(hDC);
    gfx::Prepare(g);
    g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
    g.SetCompositingQuality(Gdiplus::CompositingQualityHighQuality);
    g.DrawImage(cache_.get(), gfx::ToRectF(m_rcItem), 0.0f, 0.0f, static_cast<float>(cache_->GetWidth()),
                static_cast<float>(cache_->GetHeight()), Gdiplus::UnitPixel);
    return true;
}

// ---------------------------------------------------------------- BoxUI

LPVOID BoxUI::GetInterface(LPCTSTR name) {
    if (_tcsicmp(name, L"RoundBox") == 0) return this;
    return CHorizontalLayoutUI::GetInterface(name);
}

void BoxUI::SetAttribute(LPCTSTR name, LPCTSTR value) {
    if (_tcsicmp(name, L"boxcolor") == 0) fill_ = gfx::ParseColor(value, fill_);
    else if (_tcsicmp(name, L"boxborder") == 0) border_ = gfx::ParseColor(value, border_);
    else if (_tcsicmp(name, L"boxfocusborder") == 0) focusBorder_ = gfx::ParseColor(value, focusBorder_);
    else if (_tcsicmp(name, L"boxradius") == 0) radius_ = static_cast<float>(_wtof(value));
    else if (_tcsicmp(name, L"boxborderwidth") == 0) borderWidth_ = static_cast<float>(_wtof(value));
    else CHorizontalLayoutUI::SetAttribute(name, value);
}

bool BoxUI::DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) {
    bool childFocused = false;
    if (m_pManager) {
        for (CControlUI* f = m_pManager->GetFocus(); f; f = f->GetParent()) {
            if (f == this) {
                childFocused = true;
                break;
            }
        }
    }
    {
        Gdiplus::Graphics g(hDC);
        gfx::Prepare(g);
        const float bw = gfx::S(this, borderWidth_);
        Gdiplus::RectF r = gfx::ToRectF(m_rcItem);
        r.Inflate(-bw / 2, -bw / 2);
        Gdiplus::GraphicsPath path;
        gfx::AddRoundRect(path, r, gfx::S(this, radius_));
        Gdiplus::SolidBrush brush(fill_);
        g.FillPath(&brush, &path);
    }
    // Children are clipped to the rounded box, so their own backgrounds can be plain rectangles (e.g. the dialog's
    // close button hover): the box's shape cuts their corners. The anti-aliased border drawn afterwards covers the
    // stair-stepped edge of the (aliased) clip region.
    HRGN previous = CreateRectRgn(0, 0, 0, 0);
    const bool hadClip = GetClipRgn(hDC, previous) == 1;
    const int diameter = static_cast<int>(gfx::S(this, radius_) * 2.0f + 0.5f);
    HRGN rounded = diameter > 0 ? CreateRoundRectRgn(m_rcItem.left, m_rcItem.top, m_rcItem.right + 1, m_rcItem.bottom + 1,
                                                     diameter, diameter)
                                : nullptr;
    if (rounded) ExtSelectClipRgn(hDC, rounded, RGN_AND);
    const bool result = CHorizontalLayoutUI::DoPaint(hDC, rcPaint, pStopControl);
    if (rounded) {
        SelectClipRgn(hDC, hadClip ? previous : nullptr);
        DeleteObject(rounded);
    }
    DeleteObject(previous);
    {
        // Border last so child backgrounds never cover it.
        Gdiplus::Graphics g(hDC);
        gfx::Prepare(g);
        const float bw = gfx::S(this, borderWidth_);
        Gdiplus::RectF r = gfx::ToRectF(m_rcItem);
        r.Inflate(-bw / 2, -bw / 2);
        Gdiplus::GraphicsPath path;
        gfx::AddRoundRect(path, r, gfx::S(this, radius_));
        Gdiplus::Pen pen(childFocused ? focusBorder_ : border_, childFocused ? bw * 1.5f : bw);
        g.DrawPath(&pen, &path);
    }
    return result;
}

// ---------------------------------------------------------------- ScrollAreaUI

LPVOID ScrollAreaUI::GetInterface(LPCTSTR name) {
    if (_tcsicmp(name, L"ScrollArea") == 0) return this;
    return CVerticalLayoutUI::GetInterface(name);
}

UINT ScrollAreaUI::GetControlFlags() const {
    CScrollBarUI* sb = const_cast<ScrollAreaUI*>(this)->GetVerticalScrollBar();
    return (sb && sb->IsVisible() && sb->GetScrollRange() > 0) ? UIFLAG_TABSTOP : 0;
}

void ScrollAreaUI::DoInit() {
    CVerticalLayoutUI::DoInit();
    EnableScrollBar(true, false);
    if (CScrollBarUI* sb = GetVerticalScrollBar()) {
        sb->SetFixedWidth(0);  // invisible native bar: content keeps the full width, we draw the thumb
        sb->SetShowButton1(false);
        sb->SetShowButton2(false);
    }
}

bool ScrollAreaUI::ThumbRect(Gdiplus::RectF& thumb, float& travel) const {
    CScrollBarUI* sb = const_cast<ScrollAreaUI*>(this)->GetVerticalScrollBar();
    if (!sb || sb->GetScrollRange() <= 0) return false;
    auto* self = const_cast<ScrollAreaUI*>(this);
    const float view = static_cast<float>(m_rcItem.bottom - m_rcItem.top);
    const float total = view + sb->GetScrollRange();
    const float thumbH = (std::max)(gfx::S(self, 24.0f), view * view / total);
    travel = view - thumbH;
    const float y = m_rcItem.top + travel * sb->GetScrollPos() / sb->GetScrollRange();
    const float w = gfx::S(self, (dragging_ || hotThumb_) ? 6.0f : 4.0f);
    thumb = Gdiplus::RectF(m_rcItem.right - w - gfx::S(self, 2.0f), y, w, thumbH);
    return true;
}

bool ScrollAreaUI::InThumbBand(POINT pt) const {
    auto* self = const_cast<ScrollAreaUI*>(this);
    return ::PtInRect(&m_rcItem, pt) && pt.x >= m_rcItem.right - gfx::SI(self, 14);
}

void ScrollAreaUI::ScrollTo(int pos) {
    CScrollBarUI* sb = GetVerticalScrollBar();
    if (!sb) return;
    pos = (std::max)(0, (std::min)(pos, sb->GetScrollRange()));
    SetScrollPos(CDuiSize(GetScrollPos().cx, pos));
    Invalidate();
}

void ScrollAreaUI::DoEvent(TEventUI& event) {
    CScrollBarUI* sb = GetVerticalScrollBar();
    if (event.Type == UIEVENT_KEYDOWN && sb) {
        switch (event.chKey) {
        case VK_UP: LineUp(); return;
        case VK_DOWN: LineDown(); return;
        case VK_PRIOR: PageUp(); return;
        case VK_NEXT: PageDown(); return;
        case VK_HOME: HomeUp(); return;
        case VK_END: EndDown(); return;
        default: break;
        }
    }
    // The native scroll bar is zero-width (see DoInit), so the drawn thumb handles the mouse itself:
    // drag the thumb, or click the strip above / below it to page.
    Gdiplus::RectF thumb;
    float travel = 0;
    if ((event.Type == UIEVENT_BUTTONDOWN || event.Type == UIEVENT_DBLCLICK) && InThumbBand(event.ptMouse) &&
        ThumbRect(thumb, travel)) {
        const float y = static_cast<float>(event.ptMouse.y);
        if (y >= thumb.Y && y < thumb.GetBottom()) {
            dragging_ = true;
            dragStartY_ = event.ptMouse.y;
            dragStartPos_ = sb->GetScrollPos();
        } else if (y < thumb.Y) {
            PageUp();
        } else {
            PageDown();
        }
        Invalidate();
        return;
    }
    if (event.Type == UIEVENT_MOUSEMOVE) {
        if (dragging_ && ThumbRect(thumb, travel) && travel > 0) {
            const float delta = static_cast<float>(event.ptMouse.y - dragStartY_);
            ScrollTo(dragStartPos_ + static_cast<int>(std::lround(delta * sb->GetScrollRange() / travel)));
            return;
        }
        const bool hot = InThumbBand(event.ptMouse) && ThumbRect(thumb, travel);
        if (hot != hotThumb_) {
            hotThumb_ = hot;
            Invalidate();
        }
    }
    if (event.Type == UIEVENT_BUTTONUP && dragging_) {
        dragging_ = false;
        Invalidate();
        return;
    }
    if (event.Type == UIEVENT_MOUSELEAVE && hotThumb_ && !dragging_) {
        hotThumb_ = false;
        Invalidate();
    }
    if (event.Type == UIEVENT_SETFOCUS || event.Type == UIEVENT_KILLFOCUS) Invalidate();
    CVerticalLayoutUI::DoEvent(event);
}

bool ScrollAreaUI::DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) {
    const bool result = CVerticalLayoutUI::DoPaint(hDC, rcPaint, pStopControl);
    Gdiplus::Graphics g(hDC);
    gfx::Prepare(g);
    Gdiplus::RectF thumb;
    float travel = 0;
    if (ThumbRect(thumb, travel)) {
        Gdiplus::GraphicsPath path;
        gfx::AddRoundRect(path, thumb, thumb.Width / 2);
        Gdiplus::SolidBrush brush(Gdiplus::Color(dragging_ ? 170 : hotThumb_ ? 140 : 110, 0, 0, 0));
        g.FillPath(&brush, &path);
    }
    if (IsFocused()) gfx::DrawFocusRing(g, this, gfx::ToRectF(m_rcItem), 2.0f, false);
    return result;
}

}  // namespace dui
