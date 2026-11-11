#include "controls/ShimmerProgressUI.h"

#include <algorithm>

#include "app/Log.h"

namespace dui {
namespace {
constexpr UINT kFrameTimer = 1;
constexpr UINT kFrameMs = 10;  // rounds to one 15.6 ms USER timer tick (research R5)
}  // namespace

LPVOID ShimmerProgressUI::GetInterface(LPCTSTR name) {
    if (_tcsicmp(name, L"ShimmerProgress") == 0) return this;
    if (_tcsicmp(name, a11y::kAccProvider) == 0) return static_cast<a11y::IAccProvider*>(this);
    return CControlUI::GetInterface(name);
}

void ShimmerProgressUI::SetAttribute(LPCTSTR name, LPCTSTR value) {
    if (_tcsicmp(name, L"fill") == 0) gfx::ParseColorPair(value, fill1_, fill2_);
    else if (_tcsicmp(name, L"track") == 0) track_ = gfx::ParseColor(value, track_);
    else if (_tcsicmp(name, L"shimmercolor") == 0) shine_ = gfx::ParseColor(value, shine_);
    else CControlUI::SetAttribute(name, value);
}

void ShimmerProgressUI::Start() {
    if (running_ || !m_pManager) return;
    running_ = true;
    shimmer_.Start(core::ShimmerModel::Clock::now());
    m_pManager->SetTimer(this, kFrameTimer, kFrameMs);
}

void ShimmerProgressUI::Stop() {
    if (!running_) return;
    running_ = false;
    if (LogEnabled() && frameMs_.size() > 10) {
        std::vector<float> s = frameMs_;
        std::sort(s.begin(), s.end());
        auto pct = [&](double p) { return s[static_cast<size_t>(p * (s.size() - 1))]; };
        Log(L"frames n=%zu p50=%.2f p95=%.2f p99=%.2f max=%.2f ms", s.size(), pct(0.5), pct(0.95), pct(0.99), s.back());
    }
    frameMs_.clear();
    shimmer_.Stop();
    if (m_pManager) m_pManager->KillTimer(this, kFrameTimer);
    Invalidate();
}

void ShimmerProgressUI::DoEvent(TEventUI& event) {
    if (event.Type == UIEVENT_TIMER && event.wParam == kFrameTimer) {
        const auto now = core::ProgressMapper::Clock::now();
        if (lastFrame_.time_since_epoch().count() && frameMs_.size() < 100000)
            frameMs_.push_back(std::chrono::duration<float, std::milli>(now - lastFrame_).count());
        lastFrame_ = now;
        if (onFrame_) onFrame_();
        Invalidate();
        return;
    }
    CControlUI::DoEvent(event);
}

bool ShimmerProgressUI::DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) {
    const auto now = core::ProgressMapper::Clock::now();
    const Gdiplus::RectF r = gfx::ToRectF(m_rcItem);
    const float filled = r.Width * static_cast<float>(mapper_.DisplayFraction(now));
    Gdiplus::Graphics g(hDC);
    g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHalf);
    // Track: draw over the slide image behind it (translucent white looks pink over magenta, figure 3).
    if (filled < r.Width) {
        Gdiplus::SolidBrush track(track_);
        g.FillRectangle(&track, Gdiplus::RectF(r.X + filled, r.Y, r.Width - filled, r.Height));
    }
    if (filled <= 0.5f) return true;
    const Gdiplus::RectF fr(r.X, r.Y, filled, r.Height);
    // The gradient spans the whole bar width so colours do not "stretch" as progress grows.
    Gdiplus::LinearGradientBrush fill(Gdiplus::PointF(r.X - 1, r.Y), Gdiplus::PointF(r.GetRight() + 1, r.Y), fill1_,
                                      gfx::Mix(fill1_, fill2_, 1.0f));
    Gdiplus::Color blend[3] = {fill1_, fill2_, fill2_};
    float pos[3] = {0.0f, 0.65f, 1.0f};
    fill.SetInterpolationColors(blend, pos, 3);
    g.FillRectangle(&fill, fr);

    const auto hl = shimmer_.At(now, filled);
    if (hl && hl->opacity > 0.0 && UiState::ProgressMotionEnabled()) {
        g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
        const float hw = r.Height * 3.0f;  // highlight width = 6 x bar height
        const float x = r.X + static_cast<float>(hl->centerX);
        Gdiplus::GraphicsPath path;
        path.AddEllipse(Gdiplus::RectF(x - hw, r.Y - r.Height * 0.6f, hw * 2, r.Height * 2.2f));
        Gdiplus::PathGradientBrush brush(&path);
        // Fades out over the last quarter of the filled part (FR-027).
        brush.SetCenterColor(gfx::WithAlpha(shine_, static_cast<BYTE>(shine_.GetA() * hl->opacity + 0.5)));
        Gdiplus::Color edge = gfx::WithAlpha(shine_, 0);
        int count = 1;
        brush.SetSurroundColors(&edge, &count);
        brush.SetFocusScales(0.15f, 0.5f);
        g.SetClip(fr);  // never past the filled part (FR-027)
        g.FillPath(&brush, &path);
        g.ResetClip();
    }
    return true;
}

void ShimmerProgressUI::CollectAccItems(std::vector<a11y::AccItem>& out) {
    a11y::AccItem item;
    item.control = this;
    item.name = LangText(L"a11y.progress");
    item.role = ROLE_SYSTEM_PROGRESSBAR;
    item.state = STATE_SYSTEM_READONLY;
    item.value = std::to_wstring(mapper_.Percent()) + L"%";
    item.rc = m_rcItem;
    out.push_back(std::move(item));
}

}  // namespace dui
