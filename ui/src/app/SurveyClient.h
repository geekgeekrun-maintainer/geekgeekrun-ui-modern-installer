#pragma once

#include <windows.h>

#include <string>

// Fire-and-forget delivery of the uninstall survey (spec FR-026, research R6).
namespace dui::survey {

// POST http://127.0.0.1/uninstall_survey with `body` (application/x-www-form-urlencoded; charset=UTF-8)
// on a background thread. Never blocks the caller and never reports failure.
void Post(const std::string& body);

// Waits up to `ms` for the request started by Post() to leave the machine (called when the window closes,
// so the process does not exit before the request is written). Returns immediately when nothing is pending.
void WaitForPending(DWORD ms);

}  // namespace dui::survey
