#include "plugin/App.h"

#include <objbase.h>
#include <tlhelp32.h>

#include "app/InstallerWindow.h"
#include "app/Log.h"
#include "app/WebPane.h"
#include "app/ModalLoop.h"
#include "app/NativeErrorBox.h"
#include "app/Pages.h"
#include "app/SkinResources.h"
#include "controls/ImageCache.h"
#include "plugin/NsisBridge.h"

namespace dui {

void Defer(std::function<void()> fn) { App::Get().Dispatcher().Defer(std::move(fn)); }

namespace {
bool IsPathTarget(const std::wstring& exeNameOrPath) {
    return exeNameOrPath.find_first_of(L"\\/:") != std::wstring::npos;
}

std::wstring NormalizeImagePath(std::wstring path) {
    for (wchar_t& ch : path) {
        if (ch == L'/') ch = L'\\';
    }
    while (!path.empty() && path.back() == L'\\') path.pop_back();
    return path;
}

bool ProcessImagePath(DWORD pid, std::wstring& path) {
    HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
    if (!process) return false;
    wchar_t buffer[2048];
    DWORD size = static_cast<DWORD>(std::size(buffer));
    const bool ok = QueryFullProcessImageNameW(process, 0, buffer, &size) != 0;
    CloseHandle(process);
    if (!ok) return false;
    path.assign(buffer, size);
    return true;
}

bool SameImagePath(const std::wstring& a, const std::wstring& b) {
    return CompareStringOrdinal(NormalizeImagePath(a).c_str(), -1, NormalizeImagePath(b).c_str(), -1, TRUE) ==
           CSTR_EQUAL;
}

struct CloseWindowsContext {
    DWORD pid = 0;
    int posted = 0;
};

BOOL CALLBACK CloseWindowsProc(HWND hwnd, LPARAM lparam) {
    auto* ctx = reinterpret_cast<CloseWindowsContext*>(lparam);
    DWORD pid = 0;
    GetWindowThreadProcessId(hwnd, &pid);
    if (pid == ctx->pid) {
        PostMessageW(hwnd, WM_CLOSE, 0, 0);
        ++ctx->posted;
    }
    return TRUE;
}
}  // namespace

// True when an image with this file name - or, when a full path is given, this exact executable path -
// runs in our session. Session-scoped so another user's (or another RDP session's) instance - whose
// files we cannot touch anyway - does not block this one.
bool IsImageRunning(const std::wstring& exeNameOrPath) {
    DWORD session = 0;
    if (!ProcessIdToSessionId(GetCurrentProcessId(), &session)) return false;
    HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snapshot == INVALID_HANDLE_VALUE) return false;
    const bool byPath = IsPathTarget(exeNameOrPath);
    PROCESSENTRY32W entry{};
    entry.dwSize = sizeof(entry);
    bool found = false;
    if (Process32FirstW(snapshot, &entry)) {
        do {
            if (!byPath && _wcsicmp(entry.szExeFile, exeNameOrPath.c_str()) != 0) continue;
            DWORD entrySession = 0;
            if (!ProcessIdToSessionId(entry.th32ProcessID, &entrySession) || entrySession != session) continue;
            if (byPath) {
                std::wstring image;
                if (!ProcessImagePath(entry.th32ProcessID, image) || !SameImagePath(image, exeNameOrPath)) continue;
            }
            found = true;
            break;
        } while (Process32NextW(snapshot, &entry));
    }
    CloseHandle(snapshot);
    return found;
}

// Stops only processes whose full executable path matches fullPath. "force" terminates them (WM_CLOSE would be
// the graceful path); otherwise WM_CLOSE is posted to their top-level windows, like taskkill without /F.
// Returns the number of processes matched. Never stops the calling process.
int StopProcessesAtPath(const std::wstring& fullPath, bool force) {
    const std::wstring target = NormalizeImagePath(fullPath);
    if (target.empty()) return 0;
    const DWORD self = GetCurrentProcessId();
    HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snapshot == INVALID_HANDLE_VALUE) return 0;
    PROCESSENTRY32W entry{};
    entry.dwSize = sizeof(entry);
    int count = 0;
    if (Process32FirstW(snapshot, &entry)) {
        do {
            const DWORD pid = entry.th32ProcessID;
            if (pid == 0 || pid == self) continue;
            std::wstring image;
            if (!ProcessImagePath(pid, image) || !SameImagePath(image, target)) continue;
            if (force) {
                HANDLE process = OpenProcess(PROCESS_TERMINATE, FALSE, pid);
                if (!process) continue;
                if (TerminateProcess(process, 1)) {
                    WaitForSingleObject(process, 1000);
                    ++count;
                }
                CloseHandle(process);
            } else {
                CloseWindowsContext ctx;
                ctx.pid = pid;
                EnumWindows(CloseWindowsProc, reinterpret_cast<LPARAM>(&ctx));
                if (ctx.posted > 0) ++count;
            }
        } while (Process32NextW(snapshot, &entry));
    }
    CloseHandle(snapshot);
    return count;
}

namespace {
constexpr UINT_PTR kFailureCloseTimer = 0xD0F;
constexpr UINT_PTR kAdvanceTimer = 0xD10;

void CALLBACK FailureCloseTimer(HWND hwnd, UINT, UINT_PTR id, DWORD) {
    HWND parent = nsis::Parent();
    HWND cancel = parent ? GetDlgItem(parent, IDCANCEL) : nullptr;
    if (!cancel || !IsWindowEnabled(cancel)) return;  // install thread still unwinding
    KillTimer(hwnd, id);
    Log(L"install failed: pressing NSIS Cancel to run .onInstFailed");
    PostMessageW(parent, WM_COMMAND, MAKEWPARAM(IDCANCEL, BN_CLICKED), reinterpret_cast<LPARAM>(cancel));
}
}  // namespace

// AutoCloseWindow does not advance the uninstaller: its (hidden) NSIS page waits for its own Next button once the
// section finished. Press it as soon as NSIS enables it so un.DoneCreate runs.
static void CALLBACK AdvanceTimer(HWND hwnd, UINT, UINT_PTR id, DWORD) {
    HWND parent = nsis::Parent();
    HWND next = parent ? GetDlgItem(parent, IDOK) : nullptr;
    if (!next || !IsWindowEnabled(next)) return;  // uninstall section still running
    KillTimer(hwnd, id);
    Log(L"uninstall finished: pressing NSIS Next");
    PostMessageW(parent, WM_COMMAND, MAKEWPARAM(IDOK, BN_CLICKED), reinterpret_cast<LPARAM>(next));
}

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
    return InitImpl(langId, productName, productDir, false);
}

std::wstring App::InitUninstaller(int langId, const std::wstring& productName, const std::wstring& productDir) {
    return InitImpl(langId, productName, productDir, true);
}

std::wstring App::InitImpl(int langId, const std::wstring& productName, const std::wstring& productDir, bool uninstall) {
    if (initialized_) return L"ok";
    uninstall_ = uninstall;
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
    window_->SetMode(uninstall_ ? InstallerWindow::Mode::Uninstall : InstallerWindow::Mode::Install);
    if (!window_->CreateHidden()) {
        window_.reset();
        return false;
    }
    if (uninstall_) {
        confirm_ = std::make_unique<ConfirmPage>(*window_);
        uprogress_ = std::make_unique<UninstallProgressPage>(*window_);
        done_ = std::make_unique<DonePage>(*window_);
        return true;
    }
    welcome_ = std::make_unique<WelcomePage>(*window_);
    progress_ = std::make_unique<ProgressPage>(*window_);
    finish_ = std::make_unique<FinishPage>(*window_);
    return true;
}

void App::RegisterCallback(const std::wstring& name, int address) {
    if (_wcsicmp(name.c_str(), L"validate") == 0) validateAddress_ = address;
    else if (_wcsicmp(name.c_str(), L"agreement") == 0) agreementAddress_ = address;
    else if (_wcsicmp(name.c_str(), L"finish_shown") == 0) finishShownAddress_ = address;
    else if (_wcsicmp(name.c_str(), L"un_done_shown") == 0) unDoneShownAddress_ = address;
    else if (_wcsicmp(name.c_str(), L"running_quit") == 0) runningQuitAddress_ = address;
    else if (_wcsicmp(name.c_str(), L"running_kill") == 0) runningKillAddress_ = address;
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

bool App::AgreementRequired() {
    // Contract 2.1.0 callback "agreement": called after the path checks, before the agreement window.
    // $R9 = "skip" -> continue without it; anything else (or no callback) -> show it.
    if (!agreementAddress_) return true;
    nsis::SetVar(INST_R9, L"");
    nsis::CallFunction(agreementAddress_);
    const std::wstring r = nsis::GetVar(INST_R9);
    Log(L"agreement callback -> %s", r.c_str());
    return _wcsicmp(r.c_str(), L"skip") != 0;
}

void App::SetInstallPathLocked(bool locked, const std::wstring& reason) {
    pathLocked_ = locked;
    pathLockReason_ = locked ? reason : L"";
}

void App::SetScopeSelector(bool visible, const std::wstring& current) {
    scopeVisible_ = visible;
    scopeDefault_ = (current == L"all") ? L"all" : L"current";
}

std::wstring App::GetInstallScope() const {
    if (!welcome_) return scopeDefault_;
    return welcome_->ScopeSelection();
}

void App::SetCleanInstallAvailable(bool available) {
    cleanInstallAvailable_ = available;
}

bool App::GetCleanInstall() const {
    return welcome_ && cleanInstallAvailable_ && welcome_->CleanInstall();
}

std::wstring App::ShowRunningApp(const std::wstring& exeName) {
    if (!initialized_ || !window_) return L"cancel";
    std::wstring result = L"cancel";
    const std::wstring exe = exeName;
    const auto fillProduct = [this](const wchar_t* key) { return ReplaceAll(LangText(key), L"{product}", productName_); };
    dispatcher_.Send([&] {
        DialogSpec spec;
        spec.title = fillProduct(L"product.running.title");
        // "installer needs the program files" / "uninstaller needs to remove them".
        spec.body = fillProduct(uninstall_ ? L"product.running.un.body" : L"product.running.body");
        spec.buttons = {LangText(L"running.btn.cancel"), LangText(L"running.btn.kill"), LangText(L"running.btn.quit"),
                        LangText(L"running.btn.retry")};
        spec.defaultIndex = 3;  // Retry is the primary button
        spec.cancelIndex = 0;   // Esc, the dialog's close button (and the window's close button)
        spec.poll = [exe] { return !IsImageRunning(exe); };  // closes by itself within a second of the product exiting
        spec.onButton = [this, exe, fillProduct](int index) {
            if (index == 3) return !IsImageRunning(exe);  // Retry: continue at once if it has already gone
            if (index != 1 && index != 2) return true;    // Cancel
            const int address = index == 1 ? runningKillAddress_ : runningQuitAddress_;
            if (address) {
                nsis::StateGuard guard;  // the callback may call this plug-in again
                nsis::CallFunction(address);
            }
            window_->SetDialogBody(fillProduct(L"product.running.waiting"));
            return false;  // the script is working on it; the poll closes the dialog once the product is gone
        };
        const int chosen = window_->ShowDialog(spec);
        // Retry only closes the dialog once the product is gone, so button 3 means the same as the poll.
        result = (chosen == InstallerWindow::DialogClosedByPoll || chosen == 3) ? L"gone" : L"cancel";
    });
    Log(L"ShowRunningApp(%s) -> %s", exeName.c_str(), result.c_str());
    return result;
}

// Every Show* / Attach* prepares its page (Enter / Attach) BEFORE Reveal(): Reveal() pumps messages
// (the fade, and DumpTree after RunFor when DUI_LOG is on), so a click that arrives between the window
// appearing and the page installing its notify / close handler is dispatched to nobody and dropped.
// Preparing first means the window is only ever visible with a page that can act on input.
std::wstring App::ShowWelcome(bool& shortcut) {
    shortcut = true;
    if (!initialized_ || !window_) return L"next";
    if (welcome_) {
        welcome_->SetPathLocked(pathLocked_, pathLockReason_);
        welcome_->SetScopeSelector(scopeVisible_, scopeDefault_);
        welcome_->SetCleanInstallAvailable(cleanInstallAvailable_);
    }
    welcome_->Enter(nsis::GetVar(INST_INSTDIR));
    window_->Reveal();
    window_->BringToFront();
    const auto result = welcome_->Run();
    shortcut = welcome_->CreateShortcut();
    return result == WelcomePage::Result::Next ? L"next" : L"cancel";
}

void App::AttachProgress() {
    if (!initialized_ || !window_) return;
    progress_->Attach(nsis::Parent());
    window_->Reveal();
    window_->BringToFront();
}

void App::SetStage(const std::wstring& text) {
    // Test hook: DUI_STAGE_LOG names a file that receives every stage text as it is set. Those
    // strings carry FR-026 - "Removing the old version (1/2)" - and are otherwise invisible to a run.
    if (wchar_t envPath[1024] = L""; GetEnvironmentVariableW(L"DUI_STAGE_LOG", envPath, 1024) > 0) {
        FILE* f = nullptr;
        if (_wfopen_s(&f, envPath, L"ab") == 0 && f) {
            const int n = WideCharToMultiByte(CP_UTF8, 0, text.c_str(), -1, nullptr, 0, nullptr, nullptr);
            if (n > 1) {
                std::string utf8(static_cast<size_t>(n), '\0');
                WideCharToMultiByte(CP_UTF8, 0, text.c_str(), -1, utf8.data(), n, nullptr, nullptr);
                utf8.resize(static_cast<size_t>(n - 1));
                utf8.push_back('\n');
                fwrite(utf8.data(), 1, utf8.size(), f);
            }
            fclose(f);
        }
    }
    if (!initialized_) return;
    if (!uninstall_ && !dispatcher_.IsUiThread()) {
        // First call from the NSIS install thread: catch native write-error boxes there (R8).
        native_error::InstallForCurrentThread([this](const std::wstring& msg) {
            ShowError(msg);          // NSIS aborts the install after its (now hidden) error box
            ScheduleFailureClose();
        });
    }
    dispatcher_.Post([this, text] {
        if (uprogress_) uprogress_->SetStage(text);
        else if (progress_) progress_->SetStage(text);
    });
}

std::wstring App::AskRetry(const std::wstring& reason) {
    if (!initialized_ || !window_) return L"abort";
    std::wstring result = L"abort";
    dispatcher_.Send([&] {
        DialogSpec spec;
        spec.title = LangText(L"retry.title");
        spec.body = ReplaceAll(reason, L"\\", L"\\​");  // let long paths wrap at separators
        spec.buttons = {LangText(L"retry.exit"), LangText(L"retry.retry")};
        spec.defaultIndex = 1;
        spec.cancelIndex = -1;  // must choose explicitly
        result = window_->ShowDialog(spec) == 1 ? L"retry" : L"abort";
    });
    Log(L"AskRetry -> %s", result.c_str());
    if (result == L"abort") ScheduleFailureClose();  // the script Aborts right after this returns
    return result;
}

void App::ShowError(const std::wstring& message) {
    if (!initialized_ || !window_) return;
    dispatcher_.Send([&] {
        DialogSpec spec;
        spec.title = LangText(L"error.title");
        spec.body = ReplaceAll(message, L"\\", L"\\​");
        spec.buttons = {LangText(L"error.ok")};
        spec.defaultIndex = 0;
        spec.cancelIndex = 0;
        window_->ShowDialog(spec);
    });
}

void App::ShowFinish(std::wstring& action, bool& readme, bool& website) {
    action = L"finish";
    // The product build has no readme option; the slot stays in the stack contract and is always 0.
    readme = false;
    website = true;
    if (!initialized_ || !window_) return;
    progress_->FinishGracefully();
    progress_->Detach();
    finish_->Enter();
    window_->Reveal();
    window_->BringToFront();
    if (finishShownAddress_) {
        const int address = finishShownAddress_;
        dispatcher_.Defer([this, address] { RunPageShownCallback(address); });  // runs inside finish_->Run()
    }
    const auto result = finish_->Run();
    if (result == FinishPage::Result::Closed) {
        // specs/011-finish-close-exits: the X button exits without any finish-page action.
        action = L"close";
        readme = false;
        website = false;
    } else {
        action = result == FinishPage::Result::Launch ? L"launch" : L"finish";
        website = finish_->OpenWebsite();
    }
}

void App::ShowUninstallConfirm(bool& start, bool& keepConfig) {
    start = false;
    keepConfig = true;
    if (!initialized_ || !window_ || !confirm_) return;
    confirm_->Enter();
    window_->Reveal();
    window_->BringToFront();
    start = confirm_->Run() == ConfirmPage::Result::Start;
    keepConfig = confirm_->KeepConfig();
}

void App::AttachUninstallProgress() {
    if (!initialized_ || !window_ || !uprogress_) return;
    uprogress_->Attach();
    window_->Reveal();
    window_->BringToFront();
    SetTimer(dispatcher_.Hwnd(), kAdvanceTimer, 100, AdvanceTimer);
}

void App::SetProgress(int percent) {
    if (!initialized_) return;
    dispatcher_.Post([this, percent] {
        if (uprogress_) uprogress_->SetProgress(percent);
    });
}

void App::ShowUninstallDone() {
    if (!initialized_ || !window_ || !uprogress_ || !done_) return;
    window_->Reveal();
    uprogress_->Complete();  // bar to 100 % and its reveal animation; no user click
    uprogress_->Detach();
    done_->Enter();
    window_->BringToFront();
    if (unDoneShownAddress_) {
        const int address = unDoneShownAddress_;
        dispatcher_.Defer([this, address] { RunPageShownCallback(address); });  // runs inside done_->Run()
    }
    done_->Run();
}

void App::SetUninstallFeedbackEnabled(bool enabled) {
    if (!initialized_ || !window_ || !done_) return;
    dispatcher_.Send([this, enabled] {
        if (done_) done_->SetFeedbackEnabled(enabled);
    });
}

bool App::GetUninstallFeedback() const {
    return done_ ? done_->FeedbackWanted() : true;
}

void App::WaitMs(int ms) {
    if (!initialized_ || !window_ || ms <= 0) return;
    dispatcher_.Send([ms] { modal::RunFor(static_cast<DWORD>(ms)); });
}

void App::RunPageShownCallback(int address) {
    if (!window_ || !window_->GetHWND()) return;
    UpdateWindow(window_->GetHWND());  // the page is on screen before the script's hook starts
    Log(L"page-shown callback %d", address);
    nsis::StateGuard guard;  // the callback may call SetBusy / HookDialog (re-entrancy, contract 1.2.0)
    nsis::CallFunction(address);
}

void App::SetBusy(bool busy) {
    if (!initialized_ || !window_) return;
    dispatcher_.Send([&] {
        if (window_) window_->SetBusy(busy);
    });
}

std::wstring App::HookDialog(const std::wstring& mode, const std::wstring& message) {
    const bool ask = mode == L"ask";
    if (!initialized_ || !window_) return ask ? L"exit" : L"ok";
    std::wstring result = ask ? L"exit" : L"ok";
    dispatcher_.Send([&] {
        if (!window_) return;
        DialogSpec spec;
        spec.title = LangText(ask ? L"hook.dlg.title_ask" : L"hook.dlg.title");
        spec.body = ReplaceAll(message, L"\\", L"\\​");  // let long paths wrap at separators
        if (ask) {
            spec.buttons = {LangText(L"hook.btn.exit"), LangText(L"hook.btn.skip"), LangText(L"hook.btn.retry")};
            spec.defaultIndex = 2;
            spec.cancelIndex = 0;
            const int index = window_->ShowDialog(spec);
            result = index == 2 ? L"retry" : index == 1 ? L"skip" : L"exit";
        } else {
            spec.buttons = {LangText(L"hook.btn.ok")};
            spec.defaultIndex = 0;
            spec.cancelIndex = 0;
            window_->ShowDialog(spec);
        }
    });
    Log(L"HookDialog %s -> %s", mode.c_str(), result.c_str());
    // A section hook that aborts: NSIS only runs .onInstFailed / un.onUninstFailed once its (hidden) Cancel
    // button is pressed, exactly as after AskRetry -> exit.
    if (mode == L"fatal") ScheduleFailureClose();
    return result;
}

void App::Close() {
    if (progress_) progress_->Detach();
    if (uprogress_) uprogress_->Detach();
    if (window_ && window_->GetHWND()) window_->FadeOutAndDestroy();
    welcome_.reset();
    progress_.reset();
    finish_.reset();
    confirm_.reset();
    uprogress_.reset();
    done_.reset();
    window_.reset();
    modal::RemoveGetMessageHook();
    WaitForWebViewExit(3000);  // the agreement's WebView2 data folder lives in $PLUGINSDIR (004 FR-017)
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
