#pragma once

#include <chrono>
#include <optional>

// Progress-bar shimmer timing (data-model §5, FR-027): a highlight sweeps at constant speed from the
// left edge to the end of the filled part in 1.5 s, then pauses 0.5 s, repeating.
namespace dui::core {

class ShimmerModel {
public:
    using Clock = std::chrono::steady_clock;
    static constexpr std::chrono::milliseconds kSweep{1500};
    static constexpr std::chrono::milliseconds kGap{500};

    void Start(Clock::time_point now) {
        start_ = now;
        running_ = true;
    }
    void Stop() { running_ = false; }
    bool IsRunning() const { return running_; }
    void SetReducedMotion(bool reduced) { reduced_ = reduced; }

    // Highlight centre in [0, filledWidth], or nullopt when nothing should be drawn.
    std::optional<double> HighlightCenterX(Clock::time_point now, double filledWidth) const;

private:
    Clock::time_point start_{};
    bool running_ = false;
    bool reduced_ = false;
};

}  // namespace dui::core
