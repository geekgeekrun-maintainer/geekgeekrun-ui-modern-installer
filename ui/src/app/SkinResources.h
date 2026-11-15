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

// One file inside the skin zip.
struct SkinEntry {
    std::wstring name;  // zip name, forward slashes, e.g. "agreement/assets/page-xxx.js"
    std::vector<BYTE> bytes;
};
// Reads every file whose zip name starts with `prefix` (e.g. "agreement/"). False when there is none.
bool ReadEntries(const std::wstring& prefix, std::vector<SkinEntry>& out);

// Loads lang/<langId>.xml (falls back to 1033), substitutes {product}, registers it with CResourceManager.
bool LoadLanguage(int langId, const std::wstring& productName);
int CurrentLanguage();

}  // namespace dui::skin
