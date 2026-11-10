#include "app/InstallerWindow.h"
#include "app/ModalLoop.h"
#include "app/Pages.h"

namespace dui {

void FinishPage::Enter() {
    result_ = Result::None;
    if (auto* chk = w_.Find<COptionUI>(L"chk_shortcut")) chk->Selected(true, false);  // FR-042: default on
    w_.SetNotifyHandler([this](TNotifyUI& m) { OnNotify(m); });
    w_.SetKeyHandler([this](WPARAM key) {
        if (key != VK_RETURN) return false;
        CControlUI* focus = w_.PM().GetFocus();
        if (focus && focus->GetInterface(DUI_CTR_BUTTON)) return false;  // Enter on a focused button
        result_ = Result::Launch;  // primary action
        return true;
    });
    w_.SetCloseHandler([this] { result_ = Result::Finish; });  // FR-005 / FR-044
    w_.SetCloseEnabled(true);
    w_.ShowPage(InstallerWindow::Page::Finish);
}

FinishPage::Result FinishPage::Run() {
    modal::Run([this] { return result_ != Result::None; });
    if (result_ == Result::None) result_ = Result::Finish;
    return result_;
}

bool FinishPage::CreateShortcut() const {
    auto* chk = const_cast<InstallerWindow&>(w_).Find<COptionUI>(L"chk_shortcut");
    return chk ? chk->IsSelected() : true;
}

void FinishPage::OnNotify(TNotifyUI& msg) {
    if (msg.sType != DUI_MSGTYPE_CLICK || !msg.pSender) return;
    const CDuiString name = msg.pSender->GetName();
    if (name == L"btn_launch") result_ = Result::Launch;
    else if (name == L"btn_finish") result_ = Result::Finish;
}

}  // namespace dui
