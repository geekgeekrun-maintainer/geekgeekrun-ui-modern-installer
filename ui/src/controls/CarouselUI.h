#pragma once

#include <vector>

#include "a11y/AccTypes.h"
#include "app/Dui.h"
#include "controls/Gfx.h"
#include "core/CarouselModel.h"

namespace dui {

// Carousel (FR-020..025, design figure 3). Slides come from slides="images/slide1.jpg;images/slide2.jpg;...".
// Driven by install progress (SetProgress): with 4 slides it switches at 25 / 50 / 75 %, cross-fading
// over 300 ms. Display only: no arrows, no dot indicator, not focusable, no mouse interaction.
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
    void SetProgress(int percent);  // 0..100, from the progress page on every frame
    const core::CarouselModel& Model() const { return model_; }

private:
    void DrawSlide(HDC hDC, int index, BYTE alpha);
    void EnsureTimer(bool on);
    void OnIndexChanged();

    core::CarouselModel model_;
    std::vector<std::wstring> slides_;
    int lastIndex_ = 0;
    bool timerOn_ = false;
};

}  // namespace dui
