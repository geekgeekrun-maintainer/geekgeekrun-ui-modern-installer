#include <doctest/doctest.h>
#include "core/ProgressMapper.h"

using namespace dui::core;
using namespace std::chrono_literals;
using Clock = ProgressMapper::Clock;

TEST_CASE("Percent maps the NSIS 0..30000 range") {
    ProgressMapper m;
    const auto t = Clock::time_point{} + 1s;
    CHECK(m.Percent() == 0);
    m.SetPos(0, t);
    CHECK(m.Percent() == 0);
    m.SetPos(12000, t);
    CHECK(m.Percent() == 40);
    m.SetPos(29999, t);
    CHECK(m.Percent() == 99);
    m.SetPos(30000, t);
    CHECK(m.Percent() == 100);
}

TEST_CASE("Percent never decreases and clamps out-of-range positions") {
    ProgressMapper m;
    const auto t = Clock::time_point{} + 1s;
    m.SetPos(15000, t);
    m.SetPos(3000, t);
    CHECK(m.Percent() == 50);
    m.SetPos(99999, t);
    CHECK(m.Percent() == 100);
    m.SetPos(-5, t);
    CHECK(m.Percent() == 100);
}

TEST_CASE("Custom ranges from PBM_SETRANGE32 are honoured") {
    ProgressMapper m;
    const auto t = Clock::time_point{} + 1s;
    m.SetRange(0, 200);
    m.SetPos(50, t);
    CHECK(m.Percent() == 25);
    m.SetRange(100, 100);  // degenerate: ignored
    m.SetPos(100, t);
    CHECK(m.Percent() == 50);
}

TEST_CASE("DisplayFraction eases towards the target within 200 ms") {
    ProgressMapper m;
    const auto t0 = Clock::time_point{} + 1s;
    m.SetPos(30000, t0);
    CHECK(m.DisplayFraction(t0) == doctest::Approx(0.0));
    const double mid = m.DisplayFraction(t0 + 100ms);
    CHECK(mid > 0.5);  // ease-out: more than half way at half time
    CHECK(mid < 1.0);
    CHECK(m.DisplayFraction(t0 + 200ms) == doctest::Approx(1.0));
    CHECK(m.DisplayFraction(t0 + 5s) == doctest::Approx(1.0));
    CHECK(m.IsDisplayComplete(t0 + 200ms));
    CHECK_FALSE(m.IsDisplayComplete(t0 + 50ms));
}

TEST_CASE("DisplayFraction is monotonic across rapid updates") {
    ProgressMapper m;
    auto t = Clock::time_point{} + 1s;
    double prev = 0.0;
    for (int pos = 0; pos <= 30000; pos += 300) {
        m.SetPos(pos, t);
        for (int i = 0; i < 3; ++i) {
            t += 7ms;
            const double f = m.DisplayFraction(t);
            CHECK(f >= prev - 1e-12);
            CHECK(f <= 1.0 + 1e-12);
            prev = f;
        }
    }
    CHECK(m.DisplayFraction(t + 1s) == doctest::Approx(1.0));
}

TEST_CASE("Reset returns to zero") {
    ProgressMapper m;
    const auto t = Clock::time_point{} + 1s;
    m.SetPos(30000, t);
    m.Reset();
    CHECK(m.Percent() == 0);
    CHECK(m.DisplayFraction(t + 1s) == doctest::Approx(0.0));
}
