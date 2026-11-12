#pragma once

#include <functional>

#include "a11y/AccTypes.h"
#include "app/Dui.h"
#include "controls/Gfx.h"
#include "core/ProgressMapper.h"
#include "core/ShimmerModel.h"

namespace dui {

// Full-width progress bar (FR-026/027, design figures 3-4): filled part is a horizontal gradient
// (fill="#0070C0,#00A89C"), the remainder a translucent track (track="#66FFFFFF"), and a soft white
// highlight (shimmercolor="#C0FFFFFF") sweeps across the filled part only.
class ShimmerProgressUI : public CControlUI, public a11y::IAccProvider {
public:
    LPCTSTR GetClass() const override { return L"ShimmerProgressUI"; }
    LPVOID GetInterface(LPCTSTR name) override;
    void SetAttribute(LPCTSTR name, LPCTSTR value) override;
    bool DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) override;
    void DoEvent(TEventUI& event) override;
    void CollectAccItems(std::vector<a11y::AccItem>& out) override;

    core::ProgressMapper& Mapper() { return mapper_; }
    void Start();  // starts the 10 ms frame timer + shimmer
    void Stop();
    // The install / uninstall has finished: the current sweep ends normally, then no more shimmer.
    void FinishShimmer() { shimmer_.Finish(core::ShimmerModel::Clock::now()); }
    // The last sweep after FinishShimmer() has run out (no more highlight is drawn).
    bool ShimmerFinished() const { return shimmer_.IsFinished(core::ShimmerModel::Clock::now()); }
    // Called on every frame (UI thread) so the page can refresh its status text.
    void SetFrameCallback(std::function<void()> cb) { onFrame_ = std::move(cb); }

private:
    core::ProgressMapper mapper_;
    core::ShimmerModel shimmer_;
    std::function<void()> onFrame_;
    std::vector<float> frameMs_;  // frame intervals, logged on Stop() for scripts/perf-check.ps1
    core::ProgressMapper::Clock::time_point lastFrame_{};
    Gdiplus::Color fill1_{255, 0x00, 0x70, 0xC0}, fill2_{255, 0x00, 0xA8, 0x9C};
    Gdiplus::Color track_{0x66, 255, 255, 255};
    Gdiplus::Color shine_{0xC0, 255, 255, 255};
    bool running_ = false;
};

}  // namespace dui
