// NSIS plug-in exports (docs/plugin-contract.md v2.5.0).
// Parameters are popped left to right; results are pushed. Exceptions never cross the DLL boundary.
#include <windows.h>

#include <restartmanager.h>

#include <vector>

#include "app/Log.h"
#include "plugin/App.h"
#include "plugin/NsisBridge.h"

HINSTANCE g_hInstance = nullptr;

using dui::App;
namespace nsis = dui::nsis;

namespace {
void OnUnload() { App::Get().Unload(); }

#define DUI_ENTER()                                                                                                \
    nsis::Enter(hwndParent, string_size, variables, stacktop, extra);                                             \
    nsis::SetUnloadHandler(OnUnload)
}  // namespace

BOOL WINAPI DllMain(HINSTANCE instance, DWORD reason, LPVOID) {
    if (reason == DLL_PROCESS_ATTACH) {
        g_hInstance = instance;
        DisableThreadLibraryCalls(instance);
        App::Get().SetModule(instance);
    }
    return TRUE;
}

// GetVersion -> "2.5.0"  (exported as GetVersion via DuiInstaller.def; the C++ name avoids kernel32's GetVersion)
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

// ---- Running-product check (contract 2.3.0) --------------------------------------------------------

// IsProductRunning <exeName> -> running | gone   (any thread, any time; no UI state is touched)
DUI_NSIS_EXPORT(IsProductRunning) {
    DUI_ENTER();
    const std::wstring exe = nsis::Pop();
    nsis::Push(dui::IsImageRunning(exe) ? L"running" : L"gone");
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

// ShowFinish -> pushes website flag (1|0), readme flag (1|0), then action (launch|finish):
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

// ShowUninstallDone   (blocks: waits for Next, posts the survey, shows the done page until it is closed)
DUI_NSIS_EXPORT(ShowUninstallDone) {
    DUI_ENTER();
    if (nsis::IsSilent()) return;
    try {
        App::Get().ShowUninstallDone();
    } catch (...) {
        dui::Log(L"ShowUninstallDone: exception");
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

// Close
DUI_NSIS_EXPORT(Close) {
    DUI_ENTER();
    try {
        App::Get().Close();
    } catch (...) {
    }
}
