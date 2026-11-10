#include <doctest/doctest.h>
#include "core/ShimmerModel.h"

using namespace dui::core;
using namespace std::chrono_literals;
using Clock = ShimmerModel::Clock;

namespace {
const Clock::time_point T0 = Clock::time_point{} + 10s;
}

TEST_CASE("The highlight sweeps linearly from 0 to the filled width in 1.5 s") {
    ShimmerModel m;
    m.Start(T0);
    REQUIRE(m.HighlightCenterX(T0, 400.0).has_value());
    CHECK(*m.HighlightCenterX(T0, 400.0) == doctest::Approx(0.0));
    CHECK(*m.HighlightCenterX(T0 + 750ms, 400.0) == doctest::Approx(200.0));
    CHECK(*m.HighlightCenterX(T0 + 1500ms, 400.0) == doctest::Approx(400.0));
}

TEST_CASE("No highlight during the 0.5 s gap; the next sweep starts after 2 s") {
    ShimmerModel m;
    m.Start(T0);
    CHECK_FALSE(m.HighlightCenterX(T0 + 1600ms, 400.0).has_value());
    CHECK_FALSE(m.HighlightCenterX(T0 + 1999ms, 400.0).has_value());
    REQUIRE(m.HighlightCenterX(T0 + 2000ms, 400.0).has_value());
    CHECK(*m.HighlightCenterX(T0 + 2000ms, 400.0) == doctest::Approx(0.0));
    CHECK(*m.HighlightCenterX(T0 + 2750ms, 400.0) == doctest::Approx(200.0));
}

TEST_CASE("The centre never passes the filled width") {
    ShimmerModel m;
    m.Start(T0);
    for (auto t = T0; t < T0 + 10s; t += 13ms) {
        const auto x = m.HighlightCenterX(t, 321.0);
        if (x) {
            CHECK(*x >= 0.0);
            CHECK(*x <= 321.0 + 1e-9);
        }
    }
}

TEST_CASE("The sweep end follows the current filled width") {
    ShimmerModel m;
    m.Start(T0);
    const double before = *m.HighlightCenterX(T0 + 1000ms, 300.0);
    const double after = *m.HighlightCenterX(T0 + 1000ms, 600.0);
    CHECK(after == doctest::Approx(before * 2));
    CHECK(*m.HighlightCenterX(T0 + 3500ms, 600.0) == doctest::Approx(600.0));
}

TEST_CASE("Nothing is drawn at 0% or with reduced motion") {
    ShimmerModel m;
    m.Start(T0);
    CHECK_FALSE(m.HighlightCenterX(T0 + 500ms, 0.0).has_value());
    CHECK_FALSE(m.HighlightCenterX(T0 + 500ms, -3.0).has_value());
    m.SetReducedMotion(true);
    CHECK_FALSE(m.HighlightCenterX(T0 + 500ms, 400.0).has_value());
    m.SetReducedMotion(false);
    CHECK(m.HighlightCenterX(T0 + 500ms, 400.0).has_value());
}

TEST_CASE("Not started means no highlight") {
    ShimmerModel m;
    CHECK_FALSE(m.HighlightCenterX(T0, 400.0).has_value());
    m.Start(T0);
    m.Stop();
    CHECK_FALSE(m.HighlightCenterX(T0 + 100ms, 400.0).has_value());
}
