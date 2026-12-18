#include "controls/CarouselUI.h"

#include <cmath>

#include "a11y/AccessibleWindow.h"
#include "app/Log.h"
#include "controls/BasicControls.h"
#include "controls/ImageCache.h"
#include "core/Scale.h"

namespace dui {
namespace {
constexpr UINT kTimer = 1;
constexpr UINT kFadeTimerMs = 10;   // only during a fade (rounds to one 15.6 ms USER tick, research R5)
constexpr UINT kIdleTimerMs = 100;  // checks the 4 s boundary; the page is not repainted while idle
using Clock = core::CarouselModel::Clock;

// Slide layout at 96 DPI (760 x 415 carousel area). Shared by every slide so the illustration column
// never jumps between slides; the text layer matches the supplied design figures.
constexpr float kArtCenterX = 203.0f;
constexpr float kArtCenterY = 207.5f;
// Every carousel_artN asset is a 300 x 300 transparent canvas whose content has been pre-scaled to the
// same visible area and positioned so its alpha-weighted optical centre sits at the canvas centre. Drawing
// all canvases at one size/centre therefore keeps the illustrations optically aligned while switching.
constexpr float kArtCanvas = 300.0f;
constexpr float kTextLeft = 401.0f;
constexpr float kTitleTop = 141.0f;
constexpr float kTitlePitch = 31.2f;
constexpr float kBodyGap = 9.8f;
constexpr float kBodyPitch = 21.65f;
constexpr float kTextWidth = 340.0f;
constexpr float kTextHeight = 40.0f;
constexpr int kFontTitle = 8;  // Microsoft YaHei UI 24 px bold (window.xml)
constexpr int kFontBody = 4;   // Microsoft YaHei UI 12 px regular

std::vector<std::wstring> SplitList(const std::wstring& value) {
    std::vector<std::wstring> out;
    size_t start = 0;
    while (start <= value.size()) {
        const size_t end = value.find(L';', start);
        std::wstring item = value.substr(start, end == std::wstring::npos ? std::wstring::npos : end - start);
        if (!item.empty()) out.push_back(std::move(item));
        if (end == std::wstring::npos) break;
        start = end + 1;
    }
    return out;
}

std::vector<std::wstring> SplitLines(const std::wstring& raw) {
    // Language XML attributes cannot carry real newlines, so the packs use the two-character escape "\n".
    std::wstring text;
    text.reserve(raw.size());
    for (size_t i = 0; i < raw.size(); ++i) {
        if (raw[i] == L'\\' && i + 1 < raw.size() && raw[i + 1] == L'n') {
            text.push_back(L'\n');
            ++i;
        } else {
            text.push_back(raw[i]);
        }
    }
    std::vector<std::wstring> lines;
    std::wstring line;
    for (wchar_t ch : text) {
        if (ch == L'\n' || ch == L'\r') {
            if (!line.empty()) lines.push_back(line);
            line.clear();
        } else {
            line.push_back(ch);
        }
    }
    if (!line.empty()) lines.push_back(line);
    return lines;
}
}  // namespace

CarouselUI::~CarouselUI() { ClearCache(); }

LPVOID CarouselUI::GetInterface(LPCTSTR name) {
    if (_tcsicmp(name, L"Carousel") == 0) return this;
    if (_tcsicmp(name, a11y::kAccProvider) == 0) return static_cast<a11y::IAccProvider*>(this);
    return CControlUI::GetInterface(name);
}

void CarouselUI::SetAttribute(LPCTSTR name, LPCTSTR value) {
    if (_tcsicmp(name, L"image") == 0) {
        background_ = value;
        ClearCache();
    } else if (_tcsicmp(name, L"slides") == 0) {
        slides_ = SplitList(value);
        cache_.assign(slides_.size(), SlideBitmap{});
        model_.SetCount(static_cast<int>(slides_.size()));
    } else if (_tcsicmp(name, L"texts") == 0) {
        textKeys_ = SplitList(value);
        ClearCache();
    } else {
        CControlUI::SetAttribute(name, value);
    }
}

void CarouselUI::ClearCache() {
    for (auto& item : cache_) {
        if (item.bmp) DeleteObject(item.bmp);
        item.bmp = nullptr;
    }
    cache_.clear();
    if (!slides_.empty()) cache_.assign(slides_.size(), SlideBitmap{});
}

void CarouselUI::Start() {
    Log(L"carousel start (count %d)", model_.Count());
    ClearCache();  // language / DPI may have changed since the previous progress page
    model_.Start(Clock::now());
    lastIndex_ = 0;
    fading_ = false;
    EnsureTimer(kIdleTimerMs);
    Invalidate();
}

void CarouselUI::Stop() {
    model_.Stop();
    fading_ = false;
    StopTimer();
    ClearCache();
}

void CarouselUI::EnsureTimer(UINT ms) {
    if (!m_pManager) return;
    if (timerOn_ && timerMs_ == ms) return;
    // CPaintManagerUI::SetTimer returns false while the same timer is active; it does not
    // change the interval. Kill it first so a 100 ms idle check can become a 10 ms fade timer.
    if (timerOn_) StopTimer();
    m_pManager->SetTimer(this, kTimer, ms);
    timerOn_ = true;
    timerMs_ = ms;
}

void CarouselUI::StopTimer() {
    if (!m_pManager || !timerOn_) return;
    m_pManager->KillTimer(this, kTimer);
    timerOn_ = false;
    timerMs_ = 0;
}

void CarouselUI::OnIndexChanged() {
    if (model_.Index() == lastIndex_) return;
    Log(L"carousel %d -> %d", lastIndex_, model_.Index());
    lastIndex_ = model_.Index();
    Invalidate();
    a11y::NotifyValueChange(this);
}

void CarouselUI::DoEvent(TEventUI& event) {
    if (event.Type == UIEVENT_TIMER && event.wParam == kTimer) {
        const auto now = Clock::now();
        const bool wasFading = fading_;
        model_.Tick(now);
        OnIndexChanged();
        if (model_.IsAnimating(now)) {
            fading_ = true;
            EnsureTimer(kFadeTimerMs);
            Invalidate();
        } else {
            // Draw the fade's final frame at full opacity, then sleep until the next 4 s boundary.
            if (wasFading) Invalidate();
            fading_ = false;
            EnsureTimer(kIdleTimerMs);
        }
        return;
    }
    CControlUI::DoEvent(event);
}

void CarouselUI::DrawTextLayer(HDC hDC, int index, int scalePercent) {
    if (!m_pManager || index < 0 || index >= static_cast<int>(textKeys_.size())) return;
    const std::wstring& prefix = textKeys_[index];
    if (prefix.empty()) return;
    const auto titleLines = SplitLines(LangText((prefix + L".title").c_str()));
    const auto bodyLines = SplitLines(LangText((prefix + L".body").c_str()));
    const Gdiplus::Color titleColor = gfx::ParseColor(L"#FF0A383C");
    const Gdiplus::Color bodyColor = gfx::ParseColor(L"#FF526C70");
    gfx::TextOptions opt;
    opt.align = DT_LEFT | DT_TOP;
    opt.wordBreak = false;
    opt.ellipsis = false;
    opt.prefix = false;

    const float x = core::ScaleF(kTextLeft, scalePercent);
    const float width = core::ScaleF(kTextWidth, scalePercent);
    const float height = core::ScaleF(kTextHeight, scalePercent);
    const float pitch = core::ScaleF(kTitlePitch, scalePercent);
    float y = core::ScaleF(kTitleTop, scalePercent);
    for (const auto& line : titleLines) {
        gfx::DrawText(hDC, m_pManager, kFontTitle, line, Gdiplus::RectF(x, y, width, height), titleColor, opt);
        y += pitch;
    }
    y += core::ScaleF(kBodyGap, scalePercent);
    const float bodyPitch = core::ScaleF(kBodyPitch, scalePercent);
    for (const auto& line : bodyLines) {
        gfx::DrawText(hDC, m_pManager, kFontBody, line, Gdiplus::RectF(x, y, width, height), bodyColor, opt);
        y += bodyPitch;
    }
}

HBITMAP CarouselUI::ComposeSlide(HDC hDC, int index, int w, int h, int scalePercent) {
    if (w <= 0 || h <= 0) return nullptr;
    void* bits = nullptr;
    HBITMAP dib = gfx::CreateDib(w, h, &bits);
    if (!dib) return nullptr;
    HDC mem = CreateCompatibleDC(hDC);
    HGDIOBJ old = SelectObject(mem, dib);

    // Layer 1: shared background (opaque photo / gradient, cover-fitted).
    HBITMAP bg = background_.empty() ? nullptr : images::GetCover(background_, w, h, scalePercent);
    if (bg) {
        HDC bgDc = CreateCompatibleDC(hDC);
        HGDIOBJ oldBg = SelectObject(bgDc, bg);
        BitBlt(mem, 0, 0, w, h, bgDc, 0, 0, SRCCOPY);
        SelectObject(bgDc, oldBg);
        DeleteDC(bgDc);
    } else {
        DrawPlaceholder(mem, RECT{0, 0, w, h});
    }

    // Layer 2: transparent illustration, same height and centre for every slide.
    if (index >= 0 && index < static_cast<int>(slides_.size())) {
        auto art = images::Load(slides_[index], scalePercent);
        if (art) {
            Gdiplus::Graphics g(mem);
            g.SetSmoothingMode(Gdiplus::SmoothingModeHighQuality);
            g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
            g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);
            g.SetCompositingQuality(Gdiplus::CompositingQualityHighQuality);
            const float artH = core::ScaleF(kArtCanvas, scalePercent);
            const float aspect = art->GetHeight() > 0
                                     ? static_cast<float>(art->GetWidth()) / static_cast<float>(art->GetHeight())
                                     : 1.0f;
            const float artW = artH * aspect;
            const float cx = core::ScaleF(kArtCenterX, scalePercent);
            const float cy = core::ScaleF(kArtCenterY, scalePercent);
            const Gdiplus::RectF dst(cx - artW / 2.0f, cy - artH / 2.0f, artW, artH);
            Gdiplus::ImageAttributes attrs;
            attrs.SetWrapMode(Gdiplus::WrapModeTileFlipXY);  // no dark fringes at the edges
            g.DrawImage(art.get(), dst, 0.0f, 0.0f, static_cast<float>(art->GetWidth()),
                        static_cast<float>(art->GetHeight()), Gdiplus::UnitPixel, &attrs);
        }
    }

    // Layer 3: text from the language pack.
    DrawTextLayer(mem, index, scalePercent);

    GdiFlush();
    SelectObject(mem, old);
    DeleteDC(mem);
    auto* px = static_cast<DWORD*>(bits);
    for (int i = 0; i < w * h; ++i) px[i] |= 0xFF000000;  // layered window expects opaque pixels
    return dib;
}

HBITMAP CarouselUI::GetSlideBitmap(HDC hDC, int index, int w, int h, int scalePercent) {
    if (index < 0 || index >= static_cast<int>(cache_.size())) return nullptr;
    SlideBitmap& item = cache_[index];
    if (item.bmp && item.w == w && item.h == h && item.scale == scalePercent) return item.bmp;
    if (item.bmp) DeleteObject(item.bmp);
    item.bmp = ComposeSlide(hDC, index, w, h, scalePercent);
    item.w = w;
    item.h = h;
    item.scale = scalePercent;
    return item.bmp;
}

void CarouselUI::DrawSlide(HDC hDC, int index, BYTE alpha) {
    const int w = m_rcItem.right - m_rcItem.left, h = m_rcItem.bottom - m_rcItem.top;
    HBITMAP bmp = GetSlideBitmap(hDC, index, w, h, gfx::ScalePercent(this));
    if (!bmp) {
        if (alpha == 255) DrawPlaceholder(hDC, m_rcItem);
        return;
    }
    HDC mem = CreateCompatibleDC(hDC);
    HGDIOBJ old = SelectObject(mem, bmp);
    if (alpha == 255) {
        BitBlt(hDC, m_rcItem.left, m_rcItem.top, w, h, mem, 0, 0, SRCCOPY);
    } else {
        // Constant-alpha blend of an opaque bitmap: the window's alpha channel stays 255.
        const BLENDFUNCTION bf{AC_SRC_OVER, 0, alpha, 0};
        AlphaBlend(hDC, m_rcItem.left, m_rcItem.top, w, h, mem, 0, 0, w, h, bf);
    }
    SelectObject(mem, old);
    DeleteDC(mem);
}

bool CarouselUI::DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) {
    const auto now = Clock::now();
    if (model_.IsAnimating(now)) {
        // Cross-fade: the outgoing slide underneath, the incoming one blended over it.
        const double p = model_.FadeProgress(now);
        DrawSlide(hDC, model_.FromIndex(), 255);
        DrawSlide(hDC, model_.Index(), static_cast<BYTE>(std::lround(255.0 * p)));
    } else {
        DrawSlide(hDC, model_.Index(), 255);
    }
    return true;
}

void CarouselUI::CollectAccItems(std::vector<a11y::AccItem>& out) {
    a11y::AccItem slide;
    slide.control = this;
    slide.part = 0;
    slide.name = LangText(L"a11y.carousel");
    slide.role = ROLE_SYSTEM_GRAPHIC;
    slide.state = STATE_SYSTEM_READONLY;
    slide.value = std::to_wstring(model_.Index() + 1) + L"/" + std::to_wstring(model_.Count());
    slide.rc = m_rcItem;
    out.push_back(slide);
}

}  // namespace dui
