#include "app/Log.h"

#include <windows.h>

#include <cstdarg>
#include <cstdio>
#include <mutex>
#include <string>

#include "app/Dui.h"

namespace dui {
namespace {
std::mutex g_mutex;
std::wstring g_path;
bool g_init = false;
}  // namespace

void LogInit() {
    std::lock_guard<std::mutex> lock(g_mutex);
    if (g_init) return;
    g_init = true;
    g_path = GetEnv(L"DUI_LOG");
}

bool LogEnabled() {
    LogInit();
    return !g_path.empty();
}

void Log(const wchar_t* fmt, ...) {
    if (!LogEnabled()) return;
    wchar_t msg[2048];
    va_list args;
    va_start(args, fmt);
    _vsnwprintf_s(msg, _TRUNCATE, fmt, args);
    va_end(args);

    SYSTEMTIME st;
    GetLocalTime(&st);
    wchar_t line[2200];
    swprintf_s(line, L"%02u:%02u:%02u.%03u [%5lu] %s\r\n", st.wHour, st.wMinute, st.wSecond, st.wMilliseconds,
               GetCurrentThreadId(), msg);
    const int bytes = WideCharToMultiByte(CP_UTF8, 0, line, -1, nullptr, 0, nullptr, nullptr);
    std::string utf8(bytes > 0 ? bytes - 1 : 0, '\0');
    if (bytes > 1) WideCharToMultiByte(CP_UTF8, 0, line, -1, utf8.data(), bytes, nullptr, nullptr);

    std::lock_guard<std::mutex> lock(g_mutex);
    HANDLE h = CreateFileW(g_path.c_str(), FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_ALWAYS,
                           FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) return;
    DWORD written = 0;
    WriteFile(h, utf8.data(), static_cast<DWORD>(utf8.size()), &written, nullptr);
    CloseHandle(h);
}

}  // namespace dui
