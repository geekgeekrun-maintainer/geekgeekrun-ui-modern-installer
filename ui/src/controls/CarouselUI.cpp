#include "controls/CarouselUI.h"

#include <cmath>

#include "a11y/AccessibleWindow.h"
#include "app/Log.h"
#include "controls/BasicControls.h"
#include "controls/ImageCache.h"

namespace dui {
namespace {
constexpr UINT kTimer = 1;
constexpr UINT kFadeTimerMs = 10;   // only during a fade (rounds to one 15.6 ms USER tick, research R5)
constexpr UINT kIdleTimerMs = 100;  // checks the 4 s boundary; the page is not repainted while idle
using Clock = core::CarouselModel::Clock;
}  // namespace

LPVOID CarouselUI::GetInterface(LPCTSTR name) {
    if (_tcsicmp(name, L"Carousel") == 0) return this;
    if (_tcsicmp(name, a11y::kAccProvider) == 0) return static_cast<a11y::IAccProvider*>(this);
    return CControlUI::GetInterface(name);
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
    } else {
        CControlUI::SetAttribute(name, value);
    }
}

void CarouselUI::Start() {
    Log(L"carousel start (count %d)", model_.Count());
    model_.Start(Clock::now());
    lastIndex_ = 0;
    fading_ = false;
    EnsureTimer(kIdleTimerMs);
    Invalidate();
}

void CarouselUI::Stop() {
    model_.Stop();
    fading_ = false;
    StopTimer();
}

void CarouselUI::EnsureTimer(UINT ms) {
    if (!m_pManager) return;
    if (timerOn_ && timerMs_ == ms) return;
    // CPaintManagerUI::SetTimer returns false while the same timer is active; it does not
    // change the interval. Kill it first so a 100 ms idle check can become a 10 ms fade timer.
    if (timerOn_) StopTimer();
    m_pManager->SetTimer(this, kTimer, ms);
    timerOn_ = true;
    timerMs_ = ms;
}

void CarouselUI::StopTimer() {
    if (!m_pManager || !timerOn_) return;
    m_pManager->KillTimer(this, kTimer);
    timerOn_ = false;
    timerMs_ = 0;
}

void CarouselUI::OnIndexChanged() {
    if (model_.Index() == lastIndex_) return;
    Log(L"carousel %d -> %d", lastIndex_, model_.Index());
    lastIndex_ = model_.Index();
    Invalidate();
    a11y::NotifyValueChange(this);
}

void CarouselUI::DoEvent(TEventUI& event) {
    if (event.Type == UIEVENT_TIMER && event.wParam == kTimer) {
        const auto now = Clock::now();
        const bool wasFading = fading_;
        model_.Tick(now);
        OnIndexChanged();
        if (model_.IsAnimating(now)) {
            fading_ = true;
            EnsureTimer(kFadeTimerMs);
            Invalidate();
        } else {
            // Draw the fade's final frame at full opacity, then sleep until the next 4 s boundary.
            if (wasFading) Invalidate();
            fading_ = false;
            EnsureTimer(kIdleTimerMs);
        }
        return;
    }
    CControlUI::DoEvent(event);
}

void CarouselUI::DrawSlide(HDC hDC, int index, BYTE alpha) {
    const int w = m_rcItem.right - m_rcItem.left, h = m_rcItem.bottom - m_rcItem.top;
    HBITMAP bmp = (index >= 0 && index < static_cast<int>(slides_.size()))
                      ? images::GetCover(slides_[index], w, h, gfx::ScalePercent(this))
                      : nullptr;
    if (!bmp) {
        if (alpha == 255) DrawPlaceholder(hDC, m_rcItem);
        return;
    }
    HDC mem = CreateCompatibleDC(hDC);
    HGDIOBJ old = SelectObject(mem, bmp);
    if (alpha == 255) {
        BitBlt(hDC, m_rcItem.left, m_rcItem.top, w, h, mem, 0, 0, SRCCOPY);
    } else {
        // Constant-alpha blend of an opaque bitmap: the window's alpha channel stays 255.
        const BLENDFUNCTION bf{AC_SRC_OVER, 0, alpha, 0};
        AlphaBlend(hDC, m_rcItem.left, m_rcItem.top, w, h, mem, 0, 0, w, h, bf);
    }
    SelectObject(mem, old);
    DeleteDC(mem);
}

bool CarouselUI::DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) {
    const auto now = Clock::now();
    if (model_.IsAnimating(now)) {
        // Cross-fade: the outgoing slide underneath, the incoming one blended over it.
        const double p = model_.FadeProgress(now);
        DrawSlide(hDC, model_.FromIndex(), 255);
        DrawSlide(hDC, model_.Index(), static_cast<BYTE>(std::lround(255.0 * p)));
    } else {
        DrawSlide(hDC, model_.Index(), 255);
    }
    return true;
}

void CarouselUI::CollectAccItems(std::vector<a11y::AccItem>& out) {
    a11y::AccItem slide;
    slide.control = this;
    slide.part = 0;
    slide.name = LangText(L"a11y.carousel");
    slide.role = ROLE_SYSTEM_GRAPHIC;
    slide.state = STATE_SYSTEM_READONLY;
    slide.value = std::to_wstring(model_.Index() + 1) + L"/" + std::to_wstring(model_.Count());
    slide.rc = m_rcItem;
    out.push_back(slide);
}

}  // namespace dui
