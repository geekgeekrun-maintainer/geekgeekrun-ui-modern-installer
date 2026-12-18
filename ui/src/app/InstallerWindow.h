#pragma once

#include <functional>
#include <vector>

#include "a11y/AccessibleWindow.h"
#include "app/Dui.h"

namespace dui {

struct DialogSpec {
    std::wstring title;
    std::wstring body;
    std::vector<std::wstring> buttons;  // left to right; the last one is the primary (gradient) button
    int defaultIndex = -1;              // Enter; -1 = last button
    int cancelIndex = -1;               // Esc / caption close; -1 = Esc ignored
    bool wide = false;                  // licence text: wider card, scrollable body
    // Product-still-running dialog (contract 2.3.0): runs once a second while the dialog is open; true
    // closes it with InstallerWindow::DialogClosedByPoll.
    std::function<bool()> poll;
    // Button activation. Return true to close the dialog with that button index; false when the click only
    // started an action and the dialog must stay open (the poll decides when it closes).
    std::function<bool(int)> onButton;
};

// The single layered DuiLib window hosting all pages (research R3, R5).
class InstallerWindow : public WindowImplBase {
public:
    enum class Page { Welcome = 0, Progress = 1, Finish = 2 };  // uninstaller: confirm / placeholder progress / done
    enum class Mode { Install, Uninstall };
    void SetMode(Mode mode) { mode_ = mode; }  // before CreateHidden()
    Mode GetMode() const { return mode_; }

    bool CreateHidden();
    void ShowPage(Page page);
    Page CurrentPage() const { return page_; }
    void Reveal();             // first appearance: centre on the launch monitor, fade in, foreground
    void BringToFront();
    void FadeOutAndDestroy();

    // Modal in-window dialog (overlay layer). Returns the button index, or cancelIndex on Esc / close.
    static constexpr int DialogClosedByPoll = -3;  // ShowDialog: the spec's poll reported done
    int ShowDialog(const DialogSpec& spec);
    void SetDialogBody(const std::wstring& text);  // replaces dlg_text while a dialog is open
    bool IsDialogOpen() const { return dialogOpen_; }

    // Modal in-window list under `anchor` (drop-down boxes). Returns the chosen index, or -1 when dismissed.
    int ShowMenu(CControlUI* anchor, const std::vector<std::wstring>& items, int selected);

    void SetCloseHandler(std::function<void()> handler) { onClose_ = std::move(handler); }
    void SetKeyHandler(std::function<bool(WPARAM)> handler) { onKey_ = std::move(handler); }
    void SetNotifyHandler(std::function<void(TNotifyUI&)> handler) { onNotify_ = std::move(handler); }
    void SetCloseEnabled(bool enabled);
    // Caption text / minimize / close glyphs: dark #19373b on light pages, white on old dark pages.
    void SetCaptionTheme(bool dark);

    // Lifecycle hook running (specs/003-lifecycle-hooks FR-022): the current page's controls are disabled,
    // keyboard input is ignored, the cursor shows "working in background", close requests wait until
    // SetBusy(false). Dragging / minimising and in-window dialogs keep working.
    void SetBusy(bool busy);
    bool IsBusy() const { return busy_; }

    CPaintManagerUI& PM() { return m_pm; }
    template <class T>
    T* Find(LPCTSTR name) {
        return static_cast<T*>(m_pm.FindControl(name));
    }

    // WindowImplBase
    LPCTSTR GetWindowClassName() const override { return L"DuiInstallerWindow"; }
    CDuiString GetSkinFile() override { return mode_ == Mode::Uninstall ? L"window_un.xml" : L"window.xml"; }
    CControlUI* CreateControl(LPCTSTR pstrClass) override;
    void InitWindow() override;
    void Notify(TNotifyUI& msg) override;
    void OnFinalMessage(HWND hWnd) override;
    LRESULT MessageHandler(UINT uMsg, WPARAM wParam, LPARAM lParam, bool& bHandled) override;
    LRESULT HandleCustomMessage(UINT uMsg, WPARAM wParam, LPARAM lParam, BOOL& bHandled) override;
    LRESULT OnNcHitTest(UINT uMsg, WPARAM wParam, LPARAM lParam, BOOL& bHandled) override;
    LRESULT OnClose(UINT uMsg, WPARAM wParam, LPARAM lParam, BOOL& bHandled) override;
    LRESULT OnDestroy(UINT uMsg, WPARAM wParam, LPARAM lParam, BOOL& bHandled) override;
    UINT GetClassStyle() const override { return CS_DBLCLKS; }

private:
    bool IsDraggableAt(POINT pt);
    bool HandleShortcut(wchar_t ch);
    void CycleDialogFocus(bool backwards);
    void ActivateDialogButton(int index);
    void Fade(BYTE from, BYTE to, DWORD ms);
    void RequestClose();
    void LayoutDialog(const DialogSpec& spec);
    void OpenDropDown(CComboUI* combo);
    void MoveMenuActive(int delta);

    Mode mode_ = Mode::Install;
    Page page_ = Page::Welcome;
    bool revealed_ = false;
    bool dialogOpen_ = false;
    bool busy_ = false;
    bool closePending_ = false;
    std::vector<CControlUI*> busyDisabled_;
    bool menuOpen_ = false;
    int menuResult_ = -2;
    int menuActive_ = 0;
    int menuCount_ = 0;
    int dialogResult_ = -2;
    const DialogSpec* dialogSpec_ = nullptr;
    std::function<bool()> dialogPoll_;
    std::function<bool(int)> dialogOnButton_;
    a11y::AccessibleWindow* acc_ = nullptr;
    std::function<void()> onClose_;
    std::function<bool(WPARAM)> onKey_;
    std::function<void(TNotifyUI&)> onNotify_;
};

}  // namespace dui
