#include "app/Dui.h"

namespace dui {

bool UiState::reducedMotion = false;
bool UiState::automation = false;
bool UiState::focusCues = false;
int UiState::forcedScale = 0;
int UiState::motionOverride = -1;

void UiState::RefreshMotion() {
    if (motionOverride >= 0) {
        reducedMotion = motionOverride == 0;
        return;
    }
    BOOL animations = TRUE;
    SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &animations, 0);
    reducedMotion = !animations;
}

std::wstring GetEnv(const wchar_t* name) {
    wchar_t buf[1024];
    const DWORD n = GetEnvironmentVariableW(name, buf, ARRAYSIZE(buf));
    if (n == 0 || n >= ARRAYSIZE(buf)) return {};
    return std::wstring(buf, n);
}

std::wstring LangText(const wchar_t* key) {
    CDuiString s = CResourceManager::GetInstance()->GetText(key);
    return std::wstring(s.GetData());
}

std::wstring ReplaceAll(std::wstring s, const std::wstring& from, const std::wstring& to) {
    if (from.empty()) return s;
    size_t pos = 0;
    while ((pos = s.find(from, pos)) != std::wstring::npos) {
        s.replace(pos, from.size(), to);
        pos += to.size();
    }
    return s;
}

}  // namespace dui
