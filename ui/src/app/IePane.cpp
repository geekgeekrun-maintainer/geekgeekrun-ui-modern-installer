// IE WebBrowser fallback for the agreement page (specs/004-agreement-dialog research R3): DuiLib's CWebBrowserUI,
// forced into its ActiveX (IE) mode, with a handler that locks the browser down to our page.
#include <exdisp.h>
#include <mshtml.h>
#include <mshtmhst.h>

#include "app/Log.h"
#include "app/WebPane.h"
#include "dpi/DpiController.h"

namespace dui {
namespace {

class IePane : public WebPane, public CWebBrowserEventHandler {
public:
    IePane(CContainerUI* container, Callbacks cb) : container_(container), cb_(std::move(cb)) {}

    ~IePane() override {
        if (browser_ && container_) {
            browser_->SetWebBrowserEventHandler(nullptr);
            container_->Remove(browser_);  // deletes it (ReleaseControl)
        }
    }

    const wchar_t* Name() const override { return L"ie"; }

    bool Navigate(const std::wstring& url) override {
        browser_ = new CWebBrowserUI();
        browser_->SetWebView2Enabled(false);  // ActiveX (IE) mode
        browser_->SetWebBrowserEventHandler(this);
        browser_->SetName(L"web_ie");
        browser_->SetHomePage(url.c_str());
        browser_->SetAutoNavigation(true);
        if (!container_->Add(browser_)) {
            delete browser_;
            browser_ = nullptr;
            return false;
        }
        browser_->SetDelayCreate(false);  // create the ActiveX control now (it has a manager since Add)
        if (!browser_->GetWebBrowser2()) {
            Log(L"agreement: IE control could not be created");
            return false;
        }
        Log(L"agreement: IE control created");
        return true;
    }

    void SetBounds(const RECT&) override {}  // laid out by DuiLib inside web_host

    void SetScale(int percent) override {
        scale_ = percent;
        ApplyZoom();
    }

    void Focus(bool) override {
        if (!browser_) return;
        if (IWebBrowser2* wb = browser_->GetWebBrowser2()) {
            IDispatch* doc = nullptr;
            if (SUCCEEDED(wb->get_Document(&doc)) && doc) {
                IHTMLDocument4* doc4 = nullptr;
                if (SUCCEEDED(doc->QueryInterface(IID_PPV_ARGS(&doc4)))) {
                    doc4->focus();
                    doc4->Release();
                }
                doc->Release();
            }
        }
    }

    void Check(std::function<void(int)> done) override {
        int missing = -1;
        if (ready_ && browser_) {
            if (IDispatch* window = browser_->GetHtmlWindow()) {
                VARIANT result;
                VariantInit(&result);
                if (SUCCEEDED(CWebBrowserUI::InvokeMethod(window, const_cast<LPOLESTR>(L"checkAgreement"), &result, nullptr, 0))) {
                    // Strict page contract: only VT_BOOL true accepts; every other result keeps the dialog open.
                    if (result.vt == VT_BOOL) {
                        missing = result.boolVal == VARIANT_TRUE ? 0 : -1;
                        if (missing < 0) {
                            IHTMLWindow2* htmlWindow = nullptr;
                            if (SUCCEEDED(window->QueryInterface(IID_PPV_ARGS(&htmlWindow))) && htmlWindow) {
                                BSTR script = SysAllocString(
                                    L"(function(){var c=document.querySelectorAll('input[type=checkbox]'),m=0;"
                                    L"for(var i=0;i<c.length;i++){if(!c[i].checked)m++;}return m;})()");
                                BSTR language = SysAllocString(L"JavaScript");
                                VARIANT count;
                                VariantInit(&count);
                                if (SUCCEEDED(htmlWindow->execScript(script, language, &count))) {
                                    if (count.vt == VT_I4 || count.vt == VT_UI4) missing = static_cast<int>(count.lVal);
                                    else if (count.vt == VT_I2) missing = count.iVal;
                                    else if (count.vt == VT_R8) missing = static_cast<int>(count.dblVal);
                                    if (missing <= 0) missing = -1;  // false with no unchecked boxes: never accept
                                }
                                VariantClear(&count);
                                SysFreeString(script);
                                SysFreeString(language);
                                htmlWindow->Release();
                            }
                        }
                    }
                }
                VariantClear(&result);
                window->Release();
            }
        }
        done(missing);
    }

    // CWebBrowserEventHandler
    void BeforeNavigate2(CWebBrowserUI*, IDispatch*, VARIANT*& url, VARIANT*&, VARIANT*&, VARIANT*&, VARIANT*&,
                         VARIANT_BOOL*& cancel) override {
        if (url && url->vt == VT_BSTR && url->bstrVal) {
            const std::wstring target = url->bstrVal;
            // The page's external links come through as this scheme; cancel the navigation and let the
            // agreement window open the URL in the user's browser.
            const std::wstring prefix = L"ggr-open-external:";
            if (target.size() > prefix.size() && target.compare(0, prefix.size(), prefix) == 0) {
                *cancel = VARIANT_TRUE;
                if (cb_.external) cb_.external(target.substr(prefix.size()));
                return;
            }
        }
        if (navigations_++ > 0) *cancel = VARIANT_TRUE;  // only our own page
    }
    void NavigateError(CWebBrowserUI*, IDispatch*, VARIANT*&, VARIANT*&, VARIANT*& status, VARIANT_BOOL*&) override {
        Log(L"agreement: IE navigation error %ld", status && status->vt == VT_I4 ? status->lVal : 0);
        if (!ready_ && cb_.failed) cb_.failed();
    }
    void NewWindow3(CWebBrowserUI*, IDispatch**, VARIANT_BOOL*& cancel, DWORD, BSTR, BSTR) override { *cancel = VARIANT_TRUE; }
    void DocumentComplete(CWebBrowserUI*, IDispatch*, VARIANT*&) override {
        if (ready_) return;
        ready_ = true;
        ApplyZoom();
        Log(L"agreement: IE page ready");
        if (cb_.ready) cb_.ready();
    }
    HRESULT STDMETHODCALLTYPE ShowContextMenu(CWebBrowserUI*, DWORD, POINT*, IUnknown*, IDispatch*) override {
        return S_OK;  // no context menu
    }
    HRESULT STDMETHODCALLTYPE GetHostInfo(CWebBrowserUI*, DOCHOSTUIINFO* info) override {
        if (info) {
            // No DOCHOSTUIFLAG_DPI_AWARE: the page is zoomed to DuiLib's scale instead (research R5).
            info->dwFlags |= DOCHOSTUIFLAG_NO3DBORDER | DOCHOSTUIFLAG_NO3DOUTERBORDER | DOCHOSTUIFLAG_THEME |
                             DOCHOSTUIFLAG_DISABLE_HELP_MENU;
            info->dwDoubleClick = DOCHOSTUIDBLCLK_DEFAULT;
        }
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE TranslateAccelerator(CWebBrowserUI*, LPMSG msg, const GUID*, DWORD) override {
        if (!msg || (msg->message != WM_KEYDOWN && msg->message != WM_SYSKEYDOWN)) return S_FALSE;
        const bool ctrl = GetKeyState(VK_CONTROL) < 0;
        const bool alt = GetKeyState(VK_MENU) < 0;
        // Alt+D / Alt+A mirror the native buttons (specs/014).
        if (alt && msg->wParam == 'D') {
            if (cb_.escape) cb_.escape();
            return S_OK;
        }
        if (alt && msg->wParam == 'A') {
            if (cb_.agree) cb_.agree();
            return S_OK;
        }
        if (msg->message != WM_KEYDOWN) return S_FALSE;
        if (msg->wParam == VK_ESCAPE) {
            if (cb_.escape) cb_.escape();
            return S_OK;
        }
        // Browser commands: refresh, print, new window, open, find, zoom, address bar.
        if (msg->wParam == VK_F5 || msg->wParam == VK_BROWSER_REFRESH) return S_OK;
        if (ctrl && (msg->wParam == 'P' || msg->wParam == 'N' || msg->wParam == 'O' || msg->wParam == 'F' ||
                     msg->wParam == 'L' || msg->wParam == 'R' || msg->wParam == VK_OEM_PLUS || msg->wParam == VK_OEM_MINUS ||
                     msg->wParam == VK_ADD || msg->wParam == VK_SUBTRACT || msg->wParam == '0'))
            return S_OK;
        return S_FALSE;
    }

private:
    void ApplyZoom() {
        if (!ready_ || !browser_) return;
        IWebBrowser2* wb = browser_->GetWebBrowser2();
        if (!wb) return;
        VARIANT zoom;
        VariantInit(&zoom);
        zoom.vt = VT_I4;
        // Without DOCHOSTUIFLAG_DPI_AWARE, mshtml in this (Per-Monitor-v2) process renders at 96/system-DPI of the
        // optical zoom: compensate so the page ends up at DuiLib's scale (research R5).
        zoom.lVal = MulDiv(scale_, dpi::SystemDpi(), 96);
        const HRESULT hr = wb->ExecWB(OLECMDID_OPTICAL_ZOOM, OLECMDEXECOPT_DONTPROMPTUSER, &zoom, nullptr);
        Log(L"agreement: IE zoom %d%% (scale %d%%) -> 0x%08lX", zoom.lVal, scale_, hr);
    }

    CContainerUI* container_;
    CWebBrowserUI* browser_ = nullptr;
    Callbacks cb_;
    int scale_ = 100;
    int navigations_ = 0;
    bool ready_ = false;
};

}  // namespace

std::unique_ptr<WebPane> CreateIePane(CContainerUI* container, WebPane::Callbacks callbacks) {
    return std::make_unique<IePane>(container, std::move(callbacks));
}

}  // namespace dui
