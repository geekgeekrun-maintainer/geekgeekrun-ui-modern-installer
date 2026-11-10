#pragma once

// Debug log, enabled by DUI_LOG=<path> (contracts/plugin-contract.md). Thread-safe, UTF-8.
namespace dui {

void LogInit();
void Log(const wchar_t* fmt, ...);
bool LogEnabled();

}  // namespace dui
