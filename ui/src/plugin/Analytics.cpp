#include "plugin/Analytics.h"

#include <windows.h>
#include <winhttp.h>
#include <bcrypt.h>

#include <algorithm>
#include <chrono>
#include <condition_variable>
#include <cstdio>
#include <deque>
#include <mutex>
#include <thread>

namespace dui::analytics {
namespace {

std::mutex g_mu;
std::condition_variable g_cv;
std::deque<std::wstring> g_queue;
std::thread g_worker;
bool g_stop = false;
bool g_inFlight = false;
bool g_enabled = false;
bool g_testHooks = false;
std::wstring g_measurementId;
std::wstring g_apiSecret;
std::wstring g_appVersion;
std::wstring g_appBuildHash;
std::wstring g_installerVersion;
std::wstring g_installerCommitHash;
std::wstring g_installType;
std::wstring g_mode = L"modern";
std::wstring g_clientId;
std::wstring g_sessionId;
std::wstring g_osInfo;
unsigned long long g_processTick = 0;
unsigned long long g_installStartedTick = 0;

long long NowMs() {
    return std::chrono::duration_cast<std::chrono::milliseconds>(
               std::chrono::system_clock::now().time_since_epoch())
        .count();
}

std::string Utf8(const std::wstring& s) {
    if (s.empty()) return {};
    const int n = WideCharToMultiByte(CP_UTF8, 0, s.c_str(), static_cast<int>(s.size()), nullptr, 0, nullptr, nullptr);
    std::string out(static_cast<size_t>(n), '\0');
    if (n > 0) WideCharToMultiByte(CP_UTF8, 0, s.c_str(), static_cast<int>(s.size()), out.data(), n, nullptr, nullptr);
    return out;
}

std::string Sha256Hex(const std::string& data) {
    BCRYPT_ALG_HANDLE alg = nullptr;
    if (BCryptOpenAlgorithmProvider(&alg, BCRYPT_SHA256_ALGORITHM, nullptr, 0) != 0) return {};
    BYTE hash[32] = {};
    const NTSTATUS st = BCryptHash(
        alg, nullptr, 0, reinterpret_cast<PUCHAR>(const_cast<char*>(data.data())),
        static_cast<ULONG>(data.size()), hash, sizeof(hash));
    BCryptCloseAlgorithmProvider(alg, 0);
    if (st != 0) return {};
    static const char hex[] = "0123456789abcdef";
    std::string out(64, '0');
    for (int i = 0; i < 32; ++i) {
        out[static_cast<size_t>(i * 2)] = hex[hash[i] >> 4];
        out[static_cast<size_t>(i * 2 + 1)] = hex[hash[i] & 0x0f];
    }
    return out;
}

// Same value as node-machine-id's machineId(): SHA-256 of the lowercased MachineGuid (no whitespace).
std::wstring ClientId() {
    HKEY key = nullptr;
    if (RegOpenKeyExW(HKEY_LOCAL_MACHINE, L"SOFTWARE\\Microsoft\\Cryptography", 0,
                      KEY_READ | KEY_WOW64_64KEY, &key) != ERROR_SUCCESS) {
        return {};
    }
    wchar_t buf[256] = {};
    DWORD size = sizeof(buf), type = 0;
    const LSTATUS status = RegQueryValueExW(key, L"MachineGuid", nullptr, &type, reinterpret_cast<LPBYTE>(buf), &size);
    RegCloseKey(key);
    if (status != ERROR_SUCCESS || (type != REG_SZ && type != REG_EXPAND_SZ)) return {};
    std::string guid;
    const size_t maxChars = (std::min)(static_cast<size_t>(size / sizeof(wchar_t)), static_cast<size_t>(255));
    for (size_t i = 0; i < maxChars && buf[i] != L'\0'; ++i) {
        wchar_t c = buf[i];
        if (c <= L' ') continue;
        if (c >= L'A' && c <= L'Z') c = static_cast<wchar_t>(c - L'A' + L'a');
        if (c > 0x7e) return {};
        guid.push_back(static_cast<char>(c));
    }
    if (guid.empty()) return {};
    const std::string hex = Sha256Hex(guid);
    return hex.empty() ? std::wstring() : std::wstring(hex.begin(), hex.end());
}

std::wstring OsInfo() {
    OSVERSIONINFOW vi{};
    vi.dwOSVersionInfoSize = sizeof(vi);
    if (HMODULE nt = GetModuleHandleW(L"ntdll.dll")) {
        using RtlGetVersionFn = LONG(WINAPI*)(OSVERSIONINFOW*);
        auto fn = reinterpret_cast<RtlGetVersionFn>(
            reinterpret_cast<void*>(GetProcAddress(nt, "RtlGetVersion")));
        if (fn) fn(&vi);
    }
    SYSTEM_INFO si{};
    GetNativeSystemInfo(&si);
    const wchar_t* arch = L"ia32";
    if (si.wProcessorArchitecture == PROCESSOR_ARCHITECTURE_AMD64) arch = L"x64";
    else if (si.wProcessorArchitecture == PROCESSOR_ARCHITECTURE_ARM64) arch = L"arm64";
    return L"Windows_NT | " + std::to_wstring(vi.dwMajorVersion) + L"." + std::to_wstring(vi.dwMinorVersion) +
           L"." + std::to_wstring(vi.dwBuildNumber) + L" | " + arch;
}

std::wstring Esc(const std::wstring& s) {
    std::wstring out;
    out.reserve(s.size() + 4);
    for (wchar_t c : s) {
        if (c == L'"' || c == L'\\') {
            out.push_back(L'\\');
            out.push_back(c);
        } else if (c < 0x20) {
            wchar_t tmp[8] = {};
            _snwprintf_s(tmp, _countof(tmp), _TRUNCATE, L"\\u%04x", static_cast<unsigned>(c));
            out += tmp;
        } else {
            out.push_back(c);
        }
    }
    return out;
}

bool AllowedEvent(const std::wstring& name) {
    static const wchar_t* const kEvents[] = {
        L"installer_started",
        L"installer_agreement_accepted",
        L"installer_agreement_declined",
        L"installer_agreement_read_not_finished",
        L"installer_install_completed",
        L"installer_finish_clicked",
        L"installer_install_failed",
        L"installer_cancelled",
        L"uninstaller_completed",
        L"uninstaller_feedback_clicked",
        L"uninstaller_cleared_config",
    };
    for (const wchar_t* event : kEvents) {
        if (name == event) return true;
    }
    return false;
}

// 0 = unknown/rejected, 1 = string, 2 = non-negative integer.
int ParamKind(const std::wstring& key) {
    static const wchar_t* const kStrings[] = {
        L"install_scope", L"install_type", L"failure_reason", L"cancel_stage", L"finish_action",
    };
    for (const wchar_t* k : kStrings) {
        if (key == k) return 1;
    }
    static const wchar_t* const kNumbers[] = {
        L"clean_install", L"clean_uninstall", L"open_website", L"feedback_checked", L"unchecked_count",
    };
    for (const wchar_t* k : kNumbers) {
        if (key == k) return 2;
    }
    return 0;
}

bool ValidValue(int kind, const std::wstring& value) {
    if (kind == 2) {
        if (value.empty() || value.size() > 18) return false;
        for (wchar_t c : value) {
            if (c < L'0' || c > L'9') return false;
        }
        return true;
    }
    if (value.empty() || value.size() > 100) return false;
    for (wchar_t c : value) {
        if (c < 0x20 || c == 0x7f || c == L'\\' || c == L'/') return false;
    }
    return true;
}

bool HasParam(const Params& params, const wchar_t* key) {
    for (const auto& p : params) {
        if (p.first == key) return true;
    }
    return false;
}

std::wstring CollectUrl() {
    return L"https://www.google-analytics.com/mp/collect?measurement_id=" + g_measurementId +
           L"&api_secret=" + g_apiSecret;
}

bool AppendRecord(const wchar_t* path, const std::wstring& body) {
    const std::string bytes = Utf8(L"url=" + CollectUrl() + L"\r\nbody=" + body + L"\r\n");
    HANDLE f = CreateFileW(path, FILE_APPEND_DATA, FILE_SHARE_READ, nullptr, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (f == INVALID_HANDLE_VALUE) return false;
    DWORD written = 0;
    const bool ok = WriteFile(f, bytes.data(), static_cast<DWORD>(bytes.size()), &written, nullptr) &&
                    written == bytes.size();
    CloseHandle(f);
    return ok;
}

void SendHttp(const std::wstring& body) {
    std::wstring host = L"www.google-analytics.com";
    std::wstring path = L"/mp/collect?measurement_id=" + g_measurementId + L"&api_secret=" + g_apiSecret;
    INTERNET_PORT port = INTERNET_DEFAULT_HTTPS_PORT;
    DWORD flags = WINHTTP_FLAG_SECURE;
    wchar_t endpoint[2048] = {};
    if (g_testHooks && GetEnvironmentVariableW(L"DUI_GTAG_ENDPOINT", endpoint, _countof(endpoint)) > 0) {
        URL_COMPONENTS uc{};
        uc.dwStructSize = sizeof(uc);
        wchar_t hostBuf[256] = {};
        wchar_t pathBuf[1536] = {};
        uc.lpszHostName = hostBuf;
        uc.dwHostNameLength = _countof(hostBuf);
        uc.lpszUrlPath = pathBuf;
        uc.dwUrlPathLength = _countof(pathBuf);
        if (WinHttpCrackUrl(endpoint, 0, 0, &uc)) {
            host = hostBuf;
            path = pathBuf;
            port = uc.nPort;
            flags = uc.nScheme == INTERNET_SCHEME_HTTPS ? WINHTTP_FLAG_SECURE : 0;
        }
    }
    HINTERNET session = WinHttpOpen(L"GeekGeekRun-Installer/1.0", WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
                                    WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    if (!session) {
        session = WinHttpOpen(L"GeekGeekRun-Installer/1.0", WINHTTP_ACCESS_TYPE_DEFAULT_PROXY,
                              WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    }
    if (!session) return;
    WinHttpSetTimeouts(session, 1000, 1000, 1000, 1000);
    HINTERNET connect = WinHttpConnect(session, host.c_str(), port, 0);
    if (connect) {
        HINTERNET request = WinHttpOpenRequest(connect, L"POST", path.c_str(), nullptr, WINHTTP_NO_REFERER,
                                               WINHTTP_DEFAULT_ACCEPT_TYPES, flags);
        if (request) {
            const std::string bytes = Utf8(body);
            WinHttpSendRequest(request, L"Content-Type: application/json; charset=utf-8\r\n", static_cast<DWORD>(-1L),
                               const_cast<char*>(bytes.data()), static_cast<DWORD>(bytes.size()),
                               static_cast<DWORD>(bytes.size()), 0);
            WinHttpReceiveResponse(request, nullptr);
            WinHttpCloseHandle(request);
        }
        WinHttpCloseHandle(connect);
    }
    WinHttpCloseHandle(session);
}

void Worker() {
    for (;;) {
        try {
            std::wstring body;
            {
                std::unique_lock<std::mutex> lock(g_mu);
                g_cv.wait(lock, [] { return g_stop || !g_queue.empty(); });
                if (g_queue.empty()) {
                    if (g_stop) return;
                    continue;
                }
                body = std::move(g_queue.front());
                g_queue.pop_front();
                g_inFlight = true;
            }
            try {
                SendHttp(body);
            } catch (...) {
                // Network/WinHTTP failures are already return-code based; swallow any allocation failure too.
            }
            {
                std::lock_guard<std::mutex> lock(g_mu);
                g_inFlight = false;
                if (g_queue.empty()) g_cv.notify_all();
            }
        } catch (...) {
            // Never let an exception cross the worker-thread boundary (that would terminate the installer).
            try {
                std::lock_guard<std::mutex> lock(g_mu);
                g_inFlight = false;
                g_cv.notify_all();
            } catch (...) {
            }
            return;
        }
    }
}

std::wstring BuildBody(const std::wstring& name, const Params& params) {
    const bool installerEvent = name.rfind(L"installer_", 0) == 0;
    std::wstring json = L"{\"client_id\":\"" + g_clientId + L"\",\"events\":[{\"name\":\"" + name + L"\",\"params\":{";
    bool first = true;
    auto add = [&](const std::wstring& key, const std::wstring& value, bool number) {
        if (!first) json += L",";
        first = false;
        json += L"\"" + key + L"\":";
        json += number ? value : L"\"" + Esc(value) + L"\"";
    };
    add(L"app_version", g_appVersion, false);
    add(L"app_build_hash", g_appBuildHash, false);
    add(L"installer_version", g_installerVersion, false);
    add(L"installer_commit_hash", g_installerCommitHash, false);
    add(L"os_info", g_osInfo, false);
    add(L"t", std::to_wstring(NowMs()), true);
    add(L"session_id", g_sessionId, false);
    add(L"engagement_time_msec", L"100", true);
    if (!g_mode.empty()) add(L"ui_mode", g_mode, false);
    if (installerEvent && !g_installType.empty() && !HasParam(params, L"install_type")) {
        add(L"install_type", g_installType, false);
    }
    for (const auto& p : params) {
        const int kind = ParamKind(p.first);
        if (kind == 0 || !ValidValue(kind, p.second)) return {};
        add(p.first, p.second, kind == 2);
    }
    if (name == L"installer_started") g_installStartedTick = GetTickCount64();
    const bool needsDuration = name == L"installer_install_completed" || name == L"installer_install_failed" ||
                               name == L"installer_cancelled" || name == L"uninstaller_completed" ||
                               name == L"uninstaller_feedback_clicked" || name == L"uninstaller_cleared_config";
    if (needsDuration && !HasParam(params, L"duration_msec")) {
        const unsigned long long start = installerEvent ? g_installStartedTick : g_processTick;
        const unsigned long long now = GetTickCount64();
        add(L"duration_msec", std::to_wstring(now >= start ? now - start : 0), true);
    }
    json += L"}}]}";
    return json;
}

}  // namespace

bool Init(const std::wstring& measurementId, const std::wstring& apiSecret, const std::wstring& appVersion,
          const std::wstring& appBuildHash, const std::wstring& installerVersion,
          const std::wstring& installerCommitHash, const std::wstring& installType, bool testHooks) {
    try {
        std::lock_guard<std::mutex> lock(g_mu);
        g_enabled = false;
        g_testHooks = testHooks;
        if (measurementId.empty() || apiSecret.empty()) return false;
        const std::wstring clientId = ClientId();
        if (clientId.empty()) return false;
        g_measurementId = measurementId;
        g_apiSecret = apiSecret;
        g_appVersion = appVersion;
        g_appBuildHash = appBuildHash;
        g_installerVersion = installerVersion;
        g_installerCommitHash = installerCommitHash;
        g_installType = installType;
        g_clientId = clientId;
        const long long now = NowMs();
        g_sessionId = std::to_wstring(now);
        g_osInfo = OsInfo();
        g_processTick = GetTickCount64();
        g_installStartedTick = g_processTick;
        g_enabled = true;
        return true;
    } catch (...) {
        return false;
    }
}

void SetMode(const std::wstring& mode) {
    if (mode != L"modern" && mode != L"native" && mode != L"silent") return;
    try {
        std::lock_guard<std::mutex> lock(g_mu);
        g_mode = mode;
    } catch (...) {
    }
}

bool Track(const std::wstring& name, const Params& params) {
    try {
        std::lock_guard<std::mutex> lock(g_mu);
        if (!g_enabled || !AllowedEvent(name)) return false;
        std::wstring body = BuildBody(name, params);
        if (body.empty()) return false;
        if (g_testHooks) {
            wchar_t record[MAX_PATH * 4] = {};
            if (GetEnvironmentVariableW(L"DUI_GTAG_RECORD", record, _countof(record)) > 0) {
                return AppendRecord(record, body);
            }
        }
        if (g_queue.size() >= 32) return false;
        g_queue.push_back(std::move(body));
        if (!g_worker.joinable()) {
            g_stop = false;
            g_worker = std::thread(Worker);
        }
        g_cv.notify_one();
        return true;
    } catch (...) {
        return false;
    }
}

bool TrackKv(const std::wstring& name, const std::wstring& kv) {
    try {
        Params params;
        size_t pos = 0;
        while (pos < kv.size()) {
            size_t end = kv.find(L';', pos);
            if (end == std::wstring::npos) end = kv.size();
            const std::wstring part = kv.substr(pos, end - pos);
            if (!part.empty()) {
                const size_t eq = part.find(L'=');
                if (eq == std::wstring::npos || eq == 0) return false;
                params.emplace_back(part.substr(0, eq), part.substr(eq + 1));
            }
            pos = end + 1;
        }
        return Track(name, params);
    } catch (...) {
        return false;
    }
}

void Flush(int timeoutMs) {
    try {
        std::unique_lock<std::mutex> lock(g_mu);
        if (!g_enabled || !g_worker.joinable()) return;
        if (timeoutMs < 0) timeoutMs = 0;
        g_cv.wait_for(lock, std::chrono::milliseconds(timeoutMs),
                      [] { return g_queue.empty() && !g_inFlight; });
    } catch (...) {
    }
}

void Shutdown() {
    try {
        {
            std::lock_guard<std::mutex> lock(g_mu);
            g_enabled = false;
            g_stop = true;
            g_queue.clear();
        }
        g_cv.notify_all();
        if (g_worker.joinable()) g_worker.join();
    } catch (...) {
    }
}

}  // namespace dui::analytics
