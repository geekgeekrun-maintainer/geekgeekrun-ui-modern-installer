#pragma once

#include <functional>
#include <memory>
#include <string>

#include "app/NsisWindowHider.h"
#include "plugin/UiThreadDispatcher.h"

namespace dui {

class InstallerWindow;
class WelcomePage;
class ProgressPage;
class FinishPage;
class ConfirmPage;
class UninstallProgressPage;
class DonePage;

// Result of the NSIS `validate` callback (data-model §2).
struct ValidationResult {
    std::wstring code;  // ok | space | readonly | invalid | nonempty
    std::wstring data;  // $R8
};

// Runs fn on the UI thread later (always posted, never inline). Used by MSAA actions so an assistive
// technology / UIA client is never blocked by a modal page loop.
void Defer(std::function<void()> fn);

// Implements contracts/plugin-contract.md v1.0.0. All methods except SetStage / AskRetry / ShowError
// must be called on the UI (NSIS main) thread.
class App {
public:
    static App& Get();
    static constexpr const wchar_t* kVersion = L"2.2.0";

    void SetModule(HINSTANCE module) { module_ = module; }
    HINSTANCE Module() const { return module_; }

    std::wstring Init(int langId, const std::wstring& productName, const std::wstring& productDir);
    std::wstring InitUninstaller(int langId, const std::wstring& productName, const std::wstring& productDir);
    void RegisterCallback(const std::wstring& name, int address);
    std::wstring ShowWelcome(bool& shortcut);
    void AttachProgress();
    void SetStage(const std::wstring& text);        // any thread
    std::wstring AskRetry(const std::wstring& reason);  // any thread
    void ShowFinish(std::wstring& action, bool& readme, bool& website);
    void ShowError(const std::wstring& message);    // any thread
    void Close();
    void Unload();

    // Uninstaller (contract 1.1.0).
    void ShowUninstallConfirm(bool& start, bool& keepConfig);
    void AttachUninstallProgress();
    void SetProgress(int percent);  // any thread
    void ShowUninstallDone();

    // Lifecycle hooks (contract 1.2.0, specs/003-lifecycle-hooks).
    void SetBusy(bool busy);                                                     // any thread
    std::wstring HookDialog(const std::wstring& mode, const std::wstring& message);  // any thread; blocks

    // Install scope / upgrade (contract 2.2.0, specs/006-legacy-upgrade-cleanup).
    void SetInstallPathLocked(bool locked, const std::wstring& reason);
    void SetScopeSelector(bool visible, const std::wstring& current);
    std::wstring GetInstallScope() const;

    ValidationResult Validate(const std::wstring& path);
    bool AgreementRequired();  // callback "agreement" (2.1.0): false when NSIS answers "skip"
    // After the user chose to exit a failed install: NSIS only runs .onInstFailed (rollback) once its
    // own - hidden - Cancel button is pressed, so press it as soon as NSIS enables it.
    void ScheduleFailureClose();
    const std::wstring& ProductName() const { return productName_; }
    const std::wstring& ProductDir() const { return productDir_; }
    InstallerWindow* Window() { return window_.get(); }
    UiThreadDispatcher& Dispatcher() { return dispatcher_; }
    ProgressPage* Progress() { return progress_.get(); }

private:
    App();
    ~App();
    std::wstring InitImpl(int langId, const std::wstring& productName, const std::wstring& productDir, bool uninstall);
    bool EnsureWindow();
    void RunPageShownCallback(int address);

    HINSTANCE module_ = nullptr;
    bool initialized_ = false;
    bool uninstall_ = false;
    bool comInitialized_ = false;
    std::wstring productName_ = L"ABCD";
    std::wstring productDir_ = L"abcd";
    bool pathLocked_ = false;
    std::wstring pathLockReason_;
    bool scopeVisible_ = false;
    std::wstring scopeDefault_ = L"current";
    int validateAddress_ = 0;
    int agreementAddress_ = 0;
    int finishShownAddress_ = 0;
    int unDoneShownAddress_ = 0;
    UiThreadDispatcher dispatcher_;
    NsisWindowHider hider_;
    std::unique_ptr<InstallerWindow> window_;
    std::unique_ptr<WelcomePage> welcome_;
    std::unique_ptr<ProgressPage> progress_;
    std::unique_ptr<FinishPage> finish_;
    std::unique_ptr<ConfirmPage> confirm_;
    std::unique_ptr<UninstallProgressPage> uprogress_;
    std::unique_ptr<DonePage> done_;
};

}  // namespace dui
