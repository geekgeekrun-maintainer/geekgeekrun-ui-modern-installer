#include "app/AgreementWindow.h"

#include <dwmapi.h>
#include <shellapi.h>
#include <shlwapi.h>

#include <algorithm>
#include <cwchar>
#include <filesystem>
#include <system_error>
#include <vector>

#include "a11y/AccessibleWindow.h"
#include "app/Log.h"
#include "app/ModalLoop.h"
#include "app/SkinResources.h"
#include "controls/ControlFactory.h"
#include "core/AgreementPage.h"
#include "core/Scale.h"
#include "dpi/DpiController.h"
#include "plugin/Analytics.h"
#include "plugin/App.h"

namespace dui {
namespace {
constexpr UINT kMsgWebFailed = WM_APP + 40;  // posted: an engine failed (possibly from inside its own callback)
constexpr UINT_PTR kTimerWebView2 = 0x4A47;  // WebView2 not ready in time -> IE
constexpr UINT kWebView2TimeoutMs = 10000;

std::wstring ModuleDir(HINSTANCE module) {
    wchar_t path[MAX_PATH * 2] = {};
    GetModuleFileNameW(module, path, static_cast<DWORD>(std::size(path)));
    PathRemoveFileSpecW(path);
    return path;
}

bool WriteUtf8(const std::wstring& path, const std::wstring& text) {
    const int n = WideCharToMultiByte(CP_UTF8, 0, text.c_str(), static_cast<int>(text.size()), nullptr, 0, nullptr, nullptr);
    std::string bytes("\xEF\xBB\xBF");
    const size_t bom = bytes.size();
    bytes.resize(bom + static_cast<size_t>(n));
    WideCharToMultiByte(CP_UTF8, 0, text.c_str(), static_cast<int>(text.size()), bytes.data() + bom, n, nullptr, nullptr);
    HANDLE f = CreateFileW(path.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (f == INVALID_HANDLE_VALUE) return false;
    DWORD written = 0;
    const bool ok = WriteFile(f, bytes.data(), static_cast<DWORD>(bytes.size()), &written, nullptr) && written == bytes.size();
    CloseHandle(f);
    return ok;
}

bool ReadUtf8(const std::vector<BYTE>& bytes, std::wstring& out) {
    size_t offset = 0;
    if (bytes.size() >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) offset = 3;
    const char* src = reinterpret_cast<const char*>(bytes.data()) + offset;
    const int len = static_cast<int>(bytes.size() - offset);
    const int n = MultiByteToWideChar(CP_UTF8, 0, src, len, nullptr, 0);
    out.assign(static_cast<size_t>(n), L'\0');
    if (n > 0) MultiByteToWideChar(CP_UTF8, 0, src, len, out.data(), n);
    return true;
}

bool WriteBytes(const std::wstring& path, const std::vector<BYTE>& bytes) {
    HANDLE f = CreateFileW(path.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (f == INVALID_HANDLE_VALUE) return false;
    DWORD written = 0;
    const bool ok = bytes.empty() || (WriteFile(f, bytes.data(), static_cast<DWORD>(bytes.size()), &written, nullptr) &&
                                      written == bytes.size());
    CloseHandle(f);
    return ok;
}

// Puts the whole agreement/ folder of the skin on disk under $PLUGINSDIR\agreement before showing it:
// the page is a multi-file build (page.html + JS/CSS), so it cannot be served straight from the zip.
std::wstring AgreementDir(const std::wstring& pluginDir) { return pluginDir + L"\\agreement"; }

bool StartsWithNoCase(const std::wstring& text, const wchar_t* prefix) {
    const int n = static_cast<int>(wcslen(prefix));
    return text.size() >= static_cast<size_t>(n) &&
           CompareStringOrdinal(text.c_str(), n, prefix, n, TRUE) == CSTR_EQUAL;
}

// Opens the page's external link in the user's default browser. Explorer is used instead of ShellExecute:
// a per-machine install runs elevated, and ShellExecute would start the browser with the admin token.
// DUI_EXTERNAL_URL_FILE (tests) records the URL instead of launching anything.
void OpenUrlInBrowser(const std::wstring& url) {
    if (!StartsWithNoCase(url, L"https://") && !StartsWithNoCase(url, L"http://")) {
        Log(L"agreement: external URL rejected");
        return;
    }
    const std::wstring record = GetEnv(L"DUI_EXTERNAL_URL_FILE");
    if (!record.empty()) {
        WriteUtf8(record, url);
        Log(L"agreement: external URL recorded");
        return;
    }
    wchar_t windows[MAX_PATH] = {};
    if (!GetWindowsDirectoryW(windows, MAX_PATH)) return;
    const std::wstring explorer = std::wstring(windows) + L"\\explorer.exe";
    std::wstring command = L"\"" + explorer + L"\" \"" + url + L"\"";
    STARTUPINFOW si{};
    si.cb = sizeof(si);
    PROCESS_INFORMATION pi{};
    if (CreateProcessW(explorer.c_str(), command.data(), nullptr, nullptr, FALSE, 0, nullptr, nullptr, &si, &pi)) {
        CloseHandle(pi.hThread);
        CloseHandle(pi.hProcess);
        Log(L"agreement: opening external URL");
    } else {
        Log(L"agreement: cannot open external URL (error %lu)", GetLastError());
    }
}
}  // namespace

AgreementWindow::Result AgreementWindow::Show(HWND owner) {
    auto* window = new AgreementWindow();
    const Result result = window->Run(owner);
    delete window;
    Log(L"agreement: result %d", static_cast<int>(result));
    return result;
}

AgreementWindow::Result AgreementWindow::Run(HWND owner) {
    pluginDir_ = ModuleDir(App::Get().Module());
    if (!WritePage()) {
        Log(L"agreement: cannot write the page");
        return Result::Failed;
    }
    previousAcc_ = a11y::ActiveWindow();
    // WS_POPUP owned by the installer window: no taskbar button, always above its owner. Not layered (research R1).
    if (!Create(owner, LangText(L"license.title").c_str(), WS_POPUP | WS_SYSMENU | WS_CLIPCHILDREN, 0)) return Result::Failed;
    const DWM_WINDOW_CORNER_PREFERENCE corner = DWMWCP_ROUND;  // Windows 11; square corners on Windows 10
    DwmSetWindowAttribute(m_hWnd, DWMWA_WINDOW_CORNER_PREFERENCE, &corner, sizeof(corner));
    const COLORREF noBorder = DWMWA_COLOR_NONE;
    DwmSetWindowAttribute(m_hWnd, DWMWA_BORDER_COLOR, &noBorder, sizeof(noBorder));
    m_pm.GetShadow()->SetCornerRadius(8);

    const int dpi = UiState::forcedScale > 0 ? core::ScaleToDpi(UiState::forcedScale) : dpi::WindowDpi(owner);
    dpi::Apply(m_pm, dpi);

    // Centre over the installer window, kept inside its monitor's work area.
    RECT ownerRc{}, rc{};
    GetWindowRect(owner, &ownerRc);
    GetWindowRect(m_hWnd, &rc);
    const int w = rc.right - rc.left, h = rc.bottom - rc.top;
    MONITORINFO mi{sizeof(mi)};
    GetMonitorInfoW(MonitorFromWindow(owner, MONITOR_DEFAULTTONEAREST), &mi);
    int x = (ownerRc.left + ownerRc.right - w) / 2, y = (ownerRc.top + ownerRc.bottom - h) / 2;
    x = (std::max)(static_cast<int>(mi.rcWork.left), (std::min)(x, static_cast<int>(mi.rcWork.right) - w));
    y = (std::max)(static_cast<int>(mi.rcWork.top), (std::min)(y, static_cast<int>(mi.rcWork.bottom) - h));
    SetWindowPos(m_hWnd, nullptr, x, y, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);

    StartEngine(GetEnv(L"DUI_AGREEMENT_ENGINE") == L"ie");  // FR-019: test switch for the IE fallback
    if (result_ != Result::Failed) {
        EnableWindow(owner, FALSE);
        ShowWindow(true, true);
        SetForegroundWindow(m_hWnd);
        modal::Run([&] { return result_ != Result::None || !IsWindow(m_hWnd); });
        EnableWindow(owner, TRUE);
    }
    KillTimer(m_hWnd, kTimerWebView2);
    pane_.reset();  // before the window (the IE control lives in web_host)
    if (IsWindow(m_hWnd)) DestroyWindow(m_hWnd);
    a11y::SetActiveWindow(previousAcc_);
    SetForegroundWindow(owner);
    std::error_code cleanupError;
    std::filesystem::remove_all(AgreementDir(pluginDir_), cleanupError);
    DeleteFileW((pluginDir_ + L"\\agreement.html").c_str());  // a page written by an older build
    const Result finalResult = result_ == Result::None ? Result::Declined : result_;
    if (finalResult == Result::Accepted) {
        analytics::Track(L"installer_agreement_accepted", {{L"install_scope", App::Get().GetInstallScope()}});
    } else if (finalResult == Result::Declined) {
        analytics::Track(L"installer_agreement_declined", {{L"install_scope", App::Get().GetInstallScope()}});
    }
    return finalResult;
}

bool AgreementWindow::WritePage() {
    std::vector<skin::SkinEntry> entries;
    if (!skin::ReadEntries(L"agreement/", entries)) return false;

    const std::wstring dir = AgreementDir(pluginDir_);
    std::error_code ec;
    std::filesystem::remove_all(dir, ec);
    std::filesystem::create_directories(dir, ec);

    const int lang = skin::CurrentLanguage();
    const std::wstring product = core::HtmlEscape(App::Get().ProductName());
    // The product page (landing-page build) is self-contained and has no body fragment; the demo page
    // still ships agreement/<lang>.html. Both are supported.
    const skin::SkinEntry* body = nullptr;
    const std::wstring localized = L"agreement/" + std::to_wstring(lang) + L".html";
    for (const auto& entry : entries) {
        if (entry.name == localized) { body = &entry; break; }
    }
    if (!body) {
        for (const auto& entry : entries) {
            if (entry.name == L"agreement/1033.html") { body = &entry; break; }
        }
    }

    std::vector<std::pair<std::wstring, std::wstring>> pageVars = {
        {L"lang", lang == 2052 ? L"zh-CN" : L"en"},
        {L"motion", UiState::TransitionsEnabled() ? L"motion" : L"no-motion"},
        {L"title", core::HtmlEscape(LangText(L"license.title"))},
        {L"toast", core::HtmlEscape(LangText(L"agreement.toast"))},
        {L"clause_label", core::HtmlEscape(LangText(L"agreement.clause"))},
        {L"product", product},
    };

    bool wrotePage = false;
    for (const auto& entry : entries) {
        std::wstring rel = entry.name.substr(std::wstring(L"agreement/").size());
        std::replace(rel.begin(), rel.end(), L'/', L'\\');
        const std::wstring path = dir + L"\\" + rel;
        std::filesystem::create_directories(std::filesystem::path(path).parent_path(), ec);
        if (entry.name == L"agreement/page.html") {
            std::wstring page;
            if (!ReadUtf8(entry.bytes, page)) return false;
            if (body) {
                std::wstring bodyText;
                if (!ReadUtf8(body->bytes, bodyText)) return false;
                pageVars.emplace_back(L"body", core::ComposeAgreementPage(bodyText, {{L"product", product}}));
            }
            if (!WriteUtf8(path, core::ComposeAgreementPage(page, pageVars))) return false;
            wrotePage = true;
        } else if (!WriteBytes(path, entry.bytes)) {
            return false;
        }
    }
    if (!wrotePage) return false;

    wchar_t url[2084] = {};
    DWORD len = 2084;
    if (FAILED(UrlCreateFromPathW((dir + L"\\page.html").c_str(), url, &len, 0))) return false;
    url_ = url;
    url_ += L"#/term-of-use";  // the landing-page route; the demo page ignores the hash
    Log(L"agreement: page %s", url_.c_str());
    return true;
}

void AgreementWindow::StartEngine(bool ie) {
    pane_.reset();
    ready_ = false;
    checking_ = false;
    usingIe_ = ie;
    WebPane::Callbacks cb;
    cb.ready = [this] { OnWebReady(); };
    cb.failed = [this] { ::PostMessageW(m_hWnd, kMsgWebFailed, 0, 0); };
    cb.escape = [this] { result_ = Result::Declined; };
    cb.agree = [this] { OnAgree(); };
    cb.tabOut = [this](bool forward) { FocusButton(forward ? L"btn_disagree" : L"btn_agree"); };
    cb.external = [](const std::wstring& url) { OpenUrlInBrowser(url); };
    const int scale = static_cast<int>(m_pm.GetDPIObj()->GetScale());
    // WebView2 does not run in an elevated process: the runtime reports it as a data-folder problem
    // and puts up its own modal box, which nobody clicks mid-install. A per-machine install is always
    // elevated, so the agreement page uses the IE control there from the start rather than waiting
    // for a fallback that only begins after that box is dismissed.
    const bool elevated = ::IsUserAnAdmin() != FALSE;
    if (!ie && !elevated) {
        // A new user data folder for every opening: the browser process of the previous one may still be exiting
        // and holding its folder, which makes WebView2 show "无法读取和写入其数据目录". All of them are inside
        // $PLUGINSDIR, deleted when the installer exits. DUI_WEBVIEW2_DATA (tests) forces a folder, e.g. an
        // unwritable one.
        static int opening = 0;
        const std::wstring forcedData = GetEnv(L"DUI_WEBVIEW2_DATA");
        const std::wstring dataDir =
            forcedData.empty() ? pluginDir_ + L"\\wv2\\" + std::to_wstring(++opening) : forcedData;
        pane_ = CreateWebView2Pane(m_hWnd, dataDir, cb);
        pane_->SetScale(scale);
        LayoutWeb();
        if (pane_->Navigate(url_)) {
            SetTimer(m_hWnd, kTimerWebView2, kWebView2TimeoutMs, nullptr);
            return;
        }
        pane_.reset();
    }
    usingIe_ = true;
    Log(L"agreement: using the IE control");
    auto* host = static_cast<CContainerUI*>(m_pm.FindControl(L"web_host"));
    if (!host) {
        result_ = Result::Failed;
        return;
    }
    pane_ = CreateIePane(host, cb);
    pane_->SetScale(scale);
    if (!pane_->Navigate(url_)) {
        pane_.reset();
        result_ = Result::Failed;
    } else {
        // IE normally fires DocumentComplete/NavigateError quickly for a local page; this timeout keeps a
        // hung/never-completing control from leaving the agreement window stuck in the "not ready" state.
        SetTimer(m_hWnd, kTimerWebView2, kWebView2TimeoutMs, nullptr);
    }
}

void AgreementWindow::LayoutWeb() {
    if (!pane_) return;
    if (CControlUI* host = m_pm.FindControl(L"web_host")) pane_->SetBounds(host->GetPos());
}

void AgreementWindow::OnWebReady() {
    KillTimer(m_hWnd, kTimerWebView2);
    ready_ = true;
    Log(L"agreement: ready (%s)", pane_ ? pane_->Name() : L"-");
    if (pane_ && GetForegroundWindow() == m_hWnd) pane_->Focus(true);  // FR-012: focus starts in the page
}

void AgreementWindow::OnWebFailed() {
    if (usingIe_) {
        result_ = Result::Failed;
        return;
    }
    Log(L"agreement: WebView2 failed, falling back to IE");
    KillTimer(m_hWnd, kTimerWebView2);
    pane_.reset();
    TerminateOwnWebViewBrowsers();  // also closes an error box the browser process may be showing
    StartEngine(true);
}

void AgreementWindow::OnAgree() {
    if (checking_ || !pane_) return;
    if (!ready_) {
        Log(L"agreement: page not ready yet, agree ignored");
        return;
    }
    checking_ = true;
    pane_->Check([this](int missing) {
        checking_ = false;
        Log(L"agreement: check -> %d", missing);
        if (missing == 0) {
            result_ = Result::Accepted;
        } else if (missing > 0) {
            analytics::Track(L"installer_agreement_read_not_finished",
                             {{L"install_scope", App::Get().GetInstallScope()},
                              {L"unchecked_count", std::to_wstring(missing)}});
        }
    });
}

void AgreementWindow::FocusButton(LPCTSTR name) {
    ::SetFocus(m_hWnd);
    if (CControlUI* c = m_pm.FindControl(name)) {
        UiState::focusCues = true;
        c->SetFocus();
    }
}

CControlUI* AgreementWindow::CreateControl(LPCTSTR pstrClass) { return CreateCustomControl(pstrClass); }

void AgreementWindow::InitWindow() {
    acc_ = new a11y::AccessibleWindow(m_hWnd, &m_pm);
    a11y::SetActiveWindow(acc_);
    // The WebView2 child follows web_host whenever DuiLib lays it out (resize, DPI change).
    if (CControlUI* host = m_pm.FindControl(L"web_host")) host->OnSize += MakeDelegate(this, &AgreementWindow::OnHostSize);
}

bool AgreementWindow::OnHostSize(void*) {
    LayoutWeb();
    return true;
}

void AgreementWindow::Notify(TNotifyUI& msg) {
    const CDuiString name = msg.pSender ? msg.pSender->GetName() : CDuiString();
    if (msg.sType == DUI_MSGTYPE_SETFOCUS) a11y::NotifyFocus(msg.pSender);
    if (msg.sType == DUI_MSGTYPE_CLICK) {
        if (name == L"btn_close" || name == L"btn_disagree") result_ = Result::Declined;
        else if (name == L"btn_agree") OnAgree();
    }
}

LRESULT AgreementWindow::MessageHandler(UINT uMsg, WPARAM wParam, LPARAM lParam, bool& bHandled) {
    if (uMsg == WM_SYSKEYDOWN) {
        // Alt+D / Alt+A mirror the native buttons when focus is on the window or a button (specs/014).
        if (wParam == 'D') {
            result_ = Result::Declined;
            bHandled = true;
            return 0;
        }
        if (wParam == 'A') {
            OnAgree();
            bHandled = true;
            return 0;
        }
    }
    if (uMsg == WM_KEYDOWN) {
        if (wParam == VK_ESCAPE) {
            result_ = Result::Declined;  // Esc anywhere = "I do not agree" (FR-011)
            bHandled = true;
            return 0;
        }
        if (wParam == VK_TAB) {
            UiState::focusCues = true;
            const bool back = GetKeyState(VK_SHIFT) < 0;
            if (::GetFocus() != m_hWnd) {
                // Tab left the IE page (it did not handle the key itself): on to the buttons.
                FocusButton(back ? L"btn_agree" : L"btn_disagree");
                bHandled = true;
                return 0;
            }
            CControlUI* focus = m_pm.GetFocus();
            const CDuiString name = focus ? focus->GetName() : CDuiString();
            // Order: page -> 我不同意 -> 我已经阅读并同意 -> page (FR-012).
            if (pane_ && ((name == L"btn_agree" && !back) || (name == L"btn_disagree" && back) || name.IsEmpty())) {
                m_pm.SetFocus(nullptr);
                pane_->Focus(!back);
                bHandled = true;
                return 0;
            }
        }
    }
    return WindowImplBase::MessageHandler(uMsg, wParam, lParam, bHandled);
}

LRESULT AgreementWindow::HandleCustomMessage(UINT uMsg, WPARAM wParam, LPARAM lParam, BOOL& bHandled) {
    switch (uMsg) {
    case WM_GETOBJECT: {
        LRESULT result = 0;
        if (acc_ && acc_->HandleGetObject(wParam, lParam, &result)) {
            bHandled = TRUE;
            return result;
        }
        break;
    }
    case WM_DPICHANGED: {
        bHandled = TRUE;
        const LRESULT r = dpi::OnDpiChanged(m_pm, m_hWnd, wParam, lParam);
        if (pane_) pane_->SetScale(static_cast<int>(m_pm.GetDPIObj()->GetScale()));
        LayoutWeb();
        return r;
    }
    case WM_SIZE:
        LayoutWeb();
        break;
    case WM_TIMER:
        if (wParam == kTimerWebView2) {
            bHandled = TRUE;
            KillTimer(m_hWnd, kTimerWebView2);
            if (!ready_) {
                if (usingIe_) {
                    Log(L"agreement: IE page not ready after %u ms", kWebView2TimeoutMs);
                    result_ = Result::Failed;
                } else {
                    Log(L"agreement: WebView2 not ready after %u ms", kWebView2TimeoutMs);
                    pane_.reset();
                    TerminateOwnWebViewBrowsers();  // e.g. stuck behind its own error box
                    StartEngine(true);
                }
            }
            return 0;
        }
        break;
    case kMsgWebFailed:
        bHandled = TRUE;
        OnWebFailed();
        return 0;
    case WM_SETCURSOR:
        if (LOWORD(lParam) == HTCLIENT) {
            POINT pt;
            GetCursorPos(&pt);
            ScreenToClient(m_hWnd, &pt);
            CControlUI* c = m_pm.FindControl(pt);
            if (c && c->GetInterface(DUI_CTR_BUTTON)) {
                ::SetCursor(::LoadCursorW(nullptr, IDC_HAND));
                bHandled = TRUE;
                return TRUE;
            }
        }
        break;
    case WM_SETTINGCHANGE:
        UiState::RefreshMotion();
        break;
    default:
        break;
    }
    return 0;
}

LRESULT AgreementWindow::OnClose(UINT, WPARAM, LPARAM, BOOL& bHandled) {
    bHandled = TRUE;  // Alt+F4 = "I do not agree"; the window is destroyed by Run()
    result_ = Result::Declined;
    return 0;
}

LRESULT AgreementWindow::OnDestroy(UINT, WPARAM, LPARAM, BOOL& bHandled) {
    if (acc_) {
        if (a11y::ActiveWindow() == acc_) a11y::SetActiveWindow(previousAcc_);
        acc_->Disconnect();
        acc_->Release();
        acc_ = nullptr;
    }
    bHandled = FALSE;
    return 0;
}

}  // namespace dui
