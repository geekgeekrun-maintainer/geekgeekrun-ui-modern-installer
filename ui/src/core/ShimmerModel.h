#pragma once

#include <chrono>
#include <optional>

// Progress-bar shimmer timing (data-model §5, FR-027): a highlight sweeps at constant speed from the
// left edge to the end of the filled part in 1.5 s, then pauses 0.5 s, repeating. It is fully opaque
// up to 75 % of the filled part and fades out linearly to 0 at its end.
// Always animated, whatever the Windows "Animation effects" setting (decision 2026-11-11).
namespace dui::core {

class ShimmerModel {
public:
    using Clock = std::chrono::steady_clock;
    static constexpr std::chrono::milliseconds kSweep{1500};
    static constexpr std::chrono::milliseconds kGap{500};
    static constexpr double kFadeFrom = 0.75;  // fraction of the filled part where the fade-out starts

    struct Highlight {
        double centerX;  // in [0, filledWidth]
        double opacity;  // 0..1
    };

    void Start(Clock::time_point now) {
        start_ = now;
        running_ = true;
        finishing_ = false;
    }
    void Stop() { running_ = false; }
    bool IsRunning() const { return running_; }

    // The install / uninstall flow is complete: the sweep in progress runs to its end (where it has
    // faded out anyway), and no new sweep starts. Has no effect once already finishing.
    void Finish(Clock::time_point now);
    // True once Finish() was called and the last sweep has ended.
    bool IsFinished(Clock::time_point now) const { return finishing_ && now >= endAt_; }

    // The highlight at `now`, or nullopt when nothing should be drawn.
    std::optional<Highlight> At(Clock::time_point now, double filledWidth) const;

private:
    Clock::time_point start_{};
    Clock::time_point endAt_{};
    bool running_ = false;
    bool finishing_ = false;
};

}  // namespace dui::core
