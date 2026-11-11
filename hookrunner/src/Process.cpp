#include "Process.h"

#include <algorithm>
#include <vector>

namespace hookrunner {
namespace {

struct Handle {
    HANDLE h = nullptr;
    Handle() = default;
    explicit Handle(HANDLE v) : h(v == INVALID_HANDLE_VALUE ? nullptr : v) {}
    Handle(const Handle&) = delete;
    Handle& operator=(const Handle&) = delete;
    ~Handle() { Close(); }
    void Close() {
        if (h) CloseHandle(h);
        h = nullptr;
    }
    HANDLE* Out() { return &h; }
};

struct Reader {
    HANDLE pipe;
    std::string* keep;
    bool* truncated;
};

// Reads until EOF; keeps the first kMaxCapture bytes and keeps draining the rest so the child never blocks.
void Drain(HANDLE pipe, std::string* keep, bool* truncated) {
    char buf[8192];
    DWORD got = 0;
    while (ReadFile(pipe, buf, sizeof(buf), &got, nullptr) && got) {
        const size_t room = kMaxCapture - (std::min)(keep->size(), kMaxCapture);
        if (got <= room) keep->append(buf, got);
        else {
            keep->append(buf, room);
            *truncated = true;
        }
    }
}

DWORD WINAPI ReaderThread(LPVOID param) {
    auto* r = static_cast<Reader*>(param);
    Drain(r->pipe, r->keep, r->truncated);
    return 0;
}

// Waits for `h`, dispatching this thread's window messages meanwhile. Returns false on timeout.
bool PumpingWait(HANDLE h, DWORD timeoutMs) {
    const ULONGLONG deadline = timeoutMs ? GetTickCount64() + timeoutMs : 0;
    for (;;) {
        DWORD wait = INFINITE;
        if (timeoutMs) {
            const ULONGLONG now = GetTickCount64();
            if (now >= deadline) return WaitForSingleObject(h, 0) == WAIT_OBJECT_0;
            wait = static_cast<DWORD>(deadline - now);
        }
        const DWORD r = MsgWaitForMultipleObjectsEx(1, &h, wait, QS_ALLINPUT, MWMO_INPUTAVAILABLE);
        if (r == WAIT_OBJECT_0) return true;
        if (r == WAIT_OBJECT_0 + 1) {
            MSG msg;
            while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
                if (msg.message == WM_QUIT) {
                    PostQuitMessage(static_cast<int>(msg.wParam));  // leave it for the owner's loop
                    break;
                }
                TranslateMessage(&msg);
                DispatchMessageW(&msg);
            }
            continue;
        }
        if (r == WAIT_TIMEOUT) return WaitForSingleObject(h, 0) == WAIT_OBJECT_0;
        return WaitForSingleObject(h, timeoutMs ? 0 : INFINITE) == WAIT_OBJECT_0;  // WAIT_FAILED: fall back
    }
}

}  // namespace

ProcessResult RunProcess(const std::wstring& commandLine, const std::wstring& workDir, DWORD timeoutMs,
                         const std::wstring& environment) {
    ProcessResult r;
    const ULONGLONG start = GetTickCount64();

    SECURITY_ATTRIBUTES sa{sizeof(sa), nullptr, TRUE};
    Handle outRead, outWrite, errRead, errWrite;
    if (!CreatePipe(outRead.Out(), outWrite.Out(), &sa, 0) || !CreatePipe(errRead.Out(), errWrite.Out(), &sa, 0)) {
        r.error = GetLastError();
        return r;
    }
    SetHandleInformation(outRead.h, HANDLE_FLAG_INHERIT, 0);
    SetHandleInformation(errRead.h, HANDLE_FLAG_INHERIT, 0);
    Handle nul(CreateFileW(L"NUL", GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, &sa, OPEN_EXISTING, 0, nullptr));

    // Inherit exactly these three handles, nothing else the installer has open.
    HANDLE inherit[3] = {};
    size_t inheritCount = 0;
    if (nul.h) inherit[inheritCount++] = nul.h;
    inherit[inheritCount++] = outWrite.h;
    inherit[inheritCount++] = errWrite.h;
    SIZE_T attrSize = 0;
    InitializeProcThreadAttributeList(nullptr, 1, 0, &attrSize);
    std::vector<char> attrBuf(attrSize);
    auto* attrs = reinterpret_cast<LPPROC_THREAD_ATTRIBUTE_LIST>(attrBuf.data());
    const bool haveList = InitializeProcThreadAttributeList(attrs, 1, 0, &attrSize) &&
                          UpdateProcThreadAttribute(attrs, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST, inherit,
                                                    sizeof(HANDLE) * inheritCount, nullptr, nullptr);

    STARTUPINFOEXW si{};
    si.StartupInfo.cb = sizeof(si);
    si.StartupInfo.dwFlags = STARTF_USESTDHANDLES | STARTF_USESHOWWINDOW;
    si.StartupInfo.wShowWindow = SW_HIDE;
    si.StartupInfo.hStdInput = nul.h;
    si.StartupInfo.hStdOutput = outWrite.h;
    si.StartupInfo.hStdError = errWrite.h;
    si.lpAttributeList = haveList ? attrs : nullptr;

    Handle job(CreateJobObjectW(nullptr, nullptr));
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
    limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    if (job.h) SetInformationJobObject(job.h, JobObjectExtendedLimitInformation, &limits, sizeof(limits));

    std::wstring cmd = commandLine;  // CreateProcessW may modify the buffer
    PROCESS_INFORMATION pi{};
    DWORD flags = CREATE_SUSPENDED | CREATE_NO_WINDOW | CREATE_UNICODE_ENVIRONMENT;
    if (haveList) flags |= EXTENDED_STARTUPINFO_PRESENT;
    const BOOL ok = CreateProcessW(nullptr, cmd.data(), nullptr, nullptr, TRUE, flags,
                                   environment.empty() ? nullptr : const_cast<wchar_t*>(environment.c_str()),
                                   workDir.empty() ? nullptr : workDir.c_str(), &si.StartupInfo, &pi);
    if (haveList) DeleteProcThreadAttributeList(attrs);
    if (!ok) {
        r.error = GetLastError();
        r.elapsedMs = static_cast<DWORD>(GetTickCount64() - start);
        return r;
    }
    Handle process(pi.hProcess), thread(pi.hThread);
    if (job.h) AssignProcessToJobObject(job.h, process.h);
    ResumeThread(thread.h);
    // Our copies of the write ends must go, or the readers never see EOF.
    outWrite.Close();
    errWrite.Close();
    nul.Close();

    Reader outCtx{outRead.h, &r.out, &r.outTruncated}, errCtx{errRead.h, &r.err, &r.errTruncated};
    Handle outReader(CreateThread(nullptr, 0, ReaderThread, &outCtx, 0, nullptr));
    Handle errReader(CreateThread(nullptr, 0, ReaderThread, &errCtx, 0, nullptr));

    if (PumpingWait(process.h, timeoutMs)) {
        r.status = ProcessResult::Status::Exited;
        GetExitCodeProcess(process.h, &r.exitCode);
        // Normal exit: processes the command started on purpose (e.g. "start app.exe") must survive closing the job.
        if (job.h) {
            limits.BasicLimitInformation.LimitFlags = 0;
            SetInformationJobObject(job.h, JobObjectExtendedLimitInformation, &limits, sizeof(limits));
        }
    } else {
        r.status = ProcessResult::Status::Timeout;
        if (job.h) TerminateJobObject(job.h, 1);
        else TerminateProcess(process.h, 1);
        WaitForSingleObject(process.h, 2000);
    }

    // A grandchild that inherited the pipe can keep it open after the command exited: give the readers a moment,
    // then cancel their blocking reads.
    for (HANDLE th : {outReader.h, errReader.h}) {
        if (!th) continue;
        if (WaitForSingleObject(th, 1000) == WAIT_TIMEOUT) CancelSynchronousIo(th);
        WaitForSingleObject(th, INFINITE);
    }
    r.elapsedMs = static_cast<DWORD>(GetTickCount64() - start);
    return r;
}

}  // namespace hookrunner
