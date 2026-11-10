#include "core/CarouselModel.h"

#include "core/Easing.h"

namespace dui::core {

void CarouselModel::SetCount(int count) {
    count_ = count < 0 ? 0 : count;
    if (index_ >= count_) index_ = 0;
    from_ = index_;
    animating_ = false;
}

void CarouselModel::Start(Clock::time_point now) {
    index_ = 0;
    from_ = 0;
    dir_ = Dir::Next;
    animating_ = false;
    running_ = true;
    paused_ = false;
    nextSwitchAt_ = now + kInterval;
}

void CarouselModel::Pause(Clock::time_point now) {
    if (!running_ || paused_) return;
    paused_ = true;
    pausedRemaining_ = nextSwitchAt_ > now ? nextSwitchAt_ - now : Clock::duration::zero();
}

void CarouselModel::Resume(Clock::time_point now) {
    if (!paused_) return;
    paused_ = false;
    nextSwitchAt_ = now + pausedRemaining_;
}

bool CarouselModel::IsAnimating(Clock::time_point now) const {
    return animating_ && !reduced_ && now - animStart_ < kAnimDuration;
}

double CarouselModel::Progress(Clock::time_point now) const {
    if (!animating_ || reduced_) return 1.0;
    const double t = std::chrono::duration<double, std::milli>(now - animStart_).count() / kAnimDuration.count();
    return EaseOutCubic(t);
}

void CarouselModel::Tick(Clock::time_point now) {
    if (animating_ && now - animStart_ >= kAnimDuration) animating_ = false;
    if (!running_ || paused_ || count_ <= 1) return;
    if (now < nextSwitchAt_) return;
    Go((index_ + 1) % count_, Dir::Next, now);
    nextSwitchAt_ += kInterval + kAnimDuration;
    // After a long stall (sleep / lock screen) resync rather than firing a burst of catch-up switches.
    if (now >= nextSwitchAt_) RestartTimer(now);
}

void CarouselModel::NextClicked(Clock::time_point now) {
    if (count_ <= 1) return;
    Go((index_ + 1) % count_, Dir::Next, now);
    RestartTimer(now);
}

void CarouselModel::PrevClicked(Clock::time_point now) {
    if (count_ <= 1) return;
    Go((index_ + count_ - 1) % count_, Dir::Prev, now);
    RestartTimer(now);
}

void CarouselModel::DotClicked(int index, Clock::time_point now) {
    if (index < 0 || index >= count_ || index == index_) return;
    Go(index, index > index_ ? Dir::Next : Dir::Prev, now);
    RestartTimer(now);
}

void CarouselModel::Go(int target, Dir dir, Clock::time_point now) {
    // A new switch while animating jumps the running animation to its end first.
    from_ = index_;
    index_ = target;
    dir_ = dir;
    animating_ = !reduced_;
    animStart_ = now;
}

}  // namespace dui::core
