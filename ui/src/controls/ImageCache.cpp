#include "controls/ImageCache.h"

#include <shlwapi.h>

#include <list>
#include <memory>
#include <vector>

#include "app/Dui.h"
#include "app/Log.h"
#include "app/SkinResources.h"
#include "controls/Gfx.h"
#include "core/Scale.h"

namespace dui::images {
namespace {

struct Entry {
    std::wstring name;
    int w = 0, h = 0, asset = 0;
    HBITMAP bmp = nullptr;
};

std::list<Entry> g_cache;  // most recently used first
constexpr size_t kMaxEntries = 12;

std::unique_ptr<Gdiplus::Bitmap> Decode(const std::wstring& file) {
    std::vector<BYTE> bytes;
    if (!skin::ReadBytes(file, bytes)) return nullptr;
    IStream* stream = SHCreateMemStream(bytes.data(), static_cast<UINT>(bytes.size()));
    if (!stream) return nullptr;
    std::unique_ptr<Gdiplus::Bitmap> bmp(Gdiplus::Bitmap::FromStream(stream));
    stream->Release();
    if (!bmp || bmp->GetLastStatus() != Gdiplus::Ok) return nullptr;
    return bmp;
}

HBITMAP Render(Gdiplus::Bitmap& src, int w, int h) {
    Gdiplus::Bitmap target(w, h, PixelFormat32bppPARGB);
    {
        Gdiplus::Graphics g(&target);
        g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
        g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);
        g.SetCompositingMode(Gdiplus::CompositingModeSourceCopy);
        // Cover-fit: scale to fill, centre-crop the overflow.
        const float sw = static_cast<float>(src.GetWidth()), sh = static_cast<float>(src.GetHeight());
        const float scale = (std::max)(w / sw, h / sh);
        const float cw = w / scale, ch = h / scale;
        Gdiplus::ImageAttributes attrs;
        attrs.SetWrapMode(Gdiplus::WrapModeTileFlipXY);  // no dark fringes at the edges
        g.DrawImage(&src, Gdiplus::Rect(0, 0, w, h), static_cast<int>((sw - cw) / 2), static_cast<int>((sh - ch) / 2),
                    static_cast<int>(cw), static_cast<int>(ch), Gdiplus::UnitPixel, &attrs);
    }
    void* bits = nullptr;
    HBITMAP dib = gfx::CreateDib(w, h, &bits);
    if (!dib) return nullptr;
    Gdiplus::BitmapData data{};
    Gdiplus::Rect rect(0, 0, w, h);
    if (target.LockBits(&rect, Gdiplus::ImageLockModeRead, PixelFormat32bppPARGB, &data) == Gdiplus::Ok) {
        for (int y = 0; y < h; ++y) {
            auto* dst = static_cast<DWORD*>(bits) + static_cast<size_t>(y) * w;
            const auto* s = reinterpret_cast<const DWORD*>(static_cast<const BYTE*>(data.Scan0) + y * data.Stride);
            for (int x = 0; x < w; ++x) dst[x] = s[x] | 0xFF000000;  // photos are opaque
        }
        target.UnlockBits(&data);
    }
    return dib;
}

}  // namespace

std::wstring ScaledName(const std::wstring& name, int assetScale) {
    if (assetScale == 100) return name;
    const size_t dot = name.find_last_of(L'.');
    const size_t slash = name.find_last_of(L"/\\");
    if (dot == std::wstring::npos || (slash != std::wstring::npos && dot < slash)) return name;
    return name.substr(0, dot) + L"@" + std::to_wstring(assetScale) + name.substr(dot);
}

std::unique_ptr<Gdiplus::Bitmap> Load(const std::wstring& name, int scalePercent) {
    if (name.empty()) return nullptr;
    const int asset = core::NearestAssetScale(scalePercent);
    auto src = Decode(ScaledName(name, asset));
    if (!src && asset != 100) src = Decode(name);
    return src;
}

HBITMAP GetCover(const std::wstring& name, int w, int h, int scalePercent) {
    if (w <= 0 || h <= 0 || name.empty()) return nullptr;
    const int asset = core::NearestAssetScale(scalePercent);
    for (auto it = g_cache.begin(); it != g_cache.end(); ++it) {
        if (it->name == name && it->w == w && it->h == h && it->asset == asset) {
            g_cache.splice(g_cache.begin(), g_cache, it);
            return g_cache.front().bmp;
        }
    }
    auto src = Decode(ScaledName(name, asset));
    if (!src && asset != 100) src = Decode(name);
    if (!src) {
        Log(L"image missing: %s", name.c_str());
        return nullptr;
    }
    HBITMAP bmp = Render(*src, w, h);
    if (!bmp) return nullptr;
    g_cache.push_front(Entry{name, w, h, asset, bmp});
    while (g_cache.size() > kMaxEntries) {
        DeleteObject(g_cache.back().bmp);
        g_cache.pop_back();
    }
    return bmp;
}

void Clear() {
    for (auto& e : g_cache) DeleteObject(e.bmp);
    g_cache.clear();
}

}  // namespace dui::images
