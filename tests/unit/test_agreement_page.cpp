#include <doctest/doctest.h>

#include "core/AgreementPage.h"

using namespace dui::core;

TEST_CASE("agreement page: HTML escaping") {
    CHECK(HtmlEscape(L"A&B <x> \"q\" 'a'") == L"A&amp;B &lt;x&gt; &quot;q&quot; &#39;a&#39;");
    CHECK(HtmlEscape(L"中文 ABCD") == L"中文 ABCD");
}

TEST_CASE("agreement page: placeholders are replaced once, unknown ones kept") {
    const std::wstring page = L"<html lang=\"{{lang}}\"><h1>{{product}}</h1>{{body}}{{missing}}</html>";
    const auto out = ComposeAgreementPage(page, {{L"lang", L"zh-CN"}, {L"product", L"ABCD"}, {L"body", L"<p>{{lang}}</p>"}});
    CHECK(out == L"<html lang=\"zh-CN\"><h1>ABCD</h1><p>{{lang}}</p>{{missing}}</html>");
}

TEST_CASE("agreement page: unterminated placeholder and empty input") {
    CHECK(ComposeAgreementPage(L"a {{lang", {{L"lang", L"x"}}) == L"a {{lang");
    CHECK(ComposeAgreementPage(L"", {{L"lang", L"x"}}).empty());
    CHECK(ComposeAgreementPage(L"{{lang}}{{lang}}", {{L"lang", L"x"}}) == L"xx");
}
