#pragma once

#include <windows.h>

#include <functional>

// Message loops used while a plugin call blocks NSIS (ShowWelcome / ShowFinish / dialogs), plus a
// WH_GETMESSAGE hook so DuiLib keyboard pre-translation also runs inside NSIS's own loop (research R4).
namespace dui::modal {

// Pumps messages until done() returns true. Returns false if WM_QUIT was received (it is re-posted).
// An optional `filter` decides whether a retrieved message is dispatched: returning false discards it.
bool Run(const std::function<bool()>& done, const std::function<bool(const MSG&)>& filter = nullptr);

// Pumps messages for at most `ms` milliseconds (or until done()). The budget is a hard bound: it holds
// even while messages keep arriving, so a caller never waits longer than `ms` for the queue to go idle.
void RunFor(DWORD ms, const std::function<bool()>& done = nullptr);

void InstallGetMessageHook();
void RemoveGetMessageHook();

}  // namespace dui::modal
