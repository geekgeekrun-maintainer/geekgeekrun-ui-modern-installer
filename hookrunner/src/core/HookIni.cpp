#include "core/HookIni.h"

#include <windows.h>

#include <algorithm>
#include <cwctype>

namespace hookrunner::core {
namespace {

std::wstring Trim(const std::wstring& s) {
    size_t a = 0, b = s.size();
    while (a < b && iswspace(s[a])) ++a;
    while (b > a && iswspace(s[b - 1])) --b;
    return s.substr(a, b - a);
}

bool EqualsNoCase(const std::wstring& a, const std::wstring& b) {
    return CompareStringOrdinal(a.c_str(), static_cast<int>(a.size()), b.c_str(), static_cast<int>(b.size()), TRUE) ==
           CSTR_EQUAL;
}

std::wstring NameOf(const std::wstring& entry) {
    // "=C:=C:\x" style entries keep their leading '='.
    const size_t eq = entry.find(L'=', entry.empty() ? 0 : 1);
    return eq == std::wstring::npos ? entry : entry.substr(0, eq);
}

}  // namespace

KeyValues ParseSectionBuffer(const wchar_t* buffer, size_t size) {
    KeyValues out;
    size_t i = 0;
    while (i < size && buffer[i]) {
        const std::wstring line(buffer + i);
        i += line.size() + 1;
        const size_t eq = line.find(L'=');
        if (eq == std::wstring::npos || eq == 0) continue;
        out.emplace_back(Trim(line.substr(0, eq)), line.substr(eq + 1));
    }
    return out;
}

std::wstring EnvName(const std::wstring& key) {
    std::wstring out = L"DUI_HOOK_";
    for (wchar_t c : key) {
        if (c >= L'a' && c <= L'z') out += static_cast<wchar_t>(c - L'a' + L'A');
        else if ((c >= L'A' && c <= L'Z') || (c >= L'0' && c <= L'9') || c == L'_') out += c;
        else out += L'_';
    }
    return out;
}

std::wstring BuildEnvironmentBlock(const wchar_t* parentBlock, const KeyValues& vars) {
    std::vector<std::wstring> entries;
    if (parentBlock) {
        for (const wchar_t* p = parentBlock; *p; p += wcslen(p) + 1) {
            const std::wstring entry(p);
            const std::wstring name = NameOf(entry);
            const bool replaced = std::any_of(vars.begin(), vars.end(),
                                              [&](const auto& kv) { return EqualsNoCase(kv.first, name); });
            if (!replaced) entries.push_back(entry);
        }
    }
    for (const auto& kv : vars) entries.push_back(kv.first + L"=" + kv.second);
    std::stable_sort(entries.begin(), entries.end(), [](const std::wstring& a, const std::wstring& b) {
        const bool sa = !a.empty() && a[0] == L'=', sb = !b.empty() && b[0] == L'=';
        if (sa != sb) return sa;
        const std::wstring na = NameOf(a), nb = NameOf(b);
        return CompareStringOrdinal(na.c_str(), static_cast<int>(na.size()), nb.c_str(), static_cast<int>(nb.size()),
                                    TRUE) == CSTR_LESS_THAN;
    });
    std::wstring block;
    for (const auto& e : entries) {
        block += e;
        block += L'\0';
    }
    block += L'\0';
    return block;
}

std::vector<std::wstring> SplitList(const std::wstring& list) {
    std::vector<std::wstring> out;
    size_t start = 0;
    while (start <= list.size()) {
        const size_t comma = list.find(L',', start);
        const std::wstring item = Trim(list.substr(start, comma == std::wstring::npos ? std::wstring::npos : comma - start));
        if (!item.empty()) out.push_back(item);
        if (comma == std::wstring::npos) break;
        start = comma + 1;
    }
    return out;
}

MergeOutput MergeResult(const std::wstring& hook, const KeyValues& result, const std::vector<std::wstring>& keepKeys) {
    MergeOutput out;
    for (const auto& [key, value] : result) {
        if (EqualsNoCase(key, L"message") || EqualsNoCase(key, L"action")) continue;
        if (key.size() > 5 && EqualsNoCase(key.substr(0, 5), L"keep.")) {
            out.kept.emplace_back(key.substr(5), value);
            continue;
        }
        out.results.emplace_back(hook + L"." + key, value);
        if (std::any_of(keepKeys.begin(), keepKeys.end(), [&](const std::wstring& k) { return EqualsNoCase(k, key); }))
            out.kept.emplace_back(key, value);
    }
    return out;
}

}  // namespace hookrunner::core
