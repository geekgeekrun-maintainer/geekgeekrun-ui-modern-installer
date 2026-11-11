#include "core/ShimmerModel.h"

#include <cmath>

namespace dui::core {

void ShimmerModel::Finish(Clock::time_point now) {
    if (!running_ || finishing_) return;
    finishing_ = true;
    endAt_ = now;
    if (now < start_) return;
    // Inside a sweep: let it reach the end of the filled part; in the gap: end right away.
    const auto period = kSweep + kGap;
    const auto intoCycle = (now - start_) % period;
    if (intoCycle < kSweep) endAt_ = now + (kSweep - intoCycle);
}

std::optional<ShimmerModel::Highlight> ShimmerModel::At(Clock::time_point now, double filledWidth) const {
    if (!running_ || filledWidth <= 0.0 || now < start_ || IsFinished(now)) return std::nullopt;
    const double period = static_cast<double>((kSweep + kGap).count());
    const double elapsed = std::chrono::duration<double, std::milli>(now - start_).count();
    const double p = std::fmod(elapsed, period);
    if (p > static_cast<double>(kSweep.count())) return std::nullopt;
    const double fraction = p / static_cast<double>(kSweep.count());
    const double opacity = fraction <= kFadeFrom ? 1.0 : (1.0 - fraction) / (1.0 - kFadeFrom);
    return Highlight{filledWidth * fraction, opacity < 0.0 ? 0.0 : opacity};
}

}  // namespace dui::core
