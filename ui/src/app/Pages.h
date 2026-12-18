#pragma once

#include <chrono>
#include <mutex>
#include <string>

#include "app/Dui.h"

namespace dui {

class InstallerWindow;
class CarouselUI;
class ShimmerProgressUI;

// Welcome page (FR-010..016, design figure 1).
class WelcomePage {
public:
    enum class Result { None, Next, Cancel };
    explicit WelcomePage(InstallerWindow& w) : w_(w) {}
    void Enter(const std::wstring& initialPath);
    Result Run();  // modal until Next / Cancel
    bool CreateShortcut() const;  // "创建桌面快捷方式" (checked by default, FR-042)
    // Plugin contract 2.2.0 (specs/006-legacy-upgrade-cleanup).
    void SetPathLocked(bool locked, const std::wstring& reason);       // upgrade: the path is fixed
    void SetScopeSelector(bool visible, const std::wstring& current);  // "all" | "current"
    std::wstring ScopeSelection() const;                               // "all" | "current"
    // "进行干净安装": offered only when the product clean-install dir exists (template ~/.abcd-installer,
    // geekgeekrun ~/.geekgeekrun); chosen state is read after Run().
    void SetCleanInstallAvailable(bool available);
    bool CleanInstall() const;

private:
    void OnNotify(TNotifyUI& msg);
    bool OnKey(WPARAM key);
    void OnInstall();
    void OnBrowse();
    bool AskAgreement();
    bool AskClean();     // confirmation before enabling "进行干净安装"
    bool ConfirmExit();  // "退出安装" dialog shared by the window close and a declined agreement
    bool IsDefaultInstallPath(const std::wstring& path) const;  // %LOCALAPPDATA%\Programs\<dir> / %ProgramFiles%\<dir>
    bool HasPendingRebootDelete(const std::wstring& path) const;  // PendingFileRenameOperations under the install path
    bool TryClearPendingRebootDeletes(const std::wstring& path) const;  // elevated /CLEARPENDING child
    void ShowError(const std::wstring& text);
    void ClearError();
    void ApplyState();               // pushes the locked/selector state onto the controls
    void OnScopeChanged();           // keeps the default path in step with the chosen range
    InstallerWindow& w_;
    Result result_ = Result::None;
    bool agreed_ = false;  // accepted in this run: not asked again after hook point 1 aborted (004 FR-003)
    bool pathLocked_ = false;
    std::wstring pathLockReason_;
    bool scopeVisible_ = false;
    std::wstring scopeDefault_ = L"current";
    std::wstring lastDefaultPath_;   // the last value we wrote into the path box ourselves
    bool cleanAvailable_ = false;
    bool suppressCleanNotify_ = false;  // our own Selected() calls must not reopen the confirmation
};

// Installing page (FR-020..030, figures 3-4): carousel + progress bar fed by NSIS's progress control.
class ProgressPage {
public:
    explicit ProgressPage(InstallerWindow& w) : w_(w) {}
    ~ProgressPage();
    void Attach(HWND nsisParent);
    void SetStage(const std::wstring& stage);  // UI thread
    void Detach();
    // Lets the bar visibly reach 100% and keeps the page up for a minimum time (analyze C3).
    void FinishGracefully();
    int Percent() const;

private:
    static LRESULT CALLBACK ProgressSubclass(HWND, UINT, WPARAM, LPARAM, UINT_PTR, DWORD_PTR);
    void UpdateStatus();
    InstallerWindow& w_;
    HWND progressHwnd_ = nullptr;
    std::wstring stage_;
    std::wstring lastStatus_;
    int lastPercent_ = -1;
    std::chrono::steady_clock::time_point shownAt_{};
};

// Finish page (FR-040..044, figure 5).
class FinishPage {
public:
    enum class Result { None, Launch, Finish, Closed };
    explicit FinishPage(InstallerWindow& w) : w_(w) {}
    void Enter();
    Result Run();
    bool OpenWebsite() const;

private:
    void OnNotify(TNotifyUI& msg);
    InstallerWindow& w_;
    Result result_ = Result::None;
};


// ---- Uninstaller pages (specs/002-modern-uninstaller-ui) ----------------------------------------------

// Confirmation page (FR-010..014, design figure 1). Quitting never asks again (FR-014). Unchecking the
// keep-configuration box asks for confirmation first (specs/008 FR-001..008).
class ConfirmPage {
public:
    enum class Result { None, Start, Cancel };
    explicit ConfirmPage(InstallerWindow& w) : w_(w) {}
    void Enter();
    Result Run();  // modal until Start / Cancel
    bool KeepConfig() const;

private:
    void OnNotify(TNotifyUI& msg);
    bool AskClear();  // true when the user confirmed clearing
    InstallerWindow& w_;
    Result result_ = Result::None;
    bool suppressKeepNotify_ = false;  // our own Selected(false) must not re-open the dialog
};

// Placeholder progress page (specs/008 FR-040..046, design figure 1): hero art + bar + status. There is no
// survey and no "Next"; the bar reaching 100 % advances to the done page automatically.
class UninstallProgressPage {
public:
    explicit UninstallProgressPage(InstallerWindow& w) : w_(w) {}
    ~UninstallProgressPage();
    void Attach();
    void SetStage(const std::wstring& stage);  // UI thread
    void SetProgress(int percent);             // UI thread, monotonic
    void Complete();                           // bar to 100% and let the reveal animation finish
    void Detach();
    int Percent() const;

private:
    void UpdateStatus();
    InstallerWindow& w_;
    std::wstring stage_;
    std::wstring lastStatus_;
    bool completed_ = false;
};

// Done page (FR-040..042, design figure 3, specs/008 feedback checkbox).
class DonePage {
public:
    explicit DonePage(InstallerWindow& w) : w_(w) {}
    void Enter();
    void Run();  // modal until the user closes
    bool FeedbackWanted() const;
    void SetFeedbackEnabled(bool enabled);  // hidden when the product has no feedback URL

private:
    InstallerWindow& w_;
    bool closed_ = false;
    bool feedbackEnabled_ = true;
};

}  // namespace dui
