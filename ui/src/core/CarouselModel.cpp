#include "core/CarouselModel.h"

#include "core/Easing.h"

namespace dui::core {

void CarouselModel::SetCount(int count) {
    count_ = count < 0 ? 0 : count;
    if (index_ >= count_) index_ = 0;
    from_ = index_;
    animating_ = false;
}

void CarouselModel::Start() {
    index_ = 0;
    from_ = 0;
    percent_ = 0;
    animating_ = false;
    running_ = true;
}

int CarouselModel::IndexFor(int percent, int count) {
    if (count <= 1) return 0;
    if (percent < 0) percent = 0;
    if (percent > 100) percent = 100;
    const int index = percent * count / 100;
    return index >= count ? count - 1 : index;
}

void CarouselModel::SetProgress(int percent, Clock::time_point now) {
    percent_ = percent;
    if (animating_ && now - fadeStart_ >= kFadeDuration) animating_ = false;
    if (!running_ || animating_ || count_ <= 1) return;
    const int target = IndexFor(percent, count_);
    if (target == index_) return;
    // Jump straight to the slide for the current progress (a fast install skips slides rather than
    // queueing several fades behind the progress bar).
    from_ = index_;
    index_ = target;
    animating_ = true;
    fadeStart_ = now;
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
