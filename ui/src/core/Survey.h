#pragma once

#include <string>

// Uninstall survey data and its wire format (specs/002-modern-uninstaller-ui/data-model.md §2).
// Pure logic: no Win32 / Duilib dependency, unit-tested by tests/unit/test_survey.cpp.
namespace dui::core {

constexpr int kSurveyReasonCount = 8;

// Stable (untranslated) id of reason `index`: unmet_needs, conflict, disk_space, hard_to_use, slow, ads,
// not_mine, reinstall. Returns an empty string for an index out of range.
const wchar_t* SurveyReasonId(int index);

struct SurveyForm {
    bool reasons[kSurveyReasonCount] = {};
    std::wstring suggestion;
    std::wstring contactType = L"qq";  // qq | email | wechat
    std::wstring contact;
    std::wstring product;
    int lang = 1033;
};

// Percent-encodes `text` as UTF-8 (RFC 3986 unreserved characters stay, everything else becomes %XX).
// Unpaired surrogates are replaced by U+FFFD.
std::string UrlEncodeUtf8(const std::wstring& text);

// "\r\n" and lone "\r" become "\n".
std::wstring NormalizeNewlines(const std::wstring& text);

// application/x-www-form-urlencoded body:
// product=..&lang=..&reasons=a,b&suggestion=..&contact_type=..&contact=..
// (the commas between reason ids are encoded as %2C).
std::string EncodeSurveyForm(const SurveyForm& form);

}  // namespace dui::core
