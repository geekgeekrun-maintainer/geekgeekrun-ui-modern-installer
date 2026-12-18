#pragma once

#include <memory>

#include "a11y/AccTypes.h"
#include "app/Dui.h"
#include "controls/Gfx.h"

namespace dui {

// Root container: stacks every child over the full client area (content, dialog overlay, caption bar)
// and writes an anti-aliased rounded-corner alpha mask into the layered window bitmap.
// Attribute: radius="8" (96-DPI).
class RootUI : public CContainerUI {
public:
    LPCTSTR GetClass() const override { return L"RootUI"; }
    LPVOID GetInterface(LPCTSTR name) override;
    void SetAttribute(LPCTSTR name, LPCTSTR value) override;
    void SetPos(RECT rc, bool bNeedInvalidate = true) override;
    bool DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) override;
    int Radius() const { return radius_; }  // 96-DPI px

private:
    void ApplyCornerMask(HDC hDC, const RECT& rcPaint);
    int radius_ = 8;
};

// Label drawn with GDI+ (alpha-correct in a layered window) that renders "&X" mnemonics.
// Uses the standard label attributes: font, textcolor, align/valign, wordbreak, endellipsis, autocalcheight.
class GTextUI : public CLabelUI {
public:
    LPCTSTR GetClass() const override { return L"GTextUI"; }
    LPVOID GetInterface(LPCTSTR name) override;
    void PaintText(HDC hDC) override;
    SIZE EstimateSize(SIZE szAvailable) override;
    gfx::TextOptions Options() const;
};

// Photographic image, cover-fitted and cached per pixel size (controls/ImageCache.h).
// Attribute: image="images/hero.jpg". Draws the placeholder gradient if the image is missing.
class ScaledImageUI : public CControlUI {
public:
    LPCTSTR GetClass() const override { return L"ScaledImageUI"; }
    LPVOID GetInterface(LPCTSTR name) override;
    void SetAttribute(LPCTSTR name, LPCTSTR value) override;
    bool DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) override;
    void SetImage(const std::wstring& image) { image_ = image; Invalidate(); }

private:
    std::wstring image_;
};

// Draws an opaque placeholder gradient (#3D9AC6 -> #A0005A) for missing images.
void DrawPlaceholder(HDC hDC, const RECT& rc);

// Transparent image layer, drawn at its control rect through GDI+ (alpha preserved).
// Attributes: image="images/finish_icon.jpg" (opaque RGB/JPEG or transparent PNG) and optional
// mask="images/finish_icon_mask.png" (grayscale alpha mask, multiplied into the image alpha).
class AlphaImageUI : public CControlUI {
public:
    LPCTSTR GetClass() const override { return L"AlphaImageUI"; }
    LPVOID GetInterface(LPCTSTR name) override;
    void SetAttribute(LPCTSTR name, LPCTSTR value) override;
    bool DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) override;
    void SetImage(const std::wstring& image) { image_ = image; ClearCache(); Invalidate(); }

private:
    void ClearCache() { cache_.reset(); cacheScale_ = 0; cacheW_ = 0; cacheH_ = 0; }
    bool BuildCache(int w, int h, int scale);

    std::wstring image_;
    std::wstring mask_;
    std::unique_ptr<Gdiplus::Bitmap> cache_;
    int cacheScale_ = 0;
    int cacheW_ = 0;
    int cacheH_ = 0;
};

// Horizontal container with a GDI+ rounded background + border.
// Attributes: boxcolor, boxborder, boxfocusborder, boxradius, boxborderwidth (96-DPI).
class BoxUI : public CHorizontalLayoutUI {
public:
    LPCTSTR GetClass() const override { return L"BoxUI"; }
    LPVOID GetInterface(LPCTSTR name) override;
    void SetAttribute(LPCTSTR name, LPCTSTR value) override;
    bool DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) override;

private:
    Gdiplus::Color fill_{255, 255, 255, 255};
    Gdiplus::Color border_{255, 0x22, 0x22, 0x22};
    Gdiplus::Color focusBorder_{255, 0x1F, 0x6F, 0xD6};
    float radius_ = 6.0f;
    float borderWidth_ = 1.0f;
};

// Vertical scroll area with a thin vector scroll thumb (DuiLib's scrollbar is image-only, which would
// need bitmaps at every scale). Mouse wheel + Up/Down/PgUp/PgDn/Home/End when focused.
class ScrollAreaUI : public CVerticalLayoutUI {
public:
    LPCTSTR GetClass() const override { return L"ScrollAreaUI"; }
    LPVOID GetInterface(LPCTSTR name) override;
    UINT GetControlFlags() const override;
    void DoInit() override;
    void DoEvent(TEventUI& event) override;
    bool DoPaint(HDC hDC, const RECT& rcPaint, CControlUI* pStopControl) override;

private:
    // Thumb geometry in window pixels; false when there is nothing to scroll.
    bool ThumbRect(Gdiplus::RectF& thumb, float& travel) const;
    bool InThumbBand(POINT pt) const;  // the right-hand strip the thumb moves in (wider than the thumb)
    void ScrollTo(int pos);

    bool dragging_ = false;
    bool hotThumb_ = false;
    int dragStartY_ = 0;
    int dragStartPos_ = 0;
};

}  // namespace dui
