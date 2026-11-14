// ABCD demo payload: a minimal Per-Monitor-v2 aware Win32 window used to verify the installer.
#include <windows.h>
#include <shellapi.h>

namespace {

constexpr wchar_t kClassName[] = L"AbcdDemoWindow";

// --ignore-installer-request-quit: test-only, the window refuses WM_CLOSE, so both the "关闭程序" path and
// taskkill without /F leave the product running and the installer has to fall through to /F (or report failure).
bool g_ignoreClose = false;

int Scale(HWND hwnd, int px96) {
    return MulDiv(px96, static_cast<int>(GetDpiForWindow(hwnd)), USER_DEFAULT_SCREEN_DPI);
}

HFONT CreateUiFont(HWND hwnd) {
    LOGFONTW lf{};
    lf.lfHeight = -Scale(hwnd, 20);
    lf.lfWeight = FW_SEMIBOLD;
    lf.lfQuality = CLEARTYPE_QUALITY;
    wcscpy_s(lf.lfFaceName, L"Segoe UI");
    return CreateFontIndirectW(&lf);
}

LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam) {
    static HFONT font = nullptr;
    switch (msg) {
    case WM_CREATE:
        font = CreateUiFont(hwnd);
        return 0;
    case WM_DPICHANGED: {
        const RECT* suggested = reinterpret_cast<const RECT*>(lParam);
        SetWindowPos(hwnd, nullptr, suggested->left, suggested->top, suggested->right - suggested->left,
                     suggested->bottom - suggested->top, SWP_NOZORDER | SWP_NOACTIVATE);
        if (font) DeleteObject(font);
        font = CreateUiFont(hwnd);
        InvalidateRect(hwnd, nullptr, TRUE);
        return 0;
    }
    case WM_PAINT: {
        PAINTSTRUCT ps;
        HDC dc = BeginPaint(hwnd, &ps);
        RECT rc;
        GetClientRect(hwnd, &rc);
        HBRUSH bg = CreateSolidBrush(RGB(0x3D, 0x9A, 0xC6));
        FillRect(dc, &rc, bg);
        DeleteObject(bg);
        SetBkMode(dc, TRANSPARENT);
        SetTextColor(dc, RGB(255, 255, 255));
        HGDIOBJ old = SelectObject(dc, font);
        DrawTextW(dc, L"ABCD is running", -1, &rc, DT_CENTER | DT_VCENTER | DT_SINGLELINE);
        SelectObject(dc, old);
        EndPaint(hwnd, &ps);
        return 0;
    }
    case WM_CLOSE:
        if (g_ignoreClose) return 0;
        return DefWindowProcW(hwnd, msg, wParam, lParam);  // destroy the window: the graceful quit path
    case WM_DESTROY:
        if (font) DeleteObject(font);
        PostQuitMessage(0);
        return 0;
    default:
        return DefWindowProcW(hwnd, msg, wParam, lParam);
    }
}



// `abcd.exe --hook <context.ini> <result.ini>`: example of a lifecycle hook implemented by the product itself
// (specs/003-lifecycle-hooks, docs/hooks.md). Reads the context the installer wrote, does its work (here: just
// reports what it saw) and leaves a result for the installer. No window.
int RunHook(const wchar_t* contextFile, const wchar_t* resultFile) {
    wchar_t hook[128] = {}, installDir[MAX_PATH * 2] = {};
    GetPrivateProfileStringW(L"context", L"hook", L"", hook, ARRAYSIZE(hook), contextFile);
    GetPrivateProfileStringW(L"context", L"install_dir", L"", installDir, ARRAYSIZE(installDir), contextFile);
    if (!hook[0]) return 2;  // not a hook context
    // UTF-16LE with BOM so the INI API keeps every character.
    HANDLE f = CreateFileW(resultFile, GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (f == INVALID_HANDLE_VALUE) return 3;
    const wchar_t bom = 0xFEFF;
    DWORD written = 0;
    WriteFile(f, &bom, sizeof(bom), &written, nullptr);
    CloseHandle(f);
    WritePrivateProfileStringW(L"result", L"seen_hook", hook, resultFile);
    WritePrivateProfileStringW(L"result", L"seen_install_dir", installDir, resultFile);
    WritePrivateProfileStringW(L"result", L"keep.first_run", L"1", resultFile);
    return 0;
}

}  // namespace

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE, PWSTR, int showCmd) {
    int argc = 0;
    LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    if (argv && argc >= 4 && lstrcmpiW(argv[1], L"--hook") == 0) {
        const int code = RunHook(argv[2], argv[3]);
        LocalFree(argv);
        return code;
    }
    // `abcd.exe --installer-request-quit`: asked by the installer (PRODUCT_QUIT_ARGS) to quit so its files can be
    // replaced. A running instance gets WM_CLOSE - the same graceful path as a click on the close button - and this
    // second process only delivers it and exits. No window is created here.
    bool quitRequested = false;
    for (int i = 1; argv && i < argc; ++i) {
        if (lstrcmpiW(argv[i], L"--installer-request-quit") == 0) quitRequested = true;
        if (lstrcmpiW(argv[i], L"--ignore-installer-request-quit") == 0) g_ignoreClose = true;
    }
    if (quitRequested) {
        if (HWND running = FindWindowW(kClassName, nullptr)) PostMessageW(running, WM_CLOSE, 0, 0);
        LocalFree(argv);
        return 0;
    }
    if (argv) LocalFree(argv);
    WNDCLASSEXW wc{sizeof(wc)};
    wc.lpfnWndProc = WndProc;
    wc.hInstance = instance;
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.lpszClassName = kClassName;
    RegisterClassExW(&wc);

    HWND hwnd = CreateWindowExW(0, kClassName, L"ABCD Demo", WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT,
                                CW_USEDEFAULT, CW_USEDEFAULT, nullptr, nullptr, instance, nullptr);
    if (!hwnd) return 1;

    // Size the window in 96-DPI units, then center it on its monitor.
    const int w = Scale(hwnd, 480), h = Scale(hwnd, 300);
    MONITORINFO mi{sizeof(mi)};
    GetMonitorInfoW(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &mi);
    SetWindowPos(hwnd, nullptr, (mi.rcWork.left + mi.rcWork.right - w) / 2, (mi.rcWork.top + mi.rcWork.bottom - h) / 2,
                 w, h, SWP_NOZORDER);
    ShowWindow(hwnd, showCmd);

    MSG msg;
    while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
    return static_cast<int>(msg.wParam);
}
