#include <doctest/doctest.h>

#include "core/Survey.h"

using namespace dui::core;

TEST_CASE("survey reason ids are stable") {
    CHECK(std::wstring(SurveyReasonId(0)) == L"unmet_needs");
    CHECK(std::wstring(SurveyReasonId(7)) == L"reinstall");
    CHECK(std::wstring(SurveyReasonId(8)).empty());
    CHECK(std::wstring(SurveyReasonId(-1)).empty());
}

TEST_CASE("url encoding keeps unreserved characters and encodes UTF-8") {
    CHECK(UrlEncodeUtf8(L"abc-XYZ_0.9~") == "abc-XYZ_0.9~");
    CHECK(UrlEncodeUtf8(L"a b&c=d") == "a%20b%26c%3Dd");
    CHECK(UrlEncodeUtf8(L"微信") == "%E5%BE%AE%E4%BF%A1");  // 微信
    CHECK(UrlEncodeUtf8(L"\xD83D\xDE00") == "%F0%9F%98%80");          // surrogate pair (U+1F600)
    CHECK(UrlEncodeUtf8(L"\xD83D") == "%EF%BF%BD");                   // lone high surrogate -> U+FFFD
    CHECK(UrlEncodeUtf8(L"") == "");
}

TEST_CASE("newlines are normalised to LF") {
    CHECK(NormalizeNewlines(L"a\r\nb\rc\nd") == L"a\nb\nc\nd");
}

TEST_CASE("form encoding") {
    SurveyForm f;
    f.product = L"ABCD";
    f.lang = 2052;
    f.reasons[0] = true;
    f.reasons[3] = true;
    f.suggestion = L"too\r\nslow";
    f.contactType = L"email";
    f.contact = L"a@b.c?x=1";
    CHECK(EncodeSurveyForm(f) ==
          "product=ABCD&lang=2052&reasons=unmet_needs%2Chard_to_use&suggestion=too%0Aslow&contact_type=email&contact="
          "a%40b.c%3Fx%3D1");
}

TEST_CASE("empty form still produces every field") {
    SurveyForm f;
    f.product = L"ABCD";
    CHECK(EncodeSurveyForm(f) == "product=ABCD&lang=1033&reasons=&suggestion=&contact_type=qq&contact=");
}
