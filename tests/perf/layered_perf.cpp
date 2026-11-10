// Spike R5 (T010): frame pacing / CPU of a 760x490 DuiLib *layered* window at 250% scale while a
// slide transition (two full-width bitmaps moving horizontally) and a gradient progress bar with a
// shimmer highlight animate continuously. Usage: layered_perf.exe [seconds=60] [scale=250]
#include <UIlib.h>

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <vector>

using namespace DuiLib;

namespace {

LARGE_INTEGER g_freq;
std::vector<double> g_frameMs;
LARGE_INTEGER g_lastFrame{};
double g_seconds = 60.0;
int g_scale = 250;
UINT g_timerMs = 10;

double NowMs() {
    LARGE_INTEGER t;
    QueryPerformanceCounter(&t);
    return t.QuadPart * 1000.0 / g_freq.QuadPart;
}

HBITMAP MakeSlide(int w, int h, COLORREF a, COLORREF b) {
    BITMAPINFO bi{};
    bi.bmiHeader.biSize = sizeof(bi.bmiHeader);
    bi.bmiHeader.biWidth = w;
    bi.bmiHeader.biHeight = -h;
    bi.bmiHeader.biPlanes = 1;
    bi.bmiHeader.biBitCount = 32;
    void* bits = nullptr;
    HBITMAP bmp = CreateDIBSection(nullptr, &bi, DIB_RGB_COLORS, &bits, nullptr, 0);
    auto* px = static_cast<DWORD*>(bits);
    for (int y = 0; y < h; ++y)
        for (int x = 0; x < w; ++x) {
            const double t = (x + y * 0.4) / (w + h * 0.4);
            const BYTE r = static_cast<BYTE>(GetRValue(a) + (GetRValue(b) - GetRValue(a)) * t);
            const BYTE g = static_cast<BYTE>(GetGValue(a) + (GetGValue(b) - GetGValue(a)) * t);
            const BYTE bl = static_cast<BYTE>(GetBValue(a) + (GetBValue(b) - GetBValue(a)) * t);
            px[y * w + x] = 0xFF000000 | (r << 16) | (g << 8) | bl;
        }
    return bmp;
}

class AnimUI : public CControlUI {
public:
    void DoInit() override {
        m_pManager->SetTimer(this, 1, g_timerMs);
        m_start = NowMs();
    }
    void DoEvent(TEventUI& e) override {
        if (e.Type == UIEVENT_TIMER) {
            Invalidate();
            if (NowMs() - m_start > g_seconds * 1000.0) PostQuitMessage(0);
            return;
        }
        CControlUI::DoEvent(e);
    }
    bool DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStop) override {
        const RECT rc = m_rcItem;
        const int w = rc.right - rc.left, h = rc.bottom - rc.top;
        const int barH = GetManager()->GetDPIObj()->Scale(14);
        const int slideH = h - barH - GetManager()->GetDPIObj()->Scale(75);
        if (!m_slideA || m_w != w || m_h != slideH) {
            if (m_slideA) DeleteObject(m_slideA), DeleteObject(m_slideB);
            m_slideA = MakeSlide(w, slideH, RGB(0x3D, 0x9A, 0xC6), RGB(0xA0, 0x00, 0x5A));
            m_slideB = MakeSlide(w, slideH, RGB(0x5A, 0x40, 0xA0), RGB(0x20, 0xA0, 0x80));
            m_w = w;
            m_h = slideH;
        }
        // Continuous slide: offset cycles every 400 ms.
        const double t = fmod((NowMs() - m_start) / 400.0, 1.0);
        const int off = static_cast<int>(t * w);
        HDC mem = CreateCompatibleDC(hDC);
        HGDIOBJ old = SelectObject(mem, m_slideA);
        BitBlt(hDC, rc.left - off, rc.top, w, slideH, mem, 0, 0, SRCCOPY);
        SelectObject(mem, m_slideB);
        BitBlt(hDC, rc.left + w - off, rc.top, w, slideH, mem, 0, 0, SRCCOPY);
        SelectObject(mem, old);
        DeleteDC(mem);

        Gdiplus::Graphics g(hDC);
        g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
        const float barY = static_cast<float>(rc.top + slideH);
        const float filled = static_cast<float>(w) * 0.4f;
        Gdiplus::SolidBrush track(Gdiplus::Color(0x66, 0xFF, 0xFF, 0xFF));
        g.FillRectangle(&track, Gdiplus::RectF(rc.left + filled, barY, w - filled, (float)barH));
        Gdiplus::LinearGradientBrush fill(Gdiplus::PointF((float)rc.left, barY), Gdiplus::PointF(rc.left + filled, barY),
                                          Gdiplus::Color(255, 0x00, 0x70, 0xC0), Gdiplus::Color(255, 0x00, 0xA8, 0x9C));
        g.FillRectangle(&fill, Gdiplus::RectF((float)rc.left, barY, filled, (float)barH));
        const float sx = rc.left + filled * static_cast<float>(fmod((NowMs() - m_start) / 1500.0, 1.0));
        Gdiplus::GraphicsPath path;
        path.AddEllipse(Gdiplus::RectF(sx - barH * 3.0f, barY - barH * 0.5f, barH * 6.0f, barH * 2.0f));
        Gdiplus::PathGradientBrush shine(&path);
        shine.SetCenterColor(Gdiplus::Color(0xC0, 0xFF, 0xFF, 0xFF));
        Gdiplus::Color edge(0, 0xFF, 0xFF, 0xFF);
        int n = 1;
        shine.SetSurroundColors(&edge, &n);
        g.SetClip(Gdiplus::RectF((float)rc.left, barY, filled, (float)barH));
        g.FillPath(&shine, &path);
        g.ResetClip();
        Gdiplus::SolidBrush panel(Gdiplus::Color(255, 0xF5, 0xF5, 0xF5));
        g.FillRectangle(&panel, Gdiplus::RectF((float)rc.left, barY + barH, (float)w, (float)(rc.bottom - barY - barH)));

        LARGE_INTEGER now;
        QueryPerformanceCounter(&now);
        if (g_lastFrame.QuadPart) g_frameMs.push_back((now.QuadPart - g_lastFrame.QuadPart) * 1000.0 / g_freq.QuadPart);
        g_lastFrame = now;
        return true;
    }

private:
    double m_start = 0;
    HBITMAP m_slideA = nullptr, m_slideB = nullptr;
    int m_w = 0, m_h = 0;
};

class PerfWindow : public WindowImplBase {
public:
    LPCTSTR GetWindowClassName() const override { return _T("DuiPerfWindow"); }
    CPaintManagerUI* GetPaintManager() { return &m_pm; }
    CDuiString GetSkinFile() override {
        return _T("<?xml version=\"1.0\" encoding=\"utf-8\"?><Window size=\"760,490\" layered=\"true\" ")
               _T("roundcorner=\"8,8\"><VerticalLayout><Anim name=\"anim\"/></VerticalLayout></Window>");
    }
    CControlUI* CreateControl(LPCTSTR cls) override {
        if (_tcscmp(cls, _T("Anim")) == 0) return new AnimUI;
        return nullptr;
    }
};

}  // namespace

int main(int argc, char** argv) {
    if (argc > 1) g_seconds = atof(argv[1]);
    if (argc > 2) g_scale = atoi(argv[2]);
    if (argc > 3) g_timerMs = static_cast<UINT>(atoi(argv[3]));
    QueryPerformanceFrequency(&g_freq);
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    timeBeginPeriod(1);

    CPaintManagerUI::SetInstance(GetModuleHandle(nullptr));
    PerfWindow wnd;
    wnd.Create(nullptr, _T("layered_perf"), UI_WNDSTYLE_FRAME, WS_EX_WINDOWEDGE);
    wnd.GetPaintManager()->SetDPI(g_scale * 96 / 100);
    wnd.CenterWindow();
    wnd.ShowWindow(true);

    FILETIME c, e, k0, u0, k1, u1;
    GetProcessTimes(GetCurrentProcess(), &c, &e, &k0, &u0);
    const double wall0 = NowMs();
    CPaintManagerUI::MessageLoop();
    const double wall = NowMs() - wall0;
    GetProcessTimes(GetCurrentProcess(), &c, &e, &k1, &u1);
    auto ft = [](FILETIME f) { return (static_cast<ULONGLONG>(f.dwHighDateTime) << 32 | f.dwLowDateTime) / 10000.0; };
    const double cpuMs = (ft(k1) - ft(k0)) + (ft(u1) - ft(u0));
    SYSTEM_INFO si;
    GetSystemInfo(&si);

    std::sort(g_frameMs.begin(), g_frameMs.end());
    auto pct = [](double p) { return g_frameMs.empty() ? 0.0 : g_frameMs[static_cast<size_t>(p * (g_frameMs.size() - 1))]; };
    RECT wr;
    GetWindowRect(wnd.GetHWND(), &wr);
    printf("scale=%d%% window=%ldx%ld frames=%zu wall=%.1fs\n", g_scale, wr.right - wr.left, wr.bottom - wr.top,
           g_frameMs.size(), wall / 1000.0);
    printf("frame_ms p50=%.2f p95=%.2f p99=%.2f max=%.2f\n", pct(0.5), pct(0.95), pct(0.99), pct(1.0));
    printf("cpu_total=%.1f%% (of all %lu logical cores) cpu_one_core=%.1f%%\n",
           100.0 * cpuMs / wall / si.dwNumberOfProcessors, si.dwNumberOfProcessors, 100.0 * cpuMs / wall);
    timeEndPeriod(1);
    return 0;
}
