#include "core/PathRules.h"

#include <algorithm>
#include <cwctype>
#include <vector>

namespace dui::core {
namespace {

bool IsDriveLetter(wchar_t c) {
    return (c >= L'A' && c <= L'Z') || (c >= L'a' && c <= L'z');
}

bool HasDrivePrefix(const std::wstring& p) {
    return p.size() >= 2 && IsDriveLetter(p[0]) && p[1] == L':';
}

std::wstring ToUpper(std::wstring s) {
    std::transform(s.begin(), s.end(), s.begin(), [](wchar_t c) { return static_cast<wchar_t>(std::towupper(c)); });
    return s;
}

bool IsReservedName(const std::wstring& component) {
    // Device names are reserved with or without an extension (CON, con.txt, ...).
    std::wstring base = ToUpper(component.substr(0, component.find(L'.')));
    while (!base.empty() && base.back() == L' ') base.pop_back();
    static const wchar_t* kReserved[] = {L"CON", L"PRN", L"AUX", L"NUL", L"COM1", L"COM2", L"COM3", L"COM4",
                                         L"COM5", L"COM6", L"COM7", L"COM8", L"COM9", L"LPT1", L"LPT2", L"LPT3",
                                         L"LPT4", L"LPT5", L"LPT6", L"LPT7", L"LPT8", L"LPT9"};
    for (const wchar_t* r : kReserved)
        if (base == r) return true;
    return false;
}

std::vector<std::wstring> SplitComponents(const std::wstring& s) {
    std::vector<std::wstring> parts;
    std::wstring cur;
    for (wchar_t c : s) {
        if (c == L'\\') {
            if (!cur.empty()) parts.push_back(cur);
            cur.clear();
        } else {
            cur.push_back(c);
        }
    }
    if (!cur.empty()) parts.push_back(cur);
    return parts;
}

}  // namespace

std::wstring NormalizePath(const std::wstring& path) {
    size_t b = 0, e = path.size();
    while (b < e && std::iswspace(path[b])) ++b;
    while (e > b && std::iswspace(path[e - 1])) --e;
    std::wstring in = path.substr(b, e - b);
    std::replace(in.begin(), in.end(), L'/', L'\\');

    std::wstring out;
    out.reserve(in.size());
    size_t i = 0;
    if (in.size() >= 2 && in[0] == L'\\' && in[1] == L'\\') {  // UNC prefix
        out = L"\\\\";
        i = 2;
        while (i < in.size() && in[i] == L'\\') ++i;
    }
    for (; i < in.size(); ++i) {
        if (in[i] == L'\\' && !out.empty() && out.back() == L'\\') continue;
        out.push_back(in[i]);
    }
    const bool driveRoot = out.size() == 3 && HasDrivePrefix(out) && out[2] == L'\\';
    if (!driveRoot && out.size() > 1 && out.back() == L'\\' && out != L"\\\\") out.pop_back();
    return out;
}

PathError ValidatePath(const std::wstring& path) {
    const std::wstring p = NormalizePath(path);
    if (p.empty()) return PathError::Empty;

    std::wstring rest;
    if (HasDrivePrefix(p)) {
        if (p.size() == 2 || (p.size() == 3 && p[2] == L'\\')) return PathError::DriveRootOnly;
        if (p[2] != L'\\') return PathError::NotAbsolute;  // "C:Apps" is drive-relative
        rest = p.substr(3);
    } else if (p.size() > 2 && p[0] == L'\\' && p[1] == L'\\') {
        const auto parts = SplitComponents(p.substr(2));
        if (parts.size() < 2) return PathError::NotAbsolute;  // need \\server\share
        rest = p.substr(2);
    } else {
        return PathError::NotAbsolute;
    }

    for (wchar_t c : rest) {
        if (c < 0x20 || c == L'<' || c == L'>' || c == L'"' || c == L'|' || c == L'?' || c == L'*' || c == L':')
            return PathError::IllegalChar;
    }
    for (const auto& comp : SplitComponents(rest)) {
        if (comp.back() == L'.' || comp.back() == L' ') return PathError::IllegalChar;
        if (IsReservedName(comp)) return PathError::IllegalChar;
    }
    if (p.size() > kMaxPathLength) return PathError::TooLong;
    return PathError::Ok;
}

std::wstring AppendProductDir(const std::wstring& selected, const std::wstring& dirName) {
    std::wstring base = NormalizePath(selected);
    if (base.size() == 2 && HasDrivePrefix(base)) base.push_back(L'\\');
    const auto parts = SplitComponents(base);
    if (!parts.empty() && !(base.size() == 3 && HasDrivePrefix(base)) && ToUpper(parts.back()) == ToUpper(dirName))
        return base;
    if (!base.empty() && base.back() != L'\\') base.push_back(L'\\');
    return base + dirName;
}

}  // namespace dui::core
