#include "controls/CarouselUI.h"

#include <cmath>

#include "a11y/AccessibleWindow.h"
#include "app/Log.h"
#include "controls/BasicControls.h"
#include "controls/ImageCache.h"

namespace dui {
namespace {
constexpr UINT kTimer = 1;
constexpr UINT kTimerMs = 10;
using Clock = core::CarouselModel::Clock;

RECT Inflate(RECT rc, int d) {
    InflateRect(&rc, d, d);
    return rc;
}
}  // namespace

LPVOID CarouselUI::GetInterface(LPCTSTR name) {
    if (_tcsicmp(name, L"Carousel") == 0) return this;
    if (_tcsicmp(name, a11y::kAccProvider) == 0) return static_cast<a11y::IAccProvider*>(this);
    return CControlUI::GetInterface(name);
}

UINT CarouselUI::GetControlFlags() const {
    return (IsEnabled() && model_.Count() > 1) ? (UIFLAG_TABSTOP | UIFLAG_SETCURSOR) : UIFLAG_SETCURSOR;
}

void CarouselUI::SetAttribute(LPCTSTR name, LPCTSTR value) {
    if (_tcsicmp(name, L"slides") == 0) {
        slides_.clear();
        std::wstring s = value;
        size_t start = 0;
        while (start <= s.size()) {
            const size_t end = s.find(L';', start);
            std::wstring item = s.substr(start, end == std::wstring::npos ? std::wstring::npos : end - start);
            if (!item.empty()) slides_.push_back(item);
            if (end == std::wstring::npos) break;
            start = end + 1;
        }
        model_.SetCount(static_cast<int>(slides_.size()));
    } else if (_tcsicmp(name, L"arrowsize") == 0) {
        arrowSize_ = static_cast<float>(_wtof(value));
    } else if (_tcsicmp(name, L"arrowmargin") == 0) {
        arrowMargin_ = static_cast<float>(_wtof(value));
    } else if (_tcsicmp(name, L"dotsize") == 0) {
        swscanf_s(value, L"%f,%f", &dotSmall_, &dotLarge_);
    } else if (_tcsicmp(name, L"dotgap") == 0) {
        dotGap_ = static_cast<float>(_wtof(value));
    } else if (_tcsicmp(name, L"dotbottom") == 0) {
        dotBottom_ = static_cast<float>(_wtof(value));
    } else {
        CControlUI::SetAttribute(name, value);
    }
}

void CarouselUI::Start() {
    Log(L"carousel start (count %d)", model_.Count());
    model_.SetReducedMotion(!UiState::AnimationsEnabled());
    model_.Start(Clock::now());
    lastIndex_ = 0;
    if (m_pManager && !timerOn_) {
        m_pManager->SetTimer(this, kTimer, kTimerMs);
        timerOn_ = true;
    }
    Invalidate();
}

void CarouselUI::Stop() {
    model_.Stop();
    if (m_pManager && timerOn_) m_pManager->KillTimer(this, kTimer);
    timerOn_ = false;
}

void CarouselUI::Pause() { model_.Pause(Clock::now()); }
void CarouselUI::Resume() { model_.Resume(Clock::now()); }

RECT CarouselUI::ArrowRect(bool next) const {
    const int size = gfx::SI(const_cast<CarouselUI*>(this), static_cast<int>(arrowSize_));
    const int margin = gfx::SI(const_cast<CarouselUI*>(this), static_cast<int>(arrowMargin_));
    const int cy = (m_rcItem.top + m_rcItem.bottom) / 2;
    RECT rc;
    rc.left = next ? m_rcItem.right - margin - size : m_rcItem.left + margin;
    rc.right = rc.left + size;
    rc.top = cy - size / 2;
    rc.bottom = rc.top + size;
    return rc;
}

RECT CarouselUI::DotRect(int i) const {
    auto* self = const_cast<CarouselUI*>(this);
    const int n = model_.Count();
    const float gap = gfx::S(self, dotGap_);
    const float cxMid = (m_rcItem.left + m_rcItem.right) / 2.0f;
    const float cx = cxMid + (i - (n - 1) / 2.0f) * gap;
    const float cy = m_rcItem.bottom - gfx::S(self, dotBottom_);
    const float hit = gfx::S(self, dotLarge_ + 6) / 2;  // generous hit target
    return RECT{static_cast<LONG>(cx - hit), static_cast<LONG>(cy - hit), static_cast<LONG>(cx + hit),
                static_cast<LONG>(cy + hit)};
}

int CarouselUI::HitTest(POINT pt) const {
    if (model_.Count() <= 1) return kNone;
    RECT a = ArrowRect(false), b = ArrowRect(true);
    if (PtInRect(&a, pt)) return kPrev;
    if (PtInRect(&b, pt)) return kNext;
    for (int i = 0; i < model_.Count(); ++i) {
        RECT d = DotRect(i);
        if (PtInRect(&d, pt)) return kDot0 + i;
    }
    return kNone;
}

bool CarouselUI::IsInteractiveAt(POINT pt) const { return HitTest(pt) != kNone; }

void CarouselUI::Activate(int part) {
    Log(L"carousel activate part %d", part);
    const auto now = Clock::now();
    model_.SetReducedMotion(!UiState::AnimationsEnabled());
    if (part == kPrev) model_.PrevClicked(now);
    else if (part == kNext) model_.NextClicked(now);
    else if (part >= kDot0) model_.DotClicked(part - kDot0, now);
    OnIndexChanged();
    Invalidate();
}

void CarouselUI::OnIndexChanged() {
    if (model_.Index() == lastIndex_) return;
    Log(L"carousel %d -> %d (dir %d)", lastIndex_, model_.Index(), static_cast<int>(model_.Direction()));
    lastIndex_ = model_.Index();
    a11y::NotifyValueChange(this);
}

void CarouselUI::DoEvent(TEventUI& event) {
    switch (event.Type) {
    case UIEVENT_TIMER:
        if (event.wParam == kTimer) {
            const auto now = Clock::now();
            const bool wasAnimating = model_.IsAnimating(now);
            model_.SetReducedMotion(!UiState::AnimationsEnabled());
            model_.Tick(now);
            OnIndexChanged();
            if (wasAnimating || model_.IsAnimating(now)) Invalidate();  // idle: no repaint (research R5)
            return;
        }
        break;
    case UIEVENT_SETCURSOR:
        ::SetCursor(::LoadCursor(nullptr, HitTest(event.ptMouse) != kNone ? IDC_HAND : IDC_ARROW));
        return;
    case UIEVENT_MOUSEMOVE: {
        const int h = HitTest(event.ptMouse);
        if (h != hot_) {
            hot_ = h;
            Invalidate();
        }
        return;
    }
    case UIEVENT_MOUSELEAVE:
        if (hot_ != kNone) {
            hot_ = kNone;
            Invalidate();
        }
        return;
    case UIEVENT_BUTTONDOWN:
    case UIEVENT_DBLCLICK:
        pressed_ = HitTest(event.ptMouse);
        return;
    case UIEVENT_BUTTONUP: {
        const int h = HitTest(event.ptMouse);
        if (h != kNone && h == pressed_) Activate(h);
        pressed_ = kNone;
        return;
    }
    case UIEVENT_KEYDOWN:
        if (event.chKey == VK_LEFT) {
            Activate(kPrev);
            return;
        }
        if (event.chKey == VK_RIGHT) {
            Activate(kNext);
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
    CControlUI::DoEvent(event);
}

void CarouselUI::DrawSlide(HDC hDC, int index, int x) {
    const int w = m_rcItem.right - m_rcItem.left, h = m_rcItem.bottom - m_rcItem.top;
    if (index < 0 || index >= static_cast<int>(slides_.size())) {
        DrawPlaceholder(hDC, RECT{x, m_rcItem.top, x + w, m_rcItem.bottom});
        return;
    }
    HBITMAP bmp = images::GetCover(slides_[index], w, h, gfx::ScalePercent(this));
    if (!bmp) {
        DrawPlaceholder(hDC, RECT{x, m_rcItem.top, x + w, m_rcItem.bottom});
        return;
    }
    HDC mem = CreateCompatibleDC(hDC);
    HGDIOBJ old = SelectObject(mem, bmp);
    BitBlt(hDC, x, m_rcItem.top, w, h, mem, 0, 0, SRCCOPY);
    SelectObject(mem, old);
    DeleteDC(mem);
}

void CarouselUI::DrawArrow(Gdiplus::Graphics& g, const RECT& rc, bool next, bool hot) {
    const Gdiplus::RectF r = gfx::ToRectF(rc);
    // Translucent white disc with the chevron cut out, so the slide shows through it (figure 3).
    Gdiplus::GraphicsPath disc;
    disc.AddEllipse(r);
    const float cx = r.X + r.Width / 2, cy = r.Y + r.Height / 2, s = r.Width * 0.16f;
    const float dir = next ? 1.0f : -1.0f;
    Gdiplus::GraphicsPath chevron;
    chevron.AddLine(cx - dir * s * 0.55f, cy - s * 1.1f, cx + dir * s * 0.55f, cy);
    chevron.AddLine(cx + dir * s * 0.55f, cy, cx - dir * s * 0.55f, cy + s * 1.1f);
    Gdiplus::Pen widen(Gdiplus::Color(255, 0, 0, 0), r.Width * 0.06f);
    widen.SetLineJoin(Gdiplus::LineJoinMiter);
    chevron.Widen(&widen);
    Gdiplus::Region region(&disc);
    region.Exclude(&chevron);
    Gdiplus::SolidBrush brush(Gdiplus::Color(hot ? 190 : 120, 255, 255, 255));
    g.FillRegion(&brush, &region);
}

bool CarouselUI::DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) {
    const auto now = Clock::now();
    const int w = m_rcItem.right - m_rcItem.left;
    if (model_.IsAnimating(now)) {
        const double p = model_.Progress(now);
        const int shift = static_cast<int>(std::lround(w * p));
        const bool next = model_.Direction() == core::CarouselModel::Dir::Next;
        // Next: old slide leaves to the left, new one enters from the right; Prev mirrors it.
        DrawSlide(hDC, model_.FromIndex(), m_rcItem.left + (next ? -shift : shift));
        DrawSlide(hDC, model_.Index(), m_rcItem.left + (next ? w - shift : shift - w));
    } else {
        DrawSlide(hDC, model_.Index(), m_rcItem.left);
    }
    if (model_.Count() <= 1) return true;

    Gdiplus::Graphics g(hDC);
    gfx::Prepare(g);
    DrawArrow(g, ArrowRect(false), false, hot_ == kPrev);
    DrawArrow(g, ArrowRect(true), true, hot_ == kNext);
    for (int i = 0; i < model_.Count(); ++i) {
        const RECT hit = DotRect(i);
        const float cx = (hit.left + hit.right) / 2.0f, cy = (hit.top + hit.bottom) / 2.0f;
        const bool current = i == model_.Index();
        const float d = gfx::S(this, current ? dotLarge_ : dotSmall_);
        Gdiplus::SolidBrush brush(current ? Gdiplus::Color(255, 255, 255, 255)
                                          : Gdiplus::Color(hot_ == kDot0 + i ? 220 : 150, 255, 255, 255));
        g.FillEllipse(&brush, cx - d / 2, cy - d / 2, d, d);
    }
    if (IsFocused()) {
        Gdiplus::RectF focus = gfx::ToRectF(Inflate(m_rcItem, -gfx::SI(this, 6)));
        gfx::DrawFocusRing(g, this, focus, 4.0f, true);
    }
    return true;
}

void CarouselUI::CollectAccItems(std::vector<a11y::AccItem>& out) {
    const int n = model_.Count();
    a11y::AccItem slide;
    slide.control = this;
    slide.part = 0;
    slide.name = LangText(L"a11y.carousel");
    slide.role = ROLE_SYSTEM_GRAPHIC;
    slide.state = STATE_SYSTEM_READONLY | (n > 1 ? STATE_SYSTEM_FOCUSABLE : 0) |
                  (m_pManager && m_pManager->GetFocus() == this ? STATE_SYSTEM_FOCUSED : 0);
    slide.value = std::to_wstring(model_.Index() + 1) + L"/" + std::to_wstring(n);
    slide.rc = m_rcItem;
    out.push_back(slide);
    if (n <= 1) return;
    auto addButton = [&](int part, const std::wstring& name, const RECT& rc) {
        a11y::AccItem item;
        item.control = this;
        item.part = part;
        item.name = name;
        item.role = ROLE_SYSTEM_PUSHBUTTON;
        item.defaultAction = LangText(L"a11y.action_press");
        item.rc = rc;
        item.doDefault = [this, part] { Activate(part); };
        out.push_back(std::move(item));
    };
    addButton(kPrev, LangText(L"a11y.carousel_prev"), ArrowRect(false));
    addButton(kNext, LangText(L"a11y.carousel_next"), ArrowRect(true));
    const std::wstring dotFmt = LangText(L"a11y.carousel_dot");
    for (int i = 0; i < n; ++i)
        addButton(kDot0 + i, ReplaceAll(dotFmt, L"{n}", std::to_wstring(i + 1)), DotRect(i));
}

}  // namespace dui
