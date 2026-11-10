#include "core/ProgressMapper.h"

#include <cmath>

#include "core/Easing.h"

namespace dui::core {

void ProgressMapper::SetRange(int lo, int hi) {
    if (hi <= lo) return;
    lo_ = lo;
    hi_ = hi;
}

void ProgressMapper::SetPos(int pos, Clock::time_point now) {
    double f = static_cast<double>(pos - lo_) / static_cast<double>(hi_ - lo_);
    f = Clamp01(f);
    if (f <= target_) return;  // monotonic
    animFrom_ = DisplayFraction(now);
    animStart_ = now;
    target_ = f;
}

void ProgressMapper::Reset() {
    target_ = 0.0;
    animFrom_ = 0.0;
    animStart_ = {};
}

int ProgressMapper::Percent() const {
    return static_cast<int>(std::floor(target_ * 100.0 + 1e-9));
}

double ProgressMapper::DisplayFraction(Clock::time_point now) const {
    if (target_ <= animFrom_) return target_;
    const double t = std::chrono::duration<double, std::milli>(now - animStart_).count() / kCatchUp.count();
    return animFrom_ + (target_ - animFrom_) * EaseOutCubic(t);
}

bool ProgressMapper::IsDisplayComplete(Clock::time_point now) const {
    return target_ >= 1.0 && DisplayFraction(now) >= 0.9999;
}

}  // namespace dui::core
