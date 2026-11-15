#include "app/SkinResources.h"

#include "app/Dui.h"
#include "app/Log.h"
#include "resource.h"

namespace dui::skin {
namespace {
int g_lang = 1033;
}

bool Load(HINSTANCE module) {
    HRSRC res = FindResourceW(module, MAKEINTRESOURCEW(IDR_SKIN_ZIP), RT_RCDATA);
    if (!res) return false;
    HGLOBAL data = LoadResource(module, res);
    const DWORD size = SizeofResource(module, res);
    if (!data || size == 0) return false;
    CPaintManagerUI::SetResourceZip(LockResource(data), size);  // DuiLib copies the buffer
    return CPaintManagerUI::GetResourceZipHandle() != nullptr;
}

bool ReadBytes(const std::wstring& name, std::vector<BYTE>& out) {
    HZIP hz = static_cast<HZIP>(CPaintManagerUI::GetResourceZipHandle());
    if (!hz) return false;
    std::wstring key = ReplaceAll(name, L"\\", L"/");
    ZIPENTRY ze{};
    int index = 0;
    if (FindZipItem(hz, key.c_str(), true, &index, &ze) != 0 || ze.unc_size <= 0) return false;
    out.resize(static_cast<size_t>(ze.unc_size));
    const ZRESULT r = UnzipItem(hz, index, out.data(), static_cast<unsigned int>(out.size()));
    return r == 0 || r == 0x00000600;  // ZR_OK / ZR_MORE (DuiLib's convention)
}

bool ReadText(const std::wstring& name, std::wstring& out) {
    std::vector<BYTE> bytes;
    if (!ReadBytes(name, bytes)) return false;
    size_t offset = 0;
    if (bytes.size() >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) offset = 3;
    const char* src = reinterpret_cast<const char*>(bytes.data()) + offset;
    const int len = static_cast<int>(bytes.size() - offset);
    const int n = MultiByteToWideChar(CP_UTF8, 0, src, len, nullptr, 0);
    out.assign(static_cast<size_t>(n), L'\0');
    if (n > 0) MultiByteToWideChar(CP_UTF8, 0, src, len, out.data(), n);
    return true;
}

bool ReadEntries(const std::wstring& prefix, std::vector<SkinEntry>& out) {
    HZIP hz = static_cast<HZIP>(CPaintManagerUI::GetResourceZipHandle());
    if (!hz) return false;
    ZIPENTRY count{};
    if (GetZipItem(hz, -1, &count) != 0) return false;
    bool found = false;
    for (int i = 0; i < count.index; ++i) {
        ZIPENTRY ze{};
        if (GetZipItem(hz, i, &ze) != 0) continue;
        if (ze.attr & FILE_ATTRIBUTE_DIRECTORY) continue;
        const std::wstring name = ze.name;
        if (name.size() <= prefix.size() || name.compare(0, prefix.size(), prefix) != 0) continue;
        if (ze.unc_size <= 0) continue;
        SkinEntry entry;
        entry.name = name;
        entry.bytes.resize(static_cast<size_t>(ze.unc_size));
        const ZRESULT r = UnzipItem(hz, i, entry.bytes.data(), static_cast<unsigned int>(entry.bytes.size()));
        if (r != 0 && r != 0x00000600) continue;  // ZR_OK / ZR_MORE
        out.push_back(std::move(entry));
        found = true;
    }
    return found;
}

bool LoadLanguage(int langId, const std::wstring& productName) {
    std::wstring xml;
    int lang = langId;
    if (!ReadText(L"lang/" + std::to_wstring(lang) + L".xml", xml)) {
        lang = 1033;
        if (!ReadText(L"lang/1033.xml", xml)) return false;
    }
    xml = ReplaceAll(xml, L"{product}", productName);
    CResourceManager::GetInstance()->ResetTextMap();
    if (!CResourceManager::GetInstance()->LoadLanguage(xml.c_str())) return false;
    g_lang = lang;
    Log(L"language %d loaded (requested %d)", lang, langId);
    return true;
}

int CurrentLanguage() { return g_lang; }

}  // namespace dui::skin
