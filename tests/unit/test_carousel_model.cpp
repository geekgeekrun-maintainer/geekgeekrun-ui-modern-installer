#include <doctest/doctest.h>
#include <vector>
#include "core/CarouselModel.h"

using namespace dui::core;
using namespace std::chrono_literals;
using Clock = CarouselModel::Clock;

namespace {
const Clock::time_point T0 = Clock::time_point{} + 10s;
}

TEST_CASE("Four slides switch at 25 / 50 / 75 % and stay on the last one") {
    CHECK(CarouselModel::IndexFor(0, 4) == 0);
    CHECK(CarouselModel::IndexFor(24, 4) == 0);
    CHECK(CarouselModel::IndexFor(25, 4) == 1);
    CHECK(CarouselModel::IndexFor(49, 4) == 1);
    CHECK(CarouselModel::IndexFor(50, 4) == 2);
    CHECK(CarouselModel::IndexFor(74, 4) == 2);
    CHECK(CarouselModel::IndexFor(75, 4) == 3);
    CHECK(CarouselModel::IndexFor(100, 4) == 3);
    CHECK(CarouselModel::IndexFor(150, 4) == 3);  // clamped
    CHECK(CarouselModel::IndexFor(-5, 4) == 0);
}

TEST_CASE("The step size follows the slide count") {
    CHECK(CarouselModel::IndexFor(32, 3) == 0);
    CHECK(CarouselModel::IndexFor(34, 3) == 1);
    CHECK(CarouselModel::IndexFor(67, 3) == 2);
    CHECK(CarouselModel::IndexFor(50, 2) == 1);
    CHECK(CarouselModel::IndexFor(99, 1) == 0);
    CHECK(CarouselModel::IndexFor(99, 0) == 0);
}

TEST_CASE("Start shows the first slide without animation") {
    CarouselModel m(4);
    m.Start();
    m.SetProgress(0, T0);
    CHECK(m.Index() == 0);
    CHECK_FALSE(m.IsAnimating(T0));
    CHECK(m.FadeProgress(T0) == doctest::Approx(1.0));
}

TEST_CASE("Reaching 25 % cross-fades to slide 2 over 300 ms") {
    CarouselModel m(4);
    m.Start();
    m.SetProgress(24, T0);
    CHECK(m.Index() == 0);
    m.SetProgress(25, T0 + 1s);
    CHECK(m.Index() == 1);
    CHECK(m.FromIndex() == 0);
    CHECK(m.IsAnimating(T0 + 1s));
    CHECK(m.FadeProgress(T0 + 1s) == doctest::Approx(0.0));
    CHECK(m.FadeProgress(T0 + 1s + 150ms) == doctest::Approx(0.5).epsilon(0.01));
    CHECK(m.IsAnimating(T0 + 1s + 299ms));
    CHECK_FALSE(m.IsAnimating(T0 + 1s + 300ms));
    CHECK(m.FadeProgress(T0 + 1s + 300ms) == doctest::Approx(1.0));
}

TEST_CASE("The fade opacity rises monotonically") {
    CarouselModel m(4);
    m.Start();
    m.SetProgress(30, T0);
    double last = -1.0;
    for (auto t = T0; t <= T0 + 300ms; t += 10ms) {
        const double p = m.FadeProgress(t);
        CHECK(p >= last);
        CHECK(p >= 0.0);
        CHECK(p <= 1.0);
        last = p;
    }
}

TEST_CASE("A full install visits every slide once, in order, without wrapping") {
    CarouselModel m(4);
    m.Start();
    std::vector<int> seen;
    auto t = T0;
    for (int percent = 0; percent <= 100; ++percent) {
        for (int i = 0; i < 40; ++i, t += 10ms) {  // 400 ms per percent: every fade completes
            const int before = m.Index();
            m.SetProgress(percent, t);
            if (m.Index() != before) seen.push_back(m.Index());
        }
    }
    CHECK(seen == std::vector<int>{1, 2, 3});
    CHECK(m.Index() == 3);
}

TEST_CASE("Progress that moves on during a fade is picked up when the fade ends") {
    CarouselModel m(4);
    m.Start();
    m.SetProgress(25, T0);           // fade 0 -> 1 starts
    m.SetProgress(80, T0 + 100ms);   // still fading: no new fade yet
    CHECK(m.Index() == 1);
    m.Tick(T0 + 300ms);              // fade over: jumps straight to the slide for 80 %
    CHECK(m.FromIndex() == 1);
    CHECK(m.Index() == 3);
    CHECK(m.IsAnimating(T0 + 300ms));
}

TEST_CASE("A big jump in progress goes straight to the matching slide") {
    CarouselModel m(4);
    m.Start();
    m.SetProgress(100, T0);
    CHECK(m.FromIndex() == 0);
    CHECK(m.Index() == 3);
}

TEST_CASE("Nothing happens before Start, after Stop, or with a single slide") {
    CarouselModel m(4);
    m.SetProgress(60, T0);
    CHECK(m.Index() == 0);
    m.Start();
    m.Stop();
    m.SetProgress(60, T0);
    CHECK(m.Index() == 0);

    CarouselModel one(1);
    one.Start();
    one.SetProgress(90, T0);
    CHECK(one.Index() == 0);
    CHECK_FALSE(one.IsAnimating(T0));
}

TEST_CASE("Start resets to the first slide") {
    CarouselModel m(4);
    m.Start();
    m.SetProgress(60, T0);
    m.Start();
    CHECK(m.Index() == 0);
    CHECK_FALSE(m.IsAnimating(T0));
}
