#include "controls/ControlFactory.h"

#include "controls/BasicControls.h"
#include "controls/ButtonControls.h"
#include "controls/CarouselUI.h"
#include "controls/ShimmerProgressUI.h"
#include "controls/UninstallControls.h"

namespace dui {

CControlUI* CreateCustomControl(LPCTSTR className) {
    if (_tcsicmp(className, L"Root") == 0) return new RootUI;
    if (_tcsicmp(className, L"GText") == 0) return new GTextUI;
    if (_tcsicmp(className, L"ScaledImage") == 0) return new ScaledImageUI;
    if (_tcsicmp(className, L"RoundBox") == 0) return new BoxUI;
    if (_tcsicmp(className, L"ScrollArea") == 0) return new ScrollAreaUI;
    if (_tcsicmp(className, L"GradientButton") == 0) return new GradientButtonUI;
    if (_tcsicmp(className, L"CaptionButton") == 0) return new CaptionButtonUI;
    if (_tcsicmp(className, L"VectorCheckBox") == 0) return new VectorCheckBoxUI;
    if (_tcsicmp(className, L"VectorOption") == 0) return new VectorOptionUI;
    if (_tcsicmp(className, L"LinkText") == 0) return new LinkTextUI;
    if (_tcsicmp(className, L"ShimmerProgress") == 0) return new ShimmerProgressUI;
    if (_tcsicmp(className, L"Carousel") == 0) return new CarouselUI;
    if (_tcsicmp(className, L"GradientBar") == 0) return new GradientBarUI;
    if (_tcsicmp(className, L"RecycleIcon") == 0) return new RecycleIconUI;
    if (_tcsicmp(className, L"DropDown") == 0) return new DropDownUI;
    if (_tcsicmp(className, L"MenuItem") == 0) return new MenuItemUI;
    return nullptr;
}

}  // namespace dui
