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

// Index in the contact-type drop-down -> stable id sent to the server.
const wchar_t* ContactTypeId(int index) {
    switch (index) {
    case 1: return L"email";
    case 2: return L"wechat";
    default: return L"qq";
    }
}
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

void ConfirmPage::OnNotify(TNotifyUI& msg) {
    if (msg.sType != DUI_MSGTYPE_CLICK || !msg.pSender) return;
    const CDuiString name = msg.pSender->GetName();
    if (name == L"btn_start") result_ = Result::Start;
    else if (name == L"btn_cancel") result_ = Result::Cancel;
}

// ---------------------------------------------------------------- UninstallProgressPage

UninstallProgressPage::~UninstallProgressPage() { Detach(); }

void UninstallProgressPage::Attach() {
    completed_ = false;
    next_ = false;
    stage_.clear();
    lastStatus_.clear();
    if (auto* next = w_.Find<CControlUI>(L"btn_next")) next->SetEnabled(false);  // FR-025
    if (auto* bar = Bar(w_)) {
        bar->Mapper().Reset();
        bar->Mapper().SetRange(0, 100);
    }
    w_.SetKeyHandler(nullptr);
    w_.SetNotifyHandler([this](TNotifyUI& m) {
        if (m.sType == DUI_MSGTYPE_CLICK && m.pSender && m.pSender->GetName() == L"btn_next" && completed_) next_ = true;
    });
    // FR-028 / FR-031: closing is disabled while uninstalling; afterwards it behaves like "Next".
    w_.SetCloseHandler([this] {
        if (completed_) next_ = true;
    });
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
    if (auto* next = w_.Find<CControlUI>(L"btn_next")) {
        next->SetEnabled(true);  // FR-025: unlocks as soon as the uninstall is done
        a11y::NotifyStateChange(next);
    }
    w_.SetCloseEnabled(true);
    Log(L"uninstall complete: Next unlocked");
}

bool UninstallProgressPage::WaitForNext() {
    return modal::Run([this] { return next_; });
}

core::SurveyForm UninstallProgressPage::CollectSurvey() const {
    auto& w = const_cast<InstallerWindow&>(w_);
    core::SurveyForm form;
    for (int i = 0; i < core::kSurveyReasonCount; ++i) {
        auto* chk = w.Find<COptionUI>((L"chk_reason_" + std::to_wstring(i)).c_str());
        form.reasons[i] = chk && chk->IsSelected();
    }
    if (auto* memo = w.Find<CControlUI>(L"memo_suggest")) form.suggestion = memo->GetText().GetData();
    if (auto* combo = w.Find<CComboUI>(L"combo_contact")) form.contactType = ContactTypeId(combo->GetCurSel());
    if (auto* contact = w.Find<CControlUI>(L"edit_contact")) form.contact = contact->GetText().GetData();
    return form;
}

void UninstallProgressPage::Detach() {
    if (auto* bar = Bar(w_)) {
        bar->Stop();
        bar->SetFrameCallback(nullptr);
    }
}

// ---------------------------------------------------------------- DonePage

void DonePage::Enter() {
    closed_ = false;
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
    w_.SetCloseHandler([this] { closed_ = true; });
    w_.SetCloseEnabled(true);
    w_.ShowPage(InstallerWindow::Page::Finish);
}

void DonePage::Run() { modal::Run([this] { return closed_; }); }

}  // namespace dui
