#pragma once

#include <string>
#include <vector>

#include "a11y/AccTypes.h"
#include "app/Dui.h"
#include "controls/Gfx.h"
#include "core/CarouselModel.h"

namespace dui {

// Carousel (FR-020..025, design figure 3). Display only: no arrows, no dot indicator, not focusable.
// Each slide is composed from three layers instead of a single baked bitmap:
//   image="images/carousel_bg.jpg"                        shared background layer
//   slides="images/carousel_art1.jpg;..."                 left illustration RGB layers (high-res masters, scaled
//   masks="images/carousel_art1_mask.png;..."            by GDI+ to the active DPI slot; optional grayscale alpha masks)
//   texts="carousel.1;..."                                right text layers from lang/<id>.xml keys
//                                                         <prefix>.title / <prefix>.body ("\n" = hard break)
// Time-driven: every 4 s it advances to the next slide, wrapping after the last one, with a 300 ms
// cross-fade. Illustrations are drawn at one common vertical slot (same height and centre) so they stay
// aligned while switching.
class CarouselUI : public CControlUI, public a11y::IAccProvider {
public:
    CarouselUI() = default;
    ~CarouselUI() override;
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
    struct SlideBitmap {
        int w = 0;
        int h = 0;
        int scale = 0;
        HBITMAP bmp = nullptr;
    };

    void DrawSlide(HDC hDC, int index, BYTE alpha);
    HBITMAP GetSlideBitmap(HDC hDC, int index, int w, int h, int scalePercent);
    HBITMAP ComposeSlide(HDC hDC, int index, int w, int h, int scalePercent);
    void DrawTextLayer(HDC hDC, int index, int scalePercent);
    void ClearCache();
    void EnsureTimer(UINT ms);
    void StopTimer();
    void OnIndexChanged();

    core::CarouselModel model_;
    std::wstring background_;
    std::vector<std::wstring> slides_;
    std::vector<std::wstring> masks_;
    std::vector<std::wstring> textKeys_;
    std::vector<SlideBitmap> cache_;
    int lastIndex_ = 0;
    UINT timerMs_ = 0;
    bool timerOn_ = false;
    bool fading_ = false;
};

}  // namespace dui
