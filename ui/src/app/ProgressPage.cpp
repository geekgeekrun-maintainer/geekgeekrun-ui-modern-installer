#include "a11y/AccessibleWindow.h"
#include "app/InstallerWindow.h"
#include "app/Log.h"
#include "app/ModalLoop.h"
#include "app/Pages.h"
#include "controls/CarouselUI.h"
#include "controls/ShimmerProgressUI.h"

namespace dui {
namespace {
constexpr UINT_PTR kSubclassId = 0xD01;
constexpr int kNsisProgressId = 1004;  // instfiles page progress bar (NSIS resource IDC_PROGRESS)

ShimmerProgressUI* Bar(InstallerWindow& w) { return w.Find<ShimmerProgressUI>(L"progress"); }
CarouselUI* Carousel(InstallerWindow& w) { return w.Find<CarouselUI>(L"carousel"); }
}  // namespace

ProgressPage::~ProgressPage() { Detach(); }

void ProgressPage::Attach(HWND nsisParent) {
    HWND inner = FindWindowExW(nsisParent, nullptr, L"#32770", nullptr);
    progressHwnd_ = inner ? GetDlgItem(inner, kNsisProgressId) : nullptr;
    auto* bar = Bar(w_);
    if (bar) {
        bar->Mapper().Reset();
        if (progressHwnd_) {
            PBRANGE range{};
            SendMessageW(progressHwnd_, PBM_GETRANGE, FALSE, reinterpret_cast<LPARAM>(&range));
            if (range.iHigh > range.iLow) bar->Mapper().SetRange(range.iLow, range.iHigh);
            bar->Mapper().SetPos(static_cast<int>(SendMessageW(progressHwnd_, PBM_GETPOS, 0, 0)),
                                 std::chrono::steady_clock::now());
        }
    }
    if (progressHwnd_) SetWindowSubclass(progressHwnd_, ProgressSubclass, kSubclassId, reinterpret_cast<DWORD_PTR>(this));
    Log(L"progress attached: inner=%p bar=%p", inner, progressHwnd_);

    stage_.clear();
    lastStatus_.clear();
    lastPercent_ = -1;
    w_.SetNotifyHandler(nullptr);
    w_.SetKeyHandler(nullptr);
    w_.SetCloseHandler(nullptr);
    w_.ShowPage(InstallerWindow::Page::Progress);
    w_.SetCloseEnabled(false);  // FR-004
    shownAt_ = std::chrono::steady_clock::now();
    if (auto* carousel = Carousel(w_)) carousel->Start();
    if (bar) {
        bar->SetFrameCallback([this] { UpdateStatus(); });
        bar->Start();
    }
    UpdateStatus();
}

LRESULT CALLBACK ProgressPage::ProgressSubclass(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam, UINT_PTR,
                                                DWORD_PTR ref) {
    auto* self = reinterpret_cast<ProgressPage*>(ref);
    const LRESULT result = DefSubclassProc(hwnd, msg, wParam, lParam);
    auto* bar = Bar(self->w_);
    const auto now = std::chrono::steady_clock::now();
    switch (msg) {
    case PBM_SETRANGE:
        if (bar) bar->Mapper().SetRange(LOWORD(lParam), HIWORD(lParam));
        break;
    case PBM_SETRANGE32:
        if (bar) bar->Mapper().SetRange(static_cast<int>(wParam), static_cast<int>(lParam));
        break;
    case PBM_SETPOS:
    case PBM_DELTAPOS:
    case PBM_STEPIT:
        if (bar) {
            const int before = bar->Mapper().Percent();
            bar->Mapper().SetPos(static_cast<int>(DefSubclassProc(hwnd, PBM_GETPOS, 0, 0)), now);
            if (bar->Mapper().Percent() / 10 != before / 10) Log(L"progress %d%%", bar->Mapper().Percent());
        }
        break;
    case WM_NCDESTROY:
        RemoveWindowSubclass(hwnd, ProgressSubclass, kSubclassId);
        if (self->progressHwnd_ == hwnd) self->progressHwnd_ = nullptr;
        break;
    default:
        break;
    }
    return result;
}

int ProgressPage::Percent() const {
    auto* bar = Bar(const_cast<InstallerWindow&>(w_));
    return bar ? bar->Mapper().Percent() : 0;
}

void ProgressPage::SetStage(const std::wstring& stage) {
    Log(L"stage: %s (%d%%)", stage.c_str(), Percent());
    stage_ = stage;
    UpdateStatus();
}

void ProgressPage::UpdateStatus() {
    const int percent = Percent();
    const std::wstring stage = stage_.empty() ? LangText(L"progress.initial") : stage_;
    const std::wstring text =
        ReplaceAll(ReplaceAll(LangText(L"progress.format"), L"{stage}", stage), L"{percent}", std::to_wstring(percent));
    if (text != lastStatus_) {
        lastStatus_ = text;
        if (auto* label = w_.Find<CControlUI>(L"lbl_status")) {
            label->SetText(text.c_str());
            a11y::NotifyValueChange(label);
        }
    }
    if (percent != lastPercent_) {
        lastPercent_ = percent;
        a11y::NotifyValueChange(Bar(w_));
    }
    // The carousel follows the displayed progress: 4 slides switch at 25 / 50 / 75 % (FR-021).
    if (auto* carousel = Carousel(w_)) carousel->SetProgress(percent);
}

void ProgressPage::FinishGracefully() {
    auto* bar = Bar(w_);
    if (!bar) return;
    // instfiles completed: the bar is at its end even if NSIS skipped the last PBM_SETPOS.
    bar->Mapper().SetPos(INT_MAX / 2, std::chrono::steady_clock::now());
    bar->FinishShimmer();  // the flow is complete: no new sweep after the current one
    UpdateStatus();
    const auto minShown = shownAt_ + std::chrono::milliseconds(600);
    modal::RunFor(1500, [&] {
        const auto now = std::chrono::steady_clock::now();
        return bar->Mapper().IsDisplayComplete(now) && now >= minShown;
    });
}

void ProgressPage::Detach() {
    if (progressHwnd_) {
        RemoveWindowSubclass(progressHwnd_, ProgressSubclass, kSubclassId);
        progressHwnd_ = nullptr;
    }
    if (auto* bar = Bar(w_)) {
        bar->Stop();
        bar->SetFrameCallback(nullptr);
    }
    if (auto* carousel = Carousel(w_)) carousel->Stop();
}

}  // namespace dui
