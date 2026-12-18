#include "app/InstallerWindow.h"

#include <dwmapi.h>

#include "app/Log.h"
#include "app/ModalLoop.h"
#include "controls/BasicControls.h"
#include "controls/ButtonControls.h"
#include "controls/ControlFactory.h"
#include "controls/UninstallControls.h"
#include "dpi/DpiController.h"

namespace dui {
namespace {
constexpr int kDialogButtons = 4;
constexpr UINT_PTR kDialogPollTimer = 0xD1A1;
constexpr UINT kDialogPollMs = 1000;

void CollectFocusable(CControlUI* c, std::vector<CControlUI*>& out) {
    if (!c || !c->IsVisible()) return;
    if (c->IsEnabled() && c->IsKeyboardEnabled() && (c->GetControlFlags() & UIFLAG_TABSTOP)) out.push_back(c);
    if (auto* container = static_cast<IContainerUI*>(c->GetInterface(L"IContainer")))
        for (int i = 0; i < container->GetCount(); ++i) CollectFocusable(container->GetItemAt(i), out);
}

void DumpTree(CControlUI* c, int depth) {
    if (!c) return;
    const RECT rc = c->GetPos();
    Log(L"%*s%s '%s' vis=%d pos=%ld,%ld,%ld,%ld text='%s'", depth * 2, L"", c->GetClass(), c->GetName().GetData(),
        c->IsVisible() ? 1 : 0, rc.left, rc.top, rc.right, rc.bottom, c->GetText().Left(24).GetData());
    if (auto* container = static_cast<IContainerUI*>(c->GetInterface(L"IContainer")))
        for (int i = 0; i < container->GetCount(); ++i) DumpTree(container->GetItemAt(i), depth + 1);
}

// Pointer feedback for clickable controls (buttons, check boxes, links).
// Returns nullptr when DuiLib's default cursor handling should apply.
LPCWSTR CursorFor(CControlUI* c) {
    if (!c) return nullptr;
    const bool clickable = c->GetInterface(DUI_CTR_BUTTON) || c->GetInterface(L"LinkText") || c->GetInterface(L"DropDown");  // COption too
    if (!clickable) return nullptr;
    for (CControlUI* p = c; p; p = p->GetParent())
        if (!p->IsEnabled()) return IDC_NO;
    return IDC_HAND;
}

CControlUI* FindShortcut(CControlUI* c, wchar_t ch) {
    if (!c || !c->IsVisible() || !c->IsEnabled()) return nullptr;
    if (c->GetShortcut() && towupper(c->GetShortcut()) == ch) return c;
    if (auto* container = static_cast<IContainerUI*>(c->GetInterface(L"IContainer"))) {
        for (int i = 0; i < container->GetCount(); ++i)
            if (CControlUI* hit = FindShortcut(container->GetItemAt(i), ch)) return hit;
    }
    return nullptr;
}
}  // namespace

bool InstallerWindow::CreateHidden() {
    const std::wstring title = LangText(mode_ == Mode::Uninstall ? L"un.window.title" : L"window.title");
    // WS_POPUP + minimize box: taskbar minimise works, no system frame (FR-001).
    // WS_EX_LAYERED from the start: DuiLib only adds it in its first WM_PAINT, so on ShowWindow the window
    // would briefly be an ordinary, unpainted (blank) window. A layered window stays invisible until its
    // first UpdateLayeredWindow, i.e. until the first real frame.
    HWND hwnd = Create(nullptr, title.c_str(), WS_POPUP | WS_SYSMENU | WS_MINIMIZEBOX | WS_CLIPCHILDREN,
                       WS_EX_APPWINDOW | WS_EX_LAYERED);
    if (!hwnd) return false;
    // Windows 11 would otherwise also round / shadow the layered window frame on its own.
    const DWM_WINDOW_CORNER_PREFERENCE pref = DWMWCP_DONOTROUND;
    DwmSetWindowAttribute(hwnd, DWMWA_WINDOW_CORNER_PREFERENCE, &pref, sizeof(pref));
    HMONITOR monitor = nullptr;
    dpi::Apply(m_pm, dpi::InitialDpi(&monitor));
    return true;
}

CControlUI* InstallerWindow::CreateControl(LPCTSTR pstrClass) { return CreateCustomControl(pstrClass); }

void InstallerWindow::InitWindow() {
    acc_ = new a11y::AccessibleWindow(m_hWnd, &m_pm);
    a11y::SetActiveWindow(acc_);
    if (auto* pages = Find<CTabLayoutUI>(L"pages")) pages->SelectItem(0);
    if (auto* overlay = Find<CControlUI>(L"overlay")) overlay->SetVisible(false);
    // The layered window draws its own anti-aliased rounded corners and has no window region: tell the
    // shadow, so it is not cut out (left transparent) in the corners outside the rounded frame.
    if (auto* root = static_cast<RootUI*>(m_pm.GetRoot() ? m_pm.GetRoot()->GetInterface(L"Root") : nullptr))
        m_pm.GetShadow()->SetCornerRadius(root->Radius());
}

void InstallerWindow::OnFinalMessage(HWND hWnd) {
    WindowImplBase::OnFinalMessage(hWnd);
    // The window object itself is owned by App.
}

LRESULT InstallerWindow::OnDestroy(UINT uMsg, WPARAM wParam, LPARAM lParam, BOOL& bHandled) {
    if (acc_) {
        acc_->Disconnect();
        acc_->Release();
        acc_ = nullptr;
    }
    a11y::SetActiveWindow(nullptr);
    bHandled = FALSE;
    return 0;
}

void InstallerWindow::ShowPage(Page page) {
    auto* pages = Find<CTabLayoutUI>(L"pages");
    if (!pages) return;
    const bool animate = revealed_ && page != page_ && UiState::TransitionsEnabled();
    if (animate) Fade(255, 150, 110);
    page_ = page;
    pages->SelectItem(static_cast<int>(page));
    m_pm.SetFocus(nullptr);
    m_pm.SetFocusNeeded(pages->GetItemAt(static_cast<int>(page)));
    if (animate) Fade(150, 255, 130);
    Log(L"page -> %d", static_cast<int>(page));
}

void InstallerWindow::Reveal() {
    if (revealed_) return;
    revealed_ = true;
    // Centre on the monitor the installer was launched on.
    HMONITOR monitor = nullptr;
    dpi::InitialDpi(&monitor);
    MONITORINFO mi{sizeof(mi)};
    GetMonitorInfoW(monitor, &mi);
    RECT rc;
    GetWindowRect(m_hWnd, &rc);
    const int w = rc.right - rc.left, h = rc.bottom - rc.top;
    SetWindowPos(m_hWnd, nullptr, mi.rcWork.left + (mi.rcWork.right - mi.rcWork.left - w) / 2,
                 mi.rcWork.top + (mi.rcWork.bottom - mi.rcWork.top - h) / 2, 0, 0,
                 SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
    // The shadow is a separate window that DuiLib shows together with ours (WM_SHOWWINDOW), before our first
    // frame is painted: an empty, shadowed frame would flash up. Keep it hidden until the window is drawn.
    CShadowUI* shadow = m_pm.GetShadow();
    shadow->DisableShadow(true);
    const bool fade = UiState::TransitionsEnabled();
    if (fade) m_pm.SetLayeredOpacity(0);
    ShowWindow(true, true);
    shadow->DisableShadow(true);  // WM_SHOWWINDOW has just shown it again
    // Ask for the first frame explicitly. A page prepared before the window was shown (App::Show*, engineering
    // rule 5) invalidated its controls while they still had their pre-layout rects, which invalidates nothing:
    // left alone, the window stays unlaid-out and unfocused until the first mouse move or key press - the
    // keyboard then spends its first Tab merely placing the initial focus, and a hover reads empty rects.
    m_pm.Invalidate();
    // DuiLib's first WM_PAINT may only lay out and invalidate again (layered opacity changed), so allow a few
    // passes; each is a no-op once nothing is invalid.
    for (int i = 0; i < 3; ++i) ::UpdateWindow(m_hWnd);
    BringToFront();
    if (fade) Fade(0, 255, 180);
    shadow->DisableShadow(false);  // shows and draws the shadow right behind the finished window
    if (LogEnabled()) {
        modal::RunFor(50);  // let the first layout happen
        DumpTree(m_pm.GetRoot(), 0);
    }
}

void InstallerWindow::BringToFront() {
    if (!m_hWnd) return;
    if (IsIconic(m_hWnd)) return;  // respect a user-minimised window (US4 scenario 3)
    SetForegroundWindow(m_hWnd);
    SetActiveWindow(m_hWnd);
    ::SetFocus(m_hWnd);
}

void InstallerWindow::Fade(BYTE from, BYTE to, DWORD ms) {
    const DWORD start = GetTickCount();
    m_pm.SetLayeredOpacity(from);
    modal::RunFor(ms, [&] {
        const DWORD t = GetTickCount() - start;
        const double p = t >= ms ? 1.0 : static_cast<double>(t) / ms;
        m_pm.SetLayeredOpacity(static_cast<BYTE>(from + (to - from) * p));
        return t >= ms;
    });
    m_pm.SetLayeredOpacity(to);
}

void InstallerWindow::FadeOutAndDestroy() {
    if (!m_hWnd) return;
    m_pm.GetShadow()->DisableShadow(true);  // no shadow left behind a window that is fading out
    if (revealed_ && IsWindowVisible(m_hWnd) && !IsIconic(m_hWnd) && UiState::TransitionsEnabled()) Fade(255, 0, 160);
    ShowWindow(false, false);
    DestroyWindow(m_hWnd);
}

void InstallerWindow::SetCaptionTheme(bool dark) {
    const LPCTSTR color = dark ? L"#FF19373B" : L"#FFFFFFFF";
    if (auto* title = Find<CControlUI>(L"title")) {
        title->SetAttribute(L"textcolor", color);
        title->Invalidate();
    }
    for (const LPCTSTR name : {L"btn_min", L"btn_close"}) {
        if (auto* btn = Find<CControlUI>(name)) {
            btn->SetAttribute(L"glyphcolor", color);
            btn->SetAttribute(L"hoverglyphcolor", L"#FFFFFFFF");
            btn->Invalidate();
        }
    }
    if (auto* bar = Find<CControlUI>(L"captionbar")) bar->Invalidate();
}

void InstallerWindow::SetCloseEnabled(bool enabled) {
    if (auto* close = Find<CControlUI>(L"btn_close")) {
        close->SetEnabled(enabled);
        a11y::NotifyStateChange(close);
    }
}

namespace {
void CollectInteractive(CControlUI* c, std::vector<CControlUI*>& out) {
    if (!c || !c->IsVisible() || !c->IsEnabled()) return;
    if (c->GetInterface(DUI_CTR_BUTTON) || c->GetInterface(DUI_CTR_EDIT) || c->GetInterface(DUI_CTR_COMBO) ||
        c->GetInterface(DUI_CTR_RICHEDIT) || c->GetInterface(L"LinkText")) {
        out.push_back(c);
        return;
    }
    if (auto* container = static_cast<IContainerUI*>(c->GetInterface(L"IContainer")))
        for (int i = 0; i < container->GetCount(); ++i) CollectInteractive(container->GetItemAt(i), out);
}
}  // namespace

void InstallerWindow::SetBusy(bool busy) {
    if (busy == busy_) return;
    busy_ = busy;
    if (busy) {
        busyDisabled_.clear();
        if (auto* pages = Find<CTabLayoutUI>(L"pages")) CollectInteractive(pages->GetItemAt(pages->GetCurSel()), busyDisabled_);
        for (CControlUI* c : busyDisabled_) c->SetEnabled(false);
    } else {
        for (CControlUI* c : busyDisabled_) c->SetEnabled(true);
        busyDisabled_.clear();
    }
    // Refresh the cursor now rather than on the next mouse move.
    POINT pt;
    GetCursorPos(&pt);
    if (WindowFromPoint(pt) == m_hWnd) ::SendMessageW(m_hWnd, WM_SETCURSOR, reinterpret_cast<WPARAM>(m_hWnd), MAKELPARAM(HTCLIENT, WM_MOUSEMOVE));
    Log(L"busy: %d", busy ? 1 : 0);
    if (!busy && closePending_) {
        closePending_ = false;
        RequestClose();
    }
}

void InstallerWindow::RequestClose() {
    if (busy_ && !dialogOpen_ && !menuOpen_) {
        closePending_ = true;  // handled once the hook has finished (SetBusy(false))
        return;
    }
    if (menuOpen_) {
        menuResult_ = -1;
        return;
    }
    if (dialogOpen_) {
        if (dialogSpec_ && dialogSpec_->cancelIndex >= 0) dialogResult_ = dialogSpec_->cancelIndex;
        return;
    }
    auto* close = Find<CControlUI>(L"btn_close");
    if (close && !close->IsEnabled()) return;  // installing: closing is disabled (FR-004)
    if (onClose_) onClose_();
}

LRESULT InstallerWindow::OnClose(UINT, WPARAM, LPARAM, BOOL& bHandled) {
    // Alt+F4, taskbar "Close window", SC_CLOSE: never destroy directly; the page decides (FR-005).
    bHandled = TRUE;
    RequestClose();
    return 0;
}

void InstallerWindow::Notify(TNotifyUI& msg) {
    const CDuiString& type = msg.sType;
    const CDuiString name = msg.pSender ? msg.pSender->GetName() : CDuiString();
    if (type == DUI_MSGTYPE_SETFOCUS) a11y::NotifyFocus(msg.pSender);
    else if (type == DUI_MSGTYPE_SELECTCHANGED) a11y::NotifyStateChange(msg.pSender);
    else if (type == DUI_MSGTYPE_TEXTCHANGED) a11y::NotifyValueChange(msg.pSender);

    if (type == L"dropdown") {
        if (!menuOpen_ && !dialogOpen_) OpenDropDown(static_cast<CComboUI*>(msg.pSender));
        return;
    }
    if (menuOpen_) {
        if (type == DUI_MSGTYPE_CLICK && name.Left(10) == L"menu_item_")
            menuResult_ = static_cast<int>(msg.pSender->GetTag());
        return;
    }
    if (type == DUI_MSGTYPE_CLICK) {
        if (name == L"btn_min") {
            ::ShowWindow(m_hWnd, SW_MINIMIZE);
            return;
        }
        if (name == L"btn_close") {
            RequestClose();
            return;
        }
        if (dialogOpen_ && name.Left(8) == L"dlg_btn_") {
            ActivateDialogButton(static_cast<int>(msg.pSender->GetTag()));  // spec index (see LayoutDialog)
            return;
        }
        if (dialogOpen_ && name == L"dlg_close") {
            RequestClose();  // same as Esc: the spec's cancel button
            return;
        }
    }
    if (!dialogOpen_ && onNotify_) onNotify_(msg);
}

bool InstallerWindow::HandleShortcut(wchar_t ch) {
    CControlUI* root = dialogOpen_ ? Find<CControlUI>(L"overlay") : m_pm.GetRoot();
    CControlUI* target = FindShortcut(root, static_cast<wchar_t>(towupper(ch)));
    if (!target) return false;
    UiState::focusCues = true;
    target->SetFocus();
    target->Activate();
    return true;
}

void InstallerWindow::CycleDialogFocus(bool backwards) {
    std::vector<CControlUI*> items;
    CollectFocusable(Find<CControlUI>(L"overlay"), items);
    if (items.empty()) return;
    CControlUI* focus = m_pm.GetFocus();
    int index = -1;
    for (int i = 0; i < static_cast<int>(items.size()); ++i)
        if (items[i] == focus) index = i;
    const int n = static_cast<int>(items.size());
    index = index < 0 ? 0 : (index + (backwards ? n - 1 : 1)) % n;
    items[index]->SetFocus();
}

LRESULT InstallerWindow::MessageHandler(UINT uMsg, WPARAM wParam, LPARAM lParam, bool& bHandled) {
    if (menuOpen_) {
        switch (uMsg) {
        case WM_LBUTTONDOWN:
        case WM_RBUTTONDOWN: {
            const POINT pt{GET_X_LPARAM(lParam), GET_Y_LPARAM(lParam)};
            CControlUI* hit = m_pm.FindControl(pt);
            if (!hit || hit->GetName().Left(10) != L"menu_item_") {  // click outside the list: close it
                menuResult_ = -1;
                bHandled = true;
                return 0;
            }
            break;
        }
        case WM_KEYDOWN:
            if (wParam == VK_ESCAPE) menuResult_ = -1;
            else if (wParam == VK_UP) MoveMenuActive(-1);
            else if (wParam == VK_DOWN) MoveMenuActive(+1);
            else if (wParam == VK_RETURN || wParam == VK_SPACE) menuResult_ = menuActive_;
            bHandled = true;
            return 0;
        case WM_CHAR:
        case WM_SYSCHAR:
            bHandled = true;
            return 0;
        default:
            break;
        }
    }
    if (busy_ && !dialogOpen_ && (uMsg == WM_KEYDOWN || uMsg == WM_CHAR || uMsg == WM_SYSCHAR)) {
        bHandled = true;  // a hook is running: no Enter / Esc / Alt+letter on the page
        return 0;
    }
    switch (uMsg) {
    case WM_LBUTTONDOWN:
    case WM_RBUTTONDOWN:
        if (UiState::focusCues) {
            UiState::focusCues = false;
            m_pm.Invalidate();
        }
        break;
    case WM_SYSKEYDOWN:
        if (!UiState::focusCues && (wParam == VK_MENU || wParam == VK_F10)) {
            UiState::focusCues = true;
            m_pm.Invalidate();
        }
        break;
    case WM_CHAR:
        // In a dialog the mnemonic letter works without Alt too, like a Windows message box (是(Y) / 否(N)).
        if (dialogOpen_ && iswalnum(static_cast<wint_t>(wParam))) {
            if (HandleShortcut(static_cast<wchar_t>(wParam))) {
                bHandled = true;
                return 0;
            }
        }
        break;
    case WM_SYSCHAR:
        // Our own lookup: only visible controls of the current page / open dialog (DuiLib's would also
        // trigger controls on hidden pages).
        bHandled = true;
        if (!HandleShortcut(static_cast<wchar_t>(wParam))) MessageBeep(0);
        return 0;
    case WM_KEYDOWN:
        if (wParam == VK_TAB || wParam == VK_LEFT || wParam == VK_RIGHT || wParam == VK_UP || wParam == VK_DOWN) {
            if (!UiState::focusCues) {
                UiState::focusCues = true;
                m_pm.Invalidate();
            }
        }
        if (dialogOpen_) {
            if (wParam == VK_TAB) {
                CycleDialogFocus(GetKeyState(VK_SHIFT) < 0);
                bHandled = true;
                return 0;
            }
            if (wParam == VK_ESCAPE) {
                RequestClose();
                bHandled = true;
                return 0;
            }
            if (wParam == VK_RETURN) {
                CControlUI* focus = m_pm.GetFocus();
                int index = static_cast<int>(dialogSpec_ ? dialogSpec_->buttons.size() : 1) - 1;  // the primary button
                if (focus && focus->GetName().Left(8) == L"dlg_btn_") index = static_cast<int>(focus->GetTag());
                else if (dialogSpec_ && dialogSpec_->defaultIndex >= 0) index = dialogSpec_->defaultIndex;
                ActivateDialogButton(index);
                bHandled = true;
                return 0;
            }
            break;
        }
        if (wParam == VK_ESCAPE) {
            RequestClose();
            bHandled = true;
            return 0;
        }
        if (onKey_ && onKey_(wParam)) {
            bHandled = true;
            return 0;
        }
        break;
    default:
        break;
    }
    return FALSE;
}

LRESULT InstallerWindow::HandleCustomMessage(UINT uMsg, WPARAM wParam, LPARAM lParam, BOOL& bHandled) {
    switch (uMsg) {
    case WM_GETOBJECT: {
        LRESULT result = 0;
        if (acc_ && acc_->HandleGetObject(wParam, lParam, &result)) {
            bHandled = TRUE;
            return result;
        }
        break;
    }
    case WM_DPICHANGED:
        bHandled = TRUE;
        return dpi::OnDpiChanged(m_pm, m_hWnd, wParam, lParam);
    case WM_SETTINGCHANGE:
        UiState::RefreshMotion();  // FR-054: follow "Animation effects" changes while running
        break;
    case WM_SETCURSOR: {
        if (busy_ && !dialogOpen_ && (LOWORD(lParam) == HTCLIENT || LOWORD(lParam) == HTCAPTION)) {
            ::SetCursor(::LoadCursorW(nullptr, IDC_APPSTARTING));
            bHandled = TRUE;
            return TRUE;
        }
        if (LOWORD(lParam) != HTCLIENT || GetCapture() == m_hWnd) break;
        POINT pt;
        GetCursorPos(&pt);
        ::ScreenToClient(m_hWnd, &pt);
        if (LPCWSTR cursor = CursorFor(m_pm.FindControl(pt))) {
            ::SetCursor(::LoadCursorW(nullptr, cursor));
            bHandled = TRUE;
            return TRUE;
        }
        break;
    }
    case WM_ACTIVATE:
        if (LOWORD(wParam) == WA_INACTIVE) break;
        m_pm.Invalidate();
        break;
    case WM_TIMER:
        // The product-still-running dialog closes itself as soon as its poll sees the product gone.
        if (dialogOpen_ && wParam == kDialogPollTimer && dialogPoll_ && dialogPoll_()) {
            dialogResult_ = DialogClosedByPoll;
            bHandled = TRUE;
            return 0;
        }
        break;
    default:
        break;
    }
    bHandled = FALSE;
    return 0;
}

bool InstallerWindow::IsDraggableAt(POINT pt) {
    CControlUI* c = m_pm.FindControl(pt);
    if (!c) return true;
    if (c->GetInterface(DUI_CTR_BUTTON) || c->GetInterface(DUI_CTR_EDIT) || c->GetInterface(L"LinkText") ||
        c->GetInterface(DUI_CTR_SCROLLBAR) || c->GetInterface(L"DropDown"))
        return false;
    for (CControlUI* p = c; p; p = p->GetParent()) {
        if (p->GetName() == L"overlay" || p->GetName() == L"menu_layer") return false;  // modal layers: no dragging
        if (p->GetInterface(L"RoundBox")) return false;     // the path box (edit + browse)
    }
    return true;
}

LRESULT InstallerWindow::OnNcHitTest(UINT, WPARAM, LPARAM lParam, BOOL& bHandled) {
    bHandled = TRUE;
    POINT pt{GET_X_LPARAM(lParam), GET_Y_LPARAM(lParam)};
    ::ScreenToClient(m_hWnd, &pt);
    return IsDraggableAt(pt) ? HTCAPTION : HTCLIENT;  // never resizable (FR-006)
}

void InstallerWindow::LayoutDialog(const DialogSpec& spec) {
    const int count = static_cast<int>(spec.buttons.size());
    if (auto* t = Find<CControlUI>(L"dlg_title")) t->SetText(spec.title.c_str());
    if (auto* b = Find<CControlUI>(L"dlg_text")) b->SetText(spec.body.c_str());
    if (auto* card = Find<CControlUI>(L"dlg_card")) {
        card->SetFixedWidth(spec.wide ? 600 : (count > 3 ? 520 : 420));
        card->SetFixedHeight(spec.wide ? 400 : 210);
    }
    if (auto* scroll = Find<CVerticalLayoutUI>(L"dlg_scroll")) {
        if (auto* sb = scroll->GetVerticalScrollBar()) sb->SetScrollPos(0);
        scroll->NeedUpdate();
    }
    if (auto* row = Find<CControlUI>(L"dlg_row")) row->SetFixedHeight(spec.wide ? 400 : 210);
    if (auto* close = Find<CControlUI>(L"dlg_close")) close->SetVisible(spec.cancelIndex >= 0);
    const int def = spec.defaultIndex >= 0 ? spec.defaultIndex : count - 1;
    for (int i = 0; i < kDialogButtons; ++i) {
        auto* btn = Find<CControlUI>((L"dlg_btn_" + std::to_wstring(i)).c_str());
        if (!btn) continue;
        // Buttons are filled right-aligned: the last spec button uses dlg_btn_<n-1> (primary style).
        const bool visible = i >= kDialogButtons - count;
        btn->SetVisible(visible);
        if (visible) {
            const int specIndex = i - (kDialogButtons - count);
            btn->SetText(spec.buttons[static_cast<size_t>(specIndex)].c_str());
            btn->SetTag(static_cast<UINT_PTR>(specIndex));
            // The default button (Enter) is the primary, gradient one; the others are outlined.
            const bool primary = specIndex == def;
            btn->SetAttribute(L"style", primary ? L"fill" : L"outline");
            btn->SetAttribute(L"textcolor", primary ? L"#FFFFFFFF" : L"#FF505050");
            btn->Invalidate();
        }
    }
}

int InstallerWindow::ShowDialog(const DialogSpec& spec) {
    auto* overlay = Find<CControlUI>(L"overlay");
    if (!overlay || spec.buttons.empty()) return spec.cancelIndex;
    if (!revealed_) Reveal();
    LayoutDialog(spec);
    CControlUI* previousFocus = m_pm.GetFocus();
    dialogSpec_ = &spec;
    dialogResult_ = -2;
    dialogPoll_ = spec.poll;
    dialogOnButton_ = spec.onButton;
    dialogOpen_ = true;
    overlay->SetVisible(true);
    m_pm.NeedUpdate();
    const int count = static_cast<int>(spec.buttons.size());
    const int def = spec.defaultIndex >= 0 ? spec.defaultIndex : count - 1;
    if (auto* btn = Find<CControlUI>((L"dlg_btn_" + std::to_wstring(kDialogButtons - count + def)).c_str())) btn->SetFocus();
    if (auto* text = Find<CControlUI>(L"dlg_text")) a11y::NotifyFocus(text);
    if (dialogPoll_) SetTimer(m_hWnd, kDialogPollTimer, kDialogPollMs, nullptr);
    Log(L"dialog: %s", spec.title.c_str());

    modal::Run([&] { return dialogResult_ != -2 || !IsWindow(m_hWnd); });
    if (dialogPoll_) KillTimer(m_hWnd, kDialogPollTimer);
    const int result = dialogResult_ == -2 ? spec.cancelIndex : dialogResult_;  // a spec index, or DialogClosedByPoll
    dialogOpen_ = false;
    dialogSpec_ = nullptr;
    dialogPoll_ = nullptr;
    dialogOnButton_ = nullptr;
    overlay->SetVisible(false);
    m_pm.NeedUpdate();
    if (previousFocus && previousFocus->IsVisible()) previousFocus->SetFocus();
    Log(L"dialog result: %d", result);
    return result;
}

void InstallerWindow::SetDialogBody(const std::wstring& text) {
    if (!dialogOpen_) return;
    if (auto* body = Find<CControlUI>(L"dlg_text")) body->SetText(text.c_str());  // autocalcheight: relayouts itself
}

void InstallerWindow::ActivateDialogButton(int index) {
    if (dialogOnButton_ && !dialogOnButton_(index)) return;  // the click started an action; the poll closes the dialog
    dialogResult_ = index;
}

// ---- in-window drop-down list --------------------------------------------------------------------------------

void InstallerWindow::MoveMenuActive(int delta) {
    if (menuCount_ <= 0) return;
    menuActive_ = (menuActive_ + delta + menuCount_) % menuCount_;
    for (int i = 0; i < menuCount_; ++i)
        if (auto* item = Find<MenuItemUI>((L"menu_item_" + std::to_wstring(i)).c_str())) item->SetActive(i == menuActive_);
}

void InstallerWindow::OpenDropDown(CComboUI* combo) {
    if (!combo) return;
    std::vector<std::wstring> items;
    for (int i = 0; i < combo->GetCount(); ++i) items.push_back(combo->GetItemAt(i)->GetText().GetData());
    const int chosen = ShowMenu(combo, items, combo->GetCurSel());
    if (chosen >= 0) combo->SelectItem(chosen, true);
    combo->SetFocus();
}

int InstallerWindow::ShowMenu(CControlUI* anchor, const std::vector<std::wstring>& items, int selected) {
    auto* layer = Find<CControlUI>(L"menu_layer");
    auto* card = Find<CControlUI>(L"menu_card");
    constexpr int kMaxItems = 6;
    constexpr int kItemHeight = 26;  // 96-DPI px
    if (!layer || !card || !anchor || items.empty() || static_cast<int>(items.size()) > kMaxItems) return -1;
    if (menuOpen_ || dialogOpen_) return -1;

    // Window pixels -> 96-DPI units (DuiLib scales fixed sizes / positions back when laying out).
    const int scale = (std::max)(1, static_cast<int>(m_pm.GetDPIObj()->GetScale()));
    auto unscale = [&](int px) { return (px * 100 + scale / 2) / scale; };
    const RECT rc = anchor->GetPos();
    card->SetFixedXY(CDuiSize(unscale(rc.left), unscale(rc.bottom)));
    card->SetFixedWidth(unscale(rc.right - rc.left));
    card->SetFixedHeight(static_cast<int>(items.size()) * kItemHeight + 2);

    menuCount_ = static_cast<int>(items.size());
    menuActive_ = (selected >= 0 && selected < menuCount_) ? selected : 0;
    for (int i = 0; i < kMaxItems; ++i) {
        auto* item = Find<MenuItemUI>((L"menu_item_" + std::to_wstring(i)).c_str());
        if (!item) continue;
        item->SetVisible(i < menuCount_);
        if (i < menuCount_) {
            item->SetText(items[static_cast<size_t>(i)].c_str());
            item->SetTag(static_cast<UINT_PTR>(i));
            item->SetActive(i == menuActive_);
        }
    }
    menuResult_ = -2;
    menuOpen_ = true;
    layer->SetVisible(true);
    m_pm.NeedUpdate();
    Log(L"menu open: %d items", menuCount_);

    modal::Run([&] { return menuResult_ != -2 || !IsWindow(m_hWnd); });
    const int result = menuResult_ == -2 ? -1 : menuResult_;
    menuOpen_ = false;
    layer->SetVisible(false);
    m_pm.NeedUpdate();
    Log(L"menu result: %d", result);
    return result;
}

}  // namespace dui
