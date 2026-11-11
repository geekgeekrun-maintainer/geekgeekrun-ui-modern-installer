#pragma once

#include <string>
#include <utility>
#include <vector>

// Agreement page assembly (specs/004-agreement-dialog data-model.md): the page template with its {{name}}
// placeholders replaced. Pure logic: no Win32 / Duilib dependency, unit-tested by tests/unit/test_agreement_page.cpp.
namespace dui::core {

// Escapes & < > " ' for HTML text and attribute values.
std::wstring HtmlEscape(const std::wstring& text);

// Replaces every {{name}} of `vars` in `page` (single pass: replaced text is not scanned again).
// Unknown placeholders are left as they are.
std::wstring ComposeAgreementPage(const std::wstring& page,
                                  const std::vector<std::pair<std::wstring, std::wstring>>& vars);

}  // namespace dui::core
