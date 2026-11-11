#pragma once

#include <memory>

#include "app/Dui.h"
#include "app/WebPane.h"

namespace dui {

namespace a11y {
class AccessibleWindow;
}

// The license agreement window (specs/004-agreement-dialog): a modal, NON-layered window owned by the installer
// window, with a native title / close button / two buttons around the agreement web page.
class AgreementWindow : public WindowImplBase {
public:
    enum class Result { None, Accepted, Declined, Failed };

    // Shows the agreement modally over `owner` and returns once it is closed.
    static Result Show(HWND owner);

    // WindowImplBase
    LPCTSTR GetWindowClassName() const override { return L"DuiAgreementWindow"; }
    CDuiString GetSkinFile() override { return L"agreement.xml"; }
    CControlUI* CreateControl(LPCTSTR pstrClass) override;
    void InitWindow() override;
    void Notify(TNotifyUI& msg) override;
    LRESULT MessageHandler(UINT uMsg, WPARAM wParam, LPARAM lParam, bool& bHandled) override;
    LRESULT HandleCustomMessage(UINT uMsg, WPARAM wParam, LPARAM lParam, BOOL& bHandled) override;
    LRESULT OnClose(UINT uMsg, WPARAM wParam, LPARAM lParam, BOOL& bHandled) override;
    LRESULT OnDestroy(UINT uMsg, WPARAM wParam, LPARAM lParam, BOOL& bHandled) override;
    UINT GetClassStyle() const override { return CS_DBLCLKS; }

private:
    Result Run(HWND owner);
    bool WritePage();
    void StartEngine(bool ie);
    void LayoutWeb();
    bool OnHostSize(void*);
    void OnAgree();
    void OnWebReady();
    void OnWebFailed();
    void FocusButton(LPCTSTR name);

    Result result_ = Result::None;
    bool ready_ = false;
    bool checking_ = false;
    bool usingIe_ = false;
    std::wstring url_;
    std::wstring pluginDir_;
    std::unique_ptr<WebPane> pane_;
    a11y::AccessibleWindow* acc_ = nullptr;
    a11y::AccessibleWindow* previousAcc_ = nullptr;
};

}  // namespace dui
