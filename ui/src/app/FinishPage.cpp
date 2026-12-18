#include "app/InstallerWindow.h"
#include "app/ModalLoop.h"
#include "app/Pages.h"
#include "plugin/App.h"

namespace dui {
namespace {
// Once the finish page is up, ole32 starts posting WM_USER+3 to its main-thread window and every
// dispatched one makes it post the next: the loop never goes idle (~115k messages/s measured), the
// window stops repainting and mouse input is never delivered - the installer looks frozen. Nothing on
// this page needs those callbacks: it only collects a button choice, and launching the product /
// opening the website happen in NSIS after Run() returns. So the loop drops them.
bool Dispatchable(const MSG& msg) {
    if (!msg.hwnd) return true;
    wchar_t cls[64] = {};
    if (!GetClassNameW(msg.hwnd, cls, ARRAYSIZE(cls))) return true;
    return wcscmp(cls, L"OleMainThreadWndClass") != 0;
}
}  // namespace

void FinishPage::Enter() {
    result_ = Result::None;
    if (auto* brand = w_.Find<CControlUI>(L"lbl_brand")) {
        const std::wstring& name = App::Get().BrandName();
        if (!name.empty()) brand->SetText(name.c_str());
    }
    for (const wchar_t* name : {L"chk_website"})
        if (auto* chk = w_.Find<COptionUI>(name)) chk->Selected(true, false);  // demo: default on
    w_.SetNotifyHandler([this](TNotifyUI& m) { OnNotify(m); });
    w_.SetKeyHandler([this](WPARAM key) {
        if (key != VK_RETURN) return false;
        CControlUI* focus = w_.PM().GetFocus();
        if (focus && focus->GetInterface(DUI_CTR_BUTTON)) return false;  // Enter on a focused button
        result_ = Result::Launch;  // primary action
        return true;
    });
    // The caption's X means "exit", not "finish": specs/011-finish-close-exits. The finish options
    // are ignored and no website / product is opened.
    w_.SetCloseHandler([this] { result_ = Result::Closed; });  // FR-005 / FR-044
    w_.SetCloseEnabled(true);
    w_.ShowPage(InstallerWindow::Page::Finish);
}

FinishPage::Result FinishPage::Run() {
    modal::Run([this] { return result_ != Result::None; }, Dispatchable);
    if (result_ == Result::None) result_ = Result::Closed;  // window quit: exit, no finish actions
    return result_;
}

namespace {
bool Checked(const InstallerWindow& w, const wchar_t* name) {
    auto* chk = const_cast<InstallerWindow&>(w).Find<COptionUI>(name);
    return chk ? chk->IsSelected() : true;
}
}  // namespace

bool FinishPage::OpenWebsite() const { return Checked(w_, L"chk_website"); }

void FinishPage::OnNotify(TNotifyUI& msg) {
    if (msg.sType != DUI_MSGTYPE_CLICK || !msg.pSender) return;
    const CDuiString name = msg.pSender->GetName();
    if (name == L"btn_launch") result_ = Result::Launch;
    else if (name == L"btn_finish") result_ = Result::Finish;
}

}  // namespace dui
