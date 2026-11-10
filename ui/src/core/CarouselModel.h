#pragma once

#include <chrono>

// Carousel state machine (data-model §4, FR-020..025). Time is injected so it can be unit tested.
//  - Dwell 5 s per slide, then a 400 ms slide animation (not counted in the dwell).
//  - Next = new slide enters from the right; Prev = enters from the left.
//  - Automatic switching is scheduled on planned times (no drift); manual switches restart the timer.
namespace dui::core {

class CarouselModel {
public:
    using Clock = std::chrono::steady_clock;
    enum class Dir { Next, Prev };
    static constexpr std::chrono::milliseconds kInterval{5000};
    static constexpr std::chrono::milliseconds kAnimDuration{400};

    explicit CarouselModel(int count = 0) : count_(count < 0 ? 0 : count) {}

    void SetCount(int count);
    void SetReducedMotion(bool reduced) { reduced_ = reduced; }

    void Start(Clock::time_point now);
    void Stop() { running_ = false; }
    void Pause(Clock::time_point now);
    void Resume(Clock::time_point now);
    void Tick(Clock::time_point now);

    void NextClicked(Clock::time_point now);
    void PrevClicked(Clock::time_point now);
    void DotClicked(int index, Clock::time_point now);

    int Count() const { return count_; }
    int Index() const { return index_; }
    int FromIndex() const { return from_; }
    Dir Direction() const { return dir_; }
    bool IsRunning() const { return running_; }
    bool IsPaused() const { return paused_; }
    bool IsAnimating(Clock::time_point now) const;
    // Eased animation progress 0..1 (1 when idle).
    double Progress(Clock::time_point now) const;

private:
    void Go(int target, Dir dir, Clock::time_point now);
    void RestartTimer(Clock::time_point now) { nextSwitchAt_ = now + kAnimDuration + kInterval; }

    int count_ = 0;
    int index_ = 0;
    int from_ = 0;
    Dir dir_ = Dir::Next;
    bool running_ = false;
    bool paused_ = false;
    bool reduced_ = false;
    bool animating_ = false;
    Clock::time_point animStart_{};
    Clock::time_point nextSwitchAt_{};
    Clock::duration pausedRemaining_{};
};

}  // namespace dui::core
