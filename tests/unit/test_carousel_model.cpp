#include <doctest/doctest.h>
#include <vector>
#include "core/CarouselModel.h"

using namespace dui::core;
using namespace std::chrono_literals;
using Clock = CarouselModel::Clock;

namespace {
const Clock::time_point T0 = Clock::time_point{} + 10s;
}

TEST_CASE("The slide interval is 4 s and the fade is 300 ms") {
    CHECK(CarouselModel::kSlideDuration == 4000ms);
    CHECK(CarouselModel::kFadeDuration == 300ms);
}

TEST_CASE("Start shows the first slide without animation") {
    CarouselModel m(4);
    m.Start(T0);
    CHECK(m.Index() == 0);
    CHECK_FALSE(m.IsAnimating(T0));
    CHECK(m.FadeProgress(T0) == doctest::Approx(1.0));
}

TEST_CASE("Every 4 s cross-fades to the next slide over 300 ms") {
    CarouselModel m(4);
    m.Start(T0);
    m.Tick(T0 + 3999ms);
    CHECK(m.Index() == 0);
    CHECK_FALSE(m.IsAnimating(T0 + 3999ms));

    m.Tick(T0 + 4000ms);
    CHECK(m.Index() == 1);
    CHECK(m.FromIndex() == 0);
    CHECK(m.IsAnimating(T0 + 4000ms));
    CHECK(m.FadeProgress(T0 + 4000ms) == doctest::Approx(0.0));
    CHECK(m.FadeProgress(T0 + 4000ms + 150ms) == doctest::Approx(0.5).epsilon(0.01));
    CHECK(m.IsAnimating(T0 + 4000ms + 299ms));
    CHECK_FALSE(m.IsAnimating(T0 + 4000ms + 300ms));
    CHECK(m.FadeProgress(T0 + 4000ms + 300ms) == doctest::Approx(1.0));
}

TEST_CASE("The fade opacity rises monotonically") {
    CarouselModel m(4);
    m.Start(T0);
    m.Tick(T0 + 4s);
    double last = -1.0;
    for (auto t = T0 + 4s; t <= T0 + 4s + 300ms; t += 10ms) {
        const double p = m.FadeProgress(t);
        CHECK(p >= last);
        CHECK(p >= 0.0);
        CHECK(p <= 1.0);
        last = p;
    }
}

TEST_CASE("Slides advance in order and wrap after the last one") {
    CarouselModel m(4);
    m.Start(T0);
    std::vector<int> seen;
    for (int i = 1; i <= 5; ++i) {
        m.Tick(T0 + std::chrono::seconds(4 * i));
        seen.push_back(m.Index());
    }
    CHECK(seen == std::vector<int>{1, 2, 3, 0, 1});
}

TEST_CASE("A tick during a fade does not start another one") {
    CarouselModel m(4);
    m.Start(T0);
    m.Tick(T0 + 4s);
    m.Tick(T0 + 4s + 100ms);  // still fading
    CHECK(m.Index() == 1);
    CHECK(m.FromIndex() == 0);
    CHECK(m.IsAnimating(T0 + 4s + 100ms));
    m.Tick(T0 + 4s + 300ms);  // fade over, next switch is still 4 s after the first
    CHECK_FALSE(m.IsAnimating(T0 + 4s + 300ms));
    CHECK(m.Index() == 1);
    m.Tick(T0 + 8s);
    CHECK(m.Index() == 2);
}

TEST_CASE("A delayed tick advances once and schedules the next from that tick") {
    CarouselModel m(4);
    m.Start(T0);
    m.Tick(T0 + 10s);  // missed the 4 s and 8 s boundaries: one switch, no replay
    CHECK(m.Index() == 1);
    m.Tick(T0 + 13s);
    CHECK(m.Index() == 1);
    m.Tick(T0 + 14s);
    CHECK(m.Index() == 2);
}

TEST_CASE("Nothing happens before Start, after Stop, or with a single slide") {
    CarouselModel m(4);
    m.Tick(T0 + 4s);
    CHECK(m.Index() == 0);
    m.Start(T0);
    m.Stop();
    m.Tick(T0 + 8s);
    CHECK(m.Index() == 0);

    CarouselModel one(1);
    one.Start(T0);
    one.Tick(T0 + 4s);
    CHECK(one.Index() == 0);
    CHECK_FALSE(one.IsAnimating(T0 + 4s));
}

TEST_CASE("Start resets to the first slide and restarts the 4 s clock") {
    CarouselModel m(4);
    m.Start(T0);
    m.Tick(T0 + 4s);
    CHECK(m.Index() == 1);
    m.Start(T0 + 5s);
    CHECK(m.Index() == 0);
    CHECK_FALSE(m.IsAnimating(T0 + 5s));
    m.Tick(T0 + 8s);
    CHECK(m.Index() == 0);
    m.Tick(T0 + 9s);
    CHECK(m.Index() == 1);
}
