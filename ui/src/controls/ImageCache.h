#pragma once

#include <windows.h>

#include <string>

// Photographic skin images (hero, slides, finish background). DuiLib only finds exact "@<scale>" files,
// so these bypass it: pick the nearest shipped scale (100..250), decode with GDI+, cover-fit into the
// target pixel size once with high-quality bicubic sampling, and cache the opaque 32bpp DIB.
namespace dui::images {

// Returns a cached top-down 32bpp DIB of exactly w x h (alpha = 255), or nullptr if the image is missing
// (callers then draw the placeholder gradient). The cache owns the bitmap.
HBITMAP GetCover(const std::wstring& name, int w, int h, int scalePercent);

// e.g. ("images/hero.jpg", 150) -> "images/hero@150.jpg"; 100 -> unchanged.
std::wstring ScaledName(const std::wstring& name, int assetScale);

void Clear();

}  // namespace dui::images
