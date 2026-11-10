#pragma once

#include "app/Dui.h"

namespace dui {

// Creates the custom controls referenced from the skin XML (IDialogBuilderCallback::CreateControl).
CControlUI* CreateCustomControl(LPCTSTR className);

}  // namespace dui
