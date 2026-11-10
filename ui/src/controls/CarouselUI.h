#pragma once

#include <vector>

#include "a11y/AccTypes.h"
#include "app/Dui.h"
#include "controls/Gfx.h"
#include "core/CarouselModel.h"

namespace dui {

// Carousel (FR-020..025, design figure 3). Slides come from slides="images/slide1.jpg;images/slide2.jpg;...".
// Every 5 s the next slide slides in from the right (Prev: from the left); wraps around forever.
// Translucent round arrows on both sides, dot indicator at the bottom; Left/Right keys when focused.
// Attributes: slides, arrowsize (64), arrowmargin (27), dotsize ("8,14"), dotgap (33), dotbottom (35).
class CarouselUI : public CControlUI, public a11y::IAccProvider {
public:
    LPCTSTR GetClass() const override { return L"CarouselUI"; }
    LPVOID GetInterface(LPCTSTR name) override;
    UINT GetControlFlags() const override;
    void SetAttribute(LPCTSTR name, LPCTSTR value) override;
    bool DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) override;
    void DoEvent(TEventUI& event) override;
    void CollectAccItems(std::vector<a11y::AccItem>& out) override;

    void Start();
    void Stop();
    void Pause();
    void Resume();
    bool IsInteractiveAt(POINT pt) const;  // arrows / dots (not draggable, research: OnNcHitTest)
    const core::CarouselModel& Model() const { return model_; }

private:
    enum Part { kNone = 0, kPrev = 1, kNext = 2, kDot0 = 100 };
    RECT ArrowRect(bool next) const;
    RECT DotRect(int i) const;
    int HitTest(POINT pt) const;
    void DrawSlide(HDC hDC, int index, int x);
    void DrawArrow(Gdiplus::Graphics& g, const RECT& rc, bool next, bool hot);
    void Activate(int part);
    void OnIndexChanged();

    core::CarouselModel model_;
    std::vector<std::wstring> slides_;
    float arrowSize_ = 64, arrowMargin_ = 27, dotSmall_ = 8, dotLarge_ = 14, dotGap_ = 33, dotBottom_ = 35;
    int hot_ = kNone;
    int pressed_ = kNone;
    int lastIndex_ = 0;
    bool timerOn_ = false;
};

}  // namespace dui
