#include "core/AgreementPage.h"

namespace dui::core {

std::wstring HtmlEscape(const std::wstring& text) {
    std::wstring out;
    out.reserve(text.size());
    for (wchar_t c : text) {
        switch (c) {
        case L'&': out += L"&amp;"; break;
        case L'<': out += L"&lt;"; break;
        case L'>': out += L"&gt;"; break;
        case L'"': out += L"&quot;"; break;
        case L'\'': out += L"&#39;"; break;
        default: out += c;
        }
    }
    return out;
}

std::wstring ComposeAgreementPage(const std::wstring& page,
                                  const std::vector<std::pair<std::wstring, std::wstring>>& vars) {
    std::wstring out;
    out.reserve(page.size());
    size_t pos = 0;
    while (pos < page.size()) {
        const size_t open = page.find(L"{{", pos);
        if (open == std::wstring::npos) break;
        const size_t close = page.find(L"}}", open + 2);
        if (close == std::wstring::npos) break;
        out.append(page, pos, open - pos);
        const std::wstring name = page.substr(open + 2, close - open - 2);
        bool found = false;
        for (const auto& [key, value] : vars) {
            if (key == name) {
                out += value;
                found = true;
                break;
            }
        }
        if (!found) out.append(page, open, close + 2 - open);
        pos = close + 2;
    }
    out.append(page, pos, std::wstring::npos);
    return out;
}

}  // namespace dui::core
