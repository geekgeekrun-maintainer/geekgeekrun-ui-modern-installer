#include <doctest/doctest.h>

#include "core/TextDecode.h"

using namespace hookrunner::core;

namespace {
std::string Bytes(std::initializer_list<int> b) {
    std::string s;
    for (int v : b) s += static_cast<char>(v);
    return s;
}
const std::wstring kZh = L"中文";  // 中文
}  // namespace

TEST_CASE("UTF-16LE with BOM is taken as is") {
    const std::string bytes = Bytes({0xFF, 0xFE, 0x2D, 0x4E, 0x87, 0x65});
    CHECK(Decode(bytes, 936) == kZh);
}

TEST_CASE("UTF-8 with and without BOM") {
    const std::string utf8 = Bytes({0xE4, 0xB8, 0xAD, 0xE6, 0x96, 0x87});
    CHECK(Decode(utf8, 936) == kZh);
    CHECK(Decode(Bytes({0xEF, 0xBB, 0xBF}) + utf8, 936) == kZh);
    CHECK(IsValidUtf8(utf8));
}

TEST_CASE("Invalid UTF-8 falls back to the given code page (GBK)") {
    const std::string gbk = Bytes({0xD6, 0xD0, 0xCE, 0xC4});  // 中文 in code page 936
    CHECK_FALSE(IsValidUtf8(gbk));
    CHECK(Decode(gbk, 936) == kZh);
}

TEST_CASE("Plain ASCII and empty input") {
    CHECK(Decode("hello\r\n", 936) == L"hello\r\n");
    CHECK(Decode("", 936).empty());
}

TEST_CASE("Head never splits a surrogate pair") {
    const std::wstring emoji = L"ab\U0001F600cd";  // a b <hi><lo> c d
    CHECK(Head(emoji, 3) == L"ab");
    CHECK(Head(emoji, 4) == L"ab\U0001F600");
    CHECK(Head(emoji, 100) == emoji);
    CHECK(Head(std::wstring(1500, L'x'), 1000).size() == 1000);
}
