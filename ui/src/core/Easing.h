#pragma once

#include <cmath>

namespace dui::core {

inline double Clamp01(double t) {
    return t < 0.0 ? 0.0 : (t > 1.0 ? 1.0 : t);
}

inline double EaseOutCubic(double t) {
    t = Clamp01(t);
    const double u = 1.0 - t;
    return 1.0 - u * u * u;
}

inline double EaseInOutSine(double t) {
    t = Clamp01(t);
    return -(std::cos(3.14159265358979323846 * t) - 1.0) / 2.0;
}

}  // namespace dui::core
