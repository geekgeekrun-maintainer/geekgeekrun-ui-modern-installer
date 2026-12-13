#pragma once

#include <chrono>

// Carousel state machine (data-model §4, FR-020..025). Time is injected so it can be unit tested.
//  - Time-driven: slide 0 is shown on Start; every 4 s the next slide cross-fades in, wrapping after
//    the last one (4 slides: 0 -> 1 -> 2 -> 3 -> 0 ...). The page's timer calls Tick().
//  - Each switch is a 300 ms cross-fade (old fades out while the new one fades in).
//  - Stop() when the progress page is left.
namespace dui::core {

class CarouselModel {
public:
    using Clock = std::chrono::steady_clock;
    static constexpr std::chrono::milliseconds kFadeDuration{300};
    static constexpr std::chrono::milliseconds kSlideDuration{4000};

    explicit CarouselModel(int count = 0) : count_(count < 0 ? 0 : count) {}

    void SetCount(int count);

    void Start(Clock::time_point now);
    void Stop() { running_ = false; }
    // Advance when kSlideDuration has elapsed. A tick during a fade is ignored; a delayed tick
    // advances one slide and schedules the next from that tick.
    void Tick(Clock::time_point now);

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
    bool running_ = false;
    bool animating_ = false;
    Clock::time_point fadeStart_{};
    Clock::time_point nextSwitch_{};
};

}  // namespace dui::core
