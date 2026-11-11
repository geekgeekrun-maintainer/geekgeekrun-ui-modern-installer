#include "plugin/NsisBridge.h"

#include <vector>

#include "app/Log.h"

extern HINSTANCE g_hInstance;

namespace dui::nsis {
namespace {
HWND g_parent = nullptr;
extra_parameters* g_extra = nullptr;
bool g_callbackRegistered = false;
UnloadHandler g_unload = nullptr;

UINT_PTR PluginCallback(enum NSPIM msg) {
    if (msg == NSPIM_UNLOAD) {
        Log(L"NSPIM_UNLOAD");
        if (g_unload) g_unload();
    }
    return 0;
}
}  // namespace

void Enter(HWND hwndParent, int stringSize, LPTSTR variables, stack_t** stacktop, extra_parameters* extra) {
    g_stringsize = static_cast<unsigned int>(stringSize);
    g_stacktop = stacktop;
    g_variables = variables;
    if (hwndParent) g_parent = hwndParent;
    if (extra) g_extra = extra;
    if (!g_callbackRegistered && extra && extra->RegisterPluginCallback) {
        // Keeps the DLL loaded between calls; NSPIM_UNLOAD is delivered before FreeLibrary.
        extra->RegisterPluginCallback(g_hInstance, PluginCallback);
        g_callbackRegistered = true;
    }
}

HWND Parent() { return g_parent; }
extra_parameters* Extra() { return g_extra; }

bool IsSilent() {
    return g_extra && g_extra->exec_flags && g_extra->exec_flags->silent;
}

std::wstring Pop() {
    if (!g_stacktop || !*g_stacktop) return {};
    std::vector<wchar_t> buf(g_stringsize ? g_stringsize : 1024, L'\0');
    if (popstring(buf.data()) != 0) return {};
    return std::wstring(buf.data());
}

int PopInt(int fallback) {
    const std::wstring s = Pop();
    if (s.empty()) return fallback;
    return myatoi(s.c_str());
}

void Push(const std::wstring& s) {
    if (g_stacktop) pushstring(s.c_str());
}

std::wstring GetVar(int index) {
    if (!g_variables) return {};
    LPTSTR v = getuservariable(index);
    return v ? std::wstring(v) : std::wstring();
}

void SetVar(int index, const std::wstring& value) {
    if (g_variables) setuservariable(index, value.c_str());
}

bool CallFunction(int address) {
    if (!g_extra || !g_extra->ExecuteCodeSegment || address <= 0) return false;
    g_extra->ExecuteCodeSegment(address - 1, g_parent);
    return true;
}

void SetUnloadHandler(UnloadHandler handler) { g_unload = handler; }

StateGuard::StateGuard()
    : stringSize_(g_stringsize), stack_(g_stacktop), variables_(g_variables), parent_(g_parent), extra_(g_extra) {}

StateGuard::~StateGuard() {
    g_stringsize = stringSize_;
    g_stacktop = stack_;
    g_variables = variables_;
    g_parent = parent_;
    g_extra = extra_;
}

}  // namespace dui::nsis
