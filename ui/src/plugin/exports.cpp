// NSIS plug-in exports (contracts/plugin-contract.md v1.0.0).
// Parameters are popped left to right; results are pushed. Exceptions never cross the DLL boundary.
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

// GetVersion -> "1.0.0"  (exported as GetVersion via DuiInstaller.def; the C++ name avoids kernel32's GetVersion)
DUI_NSIS_EXPORT(DuiGetVersion) {
    DUI_ENTER();
    nsis::Push(App::kVersion);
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

// ShowWelcome -> next | cancel
DUI_NSIS_EXPORT(ShowWelcome) {
    DUI_ENTER();
    if (nsis::IsSilent()) {
        nsis::Push(L"next");
        return;
    }
    std::wstring result = L"next";
    try {
        result = App::Get().ShowWelcome();
    } catch (...) {
        dui::Log(L"ShowWelcome: exception");
    }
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

// ShowFinish -> pushes shortcut flag (1|0), then action (launch|finish): Pop gives the action first.
DUI_NSIS_EXPORT(ShowFinish) {
    DUI_ENTER();
    std::wstring action = L"finish";
    bool shortcut = true;
    if (!nsis::IsSilent()) {
        try {
            App::Get().ShowFinish(action, shortcut);
        } catch (...) {
        }
    }
    nsis::Push(shortcut ? L"1" : L"0");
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

// Close
DUI_NSIS_EXPORT(Close) {
    DUI_ENTER();
    try {
        App::Get().Close();
    } catch (...) {
    }
}
