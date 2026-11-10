#include <doctest/doctest.h>
#include <string>
#include "core/PathRules.h"

using namespace dui::core;

TEST_CASE("Normalize trims, unifies separators and drops trailing backslash") {
    CHECK(NormalizePath(L"  C:\\Program Files\\abcd  ") == L"C:\\Program Files\\abcd");
    CHECK(NormalizePath(L"C:/Program Files/abcd/") == L"C:\\Program Files\\abcd");
    CHECK(NormalizePath(L"C:\\\\Apps\\\\\\abcd") == L"C:\\Apps\\abcd");
    CHECK(NormalizePath(L"D:\\") == L"D:\\");
    CHECK(NormalizePath(L"d:") == L"d:");
    CHECK(NormalizePath(L"\\\\server\\share\\\\dir\\") == L"\\\\server\\share\\dir");
    CHECK(NormalizePath(L"") == L"");
    CHECK(NormalizePath(L"   ") == L"");
}

TEST_CASE("ValidatePath accepts absolute local, UNC and non-ASCII paths") {
    CHECK(ValidatePath(L"C:\\Program Files\\abcd") == PathError::Ok);
    CHECK(ValidatePath(L"D:\\软件\\abcd") == PathError::Ok);
    CHECK(ValidatePath(L"\\\\server\\share\\abcd") == PathError::Ok);
    CHECK(ValidatePath(L"C:/Apps/abcd/") == PathError::Ok);  // normalized first
}

TEST_CASE("ValidatePath rejects empty input") {
    CHECK(ValidatePath(L"") == PathError::Empty);
    CHECK(ValidatePath(L"   ") == PathError::Empty);
}

TEST_CASE("ValidatePath rejects relative paths") {
    CHECK(ValidatePath(L"abcd") == PathError::NotAbsolute);
    CHECK(ValidatePath(L"Apps\\abcd") == PathError::NotAbsolute);
    CHECK(ValidatePath(L"\\Apps\\abcd") == PathError::NotAbsolute);
    CHECK(ValidatePath(L"C:Apps") == PathError::NotAbsolute);
    CHECK(ValidatePath(L"\\\\server") == PathError::NotAbsolute);
    CHECK(ValidatePath(L"1:\\abcd") == PathError::NotAbsolute);
}

TEST_CASE("ValidatePath rejects illegal characters and names") {
    for (const wchar_t* p : {L"C:\\a<b", L"C:\\a>b", L"C:\\a\"b", L"C:\\a|b", L"C:\\a?b", L"C:\\a*b", L"C:\\a:b"}) {
        CAPTURE(std::wstring(p));
        CHECK(ValidatePath(p) == PathError::IllegalChar);
    }
    CHECK(ValidatePath(std::wstring(L"C:\\a") + L'\x01' + L"b") == PathError::IllegalChar);
    CHECK(ValidatePath(L"C:\\Apps\\CON") == PathError::IllegalChar);
    CHECK(ValidatePath(L"C:\\Apps\\nul.txt") == PathError::IllegalChar);
    CHECK(ValidatePath(L"C:\\Apps\\abcd.") == PathError::IllegalChar);
    CHECK(ValidatePath(L"C:\\Apps \\abcd") == PathError::IllegalChar);
}

TEST_CASE("ValidatePath rejects a bare drive root") {
    CHECK(ValidatePath(L"C:\\") == PathError::DriveRootOnly);
    CHECK(ValidatePath(L"C:") == PathError::DriveRootOnly);
    CHECK(ValidatePath(L"C:/") == PathError::DriveRootOnly);
}

TEST_CASE("ValidatePath rejects paths longer than 240 characters") {
    std::wstring ok = L"C:\\" + std::wstring(237, L'a');   // 240 chars
    std::wstring tooLong = L"C:\\" + std::wstring(238, L'a');  // 241 chars
    CHECK(ok.size() == 240);
    CHECK(ValidatePath(ok) == PathError::Ok);
    CHECK(ValidatePath(tooLong) == PathError::TooLong);
}

TEST_CASE("AppendProductDir appends the product folder unless already present") {
    CHECK(AppendProductDir(L"D:\\Apps", L"abcd") == L"D:\\Apps\\abcd");
    CHECK(AppendProductDir(L"D:\\Apps\\", L"abcd") == L"D:\\Apps\\abcd");
    CHECK(AppendProductDir(L"D:\\Apps\\abcd", L"abcd") == L"D:\\Apps\\abcd");
    CHECK(AppendProductDir(L"D:\\Apps\\ABCD", L"abcd") == L"D:\\Apps\\ABCD");
    CHECK(AppendProductDir(L"D:\\", L"abcd") == L"D:\\abcd");
    CHECK(AppendProductDir(L"D:", L"abcd") == L"D:\\abcd");
    CHECK(AppendProductDir(L"D:\\my abcd", L"abcd") == L"D:\\my abcd\\abcd");
    CHECK(AppendProductDir(L"\\\\srv\\share", L"abcd") == L"\\\\srv\\share\\abcd");
}
