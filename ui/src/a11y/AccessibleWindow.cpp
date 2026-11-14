#include "a11y/AccessibleWindow.h"

#include <map>

#include <uiautomation.h>

#include "controls/Gfx.h"
#include "plugin/App.h"

namespace dui::a11y {
namespace {

AccessibleWindow* g_active = nullptr;

BSTR ToBstr(const std::wstring& s) { return SysAllocStringLen(s.data(), static_cast<UINT>(s.size())); }

bool IsTabStop(CControlUI* c) {
    return c->IsKeyboardEnabled() && (c->GetControlFlags() & UIFLAG_TABSTOP) != 0;
}

void Walk(CControlUI* c, std::vector<CControlUI*>& out) {
    if (!c || !c->IsVisible()) return;
    out.push_back(c);
    if (auto* container = static_cast<IContainerUI*>(c->GetInterface(L"IContainer"))) {
        for (int i = 0; i < container->GetCount(); ++i) Walk(container->GetItemAt(i), out);
    }
}

}  // namespace

AccessibleWindow::AccessibleWindow(HWND hwnd, CPaintManagerUI* pm) : hwnd_(hwnd), pm_(pm) {}

void AccessibleWindow::Disconnect() {
    ReleaseUiaProvider();
    hwnd_ = nullptr;
    pm_ = nullptr;
    if (g_active == this) g_active = nullptr;
}

void AccessibleWindow::ReleaseUiaProvider() {
    if (!uia_) return;
    if (hwnd_) UiaReturnRawElementProvider(hwnd_, 0, 0, nullptr);  // disconnect UIA clients
    uia_->Release();
    uia_ = nullptr;
}

bool AccessibleWindow::HandleGetObject(WPARAM wParam, LPARAM lParam, LRESULT* result) {
    if (!hwnd_) return false;
    const long id = static_cast<long>(lParam);
    if (id == OBJID_CLIENT) {
        *result = LresultFromObject(IID_IAccessible, wParam, static_cast<IAccessible*>(this));
        return true;
    }
    if (id == UiaRootObjectId) {
        if (!uia_ && FAILED(UiaProviderFromIAccessible(static_cast<IAccessible*>(this), CHILDID_SELF, UIA_PFIA_DEFAULT,
                                                       &uia_)))
            return false;
        *result = UiaReturnRawElementProvider(hwnd_, wParam, lParam, uia_);
        return true;
    }
    return false;
}

namespace {
// Set from the page when an explanation only exists at run time, e.g. "this path is fixed because an
// old version is installed". Keyed by control; cleared by passing an empty string.
std::map<CControlUI*, std::wstring> g_descriptions;

std::wstring DescriptionFor(CControlUI* c) {
    const auto it = g_descriptions.find(c);
    return it == g_descriptions.end() ? std::wstring() : it->second;
}
}  // namespace

void SetControlDescription(CControlUI* control, const std::wstring& text) {
    if (!control) return;
    if (text.empty()) g_descriptions.erase(control);
    else g_descriptions[control] = text;
}

void AccessibleWindow::Describe(CControlUI* c, std::vector<AccItem>& out) {
    if (auto* provider = static_cast<IAccProvider*>(c->GetInterface(kAccProvider))) {
        provider->CollectAccItems(out);
        return;
    }
    LPCTSTR key = c->GetCustomAttribute(L"accname");
    if (!key) return;
    AccItem item;
    item.control = c;
    item.rc = c->GetPos();
    const std::wstring text = gfx::StripPrefix(c->GetText().GetData());
    item.name = (_tcsicmp(key, L"@text") == 0) ? text : LangText(key);
    item.description = DescriptionFor(c);
    if (c->GetShortcut()) item.shortcut = std::wstring(L"Alt+") + c->GetShortcut();
    if (!c->IsEnabled()) item.state |= STATE_SYSTEM_UNAVAILABLE;
    if (IsTabStop(c)) item.state |= STATE_SYSTEM_FOCUSABLE;
    if (pm_ && pm_->GetFocus() == c) item.state |= STATE_SYSTEM_FOCUSED;

    if (auto* option = static_cast<COptionUI*>(c->GetInterface(DUI_CTR_OPTION))) {
        item.role = ROLE_SYSTEM_CHECKBUTTON;
        if (option->IsSelected()) item.state |= STATE_SYSTEM_CHECKED;
        item.defaultAction = LangText(option->IsSelected() ? L"a11y.action_uncheck" : L"a11y.action_check");
        item.doDefault = [c] { c->Activate(); };
    } else if (c->GetInterface(DUI_CTR_EDIT)) {
        item.role = ROLE_SYSTEM_TEXT;
        item.value = c->GetText().GetData();
        item.state |= STATE_SYSTEM_FOCUSABLE;
        item.setValue = [c](const std::wstring& v) {
            c->SetText(v.c_str());
            if (c->GetManager()) c->GetManager()->SendNotify(c, DUI_MSGTYPE_TEXTCHANGED);
        };
        item.doDefault = [c] { c->SetFocus(); };
    } else if (c->GetInterface(L"LinkText")) {
        item.role = ROLE_SYSTEM_LINK;
        item.state |= STATE_SYSTEM_LINKED;
        item.defaultAction = LangText(L"a11y.action_open");
        item.doDefault = [c] { c->Activate(); };
    } else if (c->GetInterface(DUI_CTR_BUTTON)) {
        item.role = ROLE_SYSTEM_PUSHBUTTON;
        item.defaultAction = LangText(L"a11y.action_press");
        item.doDefault = [c] { c->Activate(); };
    } else {
        item.role = ROLE_SYSTEM_STATICTEXT;
        item.state |= STATE_SYSTEM_READONLY;
        if (_tcsicmp(key, L"@text") != 0) item.value = text;
    }
    out.push_back(std::move(item));
}

std::vector<AccItem> AccessibleWindow::Collect() {
    std::vector<AccItem> items;
    if (!pm_ || !pm_->GetRoot()) return items;
    std::vector<CControlUI*> controls;
    // While a dialog overlay is open only it and the caption bar are reachable (it is modal).
    CControlUI* overlay = pm_->FindControl(L"overlay");
    if (overlay && overlay->IsVisible()) {
        Walk(overlay, controls);
        Walk(pm_->FindControl(L"captionbar"), controls);
    } else {
        Walk(pm_->GetRoot(), controls);
    }
    for (CControlUI* c : controls) Describe(c, items);
    return items;
}

long AccessibleWindow::ChildIdOf(CControlUI* control) {
    const auto items = Collect();
    for (size_t i = 0; i < items.size(); ++i)
        if (items[i].control == control) return static_cast<long>(i + 1);
    return 0;
}

HRESULT AccessibleWindow::Lookup(const VARIANT& v, AccItem* out, bool* self) {
    if (!hwnd_) return RPC_E_DISCONNECTED;
    if (v.vt != VT_I4) return E_INVALIDARG;
    if (v.lVal == CHILDID_SELF) {
        *self = true;
        return S_OK;
    }
    *self = false;
    auto items = Collect();
    if (v.lVal < 1 || v.lVal > static_cast<long>(items.size())) return E_INVALIDARG;
    *out = std::move(items[static_cast<size_t>(v.lVal - 1)]);
    return S_OK;
}

// --- IUnknown / IDispatch

HRESULT AccessibleWindow::QueryInterface(REFIID riid, void** ppv) {
    if (!ppv) return E_POINTER;
    if (riid == IID_IUnknown || riid == IID_IDispatch || riid == IID_IAccessible) {
        *ppv = static_cast<IAccessible*>(this);
        AddRef();
        return S_OK;
    }
    *ppv = nullptr;
    return E_NOINTERFACE;
}
ULONG AccessibleWindow::AddRef() { return InterlockedIncrement(&refs_); }
ULONG AccessibleWindow::Release() {
    const ULONG n = InterlockedDecrement(&refs_);
    if (n == 0) delete this;
    return n;
}
HRESULT AccessibleWindow::GetTypeInfoCount(UINT* pctinfo) {
    if (pctinfo) *pctinfo = 0;
    return S_OK;
}
HRESULT AccessibleWindow::GetTypeInfo(UINT, LCID, ITypeInfo**) { return E_NOTIMPL; }
HRESULT AccessibleWindow::GetIDsOfNames(REFIID, LPOLESTR*, UINT, LCID, DISPID*) { return E_NOTIMPL; }
HRESULT AccessibleWindow::Invoke(DISPID, REFIID, LCID, WORD, DISPPARAMS*, VARIANT*, EXCEPINFO*, UINT*) {
    return E_NOTIMPL;
}

// --- IAccessible

HRESULT AccessibleWindow::get_accParent(IDispatch** ppdispParent) {
    if (!hwnd_) return RPC_E_DISCONNECTED;
    return AccessibleObjectFromWindow(hwnd_, static_cast<DWORD>(OBJID_WINDOW), IID_IDispatch,
                                      reinterpret_cast<void**>(ppdispParent));
}

HRESULT AccessibleWindow::get_accChildCount(long* pcountChildren) {
    if (!hwnd_) return RPC_E_DISCONNECTED;
    *pcountChildren = static_cast<long>(Collect().size());
    return S_OK;
}

HRESULT AccessibleWindow::get_accChild(VARIANT, IDispatch** ppdispChild) {
    *ppdispChild = nullptr;
    return hwnd_ ? S_FALSE : RPC_E_DISCONNECTED;  // children are simple elements
}

HRESULT AccessibleWindow::get_accName(VARIANT varChild, BSTR* pszName) {
    AccItem item;
    bool self = false;
    HRESULT hr = Lookup(varChild, &item, &self);
    if (FAILED(hr)) return hr;
    if (self) {
        wchar_t title[256] = {};
        GetWindowTextW(hwnd_, title, ARRAYSIZE(title));
        *pszName = SysAllocString(title);
    } else {
        *pszName = ToBstr(item.name);
    }
    return S_OK;
}

HRESULT AccessibleWindow::get_accValue(VARIANT varChild, BSTR* pszValue) {
    AccItem item;
    bool self = false;
    HRESULT hr = Lookup(varChild, &item, &self);
    if (FAILED(hr)) return hr;
    if (self || (item.value.empty() && !item.setValue)) {
        *pszValue = nullptr;
        return S_FALSE;
    }
    *pszValue = ToBstr(item.value);
    return S_OK;
}

HRESULT AccessibleWindow::get_accDescription(VARIANT varChild, BSTR* pszDescription) {
    if (!pszDescription) return E_INVALIDARG;
    *pszDescription = nullptr;
    AccItem item;
    bool self = false;
    HRESULT hr = Lookup(varChild, &item, &self);
    if (FAILED(hr)) return hr;
    if (self || item.description.empty()) return S_FALSE;
    *pszDescription = ToBstr(item.description);
    return S_OK;
}

HRESULT AccessibleWindow::get_accRole(VARIANT varChild, VARIANT* pvarRole) {
    AccItem item;
    bool self = false;
    HRESULT hr = Lookup(varChild, &item, &self);
    if (FAILED(hr)) return hr;
    pvarRole->vt = VT_I4;
    pvarRole->lVal = self ? ROLE_SYSTEM_CLIENT : item.role;
    return S_OK;
}

HRESULT AccessibleWindow::get_accState(VARIANT varChild, VARIANT* pvarState) {
    AccItem item;
    bool self = false;
    HRESULT hr = Lookup(varChild, &item, &self);
    if (FAILED(hr)) return hr;
    pvarState->vt = VT_I4;
    if (self) {
        pvarState->lVal = STATE_SYSTEM_FOCUSABLE | (GetForegroundWindow() == hwnd_ ? STATE_SYSTEM_FOCUSED : 0);
    } else {
        pvarState->lVal = item.state;
    }
    return S_OK;
}

HRESULT AccessibleWindow::get_accHelp(VARIANT, BSTR* pszHelp) {
    *pszHelp = nullptr;
    return S_FALSE;
}

HRESULT AccessibleWindow::get_accHelpTopic(BSTR* pszHelpFile, VARIANT, long* pidTopic) {
    *pszHelpFile = nullptr;
    *pidTopic = 0;
    return S_FALSE;
}

HRESULT AccessibleWindow::get_accKeyboardShortcut(VARIANT varChild, BSTR* pszKeyboardShortcut) {
    AccItem item;
    bool self = false;
    HRESULT hr = Lookup(varChild, &item, &self);
    if (FAILED(hr)) return hr;
    if (self || item.shortcut.empty()) {
        *pszKeyboardShortcut = nullptr;
        return S_FALSE;
    }
    *pszKeyboardShortcut = ToBstr(item.shortcut);
    return S_OK;
}

HRESULT AccessibleWindow::get_accFocus(VARIANT* pvarChild) {
    if (!hwnd_) return RPC_E_DISCONNECTED;
    pvarChild->vt = VT_EMPTY;
    if (GetForegroundWindow() != hwnd_) return S_FALSE;
    CControlUI* focus = pm_ ? pm_->GetFocus() : nullptr;
    const long id = focus ? ChildIdOf(focus) : 0;
    pvarChild->vt = VT_I4;
    pvarChild->lVal = id ? id : CHILDID_SELF;
    return S_OK;
}

HRESULT AccessibleWindow::get_accSelection(VARIANT* pvarChildren) {
    pvarChildren->vt = VT_EMPTY;
    return S_FALSE;
}

HRESULT AccessibleWindow::get_accDefaultAction(VARIANT varChild, BSTR* pszDefaultAction) {
    AccItem item;
    bool self = false;
    HRESULT hr = Lookup(varChild, &item, &self);
    if (FAILED(hr)) return hr;
    if (self || item.defaultAction.empty()) {
        *pszDefaultAction = nullptr;
        return S_FALSE;
    }
    *pszDefaultAction = ToBstr(item.defaultAction);
    return S_OK;
}

HRESULT AccessibleWindow::accSelect(long flagsSelect, VARIANT varChild) {
    AccItem item;
    bool self = false;
    HRESULT hr = Lookup(varChild, &item, &self);
    if (FAILED(hr)) return hr;
    if (flagsSelect & SELFLAG_TAKEFOCUS) {
        SetForegroundWindow(hwnd_);
        if (!self && item.control) item.control->SetFocus();
        return S_OK;
    }
    return S_FALSE;
}

HRESULT AccessibleWindow::accLocation(long* pxLeft, long* pyTop, long* pcxWidth, long* pcyHeight, VARIANT varChild) {
    AccItem item;
    bool self = false;
    HRESULT hr = Lookup(varChild, &item, &self);
    if (FAILED(hr)) return hr;
    RECT rc{};
    if (self) GetClientRect(hwnd_, &rc);
    else rc = item.rc;
    POINT tl{rc.left, rc.top};
    ClientToScreen(hwnd_, &tl);
    *pxLeft = tl.x;
    *pyTop = tl.y;
    *pcxWidth = rc.right - rc.left;
    *pcyHeight = rc.bottom - rc.top;
    return S_OK;
}

HRESULT AccessibleWindow::accNavigate(long navDir, VARIANT varStart, VARIANT* pvarEndUpAt) {
    if (!hwnd_) return RPC_E_DISCONNECTED;
    pvarEndUpAt->vt = VT_EMPTY;
    const long count = static_cast<long>(Collect().size());
    const long start = varStart.vt == VT_I4 ? varStart.lVal : CHILDID_SELF;
    long target = 0;
    switch (navDir) {
    case NAVDIR_FIRSTCHILD: target = start == CHILDID_SELF && count ? 1 : 0; break;
    case NAVDIR_LASTCHILD: target = start == CHILDID_SELF ? count : 0; break;
    case NAVDIR_NEXT: case NAVDIR_DOWN: case NAVDIR_RIGHT: target = start != CHILDID_SELF && start < count ? start + 1 : 0; break;
    case NAVDIR_PREVIOUS: case NAVDIR_UP: case NAVDIR_LEFT: target = start > 1 ? start - 1 : 0; break;
    default: return E_INVALIDARG;
    }
    if (!target) return S_FALSE;
    pvarEndUpAt->vt = VT_I4;
    pvarEndUpAt->lVal = target;
    return S_OK;
}

HRESULT AccessibleWindow::accHitTest(long xLeft, long yTop, VARIANT* pvarChild) {
    if (!hwnd_) return RPC_E_DISCONNECTED;
    POINT pt{xLeft, yTop};
    ScreenToClient(hwnd_, &pt);
    RECT client;
    GetClientRect(hwnd_, &client);
    pvarChild->vt = VT_EMPTY;
    if (!PtInRect(&client, pt)) return S_FALSE;
    const auto items = Collect();
    long best = 0;
    long long bestArea = LLONG_MAX;
    for (size_t i = 0; i < items.size(); ++i) {
        const RECT& r = items[i].rc;
        if (!PtInRect(&r, pt)) continue;
        const long long area = static_cast<long long>(r.right - r.left) * (r.bottom - r.top);
        if (area < bestArea) {
            bestArea = area;
            best = static_cast<long>(i + 1);
        }
    }
    pvarChild->vt = VT_I4;
    pvarChild->lVal = best ? best : CHILDID_SELF;
    return S_OK;
}

HRESULT AccessibleWindow::accDoDefaultAction(VARIANT varChild) {
    AccItem item;
    bool self = false;
    HRESULT hr = Lookup(varChild, &item, &self);
    if (FAILED(hr)) return hr;
    if (self || !item.doDefault) return DISP_E_MEMBERNOTFOUND;
    if (item.control && !item.control->IsEnabled()) return E_FAIL;
    // Deferred: the action may open a modal page loop; never block the calling AT / UIA client.
    Defer(item.doDefault);
    return S_OK;
}

HRESULT AccessibleWindow::put_accName(VARIANT, BSTR) { return E_NOTIMPL; }

HRESULT AccessibleWindow::put_accValue(VARIANT varChild, BSTR szValue) {
    AccItem item;
    bool self = false;
    HRESULT hr = Lookup(varChild, &item, &self);
    if (FAILED(hr)) return hr;
    if (self || !item.setValue) return E_NOTIMPL;
    item.setValue(szValue ? szValue : L"");
    return S_OK;
}

// --- notifications

void SetActiveWindow(AccessibleWindow* window) { g_active = window; }
AccessibleWindow* ActiveWindow() { return g_active; }

namespace {
void Raise(DWORD event, CControlUI* control) {
    if (!g_active || !control) return;
    const long id = g_active->ChildIdOf(control);
    CPaintManagerUI* pm = control->GetManager();
    if (id && pm) NotifyWinEvent(event, pm->GetPaintWindow(), OBJID_CLIENT, id);
}
}  // namespace

void NotifyFocus(CControlUI* control) { Raise(EVENT_OBJECT_FOCUS, control); }
void NotifyStateChange(CControlUI* control) { Raise(EVENT_OBJECT_STATECHANGE, control); }
void NotifyValueChange(CControlUI* control) { Raise(EVENT_OBJECT_VALUECHANGE, control); }

}  // namespace dui::a11y
