// NSIS plug-in exports (docs/plugin-contract.md v3.7.0).
// Parameters are popped left to right; results are pushed. Exceptions never cross the DLL boundary.
#include <windows.h>

#include <restartmanager.h>
#include <shlwapi.h>
#include <shlobj.h>
#include <shldisp.h>
#include <exdisp.h>
#include <shlguid.h>
#include <gdiplus.h>
#include <wrl.h>

#include <utility>
#include <vector>

#include "app/Log.h"
#include "plugin/Analytics.h"
#include "plugin/App.h"
#include "plugin/NsisBridge.h"

HINSTANCE g_hInstance = nullptr;

using dui::App;
namespace nsis = dui::nsis;

namespace {
void OnUnload() {
    dui::analytics::Shutdown();
    App::Get().Unload();
}

#define DUI_ENTER()                                                                                                \
    nsis::Enter(hwndParent, string_size, variables, stacktop, extra);                                             \
    nsis::SetUnloadHandler(OnUnload)

// PendingFileRenameOperations paths use a "*<n>" delete marker and the NT "\??\" prefix.
std::wstring PendingPath(const std::wstring& entry) {
    size_t start = 0;
    if (!entry.empty() && entry[0] == L'*') {
        ++start;
        while (start < entry.size() && entry[start] >= L'0' && entry[start] <= L'9') ++start;
    }
    std::wstring candidate = entry.substr(start);
    const size_t nt = candidate.find(L"\\??\\");
    if (nt != std::wstring::npos) candidate = candidate.substr(nt + 4);
    return candidate;
}

bool PendingPathUnder(const std::wstring& entry, const std::wstring& path) {
    const std::wstring candidate = PendingPath(entry);
    if (candidate.empty()) return false;
    if (lstrcmpiW(candidate.c_str(), path.c_str()) == 0) return true;
    const std::wstring prefix = path + L"\\";
    return candidate.size() > prefix.size() &&
           CompareStringOrdinal(candidate.c_str(), static_cast<int>(prefix.size()), prefix.c_str(),
                                static_cast<int>(prefix.size()), TRUE) == CSTR_EQUAL;
}

// Reads a REG_MULTI_SZ of source/target pairs. An empty target (a delete) is preserved; the final
// list terminator ends the loop.
bool ReadPendingPairs(const wchar_t* key, const wchar_t* name,
                      std::vector<std::pair<std::wstring, std::wstring>>& pairs) {
    DWORD type = 0, size = 0;
    if (SHGetValueW(HKEY_LOCAL_MACHINE, key, name, &type, nullptr, &size) != ERROR_SUCCESS ||
        type != REG_MULTI_SZ || size < sizeof(wchar_t)) {
        return false;
    }
    std::vector<wchar_t> data(size / sizeof(wchar_t) + 1, L'\0');
    DWORD bytes = size;
    if (SHGetValueW(HKEY_LOCAL_MACHINE, key, name, &type, data.data(), &bytes) != ERROR_SUCCESS) return false;
    size_t i = 0;
    while (i < data.size()) {
        if (data[i] == L'\0') break;
        std::wstring source(&data[i]);
        i += source.size() + 1;
        std::wstring target;
        if (i < data.size() && data[i] != L'\0') {
            target.assign(&data[i]);
            i += target.size() + 1;
        } else if (i < data.size()) {
            ++i;  // the empty target of a delete pair
        }
        pairs.emplace_back(std::move(source), std::move(target));
    }
    return true;
}
bool StartsWithNoCase(const std::wstring& text, const wchar_t* prefix) {
    const size_t n = wcslen(prefix);
    return text.size() >= n &&
           CompareStringOrdinal(text.c_str(), static_cast<int>(n), prefix, static_cast<int>(n), TRUE) == CSTR_EQUAL;
}

bool WriteUtf8File(const std::wstring& path, const std::wstring& text) {
    const int n = WideCharToMultiByte(CP_UTF8, 0, text.c_str(), static_cast<int>(text.size()), nullptr, 0, nullptr, nullptr);
    std::string bytes("\xEF\xBB\xBF");
    const size_t bom = bytes.size();
    bytes.resize(bom + static_cast<size_t>(n));
    WideCharToMultiByte(CP_UTF8, 0, text.c_str(), static_cast<int>(text.size()), bytes.data() + bom, n, nullptr, nullptr);
    HANDLE f = CreateFileW(path.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (f == INVALID_HANDLE_VALUE) return false;
    DWORD written = 0;
    const bool ok = WriteFile(f, bytes.data(), static_cast<DWORD>(bytes.size()), &written, nullptr) &&
                    written == bytes.size();
    CloseHandle(f);
    return ok;
}

// Opens an http(s) URL through the running desktop shell (Explorer, medium integrity). The desktop
// shell window's automation object (IShellDispatch2) runs in Explorer, so a per-machine uninstaller
// running elevated does not start the browser with an admin token; the URL travels as a BSTR, with
// no 260-character command-line limit and no temporary shortcut/url file on disk.
bool OpenUrlViaDesktopShell(const std::wstring& url) {
    using Microsoft::WRL::ComPtr;
    const HRESULT init = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);
    const bool shouldUninitialize = SUCCEEDED(init);
    bool ok = false;
    {
        ComPtr<IShellWindows> shellWindows;
        if (SUCCEEDED(CoCreateInstance(CLSID_ShellWindows, nullptr, CLSCTX_LOCAL_SERVER,
                                       IID_PPV_ARGS(shellWindows.ReleaseAndGetAddressOf())))) {
            VARIANT loc;
            VariantInit(&loc);
            loc.vt = VT_I4;
            loc.lVal = CSIDL_DESKTOP;
            VARIANT empty;
            VariantInit(&empty);
            long hwnd = 0;
            ComPtr<IDispatch> desktop;
            if (SUCCEEDED(shellWindows->FindWindowSW(&loc, &empty, SWC_DESKTOP, &hwnd, SWFO_NEEDDISPATCH,
                                                      &desktop))) {
                ComPtr<IServiceProvider> provider;
                ComPtr<IShellBrowser> browser;
                if (SUCCEEDED(desktop.As(&provider)) &&
                    SUCCEEDED(provider->QueryService(SID_STopLevelBrowser, IID_PPV_ARGS(&browser)))) {
                    ComPtr<IShellView> view;
                    if (SUCCEEDED(browser->QueryActiveShellView(&view))) {
                        ComPtr<IDispatch> background;
                        if (SUCCEEDED(view->GetItemObject(SVGIO_BACKGROUND, IID_PPV_ARGS(&background)))) {
                            ComPtr<IShellFolderViewDual> folderView;
                            if (SUCCEEDED(background.As(&folderView))) {
                                ComPtr<IDispatch> app;
                                if (SUCCEEDED(folderView->get_Application(&app))) {
                                    ComPtr<IShellDispatch2> shell;
                                    if (SUCCEEDED(app.As(&shell))) {
                                        BSTR file = SysAllocString(url.c_str());
                                        VARIANT args, dir, operation, show;
                                        VariantInit(&args);
                                        VariantInit(&dir);
                                        VariantInit(&operation);
                                        VariantInit(&show);
                                        operation.vt = VT_BSTR;
                                        operation.bstrVal = SysAllocString(L"open");
                                        show.vt = VT_I4;
                                        show.lVal = SW_SHOWNORMAL;
                                        if (file && operation.bstrVal) {
                                            ok = SUCCEEDED(shell->ShellExecute(file, args, dir, operation, show));
                                        }
                                        if (file) SysFreeString(file);
                                        VariantClear(&args);
                                        VariantClear(&dir);
                                        VariantClear(&operation);
                                        VariantClear(&show);
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    if (shouldUninitialize) CoUninitialize();
    return ok;
}
}  // namespace

BOOL WINAPI DllMain(HINSTANCE instance, DWORD reason, LPVOID) {
    if (reason == DLL_PROCESS_ATTACH) {
        g_hInstance = instance;
        DisableThreadLibraryCalls(instance);
        App::Get().SetModule(instance);
    }
    return TRUE;
}

// GetVersion -> "3.7.0"  (exported as GetVersion via DuiInstaller.def; the C++ name avoids kernel32's GetVersion)
DUI_NSIS_EXPORT(DuiGetVersion) {
    DUI_ENTER();
    nsis::Push(App::kVersion);
}

// ---- Install scope and upgrade (contract 2.2.0, specs/006-legacy-upgrade-cleanup) ------------------

// SetInstallPathLocked <0|1> <reason>   (UI thread, before ShowWelcome)
DUI_NSIS_EXPORT(SetInstallPathLocked) {
    DUI_ENTER();
    // Parameters are popped in the order the script pushes them: <locked> first, <reason> second.
    const int locked = nsis::PopInt(0);
    const std::wstring reason = nsis::Pop();
    if (nsis::IsSilent()) return;
    App::Get().SetInstallPathLocked(locked != 0, reason);
}

// SetScopeSelector <0|1> <all|current>  (UI thread, before ShowWelcome)
DUI_NSIS_EXPORT(SetScopeSelector) {
    DUI_ENTER();
    const int visible = nsis::PopInt(0);
    const std::wstring current = nsis::Pop();
    if (nsis::IsSilent()) return;
    App::Get().SetScopeSelector(visible != 0, current);
}

// GetInstallScope -> all | current       (UI thread, after ShowWelcome returned next)
DUI_NSIS_EXPORT(GetInstallScope) {
    DUI_ENTER();
    nsis::Push(App::Get().GetInstallScope());
}

// SetCleanInstallAvailable <0|1>   (UI thread, before ShowWelcome)
DUI_NSIS_EXPORT(SetCleanInstallAvailable) {
    DUI_ENTER();
    const int available = nsis::PopInt(0);
    if (nsis::IsSilent()) return;
    App::Get().SetCleanInstallAvailable(available != 0);
}

// GetCleanInstall -> 1|0         (UI thread, after ShowWelcome returned next)
DUI_NSIS_EXPORT(GetCleanInstall) {
    DUI_ENTER();
    nsis::Push(App::Get().GetCleanInstall() ? L"1" : L"0");
}

// SetBrandName <text>   (UI thread, after Init, before ShowFinish)
DUI_NSIS_EXPORT(SetBrandName) {
    DUI_ENTER();
    const std::wstring name = nsis::Pop();
    if (nsis::IsSilent()) return;
    App::Get().SetBrandName(name);
}

// OpenUrl <url> -> ok | error   (any thread; no UI state, never writes files in production)
// Accepts http/https only. Uses the desktop shell's IShellDispatch2::ShellExecute so the browser runs
// de-elevated even when called from an elevated uninstaller. DUI_OPEN_URL_FILE records the URL in
// tests instead of launching a browser. A direct ShellExecuteW is the last-resort fallback.
DUI_NSIS_EXPORT(OpenUrl) {
    DUI_ENTER();
    const std::wstring url = nsis::Pop();
    bool ok = false;
    if (StartsWithNoCase(url, L"https://") || StartsWithNoCase(url, L"http://")) {
        wchar_t record[MAX_PATH * 4] = {};
        const DWORD n = GetEnvironmentVariableW(L"DUI_OPEN_URL_FILE", record, ARRAYSIZE(record));
        if (n > 0 && n < ARRAYSIZE(record)) {
            ok = WriteUtf8File(record, url);
        } else {
            ok = OpenUrlViaDesktopShell(url);
            if (!ok) {
                dui::Log(L"OpenUrl: desktop shell COM failed, falling back to ShellExecuteW");
                ok = reinterpret_cast<INT_PTR>(ShellExecuteW(nullptr, L"open", url.c_str(), nullptr, nullptr,
                                                             SW_SHOWNORMAL)) > 32;
            }
        }
    }
    nsis::Push(ok ? L"ok" : L"error");
}

// PrepareWizardBitmap <sourceImage> <outputBmp> -> ok | error   (native fallback wizard; any thread)
// Decodes a JPEG/PNG into a 24-bit BMP for MUI2's modern-wizard.bmp. Using a compressed source keeps
// the full-colour illustration out of the uncompressed 3x-embedded BMP overhead.
DUI_NSIS_EXPORT(PrepareWizardBitmap) {
    DUI_ENTER();
    const std::wstring source = nsis::Pop();
    const std::wstring output = nsis::Pop();
    bool ok = false;
    if (!source.empty() && !output.empty()) {
        Gdiplus::GdiplusStartupInput input;
        ULONG_PTR token = 0;
        if (Gdiplus::GdiplusStartup(&token, &input, nullptr) == Gdiplus::Ok) {
            {
                Gdiplus::Bitmap bitmap(source.c_str(), FALSE);
                if (bitmap.GetLastStatus() == Gdiplus::Ok) {
                    UINT count = 0, size = 0;
                    if (Gdiplus::GetImageEncodersSize(&count, &size) == Gdiplus::Ok && size > 0) {
                        std::vector<BYTE> buffer(size);
                        auto* codecs = reinterpret_cast<Gdiplus::ImageCodecInfo*>(buffer.data());
                        if (Gdiplus::GetImageEncoders(count, size, codecs) == Gdiplus::Ok) {
                            for (UINT i = 0; i < count; ++i) {
                                if (codecs[i].MimeType && lstrcmpiW(codecs[i].MimeType, L"image/bmp") == 0) {
                                    ok = bitmap.Save(output.c_str(), &codecs[i].Clsid, nullptr) == Gdiplus::Ok;
                                    break;
                                }
                            }
                        }
                    }
                }
            }
            Gdiplus::GdiplusShutdown(token);
        }
    }
    nsis::Push(ok ? L"ok" : L"error");
}

// ---- Running-product check (contract 2.3.0) --------------------------------------------------------

// IsProductRunning <exeName> -> running | gone   (any thread, any time; no UI state is touched)
DUI_NSIS_EXPORT(IsProductRunning) {
    DUI_ENTER();
    const std::wstring exe = nsis::Pop();
    nsis::Push(dui::IsImageRunning(exe) ? L"running" : L"gone");
}

// StopProductAtPath <fullPath> <close|force>   (any thread; path-scoped, no UI state)
DUI_NSIS_EXPORT(StopProductAtPath) {
    DUI_ENTER();
    const std::wstring path = nsis::Pop();
    const std::wstring mode = nsis::Pop();
    if (path.empty()) return;
    dui::StopProcessesAtPath(path, _wcsicmp(mode.c_str(), L"force") == 0);
}

// ShowRunningApp <exeName> -> gone | cancel   (UI thread; blocks until the product exits or the user cancels)
// The "running_quit" / "running_kill" callbacks run while the dialog is open; the dialog polls every second
// and closes itself once the product is gone.
DUI_NSIS_EXPORT(ShowRunningApp) {
    DUI_ENTER();
    const std::wstring exe = nsis::Pop();
    std::wstring result = L"cancel";
    if (!nsis::IsSilent()) {
        try {
            result = App::Get().ShowRunningApp(exe);
        } catch (...) {
            dui::Log(L"ShowRunningApp: exception");
        }
    }
    nsis::Push(result);
}

// Init <langId> <productName> <productDir> -> ok | error:<reason>
DUI_NSIS_EXPORT(Init) {
    DUI_ENTER();
    const int lang = nsis::PopInt(1033);
    const std::wstring name = nsis::Pop();
    const std::wstring dir = nsis::Pop();
    if (nsis::IsSilent()) {
        nsis::Push(L"ok");
        return;
    }
    try {
        nsis::Push(App::Get().Init(lang, name, dir));
    } catch (...) {
        nsis::Push(L"error:exception");
    }
}

// RegisterCallback <name> <functionAddress>
DUI_NSIS_EXPORT(RegisterCallback) {
    DUI_ENTER();
    const std::wstring name = nsis::Pop();
    const int address = nsis::PopInt(0);
    App::Get().RegisterCallback(name, address);
}

// ShowWelcome -> pushes desktop-shortcut flag (1|0), then next|cancel: Pop gives the result first (contract 2.0.0).
DUI_NSIS_EXPORT(ShowWelcome) {
    DUI_ENTER();
    std::wstring result = L"next";
    bool shortcut = true;
    if (!nsis::IsSilent()) {
        try {
            result = App::Get().ShowWelcome(shortcut);
        } catch (...) {
            dui::Log(L"ShowWelcome: exception");
        }
    }
    nsis::Push(shortcut ? L"1" : L"0");
    nsis::Push(result);
}

// AttachProgress
DUI_NSIS_EXPORT(AttachProgress) {
    DUI_ENTER();
    if (nsis::IsSilent()) return;
    try {
        App::Get().AttachProgress();
    } catch (...) {
        dui::Log(L"AttachProgress: exception");
    }
}

// SetStage <text>   (any thread)
DUI_NSIS_EXPORT(SetStage) {
    DUI_ENTER();
    const std::wstring text = nsis::Pop();
    if (nsis::IsSilent()) return;
    try {
        App::Get().SetStage(text);
    } catch (...) {
    }
}

// AskRetry <reason> -> retry | abort   (any thread; blocks)
DUI_NSIS_EXPORT(AskRetry) {
    DUI_ENTER();
    const std::wstring reason = nsis::Pop();
    if (nsis::IsSilent()) {
        nsis::Push(L"abort");
        return;
    }
    std::wstring result = L"abort";
    try {
        result = App::Get().AskRetry(reason);
    } catch (...) {
    }
    nsis::Push(result);
}

// ShowFinish -> pushes website flag (1|0), readme flag (1|0), then action (launch|finish|close):
// Pop gives the action, then readme, then website (contract 2.0.0). Silent: finish / 0 / 0 (nothing is opened).
DUI_NSIS_EXPORT(ShowFinish) {
    DUI_ENTER();
    std::wstring action = L"finish";
    bool readme = false;
    bool website = false;
    if (!nsis::IsSilent()) {
        try {
            App::Get().ShowFinish(action, readme, website);
        } catch (...) {
        }
    }
    nsis::Push(website ? L"1" : L"0");
    nsis::Push(readme ? L"1" : L"0");
    nsis::Push(action);
}

// ShowError <message>
DUI_NSIS_EXPORT(ShowError) {
    DUI_ENTER();
    const std::wstring message = nsis::Pop();
    if (nsis::IsSilent()) return;
    try {
        App::Get().ShowError(message);
    } catch (...) {
    }
}

// ---- Uninstaller (contract 1.1.0, specs/002-modern-uninstaller-ui/contracts/plugin-contract-delta.md) -------

// InitUninstaller <langId> <productName> <productDir> -> ok | error:<reason>
DUI_NSIS_EXPORT(InitUninstaller) {
    DUI_ENTER();
    const int lang = nsis::PopInt(1033);
    const std::wstring name = nsis::Pop();
    const std::wstring dir = nsis::Pop();
    if (nsis::IsSilent()) {
        nsis::Push(L"ok");
        return;
    }
    try {
        nsis::Push(App::Get().InitUninstaller(lang, name, dir));
    } catch (...) {
        nsis::Push(L"error:exception");
    }
}

// ShowUninstallConfirm -> pushes keep-config flag (1|0), then action (start|cancel): Pop gives the action first.
DUI_NSIS_EXPORT(ShowUninstallConfirm) {
    DUI_ENTER();
    bool start = true;
    bool keep = true;
    if (!nsis::IsSilent()) {
        start = false;
        try {
            App::Get().ShowUninstallConfirm(start, keep);
        } catch (...) {
            dui::Log(L"ShowUninstallConfirm: exception");
        }
    }
    nsis::Push(keep ? L"1" : L"0");
    nsis::Push(start ? L"start" : L"cancel");
}

// AttachUninstallProgress
DUI_NSIS_EXPORT(AttachUninstallProgress) {
    DUI_ENTER();
    if (nsis::IsSilent()) return;
    try {
        App::Get().AttachUninstallProgress();
    } catch (...) {
        dui::Log(L"AttachUninstallProgress: exception");
    }
}

// SetProgress <percent>   (any thread)
DUI_NSIS_EXPORT(SetProgress) {
    DUI_ENTER();
    const int percent = nsis::PopInt(0);
    if (nsis::IsSilent()) return;
    try {
        App::Get().SetProgress(percent);
    } catch (...) {
    }
}

// ShowUninstallDone   (blocks: completes the bar, shows the done page automatically, returns when it closes)
DUI_NSIS_EXPORT(ShowUninstallDone) {
    DUI_ENTER();
    if (nsis::IsSilent()) return;
    try {
        App::Get().ShowUninstallDone();
    } catch (...) {
        dui::Log(L"ShowUninstallDone: exception");
    }
}

// SetUninstallFeedbackEnabled <0|1>   (UI thread, before ShowUninstallDone)
DUI_NSIS_EXPORT(SetUninstallFeedbackEnabled) {
    DUI_ENTER();
    const int enabled = nsis::PopInt(1);
    if (nsis::IsSilent()) return;
    try {
        App::Get().SetUninstallFeedbackEnabled(enabled != 0);
    } catch (...) {
        dui::Log(L"SetUninstallFeedbackEnabled: exception");
    }
}

// GetUninstallFeedback -> 1|0   (UI thread, after ShowUninstallDone and before Close)
DUI_NSIS_EXPORT(GetUninstallFeedback) {
    DUI_ENTER();
    nsis::Push(App::Get().GetUninstallFeedback() ? L"1" : L"0");
}

// WaitMs <ms>   (UI thread; pumps messages for the pre-uninstall wait)
DUI_NSIS_EXPORT(WaitMs) {
    DUI_ENTER();
    const int ms = nsis::PopInt(0);
    if (nsis::IsSilent()) return;
    try {
        App::Get().WaitMs(ms);
    } catch (...) {
        dui::Log(L"WaitMs: exception");
    }
}

// ---- Lifecycle hooks (contract 1.2.0, specs/003-lifecycle-hooks/contracts/plugin-contract-delta.md) --------

// SetBusy <1|0>   (any thread)
DUI_NSIS_EXPORT(SetBusy) {
    DUI_ENTER();
    const int busy = nsis::PopInt(0);
    if (nsis::IsSilent()) return;
    try {
        App::Get().SetBusy(busy != 0);
    } catch (...) {
    }
}

// HookDialog <info|ask|fatal> <message> -> ok | retry | skip | exit   (any thread; blocks)
DUI_NSIS_EXPORT(HookDialog) {
    DUI_ENTER();
    const std::wstring mode = nsis::Pop();
    const std::wstring message = nsis::Pop();
    std::wstring result = mode == L"ask" ? L"exit" : L"ok";
    if (!nsis::IsSilent()) {
        try {
            result = App::Get().HookDialog(mode, message);
        } catch (...) {
        }
    }
    nsis::Push(result);
}

// ---- Analytics (contract 3.7.0, specs/021-installer-analytics) ------------------------------------

// InitAnalytics <measurementId> <apiSecret> <appVersion> <appBuildHash> <installerVersion> <installerCommitHash>
//               <installType> <testHooks> -> ok | error
DUI_NSIS_EXPORT(InitAnalytics) {
    DUI_ENTER();
    const std::wstring measurement = nsis::Pop();
    const std::wstring secret = nsis::Pop();
    const std::wstring version = nsis::Pop();
    const std::wstring buildHash = nsis::Pop();
    const std::wstring installerVersion = nsis::Pop();
    const std::wstring installerCommitHash = nsis::Pop();
    const std::wstring installType = nsis::Pop();
    const std::wstring testHooks = nsis::Pop();
    nsis::Push(dui::analytics::Init(measurement, secret, version, buildHash, installerVersion, installerCommitHash,
                                    installType, testHooks == L"1")
                   ? L"ok"
                   : L"error");
}

// SetAnalyticsMode <modern|native|silent>
DUI_NSIS_EXPORT(SetAnalyticsMode) {
    DUI_ENTER();
    dui::analytics::SetMode(nsis::Pop());
}

// TrackEvent <name> <params> -> ok | error
// <params> is a flat list of key=value pairs separated by ';' (contract whitelist only).
DUI_NSIS_EXPORT(TrackEvent) {
    DUI_ENTER();
    const std::wstring name = nsis::Pop();
    const std::wstring params = nsis::Pop();
    nsis::Push(dui::analytics::TrackKv(name, params) ? L"ok" : L"error");
}

// FlushAnalytics <timeoutMs>
DUI_NSIS_EXPORT(FlushAnalytics) {
    DUI_ENTER();
    dui::analytics::Flush(nsis::PopInt(1500));
}

// ---- Lock diagnostics (contract 2.5.0, specs/016-lock-diagnostics) --------------------------------

// WhoLocks <path> -> "pid|image;pid|image" (empty when Restart Manager reports none). Read-only;
// used by the uninstaller when a file cannot be deleted, so the next report names the actual holder.
DUI_NSIS_EXPORT(WhoLocks) {
    DUI_ENTER();
    const std::wstring path = nsis::Pop();
    std::wstring result;
    DWORD session = 0;
    wchar_t key[CCH_RM_SESSION_KEY + 1] = {};
    if (RmStartSession(&session, 0, key) == ERROR_SUCCESS) {
        LPCWSTR files[] = {path.c_str()};
        if (RmRegisterResources(session, 1, files, 0, nullptr, 0, nullptr) == ERROR_SUCCESS) {
            UINT needed = 0, count = 0;
            DWORD reasons = 0;
            RmGetList(session, &needed, &count, nullptr, &reasons);
            if (needed > 0) {
                std::vector<RM_PROCESS_INFO> infos(needed);
                count = needed;
                if (RmGetList(session, &needed, &count, infos.data(), &reasons) == ERROR_SUCCESS) {
                    for (UINT i = 0; i < count; ++i) {
                        if (!result.empty()) result += L";";
                        result += std::to_wstring(infos[i].Process.dwProcessId);
                        result += L"|";
                        bool named = false;
                        HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE,
                                                     infos[i].Process.dwProcessId);
                        if (process) {
                            wchar_t image[MAX_PATH] = {};
                            DWORD size = MAX_PATH;
                            if (QueryFullProcessImageNameW(process, 0, image, &size)) {
                                result += image;
                                named = true;
                            }
                            CloseHandle(process);
                        }
                        if (!named) result += infos[i].strAppName;
                    }
                }
            }
        }
        RmEndSession(session);
    }
    nsis::Push(result);
}

// ClearPendingRebootDeletes <path> -> ok | denied | error   (elevated child; contract 2.6.0)
// Removes only the source/target pairs under <path> from PendingFileRenameOperations / ...2, preserving
// every other pending operation. Read-only on failure; requires an elevated process to write HKLM.
DUI_NSIS_EXPORT(ClearPendingRebootDeletes) {
    DUI_ENTER();
    const std::wstring path = nsis::Pop();
    const wchar_t* key = L"SYSTEM\\CurrentControlSet\\Control\\Session Manager";
    bool denied = false, failed = false;
    for (const wchar_t* name : {L"PendingFileRenameOperations", L"PendingFileRenameOperations2"}) {
        std::vector<std::pair<std::wstring, std::wstring>> pairs;
        if (!ReadPendingPairs(key, name, pairs)) continue;
        std::vector<wchar_t> output;
        bool changed = false;
        for (const auto& pair : pairs) {
            if (PendingPathUnder(pair.first, path) ||
                (!pair.second.empty() && PendingPathUnder(pair.second, path))) {
                changed = true;
                continue;
            }
            output.insert(output.end(), pair.first.begin(), pair.first.end());
            output.push_back(L'\0');
            output.insert(output.end(), pair.second.begin(), pair.second.end());
            output.push_back(L'\0');
        }
        if (!changed) continue;
        output.push_back(L'\0');  // REG_MULTI_SZ terminator
        const DWORD bytes = static_cast<DWORD>(output.size() * sizeof(wchar_t));
        const LSTATUS status =
            SHSetValueW(HKEY_LOCAL_MACHINE, key, name, REG_MULTI_SZ, output.data(), bytes);
        if (status == ERROR_SUCCESS) continue;
        if (status == ERROR_ACCESS_DENIED) denied = true;
        else failed = true;
    }
    nsis::Push(denied ? L"denied" : (failed ? L"error" : L"ok"));
}

// Close
DUI_NSIS_EXPORT(Close) {
    DUI_ENTER();
    try {
        App::Get().Close();
    } catch (...) {
    }
}
