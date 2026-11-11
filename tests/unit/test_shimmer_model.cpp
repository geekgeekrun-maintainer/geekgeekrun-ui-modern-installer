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
    REQUIRE(m.At(T0, 400.0).has_value());
    CHECK(m.At(T0, 400.0)->centerX == doctest::Approx(0.0));
    CHECK(m.At(T0 + 750ms, 400.0)->centerX == doctest::Approx(200.0));
    CHECK(m.At(T0 + 1500ms, 400.0)->centerX == doctest::Approx(400.0));
}

TEST_CASE("Fully opaque up to 75 % of the filled part, then fading linearly to 0 at its end") {
    ShimmerModel m;
    m.Start(T0);
    CHECK(m.At(T0, 400.0)->opacity == doctest::Approx(1.0));
    CHECK(m.At(T0 + 750ms, 400.0)->opacity == doctest::Approx(1.0));     // 50 %
    CHECK(m.At(T0 + 1125ms, 400.0)->opacity == doctest::Approx(1.0));    // 75 %: fade starts here
    CHECK(m.At(T0 + 1312500us, 400.0)->opacity == doctest::Approx(0.5)); // 87.5 %
    CHECK(m.At(T0 + 1500ms, 400.0)->opacity == doctest::Approx(0.0));    // 100 %
}

TEST_CASE("Opacity never increases during the fade-out") {
    ShimmerModel m;
    m.Start(T0);
    double last = 1.0;
    for (auto t = T0 + 1125ms; t <= T0 + 1500ms; t += 5ms) {
        const double o = m.At(t, 300.0)->opacity;
        CHECK(o <= last + 1e-12);
        CHECK(o >= 0.0);
        last = o;
    }
}

TEST_CASE("No highlight during the 0.5 s gap; the next sweep starts after 2 s") {
    ShimmerModel m;
    m.Start(T0);
    CHECK_FALSE(m.At(T0 + 1600ms, 400.0).has_value());
    CHECK_FALSE(m.At(T0 + 1999ms, 400.0).has_value());
    REQUIRE(m.At(T0 + 2000ms, 400.0).has_value());
    CHECK(m.At(T0 + 2000ms, 400.0)->centerX == doctest::Approx(0.0));
    CHECK(m.At(T0 + 2000ms, 400.0)->opacity == doctest::Approx(1.0));
    CHECK(m.At(T0 + 2750ms, 400.0)->centerX == doctest::Approx(200.0));
}

TEST_CASE("The centre never passes the filled width") {
    ShimmerModel m;
    m.Start(T0);
    for (auto t = T0; t < T0 + 10s; t += 13ms) {
        const auto h = m.At(t, 321.0);
        if (h) {
            CHECK(h->centerX >= 0.0);
            CHECK(h->centerX <= 321.0 + 1e-9);
        }
    }
}

TEST_CASE("The sweep end follows the current filled width") {
    ShimmerModel m;
    m.Start(T0);
    const double before = m.At(T0 + 1000ms, 300.0)->centerX;
    const double after = m.At(T0 + 1000ms, 600.0)->centerX;
    CHECK(after == doctest::Approx(before * 2));
    CHECK(m.At(T0 + 3500ms, 600.0)->centerX == doctest::Approx(600.0));
}

TEST_CASE("Nothing is drawn at 0%") {
    ShimmerModel m;
    m.Start(T0);
    CHECK_FALSE(m.At(T0 + 500ms, 0.0).has_value());
    CHECK_FALSE(m.At(T0 + 500ms, -3.0).has_value());
}

TEST_CASE("Not started means no highlight") {
    ShimmerModel m;
    CHECK_FALSE(m.At(T0, 400.0).has_value());
    m.Start(T0);
    m.Stop();
    CHECK_FALSE(m.At(T0 + 100ms, 400.0).has_value());
}

TEST_CASE("Finish during a sweep lets that sweep reach the end, then no new sweep starts") {
    ShimmerModel m;
    m.Start(T0);
    m.Finish(T0 + 600ms);                                   // 40 % into the first sweep
    REQUIRE(m.At(T0 + 1000ms, 400.0).has_value());          // the current sweep goes on
    CHECK(m.At(T0 + 1000ms, 400.0)->centerX == doctest::Approx(400.0 * 1000 / 1500));
    CHECK_FALSE(m.IsFinished(T0 + 1499ms));
    CHECK(m.IsFinished(T0 + 1500ms));                       // ends at the end of the filled part
    for (auto t = T0 + 1500ms; t < T0 + 20s; t += 10ms) CHECK_FALSE(m.At(t, 400.0).has_value());
}

TEST_CASE("Finish during the gap ends the shimmer right away") {
    ShimmerModel m;
    m.Start(T0);
    m.Finish(T0 + 1700ms);                                  // between two sweeps
    CHECK(m.IsFinished(T0 + 1700ms));
    CHECK_FALSE(m.At(T0 + 2000ms, 400.0).has_value());      // the next sweep never starts
    CHECK_FALSE(m.At(T0 + 2750ms, 400.0).has_value());
}

TEST_CASE("Finish in a later cycle uses that cycle's sweep end; a second Finish changes nothing") {
    ShimmerModel m;
    m.Start(T0);
    m.Finish(T0 + 4500ms);                                  // cycle 3 (starts at 4 s), 500 ms in
    m.Finish(T0 + 5000ms);
    CHECK(m.At(T0 + 5400ms, 400.0).has_value());
    CHECK(m.IsFinished(T0 + 5500ms));
    CHECK_FALSE(m.At(T0 + 6000ms, 400.0).has_value());
}

TEST_CASE("Start after Finish shows the shimmer again") {
    ShimmerModel m;
    m.Start(T0);
    m.Finish(T0 + 1700ms);
    m.Start(T0 + 3s);
    CHECK_FALSE(m.IsFinished(T0 + 3s));
    CHECK(m.At(T0 + 3s + 100ms, 400.0).has_value());
}
