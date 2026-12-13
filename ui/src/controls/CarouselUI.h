#pragma once

#include <vector>

#include "a11y/AccTypes.h"
#include "app/Dui.h"
#include "controls/Gfx.h"
#include "core/CarouselModel.h"

namespace dui {

// Carousel (FR-020..025, design figure 3). Slides come from slides="images/slide1.jpg;images/slide2.jpg;...".
// Time-driven: every 4 s it advances to the next slide, wrapping after the last one, with a 300 ms
// cross-fade. Display only: no arrows, no dot indicator, not focusable, no mouse interaction.
class CarouselUI : public CControlUI, public a11y::IAccProvider {
public:
    LPCTSTR GetClass() const override { return L"CarouselUI"; }
    LPVOID GetInterface(LPCTSTR name) override;
    void SetAttribute(LPCTSTR name, LPCTSTR value) override;
    bool DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) override;
    void DoEvent(TEventUI& event) override;
    void CollectAccItems(std::vector<a11y::AccItem>& out) override;

    void Start();
    void Stop();
    const core::CarouselModel& Model() const { return model_; }

private:
    void DrawSlide(HDC hDC, int index, BYTE alpha);
    void EnsureTimer(UINT ms);
    void StopTimer();
    void OnIndexChanged();

    core::CarouselModel model_;
    std::vector<std::wstring> slides_;
    int lastIndex_ = 0;
    UINT timerMs_ = 0;
    bool timerOn_ = false;
    bool fading_ = false;
};

}  // namespace dui
