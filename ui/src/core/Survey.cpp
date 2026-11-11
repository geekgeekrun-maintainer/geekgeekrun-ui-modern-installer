#include "core/Survey.h"

namespace dui::core {
namespace {
constexpr const wchar_t* kReasonIds[kSurveyReasonCount] = {L"unmet_needs", L"conflict", L"disk_space", L"hard_to_use",
                                                           L"slow",        L"ads",      L"not_mine",   L"reinstall"};

void AppendEncodedByte(std::string& out, unsigned char b) {
    static const char kHex[] = "0123456789ABCDEF";
    const bool unreserved = (b >= 'A' && b <= 'Z') || (b >= 'a' && b <= 'z') || (b >= '0' && b <= '9') || b == '-' ||
                            b == '_' || b == '.' || b == '~';
    if (unreserved) {
        out.push_back(static_cast<char>(b));
    } else {
        out.push_back('%');
        out.push_back(kHex[b >> 4]);
        out.push_back(kHex[b & 0xF]);
    }
}

void AppendCodePoint(std::string& out, unsigned long cp) {
    if (cp < 0x80) {
        AppendEncodedByte(out, static_cast<unsigned char>(cp));
    } else if (cp < 0x800) {
        AppendEncodedByte(out, static_cast<unsigned char>(0xC0 | (cp >> 6)));
        AppendEncodedByte(out, static_cast<unsigned char>(0x80 | (cp & 0x3F)));
    } else if (cp < 0x10000) {
        AppendEncodedByte(out, static_cast<unsigned char>(0xE0 | (cp >> 12)));
        AppendEncodedByte(out, static_cast<unsigned char>(0x80 | ((cp >> 6) & 0x3F)));
        AppendEncodedByte(out, static_cast<unsigned char>(0x80 | (cp & 0x3F)));
    } else {
        AppendEncodedByte(out, static_cast<unsigned char>(0xF0 | (cp >> 18)));
        AppendEncodedByte(out, static_cast<unsigned char>(0x80 | ((cp >> 12) & 0x3F)));
        AppendEncodedByte(out, static_cast<unsigned char>(0x80 | ((cp >> 6) & 0x3F)));
        AppendEncodedByte(out, static_cast<unsigned char>(0x80 | (cp & 0x3F)));
    }
}

void AppendField(std::string& body, const char* name, const std::wstring& value) {
    if (!body.empty()) body.push_back('&');
    body += name;
    body.push_back('=');
    body += UrlEncodeUtf8(value);
}
}  // namespace

const wchar_t* SurveyReasonId(int index) {
    return index >= 0 && index < kSurveyReasonCount ? kReasonIds[index] : L"";
}

std::string UrlEncodeUtf8(const std::wstring& text) {
    std::string out;
    for (size_t i = 0; i < text.size(); ++i) {
        unsigned long cp = static_cast<unsigned short>(text[i]);
        if (cp >= 0xD800 && cp <= 0xDBFF) {
            const unsigned long low = i + 1 < text.size() ? static_cast<unsigned short>(text[i + 1]) : 0;
            if (low >= 0xDC00 && low <= 0xDFFF) {
                cp = 0x10000 + ((cp - 0xD800) << 10) + (low - 0xDC00);
                ++i;
            } else {
                cp = 0xFFFD;
            }
        } else if (cp >= 0xDC00 && cp <= 0xDFFF) {
            cp = 0xFFFD;
        }
        AppendCodePoint(out, cp);
    }
    return out;
}

std::wstring NormalizeNewlines(const std::wstring& text) {
    std::wstring out;
    out.reserve(text.size());
    for (size_t i = 0; i < text.size(); ++i) {
        if (text[i] == L'\r') {
            out.push_back(L'\n');
            if (i + 1 < text.size() && text[i + 1] == L'\n') ++i;
        } else {
            out.push_back(text[i]);
        }
    }
    return out;
}

std::string EncodeSurveyForm(const SurveyForm& form) {
    std::wstring reasons;
    for (int i = 0; i < kSurveyReasonCount; ++i) {
        if (!form.reasons[i]) continue;
        if (!reasons.empty()) reasons += L',';
        reasons += kReasonIds[i];
    }
    std::string body;
    AppendField(body, "product", form.product);
    AppendField(body, "lang", std::to_wstring(form.lang));
    AppendField(body, "reasons", reasons);
    AppendField(body, "suggestion", NormalizeNewlines(form.suggestion));
    AppendField(body, "contact_type", form.contactType);
    AppendField(body, "contact", NormalizeNewlines(form.contact));
    return body;
}

}  // namespace dui::core
