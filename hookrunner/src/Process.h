#pragma once

#include <windows.h>

#include <string>

// Runs one hook command (contracts/hookrunner-contract.md).
namespace hookrunner {

struct ProcessResult {
    enum class Status { Exited, Timeout, StartFailed } status = Status::StartFailed;
    DWORD exitCode = 0;
    DWORD error = 0;          // Win32 error when StartFailed
    std::string out, err;     // first kMaxCapture bytes of stdout / stderr
    bool outTruncated = false, errTruncated = false;
    DWORD elapsedMs = 0;
};

constexpr size_t kMaxCapture = 64 * 1024;

// Hidden window, own Job object (KILL_ON_JOB_CLOSE until the command exits: a timeout ends the whole process
// tree; processes the command deliberately left running survive a normal exit), stdout / stderr drained by
// reader threads. While waiting, window messages of the calling thread keep being dispatched so a UI thread
// never stops responding. `environment` is a CreateProcess environment block (UTF-16) or empty for inherit.
ProcessResult RunProcess(const std::wstring& commandLine, const std::wstring& workDir, DWORD timeoutMs,
                         const std::wstring& environment);

}  // namespace hookrunner
