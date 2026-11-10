#include "core/ShimmerModel.h"

#include <cmath>

namespace dui::core {

std::optional<double> ShimmerModel::HighlightCenterX(Clock::time_point now, double filledWidth) const {
    if (!running_ || reduced_ || filledWidth <= 0.0 || now < start_) return std::nullopt;
    const double period = static_cast<double>((kSweep + kGap).count());
    const double elapsed = std::chrono::duration<double, std::milli>(now - start_).count();
    const double p = std::fmod(elapsed, period);
    if (p > static_cast<double>(kSweep.count())) return std::nullopt;
    return filledWidth * (p / static_cast<double>(kSweep.count()));
}

}  // namespace dui::core
