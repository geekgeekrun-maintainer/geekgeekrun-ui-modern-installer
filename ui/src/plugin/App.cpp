#include "plugin/App.h"

#include <objbase.h>

#include "app/InstallerWindow.h"
#include "app/Log.h"
#include "app/ModalLoop.h"
#include "app/NativeErrorBox.h"
#include "app/Pages.h"
#include "app/SkinResources.h"
#include "controls/ImageCache.h"
#include "plugin/NsisBridge.h"

namespace dui {

void Defer(std::function<void()> fn) { App::Get().Dispatcher().Defer(std::move(fn)); }

namespace {
constexpr UINT_PTR kFailureCloseTimer = 0xD0F;

void CALLBACK FailureCloseTimer(HWND hwnd, UINT, UINT_PTR id, DWORD) {
    HWND parent = nsis::Parent();
    HWND cancel = parent ? GetDlgItem(parent, IDCANCEL) : nullptr;
    if (!cancel || !IsWindowEnabled(cancel)) return;  // install thread still unwinding
    KillTimer(hwnd, id);
    Log(L"install failed: pressing NSIS Cancel to run .onInstFailed");
    PostMessageW(parent, WM_COMMAND, MAKEWPARAM(IDCANCEL, BN_CLICKED), reinterpret_cast<LPARAM>(cancel));
}
}  // namespace

void App::ScheduleFailureClose() {
    dispatcher_.Post([this] { SetTimer(dispatcher_.Hwnd(), kFailureCloseTimer, 100, FailureCloseTimer); });
}

App& App::Get() {
    static App* app = new App;  // never destroyed: lifetime ends with NSPIM_UNLOAD / process exit
    return *app;
}

App::App() = default;
App::~App() = default;

std::wstring App::Init(int langId, const std::wstring& productName, const std::wstring& productDir) {
    if (initialized_) return L"ok";
    LogInit();
    Log(L"Init lang=%d product=%s dir=%s", langId, productName.c_str(), productDir.c_str());
    if (!productName.empty()) productName_ = productName;
    if (!productDir.empty()) productDir_ = productDir;

    UiState::automation = GetEnv(L"DUI_AUTOMATION") == L"1";
    UiState::forcedScale = _wtoi(GetEnv(L"DUI_FORCE_SCALE").c_str());
    if (UiState::forcedScale < 50 || UiState::forcedScale > 400) UiState::forcedScale = 0;
    const std::wstring motion = GetEnv(L"DUI_MOTION");
    UiState::motionOverride = motion == L"on" ? 1 : motion == L"off" ? 0 : -1;
    UiState::RefreshMotion();
    Log(L"motion: %s (override %d)", UiState::reducedMotion ? L"reduced" : L"full", UiState::motionOverride);

    comInitialized_ = SUCCEEDED(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE));
    dispatcher_.Create(module_);
    CPaintManagerUI::SetInstance(module_);
    if (!skin::Load(module_)) return L"error:skin";
    if (!skin::LoadLanguage(langId, productName_)) return L"error:language";
    if (!EnsureWindow()) return L"error:window";

    hider_.Hide(nsis::Parent());
    modal::InstallGetMessageHook();
    initialized_ = true;
    return L"ok";
}

bool App::EnsureWindow() {
    if (window_) return true;
    window_ = std::make_unique<InstallerWindow>();
    if (!window_->CreateHidden()) {
        window_.reset();
        return false;
    }
    welcome_ = std::make_unique<WelcomePage>(*window_);
    progress_ = std::make_unique<ProgressPage>(*window_);
    finish_ = std::make_unique<FinishPage>(*window_);
    return true;
}

void App::RegisterCallback(const std::wstring& name, int address) {
    if (_wcsicmp(name.c_str(), L"validate") == 0) validateAddress_ = address;
    Log(L"callback %s = %d", name.c_str(), address);
}

ValidationResult App::Validate(const std::wstring& path) {
    nsis::SetVar(INST_INSTDIR, path);
    if (!validateAddress_) return {L"ok", L""};
    nsis::SetVar(INST_R9, L"");
    nsis::SetVar(INST_R8, L"");
    nsis::CallFunction(validateAddress_);
    ValidationResult r{nsis::GetVar(INST_R9), nsis::GetVar(INST_R8)};
    if (r.code.empty()) r.code = L"ok";
    Log(L"validate(%s) -> %s [%s]", path.c_str(), r.code.c_str(), r.data.c_str());
    return r;
}

std::wstring App::ShowWelcome() {
    if (!initialized_ || !window_) return L"next";
    window_->Reveal();
    welcome_->Enter(nsis::GetVar(INST_INSTDIR));
    window_->BringToFront();
    const auto result = welcome_->Run();
    return result == WelcomePage::Result::Next ? L"next" : L"cancel";
}

void App::AttachProgress() {
    if (!initialized_ || !window_) return;
    window_->Reveal();
    progress_->Attach(nsis::Parent());
    window_->BringToFront();
}

void App::SetStage(const std::wstring& text) {
    if (!initialized_) return;
    if (!dispatcher_.IsUiThread()) {
        // First call from the NSIS install thread: catch native write-error boxes there (R8).
        native_error::InstallForCurrentThread([this](const std::wstring& msg) {
            ShowError(msg);          // NSIS aborts the install after its (now hidden) error box
            ScheduleFailureClose();
        });
    }
    dispatcher_.Post([this, text] {
        if (progress_) progress_->SetStage(text);
    });
}

std::wstring App::AskRetry(const std::wstring& reason) {
    if (!initialized_ || !window_) return L"abort";
    std::wstring result = L"abort";
    dispatcher_.Send([&] {
        progress_->PauseAnimations(true);
        DialogSpec spec;
        spec.title = LangText(L"retry.title");
        spec.body = ReplaceAll(reason, L"\\", L"\\​");  // let long paths wrap at separators
        spec.buttons = {LangText(L"retry.exit"), LangText(L"retry.retry")};
        spec.defaultIndex = 1;
        spec.cancelIndex = -1;  // must choose explicitly
        result = window_->ShowDialog(spec) == 1 ? L"retry" : L"abort";
        progress_->PauseAnimations(false);
    });
    Log(L"AskRetry -> %s", result.c_str());
    if (result == L"abort") ScheduleFailureClose();  // the script Aborts right after this returns
    return result;
}

void App::ShowError(const std::wstring& message) {
    if (!initialized_ || !window_) return;
    dispatcher_.Send([&] {
        if (progress_) progress_->PauseAnimations(true);
        DialogSpec spec;
        spec.title = LangText(L"error.title");
        spec.body = ReplaceAll(message, L"\\", L"\\​");
        spec.buttons = {LangText(L"error.ok")};
        spec.defaultIndex = 0;
        spec.cancelIndex = 0;
        window_->ShowDialog(spec);
        if (progress_) progress_->PauseAnimations(false);
    });
}

void App::ShowFinish(std::wstring& action, bool& shortcut) {
    action = L"finish";
    shortcut = true;
    if (!initialized_ || !window_) return;
    progress_->FinishGracefully();
    progress_->Detach();
    window_->Reveal();
    finish_->Enter();
    window_->BringToFront();
    const auto result = finish_->Run();
    action = result == FinishPage::Result::Launch ? L"launch" : L"finish";
    shortcut = finish_->CreateShortcut();
}

void App::Close() {
    if (progress_) progress_->Detach();
    if (window_ && window_->GetHWND()) window_->FadeOutAndDestroy();
    welcome_.reset();
    progress_.reset();
    finish_.reset();
    window_.reset();
    modal::RemoveGetMessageHook();
}

void App::Unload() {
    Log(L"Unload");
    native_error::RemoveAll();
    Close();
    images::Clear();
    hider_.Restore();
    dispatcher_.Shutdown();
    if (initialized_) {
        CPaintManagerUI::Term();
        // Window classes registered with our module must not outlive the DLL.
        UnregisterClassW(L"DuiInstallerWindow", module_);
        UnregisterClassW(L"PerryShadowWnd", module_);
    }
    if (comInitialized_) CoUninitialize();
    comInitialized_ = false;
    initialized_ = false;
}

}  // namespace dui
