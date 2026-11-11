// HookRunner.dll: runs lifecycle hook commands for the NSIS script (contracts/hookrunner-contract.md 1.0.0).
// No UI and no decisions: the script decides what to run and what to do with the result (Constitution I).
#include <windows.h>

#include <string>
#include <vector>

#include "Process.h"
#include "core/HookIni.h"
#include "core/TextDecode.h"

extern "C" {
#include "pluginapi.h"
}

namespace {

constexpr wchar_t kVersion[] = L"1.0.0";
constexpr size_t kOutputHead = 1000;  // characters of stdout handed to the script (NSIS strings are 1024)

std::wstring Pop() {
    std::vector<wchar_t> buf(g_stringsize + 1, L'\0');
    if (popstringn(buf.data(), static_cast<int>(g_stringsize)) != 0) return {};
    return buf.data();
}

void Push(const std::wstring& s) { pushstring(s.c_str()); }

std::string ReadBytes(const std::wstring& path, bool* exists) {
    *exists = false;
    HANDLE f = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
                           OPEN_EXISTING, 0, nullptr);
    if (f == INVALID_HANDLE_VALUE) return {};
    *exists = true;
    std::string bytes;
    LARGE_INTEGER size{};
    if (GetFileSizeEx(f, &size) && size.QuadPart > 0 && size.QuadPart < 16 * 1024 * 1024) {
        bytes.resize(static_cast<size_t>(size.QuadPart));
        DWORD got = 0;
        if (!ReadFile(f, bytes.data(), static_cast<DWORD>(bytes.size()), &got, nullptr)) got = 0;
        bytes.resize(got);
    }
    CloseHandle(f);
    return bytes;
}

bool WriteUtf16(const std::wstring& path, const std::wstring& text, bool append) {
    HANDLE f = CreateFileW(path.c_str(), append ? FILE_APPEND_DATA : GENERIC_WRITE, FILE_SHARE_READ, nullptr,
                           append ? OPEN_ALWAYS : CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (f == INVALID_HANDLE_VALUE) return false;
    DWORD written = 0;
    LARGE_INTEGER size{};
    if (!append || (GetFileSizeEx(f, &size) && size.QuadPart == 0)) {
        const wchar_t bom = 0xFEFF;
        WriteFile(f, &bom, sizeof(bom), &written, nullptr);
    }
    WriteFile(f, text.data(), static_cast<DWORD>(text.size() * sizeof(wchar_t)), &written, nullptr);
    CloseHandle(f);
    return true;
}

hookrunner::core::KeyValues ReadSection(const std::wstring& ini, const wchar_t* section) {
    std::vector<wchar_t> buf(32767, L'\0');
    const DWORD n = GetPrivateProfileSectionW(section, buf.data(), static_cast<DWORD>(buf.size()), ini.c_str());
    return hookrunner::core::ParseSectionBuffer(buf.data(), n + 1);
}

std::wstring OutputBlock(const wchar_t* name, const std::string& bytes, bool truncated) {
    std::wstring text = hookrunner::core::Decode(bytes, GetOEMCP());
    std::wstring block = L"  [";
    block += name;
    block += L"] " + std::to_wstring(bytes.size()) + L" bytes" + (truncated ? L" (truncated at 64 KB)" : L"") + L"\r\n";
    if (!text.empty()) {
        block += text;
        if (text.back() != L'\n') block += L"\r\n";
    }
    return block;
}

}  // namespace

#define HR_EXPORT(name)                                                                                            \
    extern "C" __declspec(dllexport) void __cdecl name(HWND hwndParent, int string_size, LPTSTR variables,          \
                                                        stack_t** stacktop, extra_parameters* extra)

// Run <cmdline> <workDir> <timeoutMs> <contextFile> <resultFile> <logFile>
//   -> pushes stdout head, exit code, status  (Pop gives: status ok|timeout|error:<n>, exit code, stdout head)
HR_EXPORT(Run) {
    EXDLL_INIT();
    const std::wstring cmdline = Pop();
    const std::wstring workDir = Pop();
    const DWORD timeoutMs = static_cast<DWORD>(_wtoi(Pop().c_str()));
    const std::wstring contextFile = Pop();
    const std::wstring resultFile = Pop();
    const std::wstring logFile = Pop();

    if (!resultFile.empty()) DeleteFileW(resultFile.c_str());

    hookrunner::core::KeyValues vars;
    for (const auto& [key, value] : ReadSection(contextFile, L"context"))
        vars.emplace_back(hookrunner::core::EnvName(key), value);
    vars.emplace_back(L"DUI_HOOK_CONTEXT", contextFile);
    vars.emplace_back(L"DUI_HOOK_RESULT", resultFile);
    wchar_t* parent = GetEnvironmentStringsW();
    const std::wstring env = hookrunner::core::BuildEnvironmentBlock(parent, vars);
    if (parent) FreeEnvironmentStringsW(parent);

    const hookrunner::ProcessResult r = hookrunner::RunProcess(cmdline, workDir, timeoutMs, env);

    // The script reads the result with ReadINIStr, which handles UTF-16 (BOM) and ANSI only: normalise.
    bool exists = false;
    const std::string resultBytes = ReadBytes(resultFile, &exists);
    std::wstring resultText;
    if (exists) {
        resultText = hookrunner::core::Decode(resultBytes, CP_ACP);
        WriteUtf16(resultFile, resultText, false);
    }

    std::wstring status;
    switch (r.status) {
    case hookrunner::ProcessResult::Status::Exited: status = L"ok"; break;
    case hookrunner::ProcessResult::Status::Timeout: status = L"timeout"; break;
    default: status = L"error:" + std::to_wstring(r.error); break;
    }

    if (!logFile.empty()) {
        std::wstring log = L"  status: " + status;
        if (r.status == hookrunner::ProcessResult::Status::Exited) log += L"  exit code: " + std::to_wstring(r.exitCode);
        log += L"  time: " + std::to_wstring(r.elapsedMs) + L" ms\r\n";
        if (r.status == hookrunner::ProcessResult::Status::StartFailed) {
            wchar_t* text = nullptr;
            FormatMessageW(FORMAT_MESSAGE_ALLOCATE_BUFFER | FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS,
                           nullptr, r.error, 0, reinterpret_cast<LPWSTR>(&text), 0, nullptr);
            log += L"  error: " + std::wstring(text ? text : L"(no description)");
            if (text) LocalFree(text);
            if (log.back() != L'\n') log += L"\r\n";
        }
        log += OutputBlock(L"stdout", r.out, r.outTruncated);
        log += OutputBlock(L"stderr", r.err, r.errTruncated);
        if (exists) {
            log += L"  [result file]\r\n" + resultText;
            if (!resultText.empty() && resultText.back() != L'\n') log += L"\r\n";
        }
        WriteUtf16(logFile, log, true);
    }

    Push(hookrunner::core::Head(hookrunner::core::Decode(r.out, GetOEMCP()), kOutputHead));
    Push(r.status == hookrunner::ProcessResult::Status::Exited ? std::to_wstring(r.exitCode) : L"");
    Push(status);
}

// MergeResult <resultFile> <runIni> <hook> <keepList>
//   Copies the hook's [result] into runIni: [results] <hook>.<key>, [kept] keep.* and keys named in keepList.
HR_EXPORT(MergeResult) {
    EXDLL_INIT();
    const std::wstring resultFile = Pop();
    const std::wstring runIni = Pop();
    const std::wstring hook = Pop();
    const std::wstring keepList = Pop();
    if (GetFileAttributesW(resultFile.c_str()) == INVALID_FILE_ATTRIBUTES) return;
    const auto merged = hookrunner::core::MergeResult(hook, ReadSection(resultFile, L"result"),
                                                      hookrunner::core::SplitList(keepList));
    for (const auto& [k, v] : merged.results) WritePrivateProfileStringW(L"results", k.c_str(), v.c_str(), runIni.c_str());
    for (const auto& [k, v] : merged.kept) WritePrivateProfileStringW(L"kept", k.c_str(), v.c_str(), runIni.c_str());
}

HR_EXPORT(HrGetVersion) {
    EXDLL_INIT();
    Push(kVersion);
}

BOOL WINAPI DllMain(HINSTANCE, DWORD reason, LPVOID) {
    if (reason == DLL_PROCESS_ATTACH) DisableThreadLibraryCalls(nullptr);
    return TRUE;
}
