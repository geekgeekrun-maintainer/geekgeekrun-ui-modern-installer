#include "core/CarouselModel.h"

#include "core/Easing.h"

namespace dui::core {

void CarouselModel::SetCount(int count) {
    count_ = count < 0 ? 0 : count;
    if (index_ >= count_) index_ = count_ > 0 ? count_ - 1 : 0;
    from_ = index_;
    animating_ = false;
}

void CarouselModel::Start(Clock::time_point now) {
    index_ = 0;
    from_ = 0;
    animating_ = false;
    running_ = true;
    nextSwitch_ = now + kSlideDuration;
}

void CarouselModel::Tick(Clock::time_point now) {
    if (!running_ || count_ <= 1) return;
    if (animating_) {
        if (now - fadeStart_ < kFadeDuration) return;
        animating_ = false;
    }
    if (now < nextSwitch_) return;
    from_ = index_;
    index_ = (index_ + 1) % count_;
    animating_ = true;
    fadeStart_ = now;
    // Keep the 4 s cadence; if the tick was very late, do not replay the missed slides.
    nextSwitch_ += kSlideDuration;
    if (nextSwitch_ <= now) nextSwitch_ = now + kSlideDuration;
}

bool CarouselModel::IsAnimating(Clock::time_point now) const {
    return animating_ && now - fadeStart_ < kFadeDuration;
}

double CarouselModel::FadeProgress(Clock::time_point now) const {
    if (!IsAnimating(now)) return 1.0;
    const double t = std::chrono::duration<double, std::milli>(now - fadeStart_).count() / kFadeDuration.count();
    return EaseInOutSine(t);
}

}  // namespace dui::core
