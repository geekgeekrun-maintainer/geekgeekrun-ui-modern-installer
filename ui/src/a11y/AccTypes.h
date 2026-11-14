#pragma once

#include <oleacc.h>

#include <functional>
#include <string>
#include <vector>

#include "app/Dui.h"

// One MSAA element exposed by AccessibleWindow (research R11). Coordinates are client pixels.
namespace dui::a11y {

// A runtime description for one control (the skin cannot carry text that is only known at run time).
void SetControlDescription(CControlUI* control, const std::wstring& text);

struct AccItem {
    CControlUI* control = nullptr;
    int part = 0;  // for controls exposing several virtual elements (carousel)
    std::wstring name;
    std::wstring description;  // MSAA Description: why the control is what it is
    std::wstring value;
    std::wstring defaultAction;
    std::wstring shortcut;  // e.g. "Alt+B"
    long role = ROLE_SYSTEM_STATICTEXT;
    long state = 0;
    RECT rc{};
    std::function<void()> doDefault;
    std::function<void(const std::wstring&)> setValue;
};

// Controls that expose custom / multiple elements implement this (GetInterface(L"AccProvider")).
class IAccProvider {
public:
    virtual ~IAccProvider() = default;
    virtual void CollectAccItems(std::vector<AccItem>& out) = 0;
};

constexpr const wchar_t* kAccProvider = L"AccProvider";

}  // namespace dui::a11y
