#include "core/TextDecode.h"

namespace hookrunner::core {
namespace {

std::wstring Convert(const char* data, int size, UINT codePage, DWORD flags) {
    if (size <= 0) return {};
    const int n = MultiByteToWideChar(codePage, flags, data, size, nullptr, 0);
    if (n <= 0) return {};
    std::wstring out(static_cast<size_t>(n), L'\0');
    MultiByteToWideChar(codePage, flags, data, size, out.data(), n);
    return out;
}

}  // namespace

bool IsValidUtf8(const std::string& bytes) {
    if (bytes.empty()) return true;
    return MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, bytes.data(), static_cast<int>(bytes.size()), nullptr,
                               0) > 0;
}

std::wstring Decode(const std::string& bytes, UINT fallbackCodePage) {
    if (bytes.size() >= 2 && static_cast<unsigned char>(bytes[0]) == 0xFF &&
        static_cast<unsigned char>(bytes[1]) == 0xFE) {
        const size_t units = (bytes.size() - 2) / 2;
        std::wstring out(units, L'\0');
        if (units) memcpy(out.data(), bytes.data() + 2, units * 2);
        return out;
    }
    if (bytes.size() >= 3 && static_cast<unsigned char>(bytes[0]) == 0xEF &&
        static_cast<unsigned char>(bytes[1]) == 0xBB && static_cast<unsigned char>(bytes[2]) == 0xBF) {
        return Convert(bytes.data() + 3, static_cast<int>(bytes.size() - 3), CP_UTF8, 0);
    }
    if (IsValidUtf8(bytes)) return Convert(bytes.data(), static_cast<int>(bytes.size()), CP_UTF8, 0);
    return Convert(bytes.data(), static_cast<int>(bytes.size()), fallbackCodePage, 0);
}

std::wstring Head(const std::wstring& text, size_t maxChars) {
    if (text.size() <= maxChars) return text;
    size_t n = maxChars;
    if (n > 0 && IS_HIGH_SURROGATE(text[n - 1])) --n;
    return text.substr(0, n);
}

}  // namespace hookrunner::core
