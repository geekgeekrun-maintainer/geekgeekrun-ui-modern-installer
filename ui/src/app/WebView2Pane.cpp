// WebView2 host for the agreement page (specs/004-agreement-dialog research R2). The loader is linked statically
// (WebView2LoaderStatic.lib), so setup.exe ships no WebView2Loader.dll; the Evergreen runtime may be missing, in
// which case Navigate() fails and the agreement window falls back to the IE control.
#include <shlobj.h>
#include <tlhelp32.h>
#include <wrl.h>

#include "WebView2.h"  // DuiLib's copy of the SDK header (third_party/duilib/DuiLib)
#include "app/Log.h"
#include "app/WebPane.h"

using Microsoft::WRL::Callback;
using Microsoft::WRL::ComPtr;

#include <vector>

namespace dui {
namespace {

std::vector<HANDLE>& ClosedBrowsers() {
    static std::vector<HANDLE> handles;
    return handles;
}

// The WebView2 browser process shows its own modal "无法读取和写入其数据目录" box when it cannot use the user data
// folder, and the API cannot turn that off. So the folder is checked first: created (with its parents) and a
// file written into it. If that fails, WebView2 is not started at all and the agreement falls back to IE.
bool DataFolderWritable(const std::wstring& dir) {
    const int r = SHCreateDirectoryExW(nullptr, dir.c_str(), nullptr);
    if (r != ERROR_SUCCESS && r != ERROR_ALREADY_EXISTS && r != ERROR_FILE_EXISTS) {
        Log(L"agreement: WebView2 data folder %s cannot be created (%d)", dir.c_str(), r);
        return false;
    }
    const std::wstring probe = dir + L"\\write-probe.tmp";
    HANDLE f = CreateFileW(probe.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS,
                           FILE_ATTRIBUTE_TEMPORARY | FILE_FLAG_DELETE_ON_CLOSE, nullptr);
    if (f == INVALID_HANDLE_VALUE) {
        Log(L"agreement: WebView2 data folder %s is not writable (%lu)", dir.c_str(), GetLastError());
        return false;
    }
    DWORD written = 0;
    bool ok = WriteFile(f, "ok", 2, &written, nullptr) && written == 2;

    // UAC file virtualisation redirects writes made by a process without a manifest (this plug-in) into
    // %LOCALAPPDATA%\VirtualStore, so a write into a protected folder "succeeds" here while the real
    // path stays untouched. WebView2's browser process is manifested, is not redirected, and answers
    // with its own "data folder" error box - exactly what this guard exists to prevent. Ask the file
    // where it really is.
    if (ok) {
        wchar_t real[MAX_PATH] = L"";
        const DWORD n = GetFinalPathNameByHandleW(f, real, MAX_PATH, FILE_NAME_NORMALIZED | VOLUME_NAME_DOS);
        const std::wstring expected = dir + L"\\write-probe.tmp";
        std::wstring actual = (n > 0 && n < MAX_PATH) ? real : L"";
        for (const wchar_t* prefix : {L"\\\\?\\", L"\\??\\"}) {
            const size_t len = wcslen(prefix);
            if (actual.compare(0, len, prefix) == 0) { actual.erase(0, len); break; }
        }
        if (_wcsicmp(actual.c_str(), expected.c_str()) != 0) {
            Log(L"agreement: WebView2 data folder %s was redirected to %s", dir.c_str(), actual.c_str());
            ok = false;
        }
    }
    CloseHandle(f);
    if (!ok) Log(L"agreement: WebView2 data folder %s: write failed", dir.c_str());
    return ok;
}

class WebView2Pane : public WebPane {
public:
    WebView2Pane(HWND host, std::wstring dataDir, Callbacks cb)
        : host_(host), dataDir_(std::move(dataDir)), cb_(std::move(cb)), alive_(std::make_shared<bool>(true)) {}

    ~WebView2Pane() override {
        *alive_ = false;
        if (controller_) controller_->Close();
        if (browserPid_) {
            if (HANDLE h = OpenProcess(SYNCHRONIZE, FALSE, browserPid_)) ClosedBrowsers().push_back(h);
        }
    }

    const wchar_t* Name() const override { return L"webview2"; }

    bool Navigate(const std::wstring& url) override {
        url_ = url;
        LPWSTR version = nullptr;
        const HRESULT hv = GetAvailableCoreWebView2BrowserVersionString(nullptr, &version);
        if (FAILED(hv) || !version) {
            Log(L"agreement: no WebView2 runtime (0x%08lX)", hv);
            return false;
        }
        Log(L"agreement: WebView2 runtime %s", version);
        CoTaskMemFree(version);
        if (!DataFolderWritable(dataDir_)) return false;  // no browser process, no error box: IE instead
        auto alive = alive_;
        const HRESULT hr = CreateCoreWebView2EnvironmentWithOptions(
            nullptr, dataDir_.c_str(), nullptr,
            Callback<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler>(
                [this, alive](HRESULT result, ICoreWebView2Environment* env) -> HRESULT {
                    if (!*alive) return S_OK;
                    if (FAILED(result) || !env) return Fail(L"environment", result);
                    return env->CreateCoreWebView2Controller(
                        host_, Callback<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler>(
                                   [this, alive](HRESULT r, ICoreWebView2Controller* controller) -> HRESULT {
                                       if (!*alive) {
                                           if (controller) controller->Close();
                                           return S_OK;
                                       }
                                       if (FAILED(r) || !controller) return Fail(L"controller", r);
                                       return Bind(controller);
                                   })
                                   .Get());
                })
                .Get());
        if (FAILED(hr)) {
            Log(L"agreement: CreateCoreWebView2Environment failed 0x%08lX", hr);
            return false;
        }
        return true;
    }

    void SetBounds(const RECT& rc) override {
        bounds_ = rc;
        if (controller_) controller_->put_Bounds(rc);
    }

    void SetScale(int percent) override {
        scale_ = percent;
        ComPtr<ICoreWebView2Controller3> c3;
        if (controller_ && SUCCEEDED(controller_.As(&c3))) c3->put_RasterizationScale(percent / 100.0);
    }

    void Focus(bool fromStart) override {
        if (controller_)
            controller_->MoveFocus(fromStart ? COREWEBVIEW2_MOVE_FOCUS_REASON_NEXT : COREWEBVIEW2_MOVE_FOCUS_REASON_PREVIOUS);
    }

    void Check(std::function<void(int)> done) override {
        if (!webview_ || !ready_) {
            done(-1);
            return;
        }
        auto alive = alive_;
        // Strict agreement-page contract: only literal boolean true accepts. Anything else (false, 0,
        // "true", null, missing method, execution error) keeps the agreement open. When it returns false
        // we count unchecked inputs in the DOM so the read-not-finished event still has unchecked_count.
        const HRESULT hr = webview_->ExecuteScript(
            L"(function(){var r=window.checkAgreement();if(r===true)return 0;"
            L"if(r===false){var c=document.querySelectorAll('input[type=checkbox]'),m=0;"
            L"for(var i=0;i<c.length;i++){if(!c[i].checked)m++;}return m>0?m:-1;}return -1;})()",
            Callback<ICoreWebView2ExecuteScriptCompletedHandler>([alive, done](HRESULT r, LPCWSTR json) -> HRESULT {
                if (*alive) done(SUCCEEDED(r) && json ? _wtoi(json) : -1);
                return S_OK;
            }).Get());
        if (FAILED(hr)) done(-1);
    }

private:
    HRESULT Fail(const wchar_t* step, HRESULT hr) {
        Log(L"agreement: WebView2 %s failed 0x%08lX", step, hr);
        if (cb_.failed) cb_.failed();
        return S_OK;
    }

    HRESULT Bind(ICoreWebView2Controller* controller) {
        controller_ = controller;
        if (FAILED(controller_->get_CoreWebView2(&webview_)) || !webview_) return Fail(L"get_CoreWebView2", E_FAIL);
        webview_->get_BrowserProcessId(&browserPid_);

        ComPtr<ICoreWebView2Controller2> c2;
        if (SUCCEEDED(controller_.As(&c2))) c2->put_DefaultBackgroundColor({255, 255, 255, 255});
        ComPtr<ICoreWebView2Controller3> c3;
        if (SUCCEEDED(controller_.As(&c3))) {
            c3->put_ShouldDetectMonitorScaleChanges(FALSE);  // the scale follows DuiLib's (research R5)
            c3->put_RasterizationScale(scale_ / 100.0);
        }

        ComPtr<ICoreWebView2Settings> settings;
        if (SUCCEEDED(webview_->get_Settings(&settings))) {
            settings->put_AreDefaultContextMenusEnabled(FALSE);
            settings->put_AreDevToolsEnabled(FALSE);
            settings->put_IsZoomControlEnabled(FALSE);
            settings->put_IsStatusBarEnabled(FALSE);
            settings->put_IsBuiltInErrorPageEnabled(FALSE);
            settings->put_AreDefaultScriptDialogsEnabled(FALSE);
            settings->put_IsWebMessageEnabled(FALSE);
            ComPtr<ICoreWebView2Settings3> s3;
            if (SUCCEEDED(settings.As(&s3))) s3->put_AreBrowserAcceleratorKeysEnabled(FALSE);  // F5, Ctrl+P, ...
        }

        EventRegistrationToken token{};
        // Only our own page: the first navigation is allowed, every later one is cancelled.
        webview_->add_NavigationStarting(
            Callback<ICoreWebView2NavigationStartingEventHandler>(
                [this](ICoreWebView2*, ICoreWebView2NavigationStartingEventArgs* args) -> HRESULT {
                    LPWSTR raw = nullptr;
                    if (SUCCEEDED(args->get_Uri(&raw)) && raw) {
                        const std::wstring uri = raw;
                        CoTaskMemFree(raw);
                        // The page's external links come through as this scheme; cancel the navigation and
                        // let the agreement window open the URL in the user's browser.
                        const std::wstring prefix = L"ggr-open-external:";
                        if (uri.size() > prefix.size() && uri.compare(0, prefix.size(), prefix) == 0) {
                            args->put_Cancel(TRUE);
                            if (cb_.external) cb_.external(uri.substr(prefix.size()));
                            return S_OK;
                        }
                    }
                    if (navigations_++ > 0) args->put_Cancel(TRUE);
                    return S_OK;
                })
                .Get(),
            &token);
        webview_->add_NewWindowRequested(
            Callback<ICoreWebView2NewWindowRequestedEventHandler>(
                [](ICoreWebView2*, ICoreWebView2NewWindowRequestedEventArgs* args) -> HRESULT {
                    args->put_Handled(TRUE);  // no new window
                    return S_OK;
                })
                .Get(),
            &token);
        webview_->add_NavigationCompleted(
            Callback<ICoreWebView2NavigationCompletedEventHandler>(
                [this](ICoreWebView2*, ICoreWebView2NavigationCompletedEventArgs* args) -> HRESULT {
                    if (ready_) return S_OK;
                    BOOL ok = FALSE;
                    args->get_IsSuccess(&ok);
                    if (!ok) return Fail(L"navigation", E_FAIL);
                    ready_ = true;
                    Log(L"agreement: WebView2 page ready");
                    if (cb_.ready) cb_.ready();
                    return S_OK;
                })
                .Get(),
            &token);
        controller_->add_AcceleratorKeyPressed(
            Callback<ICoreWebView2AcceleratorKeyPressedEventHandler>(
                [this](ICoreWebView2Controller*, ICoreWebView2AcceleratorKeyPressedEventArgs* args) -> HRESULT {
                    COREWEBVIEW2_KEY_EVENT_KIND kind{};
                    UINT key = 0;
                    args->get_KeyEventKind(&kind);
                    args->get_VirtualKey(&key);
                    if (kind == COREWEBVIEW2_KEY_EVENT_KIND_KEY_DOWN) {
                        // Alt+D / Alt+A mirror the native buttons (specs/014).
                        if (GetKeyState(VK_MENU) < 0 && key == 'D') {
                            args->put_Handled(TRUE);
                            if (cb_.escape) cb_.escape();
                            return S_OK;
                        }
                        if (GetKeyState(VK_MENU) < 0 && key == 'A') {
                            args->put_Handled(TRUE);
                            if (cb_.agree) cb_.agree();
                            return S_OK;
                        }
                        if (key == VK_ESCAPE) {
                            args->put_Handled(TRUE);
                            if (cb_.escape) cb_.escape();
                        }
                    }
                    return S_OK;
                })
                .Get(),
            &token);
        controller_->add_MoveFocusRequested(
            Callback<ICoreWebView2MoveFocusRequestedEventHandler>(
                [this](ICoreWebView2Controller*, ICoreWebView2MoveFocusRequestedEventArgs* args) -> HRESULT {
                    COREWEBVIEW2_MOVE_FOCUS_REASON reason{};
                    args->get_Reason(&reason);
                    args->put_Handled(TRUE);
                    if (cb_.tabOut) cb_.tabOut(reason != COREWEBVIEW2_MOVE_FOCUS_REASON_PREVIOUS);
                    return S_OK;
                })
                .Get(),
            &token);

        controller_->put_Bounds(bounds_);
        controller_->put_IsVisible(TRUE);
        const HRESULT hr = webview_->Navigate(url_.c_str());
        if (FAILED(hr)) return Fail(L"Navigate", hr);
        return S_OK;
    }

    HWND host_;
    std::wstring dataDir_;
    std::wstring url_;
    Callbacks cb_;
    std::shared_ptr<bool> alive_;
    ComPtr<ICoreWebView2Controller> controller_;
    ComPtr<ICoreWebView2> webview_;
    RECT bounds_{};
    int scale_ = 100;
    int navigations_ = 0;
    UINT32 browserPid_ = 0;
    bool ready_ = false;
};

}  // namespace

void TerminateOwnWebViewBrowsers() {
    // The browser process is a direct child of ours; its renderer / GPU processes are its children and exit with it.
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snap == INVALID_HANDLE_VALUE) return;
    PROCESSENTRY32W pe{sizeof(pe)};
    const DWORD self = GetCurrentProcessId();
    for (BOOL more = Process32FirstW(snap, &pe); more; more = Process32NextW(snap, &pe)) {
        if (pe.th32ParentProcessID != self || _wcsicmp(pe.szExeFile, L"msedgewebview2.exe") != 0) continue;
        if (HANDLE h = OpenProcess(PROCESS_TERMINATE, FALSE, pe.th32ProcessID)) {
            TerminateProcess(h, 1);
            CloseHandle(h);
            Log(L"agreement: terminated WebView2 browser process %lu", pe.th32ProcessID);
        }
    }
    CloseHandle(snap);
}

void WaitForWebViewExit(DWORD ms) {
    auto& handles = ClosedBrowsers();
    if (handles.empty()) return;
    const DWORD start = GetTickCount();
    const DWORD r = WaitForMultipleObjects(static_cast<DWORD>(handles.size()), handles.data(), TRUE, ms);
    Log(L"agreement: WebView2 browser exit wait %lu ms (%s)", GetTickCount() - start, r == WAIT_TIMEOUT ? L"timeout" : L"done");
    for (HANDLE h : handles) CloseHandle(h);
    handles.clear();
}

std::unique_ptr<WebPane> CreateWebView2Pane(HWND host, const std::wstring& dataDir, WebPane::Callbacks callbacks) {
    return std::make_unique<WebView2Pane>(host, dataDir, std::move(callbacks));
}

}  // namespace dui
