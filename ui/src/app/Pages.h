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

private:
    void OnNotify(TNotifyUI& msg);
    bool OnKey(WPARAM key);
    void OnInstall();
    void OnBrowse();
    void OnLicense();
    void ShowError(const std::wstring& text);
    void ClearError();
    InstallerWindow& w_;
    Result result_ = Result::None;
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
    void PauseAnimations(bool pause);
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
    enum class Result { None, Launch, Finish };
    explicit FinishPage(InstallerWindow& w) : w_(w) {}
    void Enter();
    Result Run();
    bool CreateShortcut() const;

private:
    void OnNotify(TNotifyUI& msg);
    InstallerWindow& w_;
    Result result_ = Result::None;
};

}  // namespace dui
