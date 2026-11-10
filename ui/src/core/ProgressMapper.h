#pragma once

#include <chrono>

// Maps the NSIS instfiles progress bar (PBM_SETPOS, default range 0..30000) to a monotonic
// percentage and a smoothly animated display fraction (data-model §3).
namespace dui::core {

class ProgressMapper {
public:
    using Clock = std::chrono::steady_clock;
    static constexpr std::chrono::milliseconds kCatchUp{200};

    void SetRange(int lo, int hi);
    void SetPos(int pos, Clock::time_point now);
    void Reset();

    int Percent() const;                             // 0..100, never decreases
    double TargetFraction() const { return target_; }
    double DisplayFraction(Clock::time_point now) const;  // eases to the target within kCatchUp
    bool IsDisplayComplete(Clock::time_point now) const;  // display reached 100%

private:
    int lo_ = 0;
    int hi_ = 30000;
    double target_ = 0.0;
    double animFrom_ = 0.0;
    Clock::time_point animStart_{};
};

}  // namespace dui::core
