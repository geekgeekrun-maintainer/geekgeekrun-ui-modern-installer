#include "app/SurveyClient.h"

#include <winhttp.h>

#include <memory>

#include "app/Log.h"

#pragma comment(lib, "winhttp.lib")

namespace dui::survey {
namespace {
constexpr wchar_t kHost[] = L"127.0.0.1";
constexpr wchar_t kPath[] = L"/uninstall_survey";
constexpr int kTimeoutMs = 1000;

HANDLE g_thread = nullptr;

struct Request {
    std::string body;
};

void Send(const std::string& body) {
    // No proxy: the target is the loopback address.
    HINTERNET session = WinHttpOpen(L"DuiInstaller/1.1", WINHTTP_ACCESS_TYPE_NO_PROXY, WINHTTP_NO_PROXY_NAME,
                                    WINHTTP_NO_PROXY_BYPASS, 0);
    if (!session) return;
    WinHttpSetTimeouts(session, kTimeoutMs, kTimeoutMs, kTimeoutMs, kTimeoutMs);
    if (HINTERNET connect = WinHttpConnect(session, kHost, INTERNET_DEFAULT_HTTP_PORT, 0)) {
        if (HINTERNET request = WinHttpOpenRequest(connect, L"POST", kPath, nullptr, WINHTTP_NO_REFERER,
                                                   WINHTTP_DEFAULT_ACCEPT_TYPES, 0)) {
            static const wchar_t kHeaders[] = L"Content-Type: application/x-www-form-urlencoded; charset=UTF-8";
            const DWORD length = static_cast<DWORD>(body.size());
            const BOOL sent =
                WinHttpSendRequest(request, kHeaders, static_cast<DWORD>(-1), const_cast<char*>(body.data()), length,
                                   length, 0);
            Log(L"survey: POST %s", sent ? L"sent" : L"failed");
            if (sent) WinHttpReceiveResponse(request, nullptr);  // response is ignored; this only lets the server finish
            WinHttpCloseHandle(request);
        }
        WinHttpCloseHandle(connect);
    }
    WinHttpCloseHandle(session);
}

DWORD WINAPI ThreadProc(LPVOID param) {
    std::unique_ptr<Request> request(static_cast<Request*>(param));
    try {
        Send(request->body);
    } catch (...) {
    }
    return 0;
}
}  // namespace

void Post(const std::string& body) {
    auto request = std::make_unique<Request>(Request{body});
    HANDLE thread = CreateThread(nullptr, 0, ThreadProc, request.get(), 0, nullptr);
    if (!thread) return;
    request.release();  // owned by the thread now
    if (g_thread) CloseHandle(g_thread);
    g_thread = thread;
}

void WaitForPending(DWORD ms) {
    if (!g_thread) return;
    WaitForSingleObject(g_thread, ms);
    CloseHandle(g_thread);
    g_thread = nullptr;
}

}  // namespace dui::survey
