#include <windows.h>

#include <shellapi.h>
#include <shlobj.h>
#include <shlwapi.h>
#include <shobjidl.h>

#include <vector>

#include "app/AgreementWindow.h"
#include "app/InstallerWindow.h"
#include "app/Log.h"
#include "app/ModalLoop.h"
#include "app/Pages.h"
#include "app/SkinResources.h"
#include "controls/ButtonControls.h"
#include "core/PathRules.h"
#include "plugin/Analytics.h"
#include "plugin/App.h"

namespace dui {
namespace {

const wchar_t* PathErrorKey(core::PathError e) {
    switch (e) {
    case core::PathError::Empty: return L"path.err.empty";
    case core::PathError::NotAbsolute: return L"path.err.not_absolute";
    case core::PathError::IllegalChar: return L"path.err.illegal_char";
    case core::PathError::DriveRootOnly: return L"path.err.drive_root";
    case core::PathError::TooLong: return L"path.err.too_long";
    default: return nullptr;
    }
}

std::wstring ExistingAncestor(std::wstring path) {
    while (!path.empty()) {
        const DWORD attrs = GetFileAttributesW(path.c_str());
        if (attrs != INVALID_FILE_ATTRIBUTES && (attrs & FILE_ATTRIBUTE_DIRECTORY)) return path;
        const size_t slash = path.find_last_of(L'\\');
        if (slash == std::wstring::npos) break;
        path.resize(slash);
    }
    return {};
}

std::wstring KbToMb(const std::wstring& kb) {
    const double mb = _wtof(kb.c_str()) / 1024.0;
    wchar_t buf[32];
    swprintf_s(buf, mb >= 10 ? L"%.0f" : L"%.1f", mb);
    return buf;
}

}  // namespace

void WelcomePage::SetPathLocked(bool locked, const std::wstring& reason) {
    pathLocked_ = locked;
    pathLockReason_ = locked ? reason : L"";
}

void WelcomePage::SetScopeSelector(bool visible, const std::wstring& current) {
    scopeVisible_ = visible;
    scopeDefault_ = (current == L"all") ? L"all" : L"current";
}

void WelcomePage::SetCleanInstallAvailable(bool available) {
    cleanAvailable_ = available;
}

bool WelcomePage::CleanInstall() const {
    if (!cleanAvailable_) return false;
    auto* chk = const_cast<InstallerWindow&>(w_).Find<COptionUI>(L"chk_clean");
    return chk && chk->IsVisible() && chk->IsSelected();
}

std::wstring WelcomePage::ScopeSelection() const {
    if (!scopeVisible_) return scopeDefault_;
    if (auto* all = w_.Find<COptionUI>(L"radio_scope_all")) {
        if (all->IsSelected()) return L"all";
    }
    return L"current";
}

namespace {
std::wstring ScopeDefaultPath(const std::wstring& scope) {
    const std::wstring& dir = App::Get().ProductDir();
    wchar_t buf[MAX_PATH] = L"";
    if (scope == L"all") {
        const DWORD n = GetEnvironmentVariableW(L"ProgramW6432", buf, MAX_PATH);
        const std::wstring base = (n > 0 && n < MAX_PATH) ? buf : L"C:\\Program Files";
        return base + L"\\" + dir;
    }
    const DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", buf, MAX_PATH);
    const std::wstring base = (n > 0 && n < MAX_PATH) ? buf : L"";
    return base + L"\\Programs\\" + dir;
}
}  // namespace

// FR-031: the default path follows the chosen range, but never overwrites a path the user typed.
void WelcomePage::OnScopeChanged() {
    auto* edit = w_.Find<CEditUI>(L"edit_path");
    if (!edit) return;
    if (edit->GetText().GetData() != lastDefaultPath_) return;
    const std::wstring next = ScopeDefaultPath(ScopeSelection());
    edit->SetText(next.c_str());
    lastDefaultPath_ = next;
    ClearError();
}

// Pushes the locked / selector state onto the controls. Called on entry and after every language change.
void WelcomePage::ApplyState() {
    if (auto* edit = w_.Find<CEditUI>(L"edit_path")) {
        edit->SetReadOnly(pathLocked_);
        edit->SetEnabled(!pathLocked_);
        // FR-030: a screen reader has to learn why the field accepts nothing, not just that it looks
        // grey. The reason only exists at run time, so it rides on the accessible description.
        a11y::SetControlDescription(edit, pathLocked_ ? pathLockReason_ : L"");
    }
    // The two optional rows are not there most of the time. SetVisible hides a control but the layout
    // still reserves its fixed height, which pushed the panel past the bottom of the window and left
    // the last row unpainted. So a hidden row collapses to zero height, and the hero and panel take
    // back the room a shown row needs - the window stays 760x490 (design contract 001).
    if (auto* browse = w_.Find<CControlUI>(L"btn_browse")) browse->SetEnabled(!pathLocked_);

    const bool showNote = pathLocked_ && !pathLockReason_.empty();
    int rows = 0;
    if (showNote) ++rows;
    if (scopeVisible_) ++rows;

    if (auto* hero = w_.Find<CControlUI>(L"hero")) hero->SetFixedHeight(360 - rows * 34);
    if (auto* panel = w_.Find<CControlUI>(L"welcome_panel")) panel->SetFixedHeight(130 + rows * 34);

    if (auto* note = w_.Find<CControlUI>(L"lbl_path_locked")) {
        note->SetText(pathLockReason_.c_str());
        note->SetVisible(showNote);
        note->SetFixedHeight(showNote ? 34 : 0);
    }
    if (auto* row = w_.Find<CControlUI>(L"scope_row")) {
        row->SetVisible(scopeVisible_);
        row->SetFixedHeight(scopeVisible_ ? 34 : 0);
    }
    if (scopeVisible_) {
        if (auto* cur = w_.Find<COptionUI>(L"radio_scope_current")) cur->Selected(scopeDefault_ != L"all");
        if (auto* all = w_.Find<COptionUI>(L"radio_scope_all")) all->Selected(scopeDefault_ == L"all");
    }
    if (auto* clean = w_.Find<COptionUI>(L"chk_clean")) {
        clean->SetVisible(cleanAvailable_);
        if (!cleanAvailable_) clean->Selected(false, false);
    }
}

void WelcomePage::Enter(const std::wstring& initialPath) {
    result_ = Result::None;
    if (auto* edit = w_.Find<CControlUI>(L"edit_path")) edit->SetText(initialPath.c_str());
    lastDefaultPath_ = initialPath;
    ApplyState();
    ClearError();
    w_.SetNotifyHandler([this](TNotifyUI& m) { OnNotify(m); });
    w_.SetKeyHandler([this](WPARAM k) { return OnKey(k); });
    w_.SetCloseHandler([this] {
        if (ConfirmExit()) {
            result_ = Result::Cancel;
            analytics::Track(L"installer_cancelled",
                             {{L"install_scope", App::Get().GetInstallScope()},
                              {L"clean_install", CleanInstall() ? L"1" : L"0"},
                              {L"cancel_stage", L"welcome"}});
        }
    });
    w_.ShowPage(InstallerWindow::Page::Welcome);
}

WelcomePage::Result WelcomePage::Run() {
    modal::Run([this] { return result_ != Result::None; });
    if (result_ == Result::None) result_ = Result::Cancel;  // WM_QUIT
    return result_;
}

void WelcomePage::OnNotify(TNotifyUI& msg) {
    const CDuiString name = msg.pSender ? msg.pSender->GetName() : CDuiString();
    // Same two-step confirmation as the uninstaller's "keep settings" checkbox: checking it asks first,
    // and only "确认" leaves it checked. Cancelling / Esc / closing the dialog reverts it.
    if (msg.sType == DUI_MSGTYPE_SELECTCHANGED && msg.pSender && name == L"chk_clean") {
        auto* clean = static_cast<COptionUI*>(msg.pSender->GetInterface(DUI_CTR_OPTION));
        if (clean && clean->IsSelected() && !suppressCleanNotify_) {
            clean->Selected(false, false);
            if (AskClean()) {
                suppressCleanNotify_ = true;
                clean->Selected(true, true);
                suppressCleanNotify_ = false;
            }
        }
        return;
    }
    if (msg.sType == DUI_MSGTYPE_CLICK) {
        if (name == L"btn_install") OnInstall();
        else if (name == L"btn_browse") OnBrowse();
        else if (name == L"radio_scope_all" || name == L"radio_scope_current") OnScopeChanged();
    } else if (msg.sType == DUI_MSGTYPE_SELECTCHANGED &&
               (name == L"radio_scope_all" || name == L"radio_scope_current")) {
        // A click sends both messages, but an assistive tool toggling the button sends only this one.
        OnScopeChanged();
    } else if (msg.sType == DUI_MSGTYPE_RETURN && name == L"edit_path") {
        OnInstall();  // Enter inside the native edit window
    } else if (msg.sType == DUI_MSGTYPE_TEXTCHANGED && name == L"edit_path") {
        ClearError();
    }
}

bool WelcomePage::CreateShortcut() const {
    // Not reset in Enter(): coming back after hook point 1 aborted keeps the user's choice.
    auto* chk = const_cast<InstallerWindow&>(w_).Find<COptionUI>(L"chk_shortcut");
    return chk ? chk->IsSelected() : true;
}

bool WelcomePage::OnKey(WPARAM key) {
    if (key != VK_RETURN) return false;
    CControlUI* focus = w_.PM().GetFocus();
    // Enter on a focused button / link / checkbox activates that control (DuiLib default).
    if (focus && (focus->GetInterface(DUI_CTR_BUTTON) || focus->GetInterface(L"LinkText"))) return false;
    OnInstall();  // otherwise Enter = "开始安装" (FR-051)
    return true;
}

void WelcomePage::ShowError(const std::wstring& text) {
    if (auto* label = w_.Find<CControlUI>(L"lbl_path_error")) {
        label->SetText(text.c_str());
        label->SetVisible(true);
        a11y::NotifyFocus(label);
    }
    Log(L"welcome error: %s", text.c_str());
}

void WelcomePage::ClearError() {
    if (auto* label = w_.Find<CControlUI>(L"lbl_path_error")) label->SetVisible(false);
}

void WelcomePage::OnInstall() {
    auto* edit = w_.Find<CControlUI>(L"edit_path");
    const std::wstring raw = edit ? edit->GetText().GetData() : L"";
    if (const wchar_t* key = PathErrorKey(core::ValidatePath(raw))) {
        ShowError(LangText(key));
        if (edit) edit->SetFocus();
        return;
    }
    const std::wstring path = core::NormalizePath(raw);
    if (edit && path != raw) edit->SetText(path.c_str());

    // specs/015/017: an old uninstaller may have scheduled a path-based delete at reboot. Installing now
    // would create the same path, and the pending delete would remove the new file at the next boot.
    // Offer to clear just those pending pairs (elevated child); otherwise require a reboot.
    if (HasPendingRebootDelete(path)) {
        DialogSpec spec;
        spec.title = LangText(L"reboot.pending_title");
        spec.body = LangText(L"reboot.pending");
        spec.buttons = {LangText(L"common.no"), LangText(L"common.yes")};
        spec.cancelIndex = 0;
        spec.defaultIndex = 1;
        if (w_.ShowDialog(spec) != 1) return;
        if (!TryClearPendingRebootDeletes(path)) {
            DialogSpec failed;
            failed.title = LangText(L"reboot.pending_title");
            failed.body = LangText(L"reboot.clear_failed");
            failed.buttons = {LangText(L"common.ok")};
            failed.cancelIndex = 0;
            failed.defaultIndex = 0;
            w_.ShowDialog(failed);
            return;
        }
    }

    const ValidationResult vr = App::Get().Validate(path);
    if (vr.code == L"ok") {
        if (AskAgreement()) result_ = Result::Next;
    } else if (vr.code == L"nonempty") {
        // specs/012: an older uninstaller can leave the product directory behind. A modern install has
        // dui-install.log in it, and the default install path is ours by definition (the old uninstaller
        // deletes the log but a locked file such as resources\app.asar can survive until a reboot).
        // Treat both as an upgrade and overwrite without the user-facing "overwrite?" prompt. Any other
        // non-empty directory still asks: it may hold the user's files.
        const DWORD attrs = GetFileAttributesW((path + L"\\dui-install.log").c_str());
        if ((attrs != INVALID_FILE_ATTRIBUTES && !(attrs & FILE_ATTRIBUTE_DIRECTORY)) || IsDefaultInstallPath(path)) {
            if (AskAgreement()) result_ = Result::Next;
        } else {
            DialogSpec spec;
            spec.title = LangText(L"confirm.overwrite_title");
            spec.body = ReplaceAll(LangText(L"confirm.overwrite"), L"{path}", path);
            spec.buttons = {LangText(L"common.no"), LangText(L"common.yes")};
            spec.cancelIndex = 0;
            spec.defaultIndex = 1;
            if (w_.ShowDialog(spec) == 1 && AskAgreement()) result_ = Result::Next;
        }
    } else if (vr.code == L"space") {
        const size_t colon = vr.data.find(L':');
        const std::wstring need = KbToMb(vr.data.substr(0, colon));
        const std::wstring free = colon == std::wstring::npos ? L"0" : KbToMb(vr.data.substr(colon + 1));
        ShowError(ReplaceAll(ReplaceAll(LangText(L"path.err.space"), L"{need}", need), L"{free}", free));
    } else if (vr.code == L"readonly") {
        ShowError(LangText(L"path.err.readonly"));
    } else {
        ShowError(LangText(L"path.err.invalid"));
    }
}

void WelcomePage::OnBrowse() {
    IFileOpenDialog* dlg = nullptr;
    if (FAILED(CoCreateInstance(CLSID_FileOpenDialog, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dlg)))) return;
    DWORD options = 0;
    dlg->GetOptions(&options);
    dlg->SetOptions(options | FOS_PICKFOLDERS | FOS_FORCEFILESYSTEM | FOS_PATHMUSTEXIST);
    dlg->SetTitle(LangText(L"welcome.browse_title").c_str());
    auto* edit = w_.Find<CControlUI>(L"edit_path");
    const std::wstring start = ExistingAncestor(core::NormalizePath(edit ? edit->GetText().GetData() : L""));
    if (!start.empty()) {
        IShellItem* folder = nullptr;
        if (SUCCEEDED(SHCreateItemFromParsingName(start.c_str(), nullptr, IID_PPV_ARGS(&folder)))) {
            dlg->SetFolder(folder);
            folder->Release();
        }
    }
    if (SUCCEEDED(dlg->Show(w_.GetHWND()))) {
        IShellItem* item = nullptr;
        if (SUCCEEDED(dlg->GetResult(&item))) {
            PWSTR path = nullptr;
            if (SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH, &path))) {
                const std::wstring full = core::AppendProductDir(path, App::Get().ProductDir());
                if (edit) {
                    edit->SetText(full.c_str());
                    a11y::NotifyValueChange(edit);
                }
                ClearError();
                CoTaskMemFree(path);
            }
            item->Release();
        }
    }
    dlg->Release();
}

bool WelcomePage::IsDefaultInstallPath(const std::wstring& path) const {
    // Test hook: lets a smoke test point this at a temp directory without touching the real default.
    wchar_t overrideDir[MAX_PATH] = {};
    if (GetEnvironmentVariableW(L"GGR_DEFAULT_INSTALL_DIR", overrideDir, MAX_PATH) > 0 &&
        lstrcmpiW(path.c_str(), overrideDir) == 0) {
        return true;
    }
    const std::wstring productDir = App::Get().ProductDir();
    wchar_t local[MAX_PATH] = {};
    if (SUCCEEDED(SHGetFolderPathW(nullptr, CSIDL_LOCAL_APPDATA, nullptr, 0, local))) {
        const std::wstring userDefault = std::wstring(local) + L"\\Programs\\" + productDir;
        if (lstrcmpiW(path.c_str(), userDefault.c_str()) == 0) return true;
    }
    wchar_t programFiles[MAX_PATH] = {};
    DWORD n = GetEnvironmentVariableW(L"ProgramW6432", programFiles, MAX_PATH);
    if (n == 0 || n >= MAX_PATH) n = GetEnvironmentVariableW(L"ProgramFiles", programFiles, MAX_PATH);
    if (n > 0 && n < MAX_PATH) {
        const std::wstring machineDefault = std::wstring(programFiles) + L"\\" + productDir;
        if (lstrcmpiW(path.c_str(), machineDefault.c_str()) == 0) return true;
    }
    return false;
}

bool WelcomePage::HasPendingRebootDelete(const std::wstring& path) const {
    // Test hook: lets a smoke test model a pending delete without writing HKLM.
    wchar_t fake[MAX_PATH] = {};
    if (GetEnvironmentVariableW(L"GGR_PENDING_DELETE_TEST", fake, MAX_PATH) > 0 &&
        lstrcmpiW(path.c_str(), fake) == 0) {
        return true;
    }
    const wchar_t* key = L"SYSTEM\\CurrentControlSet\\Control\\Session Manager";
    const std::wstring prefix = path + L"\\";
    for (const wchar_t* value : {L"PendingFileRenameOperations", L"PendingFileRenameOperations2"}) {
        DWORD type = 0, size = 0;
        if (SHGetValueW(HKEY_LOCAL_MACHINE, key, value, &type, nullptr, &size) != ERROR_SUCCESS ||
            type != REG_MULTI_SZ || size < sizeof(wchar_t)) {
            continue;
        }
        std::vector<wchar_t> data(size / sizeof(wchar_t) + 1, L'\0');
        DWORD bytes = size;
        if (SHGetValueW(HKEY_LOCAL_MACHINE, key, value, &type, data.data(), &bytes) != ERROR_SUCCESS) continue;
        // PendingFileRenameOperations is a sequence of source/target pairs; a delete has an empty
        // target. Do not stop at the first empty string - the entry we care about may be in a later pair.
        for (size_t i = 0; i < data.size();) {
            if (data[i] == L'\0') {
                ++i;
                continue;
            }
            std::wstring entry(&data[i]);
            i += entry.size() + 1;
            // Delete entries carry a "*<n>" marker; paths use the NT "\??\" prefix.
            size_t start = 0;
            if (start < entry.size() && entry[start] == L'*') {
                ++start;
                while (start < entry.size() && entry[start] >= L'0' && entry[start] <= L'9') ++start;
            }
            std::wstring candidate = entry.substr(start);
            const size_t nt = candidate.find(L"\\??\\");
            if (nt != std::wstring::npos) candidate = candidate.substr(nt + 4);
            if (candidate.empty()) continue;
            if (lstrcmpiW(candidate.c_str(), path.c_str()) == 0) return true;
            if (candidate.size() > prefix.size() &&
                CompareStringOrdinal(candidate.c_str(), static_cast<int>(prefix.size()), prefix.c_str(),
                                     static_cast<int>(prefix.size()), TRUE) == CSTR_EQUAL) {
                return true;
            }
        }
    }
    return false;
}

bool WelcomePage::TryClearPendingRebootDeletes(const std::wstring& path) const {
    // Test hook: the smoke test models a pending delete and does not need an elevated child.
    wchar_t fake[MAX_PATH] = {};
    if (GetEnvironmentVariableW(L"GGR_PENDING_DELETE_TEST", fake, MAX_PATH) > 0 &&
        lstrcmpiW(path.c_str(), fake) == 0) {
        return true;
    }
    wchar_t exe[MAX_PATH] = {};
    if (GetModuleFileNameW(nullptr, exe, MAX_PATH) == 0) return false;
    // The elevated child is the same installer with a maintenance marker; /D= must stay last.
    const std::wstring parameters = L"/CLEARPENDING /D=" + path;
    SHELLEXECUTEINFOW info{};
    info.cbSize = sizeof(info);
    info.fMask = SEE_MASK_NOCLOSEPROCESS | SEE_MASK_NOASYNC;
    info.lpVerb = L"runas";
    info.lpFile = exe;
    info.lpParameters = parameters.c_str();
    info.nShow = SW_HIDE;
    if (!ShellExecuteExW(&info) || !info.hProcess) return false;
    const DWORD wait = WaitForSingleObject(info.hProcess, 60000);
    DWORD code = 1;
    if (wait == WAIT_OBJECT_0) GetExitCodeProcess(info.hProcess, &code);
    CloseHandle(info.hProcess);
    return wait == WAIT_OBJECT_0 && code == 0;
}

bool WelcomePage::AskClean() {
    DialogSpec spec;
    spec.title = LangText(L"un.clear.title");
    spec.body = LangText(L"welcome.clean_confirm_body");
    spec.buttons = {LangText(L"un.clear.confirm"), LangText(L"un.clear.cancel")};
    spec.defaultIndex = 1;  // Cancel: the safe action is the primary / Enter button
    spec.cancelIndex = 1;   // Esc, the dialog's close button, the window's close button
    return w_.ShowDialog(spec) == 0;
}

bool WelcomePage::ConfirmExit() {
    DialogSpec spec;
    spec.title = LangText(L"confirm.exit_title");
    spec.body = LangText(L"confirm.exit");
    spec.buttons = {LangText(L"common.no"), LangText(L"common.yes")};
    spec.cancelIndex = 0;
    spec.defaultIndex = 0;
    return w_.ShowDialog(spec) == 1;
}

// The license agreement window, after the path checks passed (specs/004-agreement-dialog FR-002 / FR-003).
bool WelcomePage::AskAgreement() {
    if (agreed_) return true;
    // NSIS may waive the agreement (callback "agreement", e.g. ~/ABCD_INSTALLED_FLAG.txt exists). Asked on every
    // click, right before the window would open.
    if (!App::Get().AgreementRequired()) return true;
    switch (AgreementWindow::Show(w_.GetHWND())) {
    case AgreementWindow::Result::Accepted:
        agreed_ = true;
        return true;
    case AgreementWindow::Result::Failed:
        ShowError(LangText(L"agreement.err"));  // FR-016: no way around the agreement
        return false;
    default:
        // "I do not agree" / close / Esc / Alt+D: ask before cancelling the whole install (specs/014).
        // "否" stays on the welcome page; "是" cancels the install without writing anything.
        if (ConfirmExit()) result_ = Result::Cancel;
        return false;
    }
}

}  // namespace dui
