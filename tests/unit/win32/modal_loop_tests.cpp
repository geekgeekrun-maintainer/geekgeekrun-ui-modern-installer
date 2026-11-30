// Page transitions fade through modal::RunFor(). A producer that posts the next message while its own
// message is being handled keeps the queue from ever running empty - a COM call flood on the OLE
// main-thread window did exactly that on a product install (2026-11-28): the drain loop never ended, so
// ShowPage() / ShowFinish() never returned, NSIS stayed inside the plugin call and the window froze at
// the fade's half opacity. RunFor has to keep its budget in that situation.
#include <doctest/doctest.h>

#include <windows.h>

#include <atomic>

#include "app/ModalLoop.h"

namespace {

constexpr UINT kFlood = WM_APP + 0x51;  // private to this test
constexpr DWORD kBudgetMs = 60;
constexpr DWORD kGiveUpMs = 3000;  // far beyond the budget: only a stuck pump reaches it

struct Flood {
    HWND hwnd = nullptr;
    HANDLE finished = nullptr;  // signalled once RunFor returned (or the thread could not set up)
    std::atomic<bool> returned{false};
    std::atomic<DWORD> elapsedMs{0};
    std::atomic<long> dispatched{0};
    std::atomic<DWORD> setupError{0};
};

LRESULT CALLBACK FloodProc(HWND hwnd, UINT msg, WPARAM wparam, LPARAM lparam) {
    if (msg != kFlood) return DefWindowProcW(hwnd, msg, wparam, lparam);
    auto* flood = reinterpret_cast<Flood*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    if (flood) {
        flood->dispatched.fetch_add(1, std::memory_order_relaxed);
        PostMessageW(hwnd, kFlood, 0, 0);  // the next one is already queued when this one returns
    }
    return 0;
}

DWORD WINAPI PumpThread(void* param) {
    auto* flood = static_cast<Flood*>(param);
    WNDCLASSEXW wc{sizeof(wc)};
    wc.lpfnWndProc = FloodProc;
    wc.hInstance = GetModuleHandleW(nullptr);
    wc.lpszClassName = L"ModalLoopFloodTest";
    RegisterClassExW(&wc);  // a second run in the same process gets ERROR_CLASS_ALREADY_EXISTS, which is fine
    flood->hwnd = CreateWindowExW(0, wc.lpszClassName, L"", WS_POPUP, 0, 0, 0, 0, nullptr, nullptr, wc.hInstance,
                                  nullptr);
    if (!flood->hwnd) {
        flood->setupError.store(GetLastError());
        SetEvent(flood->finished);
        return 1;
    }
    SetWindowLongPtrW(flood->hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(flood));
    PostMessageW(flood->hwnd, kFlood, 0, 0);
    const DWORD start = GetTickCount();
    dui::modal::RunFor(kBudgetMs);
    flood->elapsedMs.store(GetTickCount() - start);
    flood->returned.store(true);
    DestroyWindow(flood->hwnd);
    SetEvent(flood->finished);
    return 0;
}

}  // namespace

TEST_CASE("RunFor keeps its budget while the queue never runs empty") {
    static Flood flood;  // never destroyed: a stuck thread would still be using it when the process exits
    flood.finished = CreateEventW(nullptr, FALSE, FALSE, nullptr);
    REQUIRE(flood.finished != nullptr);
    HANDLE thread = CreateThread(nullptr, 0, PumpThread, &flood, 0, nullptr);
    REQUIRE(thread != nullptr);

    const DWORD wait = WaitForSingleObject(flood.finished, kGiveUpMs);
    MESSAGE("messages dispatched while pumping: ", flood.dispatched.load(std::memory_order_relaxed));
    REQUIRE(wait == WAIT_OBJECT_0);  // a stuck drain loop is reported as a failure, not as a hanging test
    REQUIRE(flood.setupError.load() == 0);  // the flood window could not be created: case did not run
    REQUIRE(flood.returned.load());
    CHECK(flood.elapsedMs.load() <= 1000);  // budget plus generous scheduling slack, not "eventually"
    CloseHandle(thread);
}

TEST_CASE("RunFor still stops early when done() is already true") {
    const DWORD start = GetTickCount();
    dui::modal::RunFor(5000, [] { return true; });
    CHECK(GetTickCount() - start < 1000);
}
