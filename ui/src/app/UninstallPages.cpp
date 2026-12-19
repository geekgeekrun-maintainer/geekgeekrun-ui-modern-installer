#include <algorithm>

#include "a11y/AccessibleWindow.h"
#include "app/InstallerWindow.h"
#include "app/Log.h"
#include "app/ModalLoop.h"
#include "app/Pages.h"
#include "controls/ShimmerProgressUI.h"
#include "plugin/App.h"

namespace dui {
namespace {
ShimmerProgressUI* Bar(InstallerWindow& w) { return w.Find<ShimmerProgressUI>(L"progress"); }
}  // namespace

// ---------------------------------------------------------------- ConfirmPage

void ConfirmPage::Enter() {
    result_ = Result::None;
    if (auto* keep = w_.Find<COptionUI>(L"chk_keep")) keep->Selected(true, false);  // FR-011: default on
    w_.SetNotifyHandler([this](TNotifyUI& m) { OnNotify(m); });
    w_.SetKeyHandler(nullptr);  // Enter only activates the focused button (DuiLib default)
    // FR-014: close button, Esc and Alt+F4 leave at once. No confirmation dialog.
    w_.SetCloseHandler([this] { result_ = Result::Cancel; });
    w_.SetCloseEnabled(true);
    w_.SetCaptionTheme(true);  // light cloud confirm page uses the installer caption theme
    w_.ShowPage(InstallerWindow::Page::Welcome);
}

ConfirmPage::Result ConfirmPage::Run() {
    modal::Run([this] { return result_ != Result::None; });
    if (result_ == Result::None) result_ = Result::Cancel;  // WM_QUIT
    return result_;
}

bool ConfirmPage::KeepConfig() const {
    auto* keep = const_cast<InstallerWindow&>(w_).Find<COptionUI>(L"chk_keep");
    return keep ? keep->IsSelected() : true;
}

bool ConfirmPage::AskClear() {
    DialogSpec spec;
    spec.title = LangText(L"un.clear.title");
    spec.body = LangText(L"un.clear.body1") + L"\r\n\r\n" + LangText(L"un.clear.body2");
    spec.buttons = {LangText(L"un.clear.confirm"), LangText(L"un.clear.cancel")};
    spec.defaultIndex = 1;  // Cancel: the safe action is the primary / Enter button
    spec.cancelIndex = 1;   // Esc, the dialog's close button, the window's close button
    return w_.ShowDialog(spec) == 0;
}

void ConfirmPage::OnNotify(TNotifyUI& msg) {
    // A mouse click, the keyboard shortcut and a UIA Toggle all send SELECTCHANGED. Undo the toggle and ask
    // first; only "确认" leaves the box unchecked (R1).
    if (msg.sType == DUI_MSGTYPE_SELECTCHANGED && msg.pSender && msg.pSender->GetName() == L"chk_keep") {
        auto* keep = static_cast<COptionUI*>(msg.pSender->GetInterface(DUI_CTR_OPTION));
        if (keep && !keep->IsSelected() && !suppressKeepNotify_) {
            keep->Selected(true, false);
            if (AskClear()) {
                suppressKeepNotify_ = true;
                keep->Selected(false, true);
                suppressKeepNotify_ = false;
            }
        }
        return;
    }
    if (msg.sType != DUI_MSGTYPE_CLICK || !msg.pSender) return;
    const CDuiString name = msg.pSender->GetName();
    if (name == L"btn_start") result_ = Result::Start;
    else if (name == L"btn_cancel") result_ = Result::Cancel;
}

// ---------------------------------------------------------------- UninstallProgressPage

UninstallProgressPage::~UninstallProgressPage() { Detach(); }

void UninstallProgressPage::Attach() {
    completed_ = false;
    stage_.clear();
    lastStatus_.clear();
    if (auto* bar = Bar(w_)) {
        bar->Mapper().Reset();
        bar->Mapper().SetRange(0, 100);
    }
    w_.SetKeyHandler(nullptr);
    w_.SetNotifyHandler(nullptr);
    // Closing is disabled while uninstalling; the done page takes over once the bar reaches 100 %.
    w_.SetCloseHandler(nullptr);
    w_.SetCaptionTheme(true);  // progress page uses the light cloud background
    w_.ShowPage(InstallerWindow::Page::Progress);
    w_.SetCloseEnabled(false);
    if (auto* bar = Bar(w_)) {
        bar->SetFrameCallback([this] { UpdateStatus(); });
        bar->Start();
    }
    UpdateStatus();
}

int UninstallProgressPage::Percent() const {
    auto* bar = Bar(const_cast<InstallerWindow&>(w_));
    return bar ? bar->Mapper().Percent() : 0;
}

void UninstallProgressPage::SetStage(const std::wstring& stage) {
    Log(L"uninstall stage: %s (%d%%)", stage.c_str(), Percent());
    stage_ = stage;
    UpdateStatus();
}

void UninstallProgressPage::SetProgress(int percent) {
    percent = (std::max)(0, (std::min)(100, percent));
    if (auto* bar = Bar(w_)) bar->Mapper().SetPos(percent, std::chrono::steady_clock::now());
    UpdateStatus();
}

void UninstallProgressPage::UpdateStatus() {
    const int percent = Percent();
    const std::wstring stage = stage_.empty() ? LangText(L"un.progress.initial") : stage_;
    std::wstring text =
        ReplaceAll(ReplaceAll(LangText(L"progress.format"), L"{stage}", stage), L"{percent}", std::to_wstring(percent));
    // Once the uninstall is complete, the bar shows 100 % and the last shimmer sweep has run out: "卸载完成".
    // UpdateStatus runs on every frame of the bar, so this switches right when the sweep ends.
    if (completed_) {
        auto* bar = Bar(w_);
        if (!bar || (bar->ShimmerFinished() && bar->Mapper().IsDisplayComplete(std::chrono::steady_clock::now())))
            text = LangText(L"un.progress.done");
    }
    if (text == lastStatus_) return;
    lastStatus_ = text;
    if (auto* label = w_.Find<CControlUI>(L"lbl_status")) {
        label->SetText(text.c_str());
        a11y::NotifyValueChange(label);
    }
}

void UninstallProgressPage::Complete() {
    if (completed_) return;
    auto* bar = Bar(w_);
    if (bar) {
        bar->Mapper().SetPos(100, std::chrono::steady_clock::now());
        bar->FinishShimmer();  // the uninstall is complete: no new sweep after the current one
        UpdateStatus();
        modal::RunFor(1200, [&] { return bar->Mapper().IsDisplayComplete(std::chrono::steady_clock::now()); });
    }
    completed_ = true;
    Log(L"uninstall complete: bar at 100%%");
}

void UninstallProgressPage::Detach() {
    if (auto* bar = Bar(w_)) {
        bar->Stop();
        bar->SetFrameCallback(nullptr);
    }
}

// ---------------------------------------------------------------- DonePage

void DonePage::SetFeedbackEnabled(bool enabled) {
    feedbackEnabled_ = enabled;
    if (auto* chk = w_.Find<COptionUI>(L"chk_feedback")) chk->SetVisible(enabled);
}

bool DonePage::FeedbackWanted() const {
    auto* chk = const_cast<InstallerWindow&>(w_).Find<COptionUI>(L"chk_feedback");
    return chk ? chk->IsSelected() : true;
}

void DonePage::Enter() {
    closed_ = false;
    if (auto* brand = w_.Find<CControlUI>(L"lbl_brand")) {
        const std::wstring& name = App::Get().BrandName();
        if (!name.empty()) brand->SetText(name.c_str());
    }
    if (auto* chk = w_.Find<COptionUI>(L"chk_feedback")) {
        chk->Selected(true, false);  // every run starts opted in
        chk->SetVisible(feedbackEnabled_);
    }
    w_.SetNotifyHandler([this](TNotifyUI& m) {
        if (m.sType == DUI_MSGTYPE_CLICK && m.pSender && m.pSender->GetName() == L"btn_close_done") closed_ = true;
    });
    w_.SetKeyHandler([this](WPARAM key) {
        if (key != VK_RETURN) return false;
        CControlUI* focus = w_.PM().GetFocus();
        if (focus && focus->GetInterface(DUI_CTR_BUTTON)) return false;  // Enter on the focused button
        closed_ = true;
        return true;
    });
    // The done page can only be closed with its "关闭(C)" button / Enter; the caption X, Esc, Alt+F4 and
    // WM_CLOSE stay disabled, as on the progress page.
    w_.SetCloseHandler(nullptr);
    w_.SetCaptionTheme(true);  // done page now shares the light finish background
    w_.ShowPage(InstallerWindow::Page::Finish);
    w_.SetCloseEnabled(false);
}

void DonePage::Run() { modal::Run([this] { return closed_; }); }

}  // namespace dui
