#include <doctest/doctest.h>

#include <algorithm>
#include <cwchar>

#include "core/HookIni.h"

using namespace hookrunner::core;

namespace {
std::wstring Value(const KeyValues& kv, const std::wstring& key) {
    for (const auto& [k, v] : kv)
        if (k == key) return v;
    return L"<missing>";
}
std::vector<std::wstring> Entries(const std::wstring& block) {
    std::vector<std::wstring> out;
    for (const wchar_t* p = block.c_str(); *p; p += wcslen(p) + 1) out.emplace_back(p);
    return out;
}
}  // namespace

TEST_CASE("ParseSectionBuffer reads key=value lines and keeps '=' in values") {
    const wchar_t buf[] = L"hook=after_extract\0install_dir=D:\\\u6d4b\u8bd5 \u76ee\u5f55\\A&B %PATH%\\abcd\0x=a=b\0bad\0\0";
    const KeyValues kv = ParseSectionBuffer(buf, sizeof(buf) / sizeof(buf[0]));
    REQUIRE(kv.size() == 3);
    CHECK(Value(kv, L"hook") == L"after_extract");
    CHECK(Value(kv, L"install_dir") == L"D:\\\u6d4b\u8bd5 \u76ee\u5f55\\A&B %PATH%\\abcd");
    CHECK(Value(kv, L"x") == L"a=b");
}

TEST_CASE("EnvName upper-cases and replaces other characters") {
    CHECK(EnvName(L"install_dir") == L"DUI_HOOK_INSTALL_DIR");
    CHECK(EnvName(L"product-name") == L"DUI_HOOK_PRODUCT_NAME");
    CHECK(EnvName(L"a b.c") == L"DUI_HOOK_A_B_C");
}

TEST_CASE("BuildEnvironmentBlock merges, replaces case-insensitively and keeps values verbatim") {
    const wchar_t parent[] = L"=C:=C:\\x\0Path=C:\\Windows\0DUI_HOOK_HOOK=old\0zeta=1\0\0";
    const std::wstring block =
        BuildEnvironmentBlock(parent, {{L"DUI_HOOK_HOOK", L"after_extract"}, {L"DUI_HOOK_INSTALL_DIR", L"D:\\A&B %PATH%^x"}});
    const auto e = Entries(block);
    REQUIRE(e.size() == 5);
    CHECK(e[0] == L"=C:=C:\\x");  // special entries first
    CHECK(std::count(e.begin(), e.end(), L"DUI_HOOK_HOOK=after_extract") == 1);
    CHECK(std::count(e.begin(), e.end(), L"DUI_HOOK_HOOK=old") == 0);
    CHECK(std::count(e.begin(), e.end(), L"DUI_HOOK_INSTALL_DIR=D:\\A&B %PATH%^x") == 1);
    // sorted by name, case-insensitive
    for (size_t i = 2; i < e.size(); ++i) CHECK(_wcsicmp(e[i - 1].c_str(), e[i].c_str()) < 0);
    CHECK(block.size() >= 2);
    CHECK(block[block.size() - 1] == L'\0');
    CHECK(block[block.size() - 2] == L'\0');
}

TEST_CASE("SplitList trims and drops empty items") {
    const auto v = SplitList(L" 0, 3,,license_id ");
    REQUIRE(v.size() == 3);
    CHECK(v[0] == L"0");
    CHECK(v[1] == L"3");
    CHECK(v[2] == L"license_id");
    CHECK(SplitList(L"").empty());
}

TEST_CASE("MergeResult routes keys to results and kept") {
    const KeyValues result = {{L"message", L"m"},   {L"action", L"abort"}, {L"keep.license_id", L"XYZ"},
                              {L"note", L"\u4e2d\u6587"}, {L"token", L"t1"}};
    const MergeOutput m = MergeResult(L"after_extract", result, {L"token"});
    CHECK(Value(m.results, L"after_extract.note") == L"\u4e2d\u6587");
    CHECK(Value(m.results, L"after_extract.token") == L"t1");
    CHECK(Value(m.results, L"after_extract.message") == L"<missing>");
    CHECK(Value(m.results, L"after_extract.action") == L"<missing>");
    CHECK(Value(m.kept, L"license_id") == L"XYZ");
    CHECK(Value(m.kept, L"token") == L"t1");
    CHECK(m.kept.size() == 2);
}
