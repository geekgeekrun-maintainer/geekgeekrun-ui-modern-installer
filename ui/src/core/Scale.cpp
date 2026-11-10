#include "core/Scale.h"

#include <cstdlib>

namespace dui::core {

int ScalePx(int px96, int scalePercent) {
    if (px96 == 0) return 0;
    const long long scaled = static_cast<long long>(std::abs(px96)) * scalePercent;
    long long result = (scaled + 50) / 100;  // round half up on the magnitude
    if (result == 0) result = 1;
    return px96 < 0 ? -static_cast<int>(result) : static_cast<int>(result);
}

float ScaleF(float px96, int scalePercent) {
    return px96 * static_cast<float>(scalePercent) / 100.0f;
}

int DpiToScale(int dpi) {
    if (dpi <= 0) return 100;
    return (dpi * 100 + 48) / 96;
}

int ScaleToDpi(int scalePercent) {
    return (scalePercent * 96 + 50) / 100;
}

int NearestAssetScale(int scalePercent) {
    static const int kScales[] = {100, 125, 150, 175, 200, 250};
    int best = kScales[0];
    int bestDiff = std::abs(scalePercent - best);
    for (int s : kScales) {
        const int diff = std::abs(scalePercent - s);
        if (diff <= bestDiff) {  // ties prefer the larger bitmap: downscaling stays sharp
            best = s;
            bestDiff = diff;
        }
    }
    return best;
}

}  // namespace dui::core
