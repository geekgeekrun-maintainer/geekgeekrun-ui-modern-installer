#pragma once

#include <windows.h>

#include <string>

extern "C" {
#include "pluginapi.h"
}

// Thin, exception-safe wrapper around the NSIS plugin API (contracts/plugin-contract.md).
namespace dui::nsis {

// Must be called at the start of every exported function (EXDLL_INIT + callback registration).
void Enter(HWND hwndParent, int stringSize, LPTSTR variables, stack_t** stacktop, extra_parameters* extra);

HWND Parent();
extra_parameters* Extra();
bool IsSilent();

std::wstring Pop();
int PopInt(int fallback = 0);
void Push(const std::wstring& s);

std::wstring GetVar(int index);  // INST_* index
void SetVar(int index, const std::wstring& value);

// Calls an NSIS function registered with GetFunctionAddress (synchronously, on the calling thread).
bool CallFunction(int address);

// Saves the plug-in API globals (string size, stack, variables, parent, extra) and restores them on scope exit.
// Used around script callbacks that may call this plug-in again (contract 1.2.0 "re-entrancy"), so the outer
// export still pushes its results to the right place.
class StateGuard {
public:
    StateGuard();
    ~StateGuard();
    StateGuard(const StateGuard&) = delete;
    StateGuard& operator=(const StateGuard&) = delete;

private:
    unsigned int stringSize_;
    stack_t** stack_;
    LPTSTR variables_;
    HWND parent_;
    extra_parameters* extra_;
};

// Set by App: invoked on NSPIM_UNLOAD.
using UnloadHandler = void (*)();
void SetUnloadHandler(UnloadHandler handler);

}  // namespace dui::nsis

// Declares an NSIS plugin export: void __cdecl name(HWND, int, LPTSTR, stack_t**, extra_parameters*).
#define DUI_NSIS_EXPORT(name)                                                                                      \
    extern "C" __declspec(dllexport) void __cdecl name(HWND hwndParent, int string_size, LPTSTR variables,          \
                                                        stack_t** stacktop, extra_parameters* extra)
