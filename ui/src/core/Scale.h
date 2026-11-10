#pragma once

// DPI scaling helpers. All layout values are authored at 100% (96 DPI) and scaled at runtime
// (Constitution principle VI).
namespace dui::core {

// Scales a 96-DPI pixel value to `scalePercent` (100 = 96 DPI), rounding half away from zero.
// A non-zero input never collapses to zero, so 1px borders stay visible at every scale.
int ScalePx(int px96, int scalePercent);

// Exact (unrounded) scaling, for GDI+ geometry.
float ScaleF(float px96, int scalePercent);

// 96 -> 100, 120 -> 125, 144 -> 150 ...; non-positive DPI is treated as 96.
int DpiToScale(int dpi);
int ScaleToDpi(int scalePercent);

// Bitmap assets are shipped at 100/125/150/175/200/250. Returns the closest one (ties -> larger).
int NearestAssetScale(int scalePercent);

}  // namespace dui::core
