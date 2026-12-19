#pragma once

#include <functional>
#include <memory>

#include "app/Dui.h"

// The agreement page's web view (specs/004-agreement-dialog research R2 / R3): WebView2 first, the IE WebBrowser
// control as the fallback. Both are child windows of the (non-layered) agreement window.
namespace dui {

class WebPane {
public:
    struct Callbacks {
        std::function<void()> ready;            // the page has loaded: checkAgreement() can be called
        std::function<void()> failed;           // the engine cannot show the page (may come asynchronously)
        std::function<void()> escape;           // Esc pressed inside the page (decline)
        std::function<void()> agree;            // Alt+A inside the page (same as the agree button)
        std::function<void(bool forward)> tabOut;  // Tab / Shift+Tab left the page
        // The page asked to open an external URL (ggr-open-external:<url>); the navigation is already cancelled.
        std::function<void(const std::wstring&)> external;
    };
    virtual ~WebPane() = default;

    virtual const wchar_t* Name() const = 0;          // "webview2" | "ie"
    virtual bool Navigate(const std::wstring& url) = 0;  // false: failed synchronously
    virtual void SetBounds(const RECT& rc) = 0;       // client pixels of the agreement window
    virtual void SetScale(int percent) = 0;           // 100 = 96 DPI; follows DuiLib's scale (research R5)
    virtual void Focus(bool fromStart) = 0;
    // Calls window.checkAgreement(); done(0) = all clauses checked, done(n>0) = n missing, done(-1) on failure/not ready.
    virtual void Check(std::function<void(int)> done) = 0;
};

// `host` is the agreement window; `dataDir` the WebView2 user data folder.
std::unique_ptr<WebPane> CreateWebView2Pane(HWND host, const std::wstring& dataDir, WebPane::Callbacks callbacks);
// The browser control is added to `container` (DuiLib lays it out).
std::unique_ptr<WebPane> CreateIePane(CContainerUI* container, WebPane::Callbacks callbacks);

// Waits (at most `ms`) for the WebView2 browser processes of closed panes to exit: they keep the user data
// folder in $PLUGINSDIR locked, and NSIS deletes $PLUGINSDIR right after the plug-in is done (FR-017).
void WaitForWebViewExit(DWORD ms);

// Ends the WebView2 browser processes started by this process (and with them any error box they show, such as
// "无法读取和写入其数据目录"). Used before falling back to IE after an asynchronous failure or a timeout.
void TerminateOwnWebViewBrowsers();

}  // namespace dui
