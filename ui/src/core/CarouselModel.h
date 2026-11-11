#pragma once

#include <chrono>

// Carousel state machine (data-model §4, FR-020..025). Time is injected so it can be unit tested.
//  - Driven by install progress, not by a timer: with n slides, slide k (0-based) is shown from
//    k * 100 / n percent on (4 slides: 0 / 25 / 50 / 75 %). The last slide stays until the page leaves.
//  - Each switch is a 300 ms cross-fade (old fades out while the new one fades in).
//  - Progress never moves backwards in NSIS; if it does, the carousel follows it back.
namespace dui::core {

class CarouselModel {
public:
    using Clock = std::chrono::steady_clock;
    static constexpr std::chrono::milliseconds kFadeDuration{300};

    explicit CarouselModel(int count = 0) : count_(count < 0 ? 0 : count) {}

    void SetCount(int count);

    void Start();
    void Stop() { running_ = false; }
    // Feed the current progress (0..100). Starts a fade when the slide for that progress differs from the
    // one shown; a change that arrives during a fade starts as soon as that fade has finished.
    void SetProgress(int percent, Clock::time_point now);
    void Tick(Clock::time_point now) { SetProgress(percent_, now); }

    // Slide index for a progress value (clamped to 0..100).
    static int IndexFor(int percent, int count);

    int Count() const { return count_; }
    int Index() const { return index_; }      // the slide fading in (or shown)
    int FromIndex() const { return from_; }   // the slide fading out
    bool IsRunning() const { return running_; }
    bool IsAnimating(Clock::time_point now) const;
    // Opacity of the incoming slide, 0..1 (1 when idle).
    double FadeProgress(Clock::time_point now) const;

private:
    int count_ = 0;
    int index_ = 0;
    int from_ = 0;
    int percent_ = 0;
    bool running_ = false;
    bool animating_ = false;
    Clock::time_point fadeStart_{};
};

}  // namespace dui::core
