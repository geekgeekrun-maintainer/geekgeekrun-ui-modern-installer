#pragma once

// Single include point for DuiLib (static) + common Windows headers used by the plugin.
#include <windows.h>
#include <UIlib.h>

#include <string>

using namespace DuiLib;

namespace dui {

// Process-wide UI flags (set once in App::Init, refreshed on WM_SETTINGCHANGE).
struct UiState {
    static bool reducedMotion;   // SPI_GETCLIENTAREAANIMATION == FALSE (FR-054)
    static bool automation;      // DUI_AUTOMATION=1: no fades, deterministic for UIA tests
    static bool focusCues;       // keyboard navigation in progress -> draw focus rings (T074)
    static int forcedScale;      // DUI_FORCE_SCALE (0 = follow the monitor)
    static int motionOverride;   // DUI_MOTION: -1 follow the system, 0 = off (reduced), 1 = on
    static void RefreshMotion();  // re-reads SPI_GETCLIENTAREAANIMATION, honours motionOverride
    // Progress-page shimmer and slide cross-fade: always on, whatever the Windows setting (decision
    // 2026-11-11, FR-054 amended); only DUI_MOTION=off turns them off (tests / screenshots).
    static bool ProgressMotionEnabled() { return motionOverride != 0; }
    static bool TransitionsEnabled() { return !reducedMotion && !automation; }
};

std::wstring GetEnv(const wchar_t* name);
std::wstring LangText(const wchar_t* key);  // CResourceManager lookup ("{product}" already substituted)
std::wstring ReplaceAll(std::wstring s, const std::wstring& from, const std::wstring& to);

}  // namespace dui
