#pragma once

#include <windows.h>

#include <string>

// Output / file text decoding for hook commands (research R2, R5): a command may write UTF-16, UTF-8 or the
// console (OEM) / ANSI code page; the installer always works with UTF-16.
namespace hookrunner::core {

// UTF-16LE BOM -> UTF-16; UTF-8 BOM or valid UTF-8 -> UTF-8; otherwise `fallbackCodePage`.
std::wstring Decode(const std::string& bytes, UINT fallbackCodePage);

// At most `maxChars` UTF-16 units, never ending in the middle of a surrogate pair.
std::wstring Head(const std::wstring& text, size_t maxChars);

// True when `bytes` (without BOM) is well-formed UTF-8.
bool IsValidUtf8(const std::string& bytes);

}  // namespace hookrunner::core
