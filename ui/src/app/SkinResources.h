#pragma once

#include <windows.h>

#include <string>
#include <vector>

// Access to the skin.zip embedded as RCDATA (contracts/skin-resources.md).
namespace dui::skin {

// Loads IDR_SKIN_ZIP from the plugin module and hands it to DuiLib (CPaintManagerUI::SetResourceZip).
bool Load(HINSTANCE module);

bool ReadBytes(const std::wstring& name, std::vector<BYTE>& out);
// UTF-8 (BOM optional) -> UTF-16.
bool ReadText(const std::wstring& name, std::wstring& out);

// Loads lang/<langId>.xml (falls back to 1033), substitutes {product}, registers it with CResourceManager.
bool LoadLanguage(int langId, const std::wstring& productName);
int CurrentLanguage();

}  // namespace dui::skin
