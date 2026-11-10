#include <doctest/doctest.h>
#include <vector>
#include "core/CarouselModel.h"

using namespace dui::core;
using namespace std::chrono_literals;
using Clock = CarouselModel::Clock;

namespace {
const Clock::time_point T0 = Clock::time_point{} + 10s;
}

TEST_CASE("Start shows the first slide and schedules the first switch after the dwell interval") {
    CarouselModel m(4);
    m.Start(T0);
    CHECK(m.Index() == 0);
    CHECK_FALSE(m.IsAnimating(T0));
    m.Tick(T0 + 4999ms);
    CHECK(m.Index() == 0);
    m.Tick(T0 + 5000ms);
    CHECK(m.Index() == 1);
    CHECK(m.Direction() == CarouselModel::Dir::Next);
    CHECK(m.FromIndex() == 0);
    CHECK(m.IsAnimating(T0 + 5000ms));
}

TEST_CASE("Animation lasts 400 ms with ease-out progress") {
    CarouselModel m(4);
    m.Start(T0);
    m.Tick(T0 + 5s);
    CHECK(m.Progress(T0 + 5s) == doctest::Approx(0.0));
    CHECK(m.Progress(T0 + 5s + 200ms) > 0.5);
    m.Tick(T0 + 5s + 400ms);
    CHECK_FALSE(m.IsAnimating(T0 + 5s + 400ms));
    CHECK(m.Progress(T0 + 5s + 400ms) == doctest::Approx(1.0));
}

TEST_CASE("Automatic switching wraps from the last slide to the first in the Next direction") {
    CarouselModel m(4);
    m.Start(T0);
    std::vector<int> seen;
    for (auto t = T0; t <= T0 + 30s; t += 10ms) {
        const int before = m.Index();
        m.Tick(t);
        if (m.Index() != before) {
            seen.push_back(m.Index());
            CHECK(m.Direction() == CarouselModel::Dir::Next);
        }
    }
    REQUIRE(seen.size() >= 5);
    CHECK(seen[0] == 1);
    CHECK(seen[1] == 2);
    CHECK(seen[2] == 3);
    CHECK(seen[3] == 0);  // wrap: last -> first, still Next
    CHECK(seen[4] == 1);
}

TEST_CASE("Automatic switching does not drift over 10 minutes") {
    CarouselModel m(4);
    m.Start(T0);
    std::vector<Clock::time_point> switches;
    // 16 ms ticks with some jitter.
    int jitter = 0;
    for (auto t = T0; t <= T0 + 600s; t += 16ms + std::chrono::milliseconds(jitter)) {
        const int before = m.Index();
        m.Tick(t);
        if (m.Index() != before) switches.push_back(t);
        jitter = (jitter + 7) % 11;
    }
    REQUIRE(switches.size() > 100);
    // Period = 5 s dwell + 0.4 s animation (FR-021: the animation does not count towards the dwell).
    const auto expectedLast = T0 + CarouselModel::kInterval * static_cast<int>(switches.size()) +
                              CarouselModel::kAnimDuration * static_cast<int>(switches.size() - 1);
    const auto err = switches.back() - expectedLast;
    CHECK(std::chrono::abs(err) < 30ms);
}

TEST_CASE("Manual next / previous switch immediately, wrap, and restart the timer") {
    CarouselModel m(4);
    m.Start(T0);
    m.NextClicked(T0 + 2s);
    CHECK(m.Index() == 1);
    CHECK(m.Direction() == CarouselModel::Dir::Next);
    m.Tick(T0 + 5s);  // would have been the automatic switch time
    CHECK(m.Index() == 1);
    m.Tick(T0 + 2s + 400ms + 5s);
    CHECK(m.Index() == 2);

    CarouselModel p(4);
    p.Start(T0);
    p.PrevClicked(T0 + 1s);
    CHECK(p.Index() == 3);  // wrap backwards
    CHECK(p.Direction() == CarouselModel::Dir::Prev);
    p.NextClicked(T0 + 3s);
    CHECK(p.Index() == 0);
}

TEST_CASE("Dot clicks choose the direction by index and ignore the current slide") {
    CarouselModel m(4);
    m.Start(T0);
    m.DotClicked(2, T0 + 1s);
    CHECK(m.Index() == 2);
    CHECK(m.Direction() == CarouselModel::Dir::Next);
    m.DotClicked(0, T0 + 2s);
    CHECK(m.Index() == 0);
    CHECK(m.Direction() == CarouselModel::Dir::Prev);
    const auto from = m.FromIndex();
    m.DotClicked(0, T0 + 3s);
    CHECK(m.Index() == 0);
    CHECK(m.FromIndex() == from);
    m.DotClicked(9, T0 + 4s);  // out of range: ignored
    CHECK(m.Index() == 0);
}

TEST_CASE("Triggering during an animation jumps the running animation to its end") {
    CarouselModel m(4);
    m.Start(T0);
    m.NextClicked(T0 + 1s);
    m.NextClicked(T0 + 1s + 100ms);
    CHECK(m.FromIndex() == 1);
    CHECK(m.Index() == 2);
    CHECK(m.Progress(T0 + 1s + 100ms) == doctest::Approx(0.0));
}

TEST_CASE("A single slide never switches") {
    CarouselModel m(1);
    m.Start(T0);
    m.Tick(T0 + 60s);
    m.NextClicked(T0 + 61s);
    m.PrevClicked(T0 + 62s);
    CHECK(m.Index() == 0);
    CHECK_FALSE(m.IsAnimating(T0 + 62s));
    CarouselModel empty(0);
    empty.Start(T0);
    empty.Tick(T0 + 60s);
    CHECK(empty.Index() == 0);
}

TEST_CASE("Reduced motion switches instantly") {
    CarouselModel m(4);
    m.SetReducedMotion(true);
    m.Start(T0);
    m.Tick(T0 + 5s);
    CHECK(m.Index() == 1);
    CHECK_FALSE(m.IsAnimating(T0 + 5s));
    CHECK(m.Progress(T0 + 5s) == doctest::Approx(1.0));
    m.NextClicked(T0 + 6s);
    CHECK(m.Index() == 2);
    CHECK_FALSE(m.IsAnimating(T0 + 6s));
}

TEST_CASE("Pause keeps the remaining dwell time; Stop halts switching") {
    CarouselModel m(4);
    m.Start(T0);
    m.Pause(T0 + 3s);  // 2 s remaining
    m.Tick(T0 + 20s);
    CHECK(m.Index() == 0);
    m.Resume(T0 + 20s);
    m.Tick(T0 + 21900ms);
    CHECK(m.Index() == 0);
    m.Tick(T0 + 22s);
    CHECK(m.Index() == 1);
    m.Stop();
    m.Tick(T0 + 100s);
    CHECK(m.Index() == 1);
    CHECK_FALSE(m.IsRunning());
}

TEST_CASE("After a long gap (sleep / lock screen) the schedule resyncs instead of fast-forwarding") {
    CarouselModel m(4);
    m.Start(T0);
    m.Tick(T0 + 120s);  // machine was asleep
    CHECK(m.Index() == 1);
    m.Tick(T0 + 120s + 400ms);
    m.Tick(T0 + 120s + 1s);
    CHECK(m.Index() == 1);  // no burst of catch-up switches
    m.Tick(T0 + 120s + 5400ms);
    CHECK(m.Index() == 2);
}
