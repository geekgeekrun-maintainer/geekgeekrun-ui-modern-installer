#pragma once

#include <oleacc.h>

#include <vector>

struct IRawElementProviderSimple;  // <uiautomationcore.h>

#include "a11y/AccTypes.h"
#include "app/Dui.h"

// Minimal MSAA server for the windowless DuiLib UI (research R11, FR-052). Exposes the visible, named
// controls of the current page as a flat list of children. UI Automation reads it through its MSAA proxy,
// which the UIA-driven smoke tests rely on.
namespace dui::a11y {

class AccessibleWindow : public IAccessible {
public:
    AccessibleWindow(HWND hwnd, CPaintManagerUI* pm);
    void Disconnect();  // window destroyed: all calls fail with RPC_E_DISCONNECTED

    // Handles WM_GETOBJECT; returns true and sets *result when it answered. Answers both OBJID_CLIENT
    // (MSAA clients) and UiaRootObjectId (UIA clients, through UiaProviderFromIAccessible) so UIA never
    // has to guess whether to use its MSAA proxy.
    bool HandleGetObject(WPARAM wParam, LPARAM lParam, LRESULT* result);
    void ReleaseUiaProvider();

    // Child id (1-based) of a control's first element, 0 if not exposed.
    long ChildIdOf(CControlUI* control);
    std::vector<AccItem> Collect();

    // IUnknown
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** ppv) override;
    ULONG STDMETHODCALLTYPE AddRef() override;
    ULONG STDMETHODCALLTYPE Release() override;
    // IDispatch (not supported)
    HRESULT STDMETHODCALLTYPE GetTypeInfoCount(UINT* pctinfo) override;
    HRESULT STDMETHODCALLTYPE GetTypeInfo(UINT, LCID, ITypeInfo**) override;
    HRESULT STDMETHODCALLTYPE GetIDsOfNames(REFIID, LPOLESTR*, UINT, LCID, DISPID*) override;
    HRESULT STDMETHODCALLTYPE Invoke(DISPID, REFIID, LCID, WORD, DISPPARAMS*, VARIANT*, EXCEPINFO*, UINT*) override;
    // IAccessible
    HRESULT STDMETHODCALLTYPE get_accParent(IDispatch** ppdispParent) override;
    HRESULT STDMETHODCALLTYPE get_accChildCount(long* pcountChildren) override;
    HRESULT STDMETHODCALLTYPE get_accChild(VARIANT varChild, IDispatch** ppdispChild) override;
    HRESULT STDMETHODCALLTYPE get_accName(VARIANT varChild, BSTR* pszName) override;
    HRESULT STDMETHODCALLTYPE get_accValue(VARIANT varChild, BSTR* pszValue) override;
    HRESULT STDMETHODCALLTYPE get_accDescription(VARIANT varChild, BSTR* pszDescription) override;
    HRESULT STDMETHODCALLTYPE get_accRole(VARIANT varChild, VARIANT* pvarRole) override;
    HRESULT STDMETHODCALLTYPE get_accState(VARIANT varChild, VARIANT* pvarState) override;
    HRESULT STDMETHODCALLTYPE get_accHelp(VARIANT varChild, BSTR* pszHelp) override;
    HRESULT STDMETHODCALLTYPE get_accHelpTopic(BSTR* pszHelpFile, VARIANT varChild, long* pidTopic) override;
    HRESULT STDMETHODCALLTYPE get_accKeyboardShortcut(VARIANT varChild, BSTR* pszKeyboardShortcut) override;
    HRESULT STDMETHODCALLTYPE get_accFocus(VARIANT* pvarChild) override;
    HRESULT STDMETHODCALLTYPE get_accSelection(VARIANT* pvarChildren) override;
    HRESULT STDMETHODCALLTYPE get_accDefaultAction(VARIANT varChild, BSTR* pszDefaultAction) override;
    HRESULT STDMETHODCALLTYPE accSelect(long flagsSelect, VARIANT varChild) override;
    HRESULT STDMETHODCALLTYPE accLocation(long* pxLeft, long* pyTop, long* pcxWidth, long* pcyHeight,
                                          VARIANT varChild) override;
    HRESULT STDMETHODCALLTYPE accNavigate(long navDir, VARIANT varStart, VARIANT* pvarEndUpAt) override;
    HRESULT STDMETHODCALLTYPE accHitTest(long xLeft, long yTop, VARIANT* pvarChild) override;
    HRESULT STDMETHODCALLTYPE accDoDefaultAction(VARIANT varChild) override;
    HRESULT STDMETHODCALLTYPE put_accName(VARIANT varChild, BSTR szName) override;
    HRESULT STDMETHODCALLTYPE put_accValue(VARIANT varChild, BSTR szValue) override;

private:
    ~AccessibleWindow() = default;
    HRESULT Lookup(const VARIANT& v, AccItem* out, bool* self);
    void Describe(CControlUI* c, std::vector<AccItem>& out);

    LONG refs_ = 1;
    HWND hwnd_;
    CPaintManagerUI* pm_;
    ::IRawElementProviderSimple* uia_ = nullptr;
};

// Raises WinEvents for a control (no-op when no accessible window exists).
void SetActiveWindow(AccessibleWindow* window);
AccessibleWindow* ActiveWindow();
void NotifyFocus(CControlUI* control);
void NotifyStateChange(CControlUI* control);
void NotifyValueChange(CControlUI* control);

}  // namespace dui::a11y
