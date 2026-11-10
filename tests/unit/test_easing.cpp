#include <doctest/doctest.h>
#include "core/Easing.h"

using namespace dui::core;

TEST_CASE("Easing endpoints") {
    CHECK(EaseOutCubic(0.0) == doctest::Approx(0.0));
    CHECK(EaseOutCubic(1.0) == doctest::Approx(1.0));
    CHECK(EaseInOutSine(0.0) == doctest::Approx(0.0));
    CHECK(EaseInOutSine(1.0) == doctest::Approx(1.0));
    CHECK(EaseInOutSine(0.5) == doctest::Approx(0.5));
}

TEST_CASE("Easing clamps out-of-range input") {
    CHECK(EaseOutCubic(-1.0) == doctest::Approx(0.0));
    CHECK(EaseOutCubic(2.0) == doctest::Approx(1.0));
    CHECK(Clamp01(-0.5) == 0.0);
    CHECK(Clamp01(1.5) == 1.0);
    CHECK(Clamp01(0.25) == 0.25);
}

TEST_CASE("Easing is monotonic") {
    double prevOut = -1.0, prevSine = -1.0;
    for (int i = 0; i <= 100; ++i) {
        const double t = i / 100.0;
        const double out = EaseOutCubic(t);
        const double sine = EaseInOutSine(t);
        CHECK(out >= prevOut);
        CHECK(sine >= prevSine);
        prevOut = out;
        prevSine = sine;
    }
}

TEST_CASE("EaseOutCubic decelerates") {
    CHECK(EaseOutCubic(0.5) > 0.5);
}
