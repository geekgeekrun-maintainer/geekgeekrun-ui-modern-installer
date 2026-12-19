; NSIS Modern UI Demo installer (contracts/nsis-integration.md).
; Build through scripts/build.ps1, which passes:
;   PRODUCT_NAME PRODUCT_DIR PRODUCT_EXE PRODUCT_VERSION MT_EXE PLUGIN_DIR PAYLOAD_NSH INSTALL_MODE OUTFILE
;   [TEST_HOOKS] [SLOW_PAYLOAD] [BASELINE] [HOOKS_FILE HOOKRUNNER_DIR]  (lifecycle hooks, specs/003-lifecycle-hooks)
; NSIS owns every install action (files, registry, shortcuts, launch, rollback); DuiInstaller.dll only
; presents the UI and returns the user's choices (Constitution principle I).

Unicode true
Target x86-unicode

; Product identity for a real package (scripts/build.ps1 -ProductConfig). The generated file is
; UTF-8 with BOM, so Chinese names and paths survive; without it the demo defaults below apply.
!ifdef PRODUCT_DEFS
  !include "${PRODUCT_DEFS}"
!endif
; Classic MUI2 baseline has no plug-in: strip analytics defines so it stays a pure size baseline.
!ifdef BASELINE
  !undef GTAG_MEASUREMENT_ID
  !undef GTAG_API_SECRET
!endif

!ifndef PRODUCT_NAME
  !define PRODUCT_NAME "ABCD"
!endif
!ifndef PRODUCT_DIR
  !define PRODUCT_DIR "abcd"
!endif
!ifndef PRODUCT_EXE
  !define PRODUCT_EXE "abcd.exe"
!endif
!ifndef PRODUCT_VERSION
  !define PRODUCT_VERSION "1.0.0"
!endif
!ifndef PRODUCT_VERSION_4
  !define PRODUCT_VERSION_4 "${PRODUCT_VERSION}.0"
!endif
!ifndef OUTFILE
  !define OUTFILE "setup.exe"
!endif
; Authenticode signing (scripts/build.ps1 -Sign). NSIS builds the uninstaller at compile time and
; embeds it, so it has to be signed here; the installer itself is signed after makensis returns.
!ifdef SIGNTOOL
  !uninstfinalize '"${SIGNTOOL}" sign /fd sha256 /sha1 ${SIGN_SHA1} "%1"'
!endif
!ifndef UNINSTALL_DONE_URL
  ; Opened after the uninstall finished, with <sep>body=.. appended (un.FeedbackUrl).
  !define UNINSTALL_DONE_URL "http://example.com/uninstall-survey"
!endif
!ifndef UNINSTALL_DONE_SEP
  !define UNINSTALL_DONE_SEP "?"
!endif
!ifndef UNINSTALL_FEEDBACK
  !define UNINSTALL_FEEDBACK "1"
!endif
!ifndef FINISH_WEBSITE_URL
  !define FINISH_WEBSITE_URL "https://example.com/"   ; finish page option "访问 example.com" (demo)
!endif
!ifndef PRODUCT_PUBLISHER
  !define PRODUCT_PUBLISHER "ABCD Demo"
!endif
!ifndef PRODUCT_BRAND_NAME
  !define PRODUCT_BRAND_NAME "甲乙丙丁"
!endif
!ifndef PRODUCT_DESCRIPTION
  !define PRODUCT_DESCRIPTION "${PRODUCT_NAME} Setup"
!endif
!ifndef PRODUCT_COPYRIGHT
  !define PRODUCT_COPYRIGHT "${PRODUCT_PUBLISHER}"
!endif
!ifdef PRODUCT_COMMIT
  !define DUI_ANALYTICS_BUILD_HASH "${PRODUCT_COMMIT}"
!else
  !define DUI_ANALYTICS_BUILD_HASH ""
!endif
; Installer package identity reported with every installer/uninstaller analytics event.
!ifndef DUI_ANALYTICS_INSTALLER_VERSION
  !define DUI_ANALYTICS_INSTALLER_VERSION "${PRODUCT_VERSION}"
!endif
!ifndef DUI_ANALYTICS_INSTALLER_COMMIT_HASH
  !define DUI_ANALYTICS_INSTALLER_COMMIT_HASH "${DUI_ANALYTICS_BUILD_HASH}"
!endif
!ifdef TEST_HOOKS
  !define DUI_ANALYTICS_TEST_HOOKS "1"
!else
  !define DUI_ANALYTICS_TEST_HOOKS "0"
!endif
; The uninstall key is named after the product GUID when one is given: that is the identity the old
; electron-builder package registered under, so an upgrade keeps the same Control Panel entry.
!ifndef PRODUCT_ID
  !ifdef PRODUCT_GUID
    !define PRODUCT_ID "${PRODUCT_GUID}"
  !else
    !define PRODUCT_ID "${PRODUCT_NAME}"
  !endif
!endif
; ~/ABCD_INSTALLED_FLAG.txt: written after a successful install, deleted by the uninstaller (with the configuration).
; It is a compatibility marker only: whether the agreement is shown follows the app's first-run flag
; (DuiAgreementCheck, specs/013), not this file.
!define INSTALLED_FLAG_NAME "${PRODUCT_NAME}_INSTALLED_FLAG.txt"
!define INSTALLED_FLAG_TOKEN "1234"   ; written by the installer; no longer read by DuiAgreementCheck
!define UNINST_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\${PRODUCT_ID}"

Name "${PRODUCT_NAME}"
OutFile "${OUTFILE}"
SetCompressor /SOLID lzma
!ifdef PRODUCT_BRANDING
  BrandingText "${PRODUCT_BRANDING} ${PRODUCT_VERSION}"
!else
  BrandingText " "
!endif
!ifdef INSTALLER_ICON
  Icon "${INSTALLER_ICON}"
!endif
!ifdef UNINSTALLER_ICON
  UninstallIcon "${UNINSTALLER_ICON}"
!else
  !ifdef INSTALLER_ICON
    UninstallIcon "${INSTALLER_ICON}"
  !endif
!endif
AutoCloseWindow true
ShowInstDetails nevershow
ShowUninstDetails nevershow
; Integrity: the whole exe is CRC-checked at start-up, before .onInit and the UI ("Verifying installer: n%" window when
; it takes over a second; NSIS's native error box when the data is damaged). "force": /NCRC cannot skip it.
CRCCheck force
VIProductVersion "${PRODUCT_VERSION_4}"
VIAddVersionKey /LANG=0 "ProductName" "${PRODUCT_NAME}"
VIAddVersionKey /LANG=0 "FileDescription" "${PRODUCT_DESCRIPTION}"
VIAddVersionKey /LANG=0 "FileVersion" "${PRODUCT_VERSION}"
VIAddVersionKey /LANG=0 "ProductVersion" "${PRODUCT_VERSION}"
VIAddVersionKey /LANG=0 "CompanyName" "${PRODUCT_PUBLISHER}"
VIAddVersionKey /LANG=0 "LegalCopyright" "${PRODUCT_COPYRIGHT}"

; One package, both scopes (specs/006-legacy-upgrade-cleanup). The manifest stays asInvoker so a
; per-user install never sees UAC; a machine-level target re-launches itself elevated in DuiScopeInit.
; Any $INSTDIR other than this default at .onInit means the caller passed /D=.
!ifndef SCOPE_COMPILE_DIR
  !define SCOPE_COMPILE_DIR "$LOCALAPPDATA\Programs\${PRODUCT_DIR}"
!endif
RequestExecutionLevel user
InstallDir "${SCOPE_COMPILE_DIR}"

; --- HiDPI: Per-Monitor v2 manifest (research R2 / T009) -------------------------------------------
ManifestDPIAware true
ManifestSupportedOS all
!ifdef MT_EXE
  !packhdr "$%TEMP%\dui-exehead-${PRODUCT_DIR}.tmp" 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "${__FILEDIR__}\tools\merge-manifest.ps1" -ExeHead "$%TEMP%\dui-exehead-${PRODUCT_DIR}.tmp" -Mt "${MT_EXE}" -Manifest "${__FILEDIR__}\manifest\dpi.manifest"'
!endif

!include LogicLib.nsh
!include FileFunc.nsh
!include TextFunc.nsh
!include StrFunc.nsh
${UnStrRep}
!include WinMessages.nsh
!include WinVer.nsh
!include x64.nsh
!include nsDialogs.nsh
Var DuiNativeUi   ; "1" = native NSIS wizard (USE_NSIS_NATIVE_UI=1 or modern UI init failed)
!ifdef GTAG_MEASUREMENT_ID
Var DuiAnalyticsStarted
Var DuiAnalyticsCompleted
Var DuiAnalyticsCancelled
Var DuiAnalyticsFailureReason
Var DuiAnalyticsScopeTmp
Var DuiAnalyticsCleanTmp
Var DuiNativeStage
!endif
!include "include\DuiInstaller.nsh"
!include "include\Validate.nsh"
!include "include\Preflight.nsh"
!include "include\DuiUninstaller.nsh"
!include "include\HiddenExec.nsh"
; Lifecycle hooks: the packager's configuration first, then the macros that read it (docs/hooks.md).
!ifdef HOOKS_FILE
  !include "${HOOKS_FILE}"
!endif
!include "include\DuiHooks.nsh"

!ifdef PLUGIN_DIR
  !addplugindir /x86-unicode "${PLUGIN_DIR}"
!endif
!ifdef HOOKRUNNER_DIR
  !addplugindir /x86-unicode "${HOOKRUNNER_DIR}"
!endif

; Scope and legacy handling call the plug-in for stage text, so they come after addplugindir.
!include "include\Legacy.nsh"
!include "include\InstallScope.nsh"
!include "include\RunningApp.nsh"
; Data directories removed by the uninstaller when the user does not keep the configuration. Generated
; by scripts/build.ps1 from the product config (outside the install directory, so not in the install log).
!ifdef PRODUCT_DATA_NSH
  !include "${PRODUCT_DATA_NSH}"
!endif

; --- Pages & languages -------------------------------------------------------------------------------
; English is loaded first so it is the fallback for every other system language (FR-053, research R7).
!ifdef BASELINE
  ; Classic MUI2 installer with the same payload: the size baseline of Constitution principle III.
  !include MUI2.nsh
  !define MUI_FINISHPAGE_RUN "$INSTDIR\${PRODUCT_EXE}"
  !insertmacro MUI_PAGE_DIRECTORY
  !insertmacro MUI_PAGE_INSTFILES
  !insertmacro MUI_PAGE_FINISH
  !insertmacro MUI_UNPAGE_INSTFILES
  !insertmacro MUI_LANGUAGE "English"
  !insertmacro MUI_LANGUAGE "SimpChinese"
!else
  ; MUI2 is used only for the native fallback wizard (and its UI resources); the modern plugin hides the
  ; NSIS parent window. MUI_CUSTOMFUNCTION_GUIINIT runs after MUI2 has initialized the outer dialog/header.
  !include MUI2.nsh
  !ifdef INSTALLER_ICON
    !define MUI_ICON "${INSTALLER_ICON}"
  !endif
  !ifdef UNINSTALLER_ICON
    !define MUI_UNICON "${UNINSTALLER_ICON}"
  !else ifdef INSTALLER_ICON
    !define MUI_UNICON "${INSTALLER_ICON}"
  !endif
  !define MUI_WELCOMEFINISHPAGE_BITMAP "${__FILEDIR__}\assets\native-wizard-placeholder.bmp"
  !define MUI_UNWELCOMEFINISHPAGE_BITMAP "${__FILEDIR__}\assets\native-wizard-placeholder.bmp"
  !define MUI_CUSTOMFUNCTION_GUIINIT DuiOnGUIInit
  !define MUI_CUSTOMFUNCTION_ABORT DuiOnUserAbort
  !define MUI_ABORTWARNING
  !define MUI_ABORTWARNING_CANCEL_DEFAULT
  !define MUI_ABORTWARNING_TEXT "$(native.exit.confirm)"
  Page custom WelcomeCreate WelcomeLeave
  !define MUI_PAGE_CUSTOMFUNCTION_PRE NativeWelcomeSkip
  !define MUI_PAGE_CUSTOMFUNCTION_SHOW NativeWelcomeShow
  !insertmacro MUI_PAGE_WELCOME
  !define MUI_PAGE_CUSTOMFUNCTION_PRE NativeDirectorySkip
  !define MUI_PAGE_CUSTOMFUNCTION_LEAVE NativeDirectoryLeave
  !insertmacro MUI_PAGE_DIRECTORY
  Page custom NativeOptionsCreate NativeOptionsLeave
  Page instfiles "" InstShow
  Page custom FinishCreate FinishLeave
  !define MUI_PAGE_CUSTOMFUNCTION_PRE NativeFinishSkip
  !define MUI_PAGE_CUSTOMFUNCTION_SHOW NativeFinishShow
  !define MUI_PAGE_CUSTOMFUNCTION_LEAVE NativeFinishLeave
  !define MUI_FINISHPAGE_NOREBOOTSUPPORT
  !define MUI_FINISHPAGE_TITLE "$(native.finish.title)"
  !define MUI_FINISHPAGE_TEXT "$(native.finish.text)"
  !define MUI_FINISHPAGE_BUTTON "$(native.finish.button)"
  !define MUI_FINISHPAGE_RUN "$INSTDIR\${PRODUCT_EXE}"
  !define MUI_FINISHPAGE_RUN_TEXT "$(native.finish.launch)"
  !define MUI_FINISHPAGE_RUN_FUNCTION NativeFinishRun
  !define MUI_FINISHPAGE_SHOWREADME "${FINISH_WEBSITE_URL}"
  !define MUI_FINISHPAGE_SHOWREADME_TEXT "$(native.finish.website)"
  !define MUI_FINISHPAGE_SHOWREADME_FUNCTION NativeFinishWebsite
  !insertmacro MUI_PAGE_FINISH
  ; Uninstaller (specs/002-modern-uninstaller-ui): confirm -> survey + progress -> done.
  UninstPage custom un.ConfirmCreate un.ConfirmLeave
  UninstPage instfiles "" un.InstShow
  UninstPage custom un.DoneCreate un.DoneLeave
  !define MUI_CUSTOMFUNCTION_UNGUIINIT un.DuiOnGUIInit
  !define MUI_PAGE_CUSTOMFUNCTION_PRE un.NativeDoneSkip
  !define MUI_PAGE_CUSTOMFUNCTION_SHOW un.NativeDoneShow
  !define MUI_PAGE_CUSTOMFUNCTION_LEAVE un.NativeDoneLeave
  !define MUI_FINISHPAGE_NOREBOOTSUPPORT
  !define MUI_FINISHPAGE_TITLE "$(un.native.done.title)"
  !define MUI_FINISHPAGE_TEXT "$(un.native.done.text)"
  !define MUI_FINISHPAGE_BUTTON "$(native.finish.button)"
  !define MUI_FINISHPAGE_SHOWREADME "${UNINSTALL_DONE_URL}"
  !define MUI_FINISHPAGE_SHOWREADME_TEXT "$(un.native.feedback)"
  !define MUI_FINISHPAGE_SHOWREADME_FUNCTION un.NativeDoneFeedback
  !insertmacro MUI_UNPAGE_FINISH
  !insertmacro MUI_LANGUAGE "English"
  !insertmacro MUI_LANGUAGE "SimpChinese"
!endif
!include "lang\English.nsh"
!include "lang\SimpChinese.nsh"
; After the language files: its DetailPrint uses $(un.stage.stop).
!include "include\PreUninstall.nsh"

Var CreatedInstDir
Var DuiRootLogged     ; set by DuiRemoveLogged
Var DuiWroteKey       ; declared before .onInstFailed uses them (they were ignored as unknown before)
Var DuiWroteShortcut
Var DuiWroteDesktop   ; 1 once the desktop shortcut was created (rollback)
Var DesktopShortcut   ; 1 | 0  welcome page checkbox (always 1 when silent, FR-042)
Var CleanInstall      ; 1 = welcome page "进行干净安装" checked (always 0 when silent)
Var CleanInstallAvailable ; 1 when $CleanDataDir exists before ShowWelcome
Var KeepConfig   ; 1 = keep the user configuration (confirm page checkbox; always 1 when silent)
Var UninstallFeedback ; 1 = open the feedback page after the done page closes
Var InstalledFlag ; full path of ${INSTALLED_FLAG_NAME} ($PROFILE, i.e. ~)
Var DuiWroteFlag  ; 1 once the installed flag was written (rollback)
Var DuiTombstone ; specs/018: unique dir a locked file was renamed into (empty = none)
Var DuiTombstoneUsed ; 1 once at least one file was moved into $DuiTombstone
Var DuiInstallPreCleanFile ; specs/019: full destination currently checked
Var DuiInstallPreCleanRel  ; its path relative to $INSTDIR
Var DuiInstallPreCleanMoved ; 1 when the destination was moved aside
Var DuiInstallTombstone ; specs/019: unique install-side tombstone dir
Var DuiInstallTombstoneUsed ; 1 once a destination file was moved there
Var DuiInstallTombstonePath ; full path of the current tombstone file
Var AgreementSkipped  ; 1 when callback "agreement" said the terms were already accepted
Var AgreementAccepted ; 1 when this run's welcome flow accepted the agreement (never in silent mode)
Var FirstRunFlag      ; full path of ~/.geekgeekrun/storage/ui-first-launch-notice-flag
Var CleanDataDir      ; product clean-install state dir (template: ~/.abcd-installer)
; Native NSIS wizard controls (nsDialogs handles; 0 when the control is not on the page).
Var NativeShortcutCheck
Var NativeCleanCheck
Var NativeKeepCheck

; $InstalledFlag = $PROFILE\${INSTALLED_FLAG_NAME}. Test builds take the folder from ABCD_FLAG_DIR when set, so the
; smoke tests never touch the real home folder (tests/smoke/helpers/Smoke.psm1). Uses $0.
!macro DuiInitFlagPath
  StrCpy $InstalledFlag "$PROFILE\${INSTALLED_FLAG_NAME}"
  !ifdef TEST_HOOKS
    ReadEnvStr $0 ABCD_FLAG_DIR
    ${If} $0 != ""
      CreateDirectory "$0"
      StrCpy $InstalledFlag "$0\${INSTALLED_FLAG_NAME}"
    ${EndIf}
  !endif
!macroend

; $FirstRunFlag = ~/.geekgeekrun/storage/ui-first-launch-notice-flag (the app's first-run gate).
; Test builds take the root from GGR_FLAG_DIR so smoke tests never touch the real home folder.
!macro DuiInitFirstRunFlagPath
  StrCpy $FirstRunFlag "$PROFILE\.geekgeekrun\storage\ui-first-launch-notice-flag"
  !ifdef TEST_HOOKS
    ReadEnvStr $0 GGR_FLAG_DIR
    ${If} $0 != ""
      StrCpy $FirstRunFlag "$0\storage\ui-first-launch-notice-flag"
    ${EndIf}
  !endif
!macroend

; Clean-install checkbox directory: template default ~/.abcd-installer, product configs override with
; PRODUCT_CLEAN_DIR (geekgeekrun: ~/.geekgeekrun). Test builds can redirect it with ABCD_CLEAN_DIR;
; GGR_FLAG_DIR stays a fallback for existing product-branch tests.
!ifndef PRODUCT_CLEAN_DIR
  !define PRODUCT_CLEAN_DIR "$PROFILE\.abcd-installer"
!endif
!macro DuiInitCleanDataDir
  StrCpy $CleanDataDir "${PRODUCT_CLEAN_DIR}"
  !ifdef TEST_HOOKS
    ReadEnvStr $0 ABCD_CLEAN_DIR
    ${If} $0 == ""
      ReadEnvStr $0 GGR_FLAG_DIR
    ${EndIf}
    ${If} $0 != ""
      StrCpy $CleanDataDir "$0"
    ${EndIf}
  !endif
!macroend
!insertmacro DuiHookFunctions ""
!insertmacro DuiHookFunctions "un."
!ifmacrodef DuiHookHandlers
  !insertmacro DuiHookHandlers   ; the packager's handler functions (HOOK_<name>_HANDLER)
!endif

!ifdef GTAG_MEASUREMENT_ID
!macro DuiAnalyticsTrack NAME PARAMS
  Push $0
  DuiInstaller::TrackEvent "${NAME}" "${PARAMS}"
  Pop $0
  Pop $0
!macroend

Function DuiAnalyticsScope
  StrCpy $DuiAnalyticsScopeTmp "current"
  ${If} $InstallScope == "machine"
    StrCpy $DuiAnalyticsScopeTmp "all"
  ${EndIf}
FunctionEnd

Function un.DuiAnalyticsScope
  StrCpy $DuiAnalyticsScopeTmp "current"
  ${If} $InstallScope == "machine"
    StrCpy $DuiAnalyticsScopeTmp "all"
  ${EndIf}
FunctionEnd

Function un.DuiAnalyticsClean
  StrCpy $DuiAnalyticsCleanTmp "0"
  ${If} $KeepConfig == "0"
    StrCpy $DuiAnalyticsCleanTmp "1"
  ${EndIf}
FunctionEnd

Function DuiAnalyticsInstallerStarted
  ${If} $DuiAnalyticsStarted != "1"
    Call DuiAnalyticsScope
    !insertmacro DuiAnalyticsTrack "installer_started" "install_scope=$DuiAnalyticsScopeTmp"
    StrCpy $DuiAnalyticsStarted "1"
  ${EndIf}
FunctionEnd

; Preflight failure reports installer_started + installer_install_failed with the detected reasons.
Function DuiAnalyticsPreflightFailed
  Call DuiAnalyticsInstallerStarted
  Call DuiAnalyticsScope
  !insertmacro DuiAnalyticsTrack "installer_install_failed" "install_scope=$DuiAnalyticsScopeTmp;clean_install=0;failure_reason=$DuiPreflightReason"
  DuiInstaller::FlushAnalytics 1500
FunctionEnd
!endif

!ifndef BASELINE
; Native NSIS wizard cancel: MUI2 calls this only after the user confirmed the abort warning.
Function DuiOnUserAbort
  !ifdef GTAG_MEASUREMENT_ID
    ${If} $DuiNativeUi == "1"
    ${AndIfNot} ${Silent}
    ${AndIf} $DuiAnalyticsCompleted != "1"
    ${AndIf} $DuiAnalyticsCancelled != "1"
      Call DuiAnalyticsScope
      !insertmacro DuiAnalyticsTrack "installer_cancelled" "install_scope=$DuiAnalyticsScopeTmp;clean_install=$CleanInstall;cancel_stage=$DuiNativeStage"
      StrCpy $DuiAnalyticsCancelled "1"
      DuiInstaller::FlushAnalytics 1500
    ${EndIf}
  !endif
FunctionEnd
!endif

; --- Callbacks ---------------------------------------------------------------------------------------
Function .onInit
  ; Native NSIS wizard override: USE_NSIS_NATIVE_UI=1 (also used when the modern UI fails to initialise).
  ReadEnvStr $0 USE_NSIS_NATIVE_UI
  ${If} $0 == "1"
    StrCpy $DuiNativeUi "1"
  ${Else}
    StrCpy $DuiNativeUi "0"
  ${EndIf}
  ; Test-only language override: /LANG=1033 or /LANG=2052 (tests/smoke/Language.Tests.ps1).
  ; Must run before DuiScopeInit, which passes the resolved $LANGUAGE on to the elevated child.
  ${GetParameters} $0
  !ifndef BASELINE
    ; specs/017: the parent launches this same installer elevated with /CLEARPENDING to clear only the
    ; pending reboot-delete pairs under /D=<path>. Nothing else runs in this maintenance mode.
    ${GetOptions} $0 "/CLEARPENDING" $1
    ${IfNot} ${Errors}
      DuiInstaller::ClearPendingRebootDeletes "$INSTDIR"
      Pop $1
      ${If} $1 == "ok"
        SetErrorLevel 0
      ${ElseIf} $1 == "denied"
        SetErrorLevel 10
      ${Else}
        SetErrorLevel 11
      ${EndIf}
      Quit
    ${EndIf}
  !endif
  ClearErrors
  ${GetOptions} $0 "/LANG=" $1
  ${IfNot} ${Errors}
    StrCpy $LANGUAGE $1
  ${EndIf}
  ; Scope, elevation, legacy detection and the locked-path check. May Quit (FR-004, FR-032).
  ; Sets $InstallScope, $UninstRoot and the shell context, so nothing below needs a compile-time mode.
  Call DuiScopeInit
  !ifdef GTAG_MEASUREMENT_ID
    StrCpy $DuiAnalyticsStarted "0"
    StrCpy $DuiAnalyticsCompleted "0"
    StrCpy $DuiAnalyticsCancelled "0"
    StrCpy $DuiAnalyticsFailureReason "unknown"
    StrCpy $DuiNativeStage "welcome"
    Push $0
    StrCpy $0 "fresh"
    ${If} $LegacyFound == "1"
      StrCpy $0 "upgrade"
    ${EndIf}
    DuiInstaller::InitAnalytics "${GTAG_MEASUREMENT_ID}" "${GTAG_API_SECRET}" "${PRODUCT_VERSION}" "${DUI_ANALYTICS_BUILD_HASH}" "${DUI_ANALYTICS_INSTALLER_VERSION}" "${DUI_ANALYTICS_INSTALLER_COMMIT_HASH}" "$0" "${DUI_ANALYTICS_TEST_HOOKS}"
    Pop $0
    Pop $0
    ${If} ${Silent}
      DuiInstaller::SetAnalyticsMode "silent"
    ${ElseIf} $DuiNativeUi == "1"
      DuiInstaller::SetAnalyticsMode "native"
    ${Else}
      DuiInstaller::SetAnalyticsMode "modern"
    ${EndIf}
  !endif
  ; System requirements (specs/005-preflight-checks), before the hooks run and before the UI plug-in is loaded.
  ; With a UI the check runs at the start of .onGUIInit instead: NSIS only switches to the language chosen here
  ; ($LANGUAGE, /LANG=) after .onInit returns, and the native box must be in that language. Silent installs never
  ; reach .onGUIInit and show no box anyway (exit code 3 only).
  !ifdef BASELINE
    Call DuiPreflight
  !else
    ${If} ${Silent}
      Call DuiPreflight
      ; A silent run has no welcome page to come back to: stop the product now, then tell the caller that it
      ; could not be stopped (exit code 6). Nothing has been written at this point.
      !insertmacro DuiRunningAppEnsureSilent
    ${EndIf}
  !endif
  StrCpy $DesktopShortcut "1"
  StrCpy $CleanInstall "0"
  StrCpy $CleanInstallAvailable "0"
  StrCpy $AgreementSkipped "0"
  StrCpy $AgreementAccepted "0"
  !insertmacro DuiInitFlagPath
  !insertmacro DuiInitFirstRunFlagPath
  !insertmacro DuiInitCleanDataDir
  ${DuiHookInit}
  ${DuiHookSetShortcut} $DesktopShortcut
FunctionEnd

!ifndef BASELINE
; Callback "agreement" (contract 2.1.0): called by DuiInstaller after "开始安装" passed the path checks, right before
; the agreement window. Out: $R9 = skip (the app's first-run flag exists: the user already accepted the terms) |
; show (no agreement record).
Function DuiAgreementCheck
  StrCpy $R9 "show"
  StrCpy $AgreementSkipped "0"
  ; specs/013-agreement-follows-first-run-flag: the app's first-run flag is the user's agreement record.
  ; It is written by the app after the first-run flow and by this installer after an accepted agreement.
  ; The install state and the legacy GeekGeekRun_INSTALLED_FLAG.txt no longer decide this: a reinstall /
  ; upgrade with the flag missing must show the agreement again.
  ${If} ${FileExists} "$FirstRunFlag"
    StrCpy $R9 "skip"
    StrCpy $AgreementSkipped "1"
  ${EndIf}
FunctionEnd
!endif

!ifndef BASELINE
; MUI2 extracts the small placeholder wizard bitmap during its GUI init; in native mode replace it
; with the full-colour illustration embedded as JPEG (decoded by the plug-in) to stay inside the size budget.
Function DuiPrepareNativeWizardBitmap
  InitPluginsDir
  File /oname=$PLUGINSDIR\native-wizard.jpg "${__FILEDIR__}\assets\native-wizard.jpg"
  Delete "$PLUGINSDIR\modern-wizard.bmp"
  DuiInstaller::PrepareWizardBitmap "$PLUGINSDIR\native-wizard.jpg" "$PLUGINSDIR\modern-wizard.bmp"
  Pop $0
  Delete "$PLUGINSDIR\native-wizard.jpg"
FunctionEnd

Function DuiOnGUIInit
  Call DuiPreflight   ; native box + exit code 3 when the system requirements are not met; the UI is never loaded
  ${If} $DuiNativeUi == "1"
    !ifdef GTAG_MEASUREMENT_ID
      DuiInstaller::SetAnalyticsMode "native"
    !endif
    Call DuiPrepareNativeWizardBitmap
    Return
  ${EndIf}
  !ifdef TEST_HOOKS
    ReadEnvStr $0 ABCD_FORCE_UI_FAIL
    ${If} $0 == "1"
      StrCpy $DuiNativeUi "1"
      !ifdef GTAG_MEASUREMENT_ID
        DuiInstaller::SetAnalyticsMode "native"
      !endif
      Call DuiPrepareNativeWizardBitmap
      Return
    ${EndIf}
  !endif
  DuiInstaller::Init $LANGUAGE "${PRODUCT_NAME}" "${PRODUCT_DIR}"
  Pop $0
  ${If} $0 != "ok"
    ; Modern UI failed to initialise: fall back to the native NSIS wizard instead of aborting.
    StrCpy $DuiNativeUi "1"
    !ifdef GTAG_MEASUREMENT_ID
      DuiInstaller::SetAnalyticsMode "native"
    !endif
    Call DuiPrepareNativeWizardBitmap
    Return
  ${EndIf}
  DuiInstaller::SetBrandName "${PRODUCT_BRAND_NAME}"
  GetFunctionAddress $0 DuiValidate
  DuiInstaller::RegisterCallback "validate" $0
  GetFunctionAddress $0 DuiAgreementCheck
  DuiInstaller::RegisterCallback "agreement" $0
  GetFunctionAddress $0 DuiRunningAppQuit
  DuiInstaller::RegisterCallback "running_quit" $0
  GetFunctionAddress $0 DuiRunningAppKill
  DuiInstaller::RegisterCallback "running_kill" $0
  !ifdef HOOK_finish_shown_CMD
    GetFunctionAddress $0 DuiHookOnFinishShown
    DuiInstaller::RegisterCallback "finish_shown" $0
  !endif
FunctionEnd

; Callbacks "running_quit" / "running_kill" (contract 2.3.0): the plug-in calls them when 关闭程序 / 终止进程 is
; pressed on the product-still-running dialog. They act and return; the dialog's 1 s poll closes it once the
; product is gone - or keeps it open when the action did not work (access denied, the product ignores WM_CLOSE).
Function DuiRunningAppQuit
  !ifdef PRODUCT_QUIT_ARGS
    ${If} ${FileExists} "$INSTDIR\${PRODUCT_EXE}"
      Exec '"$INSTDIR\${PRODUCT_EXE}" ${PRODUCT_QUIT_ARGS}'
    ${EndIf}
  !endif
  ; Close only the copy installed at this path; other same-named installations are left alone.
  DuiInstaller::StopProductAtPath "$INSTDIR\${PRODUCT_EXE}" close
FunctionEnd

Function DuiRunningAppKill
  DuiInstaller::StopProductAtPath "$INSTDIR\${PRODUCT_EXE}" force
FunctionEnd

Function WelcomeCreate
  ${If} $DuiNativeUi == "1"
    Abort
  ${EndIf}
  ${Do}
    ; Tell the page what it may offer before it is built (plugin contract 2.2.0).
    !ifndef BASELINE
      ${If} $LegacyFound == "1"
        DuiInstaller::SetInstallPathLocked 1 "$(legacy.note)"
      ${Else}
        DuiInstaller::SetInstallPathLocked 0 ""
      ${EndIf}
      ${If} $LegacyFound != "1"
      ${AndIf} $InstallScopeUi == "1"
        ${If} $InstallScope == "machine"
          DuiInstaller::SetScopeSelector 1 "all"
        ${Else}
          DuiInstaller::SetScopeSelector 1 "current"
        ${EndIf}
      ${Else}
        ${If} $InstallScope == "machine"
          DuiInstaller::SetScopeSelector 0 "all"
        ${Else}
          DuiInstaller::SetScopeSelector 0 "current"
        ${EndIf}
      ${EndIf}
      StrCpy $CleanInstallAvailable "0"
      ${If} ${FileExists} "$CleanDataDir\*.*"
        StrCpy $CleanInstallAvailable "1"
      ${EndIf}
      DuiInstaller::SetCleanInstallAvailable $CleanInstallAvailable
    !endif
    !ifdef GTAG_MEASUREMENT_ID
      Call DuiAnalyticsInstallerStarted
    !endif
    DuiInstaller::ShowWelcome
    Pop $0                ; next | cancel
    Pop $DesktopShortcut  ; 1 | 0
    ${DuiHookSetShortcut} $DesktopShortcut
    ${If} $0 == "cancel"
      DuiInstaller::Close
      Quit
    ${EndIf}
    !ifndef BASELINE
      DuiInstaller::GetCleanInstall
      Pop $CleanInstall
    !endif
    ; "next" means the agreement was shown and accepted - unless it was skipped because this user already
    ; accepted it (upgrades / the installed flag). Only an explicit acceptance creates the app's flag.
    ${If} $AgreementSkipped != "1"
      StrCpy $AgreementAccepted "1"
    ${EndIf}
    ; The selector may have changed the range; an existing install always wins (FR-006).
    !ifndef BASELINE
      ${If} $InstallScopeUi == "1"
      ${AndIf} $LegacyFound != "1"
        DuiInstaller::GetInstallScope
        Pop $R8
        ${If} $R8 == "all"
          StrCpy $InstallScope "machine"
        ${Else}
          StrCpy $InstallScope "user"
        ${EndIf}
        Call DuiScopeApply   ; HKLM vs HKCU, all-users vs current-user shortcuts
      ${EndIf}
    !endif
    ; The product must not be running when its files are replaced. The dialog stays up until it has exited;
    ; "cancel" closes the installer here, before anything is written (exit code 6 for silent runs).
    !ifndef BASELINE
      !insertmacro DuiRunningAppPrompt
    !endif
    ; Hook point 1: aborting keeps the user on the welcome page (FR-017).
    !insertmacro DuiHookPoint before_progress $1
  ${LoopWhile} $1 == "abort"
FunctionEnd


; --- Native NSIS wizard pages (USE_NSIS_NATIVE_UI=1 or modern UI init failure) ---------------------
Function NativeWelcomeSkip
  ${If} $DuiNativeUi != "1"
    Abort
  ${EndIf}
  !ifdef GTAG_MEASUREMENT_ID
    StrCpy $DuiNativeStage "welcome"
  !endif
FunctionEnd

Function NativeWelcomeShow
  ${If} $DuiNativeUi == "1"
    ; First page: the Back button must not be clickable; hide it.
    GetDlgItem $0 $HWNDPARENT 3
    ShowWindow $0 ${SW_HIDE}
    !ifdef GTAG_MEASUREMENT_ID
      Call DuiAnalyticsInstallerStarted
    !endif
  ${EndIf}
FunctionEnd

Function NativeDirectorySkip
  ${If} $DuiNativeUi != "1"
    Abort
  ${EndIf}
  !ifdef GTAG_MEASUREMENT_ID
    StrCpy $DuiNativeStage "directory"
  !endif
FunctionEnd

Function NativeDirectoryLeave
  ${If} $DuiNativeUi != "1"
    Return
  ${EndIf}
  Call DuiValidate
  ${If} $R9 == "invalid"
    MessageBox MB_OK|MB_ICONEXCLAMATION "$(native.path.invalid)" /SD IDOK
    Abort
  ${ElseIf} $R9 == "readonly"
    MessageBox MB_OK|MB_ICONEXCLAMATION "$(native.path.readonly)" /SD IDOK
    Abort
  ${ElseIf} $R9 == "space"
    MessageBox MB_OK|MB_ICONEXCLAMATION "$(native.path.space)" /SD IDOK
    Abort
  ${ElseIf} $R9 == "nonempty"
    MessageBox MB_YESNO|MB_ICONQUESTION "$(native.path.nonempty)" /SD IDNO IDYES dui_native_nonempty_yes
    Abort
    dui_native_nonempty_yes:
  ${EndIf}
FunctionEnd

Function NativeOptionsCreate
  ${If} $DuiNativeUi != "1"
    Abort
  ${EndIf}
  !ifdef GTAG_MEASUREMENT_ID
    StrCpy $DuiNativeStage "options"
  !endif
  nsDialogs::Create 1018
  Pop $0
  ${If} $0 == error
    Abort
  ${EndIf}
  !insertmacro MUI_HEADER_TEXT "$(native.options.title)" "$(native.options.subtitle)"
  ${NSD_CreateCheckBox} 10u 16u 280u 14u "$(native.shortcut)"
  Pop $NativeShortcutCheck
  ${If} $DesktopShortcut == "1"
    ${NSD_Check} $NativeShortcutCheck
  ${EndIf}
  StrCpy $CleanInstallAvailable "0"
  ${If} ${FileExists} "$CleanDataDir\*.*"
    StrCpy $CleanInstallAvailable "1"
  ${EndIf}
  StrCpy $NativeCleanCheck "0"
  ${If} $CleanInstallAvailable == "1"
    ${NSD_CreateCheckBox} 10u 38u 280u 14u "$(native.clean)"
    Pop $NativeCleanCheck
  ${EndIf}
  nsDialogs::Show
FunctionEnd

Function NativeOptionsLeave
  ${If} $DuiNativeUi != "1"
    Return
  ${EndIf}
  StrCpy $DesktopShortcut "0"
  ${If} $NativeShortcutCheck != 0
    ${NSD_GetState} $NativeShortcutCheck $DesktopShortcut
  ${EndIf}
  ${DuiHookSetShortcut} $DesktopShortcut
  StrCpy $CleanInstall "0"
  ${If} $NativeCleanCheck != 0
    ${NSD_GetState} $NativeCleanCheck $0
    ${If} $0 == "1"
      MessageBox MB_YESNO|MB_ICONQUESTION "$(native.clean.confirm)" /SD IDNO IDYES dui_native_clean_yes
      ${NSD_Uncheck} $NativeCleanCheck
      Abort
      dui_native_clean_yes:
      StrCpy $CleanInstall "1"
    ${EndIf}
  ${EndIf}
  ; Hook point 1: aborting keeps the user on the page (FR-017).
  !insertmacro DuiHookPoint before_progress $1
  ${If} $1 == "abort"
    Abort
  ${EndIf}
FunctionEnd

Function WelcomeLeave
  Return
FunctionEnd

Function NativeFinishSkip
  ${If} $DuiNativeUi != "1"
    Abort
  ${EndIf}
FunctionEnd

Function NativeFinishShow
  ${If} $DuiNativeUi == "1"
    ; Finish page has no previous step: hide Back.
    !ifdef GTAG_MEASUREMENT_ID
      StrCpy $DuiNativeStage "finish"
    !endif
    GetDlgItem $0 $HWNDPARENT 3
    ShowWindow $0 ${SW_HIDE}
    !ifdef HOOK_finish_shown_CMD
      Call DuiHookOnFinishShown
    !endif
  ${EndIf}
FunctionEnd

Function NativeFinishLeave
  ${If} $DuiNativeUi != "1"
    Return
  ${EndIf}
  StrCpy $0 "finish"
  SendMessage $mui.FinishPage.Run ${BM_GETCHECK} 0 0 $1
  ${If} $1 == ${BST_CHECKED}
    StrCpy $0 "launch"
  ${EndIf}
  SendMessage $mui.FinishPage.ShowReadme ${BM_GETCHECK} 0 0 $2
  ${If} $2 != ${BST_CHECKED}
    StrCpy $2 "0"
  ${Else}
    StrCpy $2 "1"
  ${EndIf}
  !ifdef GTAG_MEASUREMENT_ID
    Call DuiAnalyticsScope
    !insertmacro DuiAnalyticsTrack "installer_finish_clicked" "finish_action=$0;open_website=$2;install_scope=$DuiAnalyticsScopeTmp"
  !endif
  ${DuiHookSetFinish} $0 0 $2
  ${DuiHook} finish_closed
  ${DuiHookSaveState}
  !ifdef TEST_HOOKS
    FileOpen $9 "$TEMP\abcd-finish-open.txt" w
    FileWrite $9 "readme=0$\r$\nwebsite=$2$\r$\n"
    FileClose $9
  !endif
FunctionEnd

Function NativeFinishRun
  ${If} $DuiNativeUi != "1"
    Return
  ${EndIf}
  ${If} ${FileExists} "$INSTDIR\${PRODUCT_EXE}"
    Exec '"$WINDIR\explorer.exe" "$INSTDIR\${PRODUCT_EXE}"'
  ${Else}
    MessageBox MB_OK|MB_ICONEXCLAMATION "$(err.launch)" /SD IDOK
  ${EndIf}
FunctionEnd

Function NativeFinishWebsite
  ${If} $DuiNativeUi != "1"
    Return
  ${EndIf}
  !ifndef TEST_HOOKS
    Exec '"$WINDIR\explorer.exe" "${FINISH_WEBSITE_URL}"'
  !endif
FunctionEnd

Function FinishLeave
  Return
FunctionEnd

!ifdef HOOK_finish_shown_CMD
Function DuiHookOnFinishShown
  ${DuiHook} finish_shown
  ${DuiHookSaveState}
FunctionEnd
!endif

Function InstShow
  ${If} $DuiNativeUi == "1"
    !ifdef GTAG_MEASUREMENT_ID
      StrCpy $DuiNativeStage "progress"
    !endif
    !insertmacro MUI_HEADER_TEXT "$(native.progress.title)" "$(native.progress.subtitle)"
  ${Else}
    DuiInstaller::AttachProgress
  ${EndIf}
FunctionEnd

Function FinishCreate
  ${If} $DuiNativeUi == "1"
    Abort
  ${EndIf}
  DuiInstaller::ShowFinish
  Pop $0 ; launch | finish | close
  Pop $1 ; readme slot: always 0 (the product build has no readme option)
  Pop $2 ; 1 | 0  open the website
  ; specs/011-finish-close-exits: the caption's X exits the installer without any finish-page action;
  ; the website option is ignored even when it is checked.
  ${If} $0 != "close"
    !ifdef GTAG_MEASUREMENT_ID
      Call DuiAnalyticsScope
      !insertmacro DuiAnalyticsTrack "installer_finish_clicked" "finish_action=$0;open_website=$2;install_scope=$DuiAnalyticsScopeTmp"
    !endif
    ; Hook point 6: before the launch / website, so a hook can prepare the product's first run (research R1).
    ${DuiHookSetFinish} $0 $1 $2
    ${DuiHook} finish_closed
    ${DuiHookSaveState}
    ; Through Explorer: the browser and the product run with the user's normal (non-elevated) token.
    !ifdef TEST_HOOKS
      ; Test builds record what would be opened instead of starting an editor / browser (tests/smoke/UiFlow.Tests.ps1).
      FileOpen $9 "$TEMP\abcd-finish-open.txt" w
      FileWrite $9 "readme=$1$\r$\nwebsite=$2$\r$\n"
      FileClose $9
    !else
      ${If} $2 == "1"
        Exec '"$WINDIR\explorer.exe" "${FINISH_WEBSITE_URL}"'
      ${EndIf}
    !endif
    ${If} $0 == "launch"
      ${If} ${FileExists} "$INSTDIR\${PRODUCT_EXE}"
        ; Through Explorer: the product runs with the user's normal (non-elevated) token (research R10).
        Exec '"$WINDIR\explorer.exe" "$INSTDIR\${PRODUCT_EXE}"'
      ${Else}
        DuiInstaller::ShowError "$(err.launch)"
      ${EndIf}
    ${EndIf}
  ${EndIf}
  DuiInstaller::Close
FunctionEnd
!endif

Function .onInstSuccess
  !ifndef BASELINE
    Call DuiInstallTombstoneCleanup
  !endif
  ${If} ${Silent}
    ; Silent: hook points 5 and 6 after the install succeeded, with the silent defaults (FR-023): nothing is opened.
    ${DuiHookSetFinish} finish 0 0
    ${DuiHook} finish_shown
    ${DuiHook} finish_closed
    ${DuiHookSaveState}
  ${EndIf}
  !ifdef TEST_HOOKS
    Call WritePluginsDirListing
  !endif
  !ifdef GTAG_MEASUREMENT_ID
    DuiInstaller::FlushAnalytics 1500
  !endif
FunctionEnd

Function .onInstFailed
  !ifdef GTAG_MEASUREMENT_ID
    Call DuiAnalyticsScope
    !insertmacro DuiAnalyticsTrack "installer_install_failed" "install_scope=$DuiAnalyticsScopeTmp;clean_install=$CleanInstall;failure_reason=$DuiAnalyticsFailureReason"
  !endif
  ; Rollback: remove exactly what dui-install.log recorded (research R8). Files that existed before and
  ; were not overwritten, and any user files, are left untouched. Does not need uninstall.exe, which is
  ; only written after the payload (see the Install section).
  !ifndef BASELINE
    Call DuiInstallTombstoneCleanup
  !endif
  FileClose $DuiLog
  Call DuiRemoveLogged
  Delete "$INSTDIR\uninstall.exe"
  ${If} $DuiWroteKey == "1"
    SetRegView 64
    ${DuiDelUninstKey}
    ${DuiDelProductKey}
  ${EndIf}
  ${If} $DuiWroteShortcut == "1"
    Delete "$SMPROGRAMS\${PRODUCT_NAME}.lnk"
  ${EndIf}
  ${If} $DuiWroteDesktop == "1"
    Delete "$DESKTOP\${PRODUCT_NAME}.lnk"
  ${EndIf}
  ${If} $DuiWroteFlag == "1"
    Delete "$InstalledFlag"
  ${EndIf}
  Delete "$INSTDIR\dui-install.log"
  ${If} $CreatedInstDir == "1"
    RMDir "$INSTDIR"
  ${EndIf}
  !ifdef TEST_HOOKS
    Call WritePluginsDirListing
  !endif
  !ifndef BASELINE
    ; FR-043: the old version is gone and the new one is not. What the user is told depends on that,
    ; and in a silent run the message is never seen - the hook records which one was chosen.
    !ifdef TEST_HOOKS
      ${If} $LegacyFound == "1"
        ; The key name, not the text: FileWrite uses the ANSI code page, and a test that reads the
        ; file as UTF-8 would only see noise. The name says which message was chosen.
        FileOpen $9 "$TEMP\abcd-install-failed.txt" w
        FileWrite $9 "err.legacy"
        FileClose $9
      ${EndIf}
    !endif
    ${IfNot} ${Silent}
      ${If} $DuiNativeUi != "1"
        DuiInstaller::Close
      ${EndIf}
      ${If} $LegacyFound == "1"
        MessageBox MB_OK|MB_ICONSTOP "$(err.legacy)" /SD IDOK
      ${EndIf}
    ${EndIf}
  !endif
  !ifdef GTAG_MEASUREMENT_ID
    DuiInstaller::FlushAnalytics 1500
  !endif
  Quit
FunctionEnd

!ifdef TEST_HOOKS
Function WritePluginsDirListing
  FileOpen $9 "$TEMP\abcd-plugins.txt" w
  FindFirst $7 $8 "$PLUGINSDIR\*.*"
  ${DoWhile} $8 != ""
    FileWrite $9 "$8$\r$\n"
    FindNext $7 $8
  ${Loop}
  FindClose $7
  FileClose $9
FunctionEnd
!endif

; --- Removal of logged files (shared by rollback and uninstall) ---------------------------------------
; Deletes every "F|" file of $INSTDIR\dui-install.log, then every "D|" folder deepest-first (folders are
; logged parent-first, so they go through the stack) without recursion: folders still holding user files
; stay. Sets $DuiRootLogged = 1 when the log says the install folder itself was created by the installer.
!macro DuiRemoveLoggedFunc UN
Function ${UN}DuiRemoveLogged
  Push $0
  Push $1
  Push $2
  Push $3
  Push $R0
  Push $R1
  Push $R2
  Push $R3
  StrCpy $R0 0
  StrCpy $R1 0 ; files handled so far (uninstaller progress)
  StrCpy $R2 1 ; files in the log (uninstaller progress)
  StrCpy $R3 -1 ; last percentage reported
  StrCpy $DuiRootLogged "0"
  !if "${UN}" == "un."
    ; Pass 1: count the file entries so the progress bar can advance proportionally.
    StrCpy $R2 0
    ClearErrors
    FileOpen $0 "$INSTDIR\dui-install.log" r
    ${IfNot} ${Errors}
      ${Do}
        ClearErrors
        FileRead $0 $1
        ${If} ${Errors}
          ${Break}
        ${EndIf}
        StrCpy $2 $1 2
        ${If} $2 == "F|"
          IntOp $R2 $R2 + 1
        ${EndIf}
      ${Loop}
      FileClose $0
    ${EndIf}
    ${If} $R2 < 1
      StrCpy $R2 1
    ${EndIf}
  !endif
  ClearErrors
  FileOpen $0 "$INSTDIR\dui-install.log" r
  ${IfNot} ${Errors}
    ${Do}
      ClearErrors
      FileRead $0 $1
      ${If} ${Errors}
        ${Break}
      ${EndIf}
      ${TrimNewLines} "$1" $1
      StrCpy $2 $1 2
      StrCpy $3 $1 "" 2
      ${If} $2 == "F|"
        !if "${UN}" == "un."
          !ifdef TEST_HOOKS
            ; specs/018 smoke hook: pretend this file cannot be deleted, so the tombstone path runs.
            ReadEnvStr $R9 GGR_TOMBSTONE_TEST
            StrCmp $R9 "$3" 0 +2
            Goto +2
          !endif
          Delete "$INSTDIR\$3"
          ; specs/015: never use /REBOOTOK under $INSTDIR. A pending delete is path-based and would remove
          ; a file re-installed at the same path at the next boot. A locked file stays for a later uninstall.
          ${If} ${FileExists} "$INSTDIR\$3"
            ; specs/018: try a tombstone rename before giving up. Renaming frees the original path,
            ; so a later reinstall writes a fresh file that no pending delete can hit. Only the unique
            ; tombstone path is scheduled for reboot; $INSTDIR never is.
            !ifndef BASELINE
              Call un.DuiTombstoneInit
              ${If} $DuiTombstone != ""
                StrCpy $R7 "$INSTDIR\$3"
                StrCpy $R6 "$DuiTombstone\$3"
                ${GetParent} "$R6" $R8
                CreateDirectory "$R8"
                System::Call 'kernel32::MoveFileW(w R7, w R6) i .R5'
                ${If} $R5 != 0
                  StrCpy $DuiTombstoneUsed "1"
                  Call un.DuiLogTombstone
                  SetFileAttributes "$R6" NORMAL ; a read-only source can be renamed but not deleted
                  Delete "$R6"
                  ${If} ${FileExists} "$R6"
                    Delete /REBOOTOK "$R6" ; unique tombstone path, never the reinstall target
                  ${EndIf}
                  DetailPrint "moved to tombstone: $R6"
                ${Else}
                  DetailPrint "in use, left behind: $INSTDIR\$3"
                  Call un.DuiLogLockedFile
                ${EndIf}
              ${Else}
                DetailPrint "in use, left behind: $INSTDIR\$3"
                Call un.DuiLogLockedFile
              ${EndIf}
            !else
              DetailPrint "in use, left behind: $INSTDIR\$3"
            !endif
          ${EndIf}
          !ifdef SLOW_PAYLOAD
            Sleep 250 ; test builds: visible progress
          !endif
          IntOp $R1 $R1 + 1
          IntOp $R4 $R1 * 80
          IntOp $R4 $R4 / $R2
          ${If} $R4 != $R3
            StrCpy $R3 $R4
            ${DuiUnProgress} $R4
          ${EndIf}
        !else
          Delete "$INSTDIR\$3"
        !endif
      ${ElseIf} $2 == "D|"
        ${If} $3 == "."
          StrCpy $DuiRootLogged "1"
        ${Else}
          Push $3
          IntOp $R0 $R0 + 1
        ${EndIf}
      ${EndIf}
    ${Loop}
    FileClose $0
  ${EndIf}
  ${DoWhile} $R0 > 0
    Pop $3
    IntOp $R0 $R0 - 1
    RMDir "$INSTDIR\$3"
  ${Loop}
  Pop $R3
  Pop $R2
  Pop $R1
  Pop $R0
  Pop $3
  Pop $2
  Pop $1
  Pop $0
FunctionEnd
!macroend
!insertmacro DuiRemoveLoggedFunc ""
!insertmacro DuiRemoveLoggedFunc "un."

!ifndef BASELINE
; specs/018-tombstone-locked-files: create (once per uninstall) a unique directory next to $INSTDIR.
; A locked file that can be renamed goes there; only that unique path is scheduled for reboot.
; Falls back to a unique subdirectory of $INSTDIR when the parent is not writable.
Function un.DuiTombstoneInit
  Push $0
  Push $1
  Push $2
  ${If} $DuiTombstone == ""
    System::Call 'kernel32::GetTickCount() i .r0'
    ${GetParent} "$INSTDIR" $1
    StrCpy $2 "$1\.ggr-uninstall-$0"
    ClearErrors
    CreateDirectory "$2"
    ${If} ${Errors}
      StrCpy $2 "$INSTDIR\.ggr-uninstall-$0"
      ClearErrors
      CreateDirectory "$2"
    ${EndIf}
    ${IfNot} ${Errors}
      StrCpy $DuiTombstone "$2"
    ${EndIf}
  ${EndIf}
  Pop $2
  Pop $1
  Pop $0
FunctionEnd

; specs/016-lock-diagnostics: a file the uninstaller cannot delete is reported with the process(es)
; Restart Manager says hold it. Appends to ~/.geekgeekrun/log/uninstall-lock.log; test builds redirect
; the log with GGR_LOCK_LOG (in: $3 = path relative to $INSTDIR).
Function un.DuiLogTombstone
  Push $0
  Push $1
  Push $2
  ; $3 = original path relative to $INSTDIR, $R6 = tombstone path
  StrCpy $1 "$PROFILE\.geekgeekrun\log\uninstall-lock.log"
  !ifdef TEST_HOOKS
    ReadEnvStr $2 GGR_LOCK_LOG
    ${If} $2 != ""
      StrCpy $1 "$2"
    ${EndIf}
  !endif
  ${GetParent} "$1" $2
  CreateDirectory "$2"
  ClearErrors
  FileOpen $2 "$1" a
  ${IfNot} ${Errors}
    FileWrite $2 "--- tombstoned: $INSTDIR\$3 -> $R6$\r$\n"
    FileClose $2
  ${EndIf}
  Pop $2
  Pop $1
  Pop $0
FunctionEnd

Function un.DuiLogLockedFile
  Push $0
  Push $1
  Push $2
  StrCpy $1 "$PROFILE\.geekgeekrun\log\uninstall-lock.log"
  !ifdef TEST_HOOKS
    ReadEnvStr $2 GGR_LOCK_LOG
    ${If} $2 != ""
      StrCpy $1 "$2"
    ${EndIf}
  !endif
  ${GetParent} "$1" $2
  CreateDirectory "$2"
  ${If} $DuiNativeUi == "1"
    StrCpy $0 ""
  ${Else}
    DuiInstaller::WhoLocks "$INSTDIR\$3"
    Pop $0
  ${EndIf}
  ClearErrors
  FileOpen $2 "$1" a
  ${IfNot} ${Errors}
    FileWrite $2 "--- locked: $INSTDIR\$3$\r$\n"
    ${If} $0 != ""
      FileWrite $2 "holders: $0$\r$\n"
    ${Else}
      FileWrite $2 "holders: (none reported)$\r$\n"
    ${EndIf}
    FileClose $2
  ${EndIf}
  Pop $2
  Pop $1
  Pop $0
FunctionEnd
!endif

!ifndef BASELINE
; specs/019-install-preclean-locked-files: a destination that cannot be opened for append (read-only,
; locked, or not writable) is moved to a unique sibling directory before extraction. The original path
; is then free; only this unique tombstone path may be scheduled for reboot.
Function DuiInstallTombstoneInit
  Push $0
  Push $1
  Push $2
  ${If} $DuiInstallTombstone == ""
    System::Call 'kernel32::GetTickCount() i .r0'
    ${GetParent} "$INSTDIR" $1
    StrCpy $2 "$1\.ggr-install-$0"
    ClearErrors
    CreateDirectory "$2"
    ${If} ${Errors}
      StrCpy $2 "$INSTDIR\.ggr-install-$0"
      ClearErrors
      CreateDirectory "$2"
    ${EndIf}
    ${IfNot} ${Errors}
      StrCpy $DuiInstallTombstone "$2"
    ${EndIf}
  ${EndIf}
  Pop $2
  Pop $1
  Pop $0
FunctionEnd

Function DuiInstallLogTombstone
  Push $0
  Push $1
  Push $2
  StrCpy $1 "$PROFILE\.geekgeekrun\log\install-lock.log"
  !ifdef TEST_HOOKS
    ReadEnvStr $2 GGR_INSTALL_LOCK_LOG
    ${If} $2 != ""
      StrCpy $1 "$2"
    ${EndIf}
  !endif
  ${GetParent} "$1" $2
  CreateDirectory "$2"
  ClearErrors
  FileOpen $2 "$1" a
  ${IfNot} ${Errors}
    FileWrite $2 "--- tombstoned: $INSTDIR\$DuiInstallPreCleanRel -> $DuiInstallTombstonePath$\r$\n"
    FileClose $2
  ${EndIf}
  Pop $2
  Pop $1
  Pop $0
FunctionEnd

Function DuiInstallLogLocked
  Push $0
  Push $1
  Push $2
  StrCpy $1 "$PROFILE\.geekgeekrun\log\install-lock.log"
  !ifdef TEST_HOOKS
    ReadEnvStr $2 GGR_INSTALL_LOCK_LOG
    ${If} $2 != ""
      StrCpy $1 "$2"
    ${EndIf}
  !endif
  ${GetParent} "$1" $2
  CreateDirectory "$2"
  ${If} $DuiNativeUi == "1"
    StrCpy $0 ""
  ${Else}
    DuiInstaller::WhoLocks "$DuiInstallPreCleanFile"
    Pop $0
  ${EndIf}
  ClearErrors
  FileOpen $2 "$1" a
  ${IfNot} ${Errors}
    FileWrite $2 "--- locked: $DuiInstallPreCleanFile$\r$\n"
    ${If} $0 != ""
      FileWrite $2 "holders: $0$\r$\n"
    ${Else}
      FileWrite $2 "holders: (none reported)$\r$\n"
    ${EndIf}
    FileClose $2
  ${EndIf}
  Pop $2
  Pop $1
  Pop $0
FunctionEnd

Function DuiInstallPreClean
  Push $0
  Push $1
  Push $2
  Push $3
  StrCpy $DuiInstallPreCleanMoved "0"
  ${IfNot} ${FileExists} "$DuiInstallPreCleanFile"
    Goto dui_preclean_done
  ${EndIf}
  StrCpy $1 "$DuiInstallPreCleanFile"
  System::Call 'kernel32::GetFileAttributesW(w r1) i .r0'
  IntOp $2 $0 & 0x10   ; FILE_ATTRIBUTE_DIRECTORY: never move a user directory
  ${If} $2 != 0
    Goto dui_preclean_done
  ${EndIf}
  IntOp $2 $0 & 0x400  ; FILE_ATTRIBUTE_REPARSE_POINT: leave links alone
  ${If} $2 != 0
    Goto dui_preclean_done
  ${EndIf}
  !ifdef TEST_HOOKS
    ReadEnvStr $3 GGR_INSTALL_TOMBSTONE_TEST
    ${If} $3 == "$DuiInstallPreCleanRel"
      StrCpy $0 "1"
    ${Else}
      StrCpy $0 "0"
    ${EndIf}
  !else
    StrCpy $0 "0"
  !endif
  ${If} $0 != "1"
    ; Append open does not change content; it only proves the file accepts writes.
    ClearErrors
    FileOpen $0 "$DuiInstallPreCleanFile" a
    ${IfNot} ${Errors}
      FileClose $0
      Goto dui_preclean_done
    ${EndIf}
  ${EndIf}
  Call DuiInstallTombstoneInit
  ${If} $DuiInstallTombstone == ""
    Goto dui_preclean_failed
  ${EndIf}
  StrCpy $DuiInstallTombstonePath "$DuiInstallTombstone\$DuiInstallPreCleanRel"
  ${GetParent} "$DuiInstallTombstonePath" $0
  CreateDirectory "$0"
  StrCpy $1 "$DuiInstallPreCleanFile"
  StrCpy $2 "$DuiInstallTombstonePath"
  System::Call 'kernel32::MoveFileW(w r1, w r2) i .r3'
  ${If} $3 == 0
    Goto dui_preclean_failed
  ${EndIf}
  StrCpy $DuiInstallTombstoneUsed "1"
  StrCpy $DuiInstallPreCleanMoved "1"
  Call DuiInstallLogTombstone
  SetFileAttributes "$DuiInstallTombstonePath" NORMAL
  Delete "$DuiInstallTombstonePath"
  ${If} ${FileExists} "$DuiInstallTombstonePath"
    Delete /REBOOTOK "$DuiInstallTombstonePath" ; unique tombstone path, never $INSTDIR
  ${EndIf}
  Goto dui_preclean_done
  dui_preclean_failed:
  Call DuiInstallLogLocked
  dui_preclean_done:
  Pop $3
  Pop $2
  Pop $1
  Pop $0
FunctionEnd

Function DuiInstallTombstoneCleanup
  ${If} $DuiInstallTombstone != ""
    ${If} $DuiInstallTombstoneUsed == "1"
      RMDir /r /REBOOTOK "$DuiInstallTombstone"
    ${Else}
      RMDir /r "$DuiInstallTombstone"
    ${EndIf}
  ${EndIf}
FunctionEnd
!endif

; --- Install -----------------------------------------------------------------------------------------
Section "Install" SEC_INSTALL
  ${If} $DuiNativeUi == "1"
    SetAutoClose true
  ${EndIf}
  !ifdef GTAG_MEASUREMENT_ID
    Call DuiAnalyticsInstallerStarted
  !endif
  ${If} ${Silent}
    ${DuiHook} before_progress   ; hook point 1 in silent mode (FR-023): nothing written yet
  !ifndef BASELINE
  ${Else}
    ; It may have been started again while the welcome page was up.
    !insertmacro DuiRunningAppPrompt
  !endif
  ${EndIf}
  ${DuiHook} before_extract      ; hook point 2
  ${DuiStage} stage.prepare
  StrCpy $DuiWroteKey "0"
  StrCpy $DuiWroteShortcut "0"
  StrCpy $DuiWroteDesktop "0"

  ; Remove the old version before anything is written (FR-020). Done here rather than earlier because
  ; the log file lives in $INSTDIR - which is usually where the old version is - so cleanup has to
  ; come before the log is created (research R7). Failures only land in $LegacyLog (FR-040).
  ${If} $LegacyFound == "1"
    ; No plug-in folder here: DuiLegacyCleanup uses a folder of its own, because asking NSIS for
    ; $PLUGINSDIR makes it extract plug-ins into %TEMP% and pop a native "Error writing temporary
    ; file" box when that fails - before the install has done anything.
    ${DuiStage} stage.legacy
    Call DuiLegacyCleanup
  ${EndIf}

  ; Clean install: only after any legacy uninstall above, before the new files are written.
  !ifndef BASELINE
  ${If} $CleanInstall == "1"
  ${AndIf} $CleanDataDir != ""
    ${DuiStage} stage.clean
    RMDir /r "$CleanDataDir"
  ${EndIf}
  !endif

  ; Must be recomputed after cleanup: the old version may have emptied $INSTDIR.
  StrCpy $CreatedInstDir "0"
  ${IfNot} ${FileExists} "$INSTDIR\*.*"
    StrCpy $CreatedInstDir "1"
  ${EndIf}
  SetOutPath "$INSTDIR"
  FileOpen $DuiLog "$INSTDIR\dui-install.log" w
  FileWrite $DuiLog "; ${PRODUCT_NAME} ${PRODUCT_VERSION} install log - used by the uninstaller$\r$\n"
  ${If} $LegacyLog != ""
    FileWrite $DuiLog "$LegacyLog"   ; "; legacy ..." comment lines, ignored by the uninstaller
  ${EndIf}
  ${If} $CreatedInstDir == "1"
    FileWrite $DuiLog "D|.$\r$\n"
  ${EndIf}

  ${DuiStage} stage.extract
  !ifdef PAYLOAD_NSH
    !include "${PAYLOAD_NSH}"
  !endif

  ${DuiHook} after_extract       ; hook point 3: files are in place, registry not written yet

  ${DuiStage} stage.config
  ; Written after the payload on purpose: with /SOLID LZMA the uninstaller data sits at the end of the
  ; compressed stream, so writing it first would decompress the whole payload during "准备安装" with the
  ; progress bar frozen (found with the 335 MB Firefox payload).
  WriteUninstaller "$INSTDIR\uninstall.exe"
  SetRegView 64
  StrCpy $DuiWroteKey "1"
  ; The uninstaller works out its range from this value, not from how it was launched (FR-005).
  Call DuiScopeWriteRecord
  ; Tells detection that this key belongs to the modern installer, not to the electron-builder
  ; package that used the same GUID (the two are otherwise indistinguishable when the GUID is reused).
  ${DuiRegWriteStr} "InstallSource" "dui"
  ${DuiRegWriteStr} "DisplayName" "${PRODUCT_NAME}"
  ${DuiRegWriteStr} "DisplayVersion" "${PRODUCT_VERSION}"
  ${DuiRegWriteStr} "Publisher" "${PRODUCT_PUBLISHER}"
  ${DuiRegWriteStr} "InstallLocation" "$INSTDIR"
  ; Programs and Features shows the uninstaller's own (UninstallIcon) icon here.
  ${DuiRegWriteStr} "DisplayIcon" "$INSTDIR\uninstall.exe"
  ; Quoted values with spaces cannot go through the macro above ("/S" would become a fifth argument).
  ${If} $InstallScope == "machine"
    WriteRegStr HKLM "${UNINST_KEY}" "UninstallString" '"$INSTDIR\uninstall.exe"'
    WriteRegStr HKLM "${UNINST_KEY}" "QuietUninstallString" '"$INSTDIR\uninstall.exe" /S'
  ${Else}
    WriteRegStr HKCU "${UNINST_KEY}" "UninstallString" '"$INSTDIR\uninstall.exe"'
    WriteRegStr HKCU "${UNINST_KEY}" "QuietUninstallString" '"$INSTDIR\uninstall.exe" /S'
  ${EndIf}
  ${DuiRegWriteDWORD} "NoModify" 1
  ${DuiRegWriteDWORD} "NoRepair" 1
  SectionGetSize ${SEC_INSTALL} $0
  ${DuiRegWriteDWORD} "EstimatedSize" $0
  ; The companion key electron-builder writes (Software\<GUID>): the old app's updater and uninstaller
  ; read InstallLocation from here, not from the uninstall entry.
  Call DuiScopeWriteProductKey
  ${DuiHook} after_registry      ; hook point 4
  !ifdef DUIHOOKS_ANY
    ${DuiHookSaveState}
    FileWrite $DuiLog "F|dui-hooks-state.ini$\r$\n"   ; rollback / uninstall remove it with the payload
  !endif

  ${DuiStage} stage.shortcut
  StrCpy $DuiWroteShortcut "1"
  CreateShortCut "$SMPROGRAMS\${PRODUCT_NAME}.lnk" "$INSTDIR\${PRODUCT_EXE}"
  ${If} $DesktopShortcut == "1"   ; welcome page choice (FR-042: checked by default, always when silent)
    StrCpy $DuiWroteDesktop "1"
    CreateShortCut "$DESKTOP\${PRODUCT_NAME}.lnk" "$INSTDIR\${PRODUCT_EXE}"
  ${EndIf}

  ; Installed flag, last: everything above succeeded. Outside $INSTDIR, so not in dui-install.log.
  ClearErrors
  FileOpen $9 "$InstalledFlag" w
  ${IfNot} ${Errors}
    StrCpy $DuiWroteFlag "1"
    FileWrite $9 "${INSTALLED_FLAG_TOKEN}"
    FileClose $9
  ${EndIf}

  ; The app's first-run agreement gate (specs/008-product-agreement-page). Silent installs never showed
  ; the agreement, so they must not claim the user accepted it; a skipped one was accepted earlier.
  ${IfNot} ${Silent}
  ${AndIf} $AgreementAccepted == "1"
    ${GetParent} "$FirstRunFlag" $0
    CreateDirectory "$0"
    ClearErrors
    FileOpen $9 "$FirstRunFlag" w
    ${IfNot} ${Errors}
      FileWrite $9 "${PRODUCT_VERSION}"
      FileClose $9
    ${EndIf}
  ${EndIf}
  FileClose $DuiLog
  !ifdef GTAG_MEASUREMENT_ID
    Call DuiAnalyticsScope
    !insertmacro DuiAnalyticsTrack "installer_install_completed" "install_scope=$DuiAnalyticsScopeTmp;clean_install=$CleanInstall"
    StrCpy $DuiAnalyticsCompleted "1"
  !endif
SectionEnd

; --- Uninstall ---------------------------------------------------------------------------------------
Function un.onInit
  SetRegView 64
  ReadEnvStr $0 USE_NSIS_NATIVE_UI
  ${If} $0 == "1"
    StrCpy $DuiNativeUi "1"
  ${Else}
    StrCpy $DuiNativeUi "0"
  ${EndIf}
  ; The range comes from the record written at install time, never from the launch arguments (FR-005).
  Call un.DuiScopeRead
  Call un.DuiScopeEnsureElevated   ; machine-level only; may Quit (exit code 4)
  Call un.DuiScopeApply
  !ifdef GTAG_MEASUREMENT_ID
    Push $0
    DuiInstaller::InitAnalytics "${GTAG_MEASUREMENT_ID}" "${GTAG_API_SECRET}" "${PRODUCT_VERSION}" "${DUI_ANALYTICS_BUILD_HASH}" "${DUI_ANALYTICS_INSTALLER_VERSION}" "${DUI_ANALYTICS_INSTALLER_COMMIT_HASH}" "" "${DUI_ANALYTICS_TEST_HOOKS}"
    Pop $0
    Pop $0
    ${If} ${Silent}
      DuiInstaller::SetAnalyticsMode "silent"
    ${ElseIf} $DuiNativeUi == "1"
      DuiInstaller::SetAnalyticsMode "native"
    ${Else}
      DuiInstaller::SetAnalyticsMode "modern"
    ${EndIf}
  !endif
  ; The product is stopped in the Uninstall section, after hook point 7 and before anything is deleted.
  StrCpy $KeepConfig "1"
  StrCpy $DuiTombstone ""
  StrCpy $DuiTombstoneUsed "0"
  !insertmacro DuiInitFlagPath
  !insertmacro DuiInitCleanDataDir
  ${DuiHookInit}
FunctionEnd

!ifndef BASELINE
Function un.DuiPrepareNativeWizardBitmap
  InitPluginsDir
  File /oname=$PLUGINSDIR\native-unwizard.jpg "${__FILEDIR__}\assets\native-unwizard.jpg"
  Delete "$PLUGINSDIR\modern-wizard.bmp"
  DuiInstaller::PrepareWizardBitmap "$PLUGINSDIR\native-unwizard.jpg" "$PLUGINSDIR\modern-wizard.bmp"
  Pop $0
  Delete "$PLUGINSDIR\native-unwizard.jpg"
FunctionEnd

Function un.DuiOnGUIInit
  ${If} $DuiNativeUi == "1"
    !ifdef GTAG_MEASUREMENT_ID
      DuiInstaller::SetAnalyticsMode "native"
    !endif
    Call un.DuiPrepareNativeWizardBitmap
    Return
  ${EndIf}
  !ifdef TEST_HOOKS
    ReadEnvStr $0 ABCD_FORCE_UI_FAIL
    ${If} $0 == "1"
      StrCpy $DuiNativeUi "1"
      !ifdef GTAG_MEASUREMENT_ID
        DuiInstaller::SetAnalyticsMode "native"
      !endif
      Call un.DuiPrepareNativeWizardBitmap
      Return
    ${EndIf}
  !endif
  DuiInstaller::InitUninstaller $LANGUAGE "${PRODUCT_NAME}" "${PRODUCT_DIR}"
  Pop $0
  ${If} $0 != "ok"
    ; Modern UI failed to initialise: fall back to the native NSIS wizard instead of aborting.
    StrCpy $DuiNativeUi "1"
    !ifdef GTAG_MEASUREMENT_ID
      DuiInstaller::SetAnalyticsMode "native"
    !endif
    Call un.DuiPrepareNativeWizardBitmap
    Return
  ${EndIf}
  DuiInstaller::SetBrandName "${PRODUCT_BRAND_NAME}"
  GetFunctionAddress $0 un.DuiRunningAppQuit
  DuiInstaller::RegisterCallback "running_quit" $0
  GetFunctionAddress $0 un.DuiRunningAppKill
  DuiInstaller::RegisterCallback "running_kill" $0
  !ifdef HOOK_un_done_shown_CMD
    GetFunctionAddress $0 un.DuiHookOnDoneShown
    DuiInstaller::RegisterCallback "un_done_shown" $0
  !endif
FunctionEnd

; Same as DuiRunningAppQuit / DuiRunningAppKill, for the uninstaller (contract 2.3.0).
Function un.DuiRunningAppQuit
  !ifdef PRODUCT_QUIT_ARGS
    ${If} ${FileExists} "$INSTDIR\${PRODUCT_EXE}"
      Exec '"$INSTDIR\${PRODUCT_EXE}" ${PRODUCT_QUIT_ARGS}'
    ${EndIf}
  !endif
  DuiInstaller::StopProductAtPath "$INSTDIR\${PRODUCT_EXE}" close
FunctionEnd

Function un.DuiRunningAppKill
  DuiInstaller::StopProductAtPath "$INSTDIR\${PRODUCT_EXE}" force
FunctionEnd

Function un.ConfirmCreate
  ${If} $DuiNativeUi == "1"
    nsDialogs::Create 1018
    Pop $0
    ${If} $0 == error
      Abort
    ${EndIf}
    !insertmacro MUI_HEADER_TEXT "$(un.native.confirm.title)" "$(un.native.confirm.hint)"
    ${NSD_CreateCheckBox} 10u 12u 280u 14u "$(un.native.keep)"
    Pop $NativeKeepCheck
    ${NSD_Check} $NativeKeepCheck
    nsDialogs::Show
    Return
  ${EndIf}
  ${Do}
    DuiInstaller::ShowUninstallConfirm
    Pop $0            ; start | cancel
    Pop $KeepConfig   ; 1 | 0
    ${If} $0 != "start"
      ; "Not now": leave at once, nothing is touched and no URL is opened (FR-014, FR-042).
      DuiInstaller::Close
      Quit
    ${EndIf}
    ; The product is stopped in the Uninstall section, after hook point 7 (specs/008 FR-050..058).
    ; Hook point 7: aborting keeps the user on the confirm page (FR-017).
    !insertmacro DuiHookPoint un_before_progress $1
  ${LoopWhile} $1 == "abort"
FunctionEnd

Function un.ConfirmLeave
  ${If} $DuiNativeUi != "1"
    Return
  ${EndIf}
  ${NSD_GetState} $NativeKeepCheck $KeepConfig
  ${If} $KeepConfig != "1"
    StrCpy $KeepConfig "0"
    MessageBox MB_YESNO|MB_ICONEXCLAMATION "$(un.native.clear.body)" /SD IDNO IDYES un_native_clear_yes
    ${NSD_Check} $NativeKeepCheck
    Abort
    un_native_clear_yes:
  ${Else}
    StrCpy $KeepConfig "1"
  ${EndIf}
  !insertmacro DuiHookPoint un_before_progress $1
  ${If} $1 == "abort"
    Abort
  ${EndIf}
FunctionEnd

!ifdef HOOK_un_done_shown_CMD
; Hook point 11: called by DuiInstaller once the uninstall done page is on screen.
Function un.DuiHookOnDoneShown
  ${DuiHook} un_done_shown
FunctionEnd
!endif

Function un.InstShow
  ${If} $DuiNativeUi == "1"
    !insertmacro MUI_HEADER_TEXT "$(un.native.progress.title)" "$(un.native.progress.subtitle)"
  ${Else}
    DuiInstaller::AttachUninstallProgress
  ${EndIf}
FunctionEnd

; Percent-encodes $0 as one URL query component (UTF-8; RFC 3986 unreserved characters kept) -> $0.
Function un.UrlComponent
  Push $1
  Push $2
  ; URL_ESCAPE_ASCII_URI_COMPONENT (0x80000) | URL_ESCAPE_AS_UTF8 (0x40000), Windows 7 and later.
  System::Call 'shlwapi::UrlEscapeW(w r0, w .r1, *i ${NSIS_MAX_STRLEN}, i 0xC0000) i .r2'
  ${If} $2 = 0
    StrCpy $0 $1
  ${EndIf}
  Pop $2
  Pop $1
FunctionEnd

; The feedback page: ${UNINSTALL_DONE_URL}<sep>body=<encoded body> -> $0.
; body matches the working GitHub Discussions URL: three leading newlines, a "-----" separator,
; then version/build, short commit and OS info (spaces encoded as '+', slash as %2F).
Function un.FeedbackUrl
  ; $0 is the output: do not push/pop it (a Pop would restore the caller's "start").
  Push $1
  Push $2
  Push $3
  Push $R0
  Push $R1
  Push $R2

  ${WinVerGetMajor} $R0
  ${WinVerGetMinor} $R1
  ${WinVerGetBuild} $R2
  StrCpy $2 "$R0.$R1.$R2"
  ${If} ${IsNativeARM64}
    StrCpy $3 "arm64"
  ${ElseIf} ${RunningX64}
    StrCpy $3 "x64"
  ${Else}
    StrCpy $3 "ia32"
  ${EndIf}

  StrCpy $0 "$\n$\n$\n-----$\n$(un.fb.version)"
  !ifdef PRODUCT_BUILD
    StrCpy $0 "$0${PRODUCT_VERSION}(${PRODUCT_BUILD})"
  !else
    StrCpy $0 "$0${PRODUCT_VERSION}"
  !endif
  !ifdef PRODUCT_COMMIT
    StrCpy $1 "${PRODUCT_COMMIT}" 6
    StrCpy $0 "$0$\n$(un.fb.commit)$1"
  !endif
  StrCpy $0 "$0$\n$(un.fb.os_info)`Windows_NT` / `$2` / `$3`"
  Call un.UrlComponent
  ${UnStrRep} $0 "$0" "%20" "+"
  ${UnStrRep} $0 "$0" "/" "%2F"

  StrCpy $1 "${UNINSTALL_DONE_URL}${UNINSTALL_DONE_SEP}body=$0"
  StrCpy $0 "$1"

  Pop $R2
  Pop $R1
  Pop $R0
  Pop $3
  Pop $2
  Pop $1
FunctionEnd

; Opens the feedback URL after the uninstaller closes through the desktop shell's Shell COM
; (IShellDispatch2::ShellExecute, executed in Explorer's medium-integrity process): no temp file,
; no Explorer 260-character command-line truncation, and no elevated browser.
Function un.OpenFeedbackUrl
  !ifdef TEST_HOOKS
    FileOpen $9 "$TEMP\abcd-uninstall-url.txt" w
    FileWrite $9 "$0"
    FileClose $9
  !else
    DuiInstaller::OpenUrl "$0"
    Pop $0
  !endif
FunctionEnd

Function un.NativeDoneSkip
  ${If} $DuiNativeUi != "1"
    Abort
  ${EndIf}
FunctionEnd

Function un.NativeDoneShow
  ${If} $DuiNativeUi == "1"
    ; Last page: hide Back.
    GetDlgItem $0 $HWNDPARENT 3
    ShowWindow $0 ${SW_HIDE}
    !ifdef HOOK_un_done_shown_CMD
      Call un.DuiHookOnDoneShown
    !endif
  ${EndIf}
FunctionEnd

Function un.NativeDoneLeave
  ${If} $DuiNativeUi != "1"
    Return
  ${EndIf}
  StrCpy $UninstallFeedback "0"
  !if "${UNINSTALL_FEEDBACK}" == "1"
    SendMessage $mui.FinishPage.ShowReadme ${BM_GETCHECK} 0 0 $0
    ${If} $0 == ${BST_CHECKED}
      StrCpy $UninstallFeedback "1"
    ${EndIf}
  !endif
  !ifdef GTAG_MEASUREMENT_ID
    Call un.DuiAnalyticsScope
    Call un.DuiAnalyticsClean
    !insertmacro DuiAnalyticsTrack "uninstaller_feedback_clicked" "install_scope=$DuiAnalyticsScopeTmp;clean_uninstall=$DuiAnalyticsCleanTmp;feedback_checked=$UninstallFeedback"
  !endif
  ${DuiHook} un_done_closed
FunctionEnd

Function un.NativeDoneFeedback
  ${If} $DuiNativeUi != "1"
    Return
  ${EndIf}
  !if "${UNINSTALL_FEEDBACK}" == "1"
    Call un.FeedbackUrl
    Call un.OpenFeedbackUrl
  !endif
FunctionEnd

Function un.DoneLeave
  Return
FunctionEnd

Function un.DoneCreate
  ${If} $DuiNativeUi == "1"
    Abort
  ${EndIf}
  ; The progress page completes itself and switches to the done page; no "Next", no survey.
  DuiInstaller::SetUninstallFeedbackEnabled ${UNINSTALL_FEEDBACK}
  DuiInstaller::ShowUninstallDone
  DuiInstaller::GetUninstallFeedback
  Pop $UninstallFeedback
  !ifdef GTAG_MEASUREMENT_ID
    Call un.DuiAnalyticsScope
    Call un.DuiAnalyticsClean
    !insertmacro DuiAnalyticsTrack "uninstaller_feedback_clicked" "install_scope=$DuiAnalyticsScopeTmp;clean_uninstall=$DuiAnalyticsCleanTmp;feedback_checked=$UninstallFeedback"
  !endif
  ${DuiHook} un_done_closed      ; hook point 12, before the window closes and the web page opens
  DuiInstaller::Close
  ; The compile-time switch also protects products without a feedback URL: GetUninstallFeedback defaults to 1.
  ${If} "${UNINSTALL_FEEDBACK}" == "1"
  ${AndIf} $UninstallFeedback == "1"
    Call un.FeedbackUrl
    Call un.OpenFeedbackUrl
  ${EndIf}
FunctionEnd

Function un.onUninstFailed
  ${IfNot} ${Silent}
    ${If} $DuiNativeUi != "1"
      DuiInstaller::Close
    ${EndIf}
  ${EndIf}
FunctionEnd
!endif

Function un.onUninstSuccess
  ${If} ${Silent}
    ${DuiHook} un_done_shown     ; hook points 11 and 12 in silent mode (FR-023)
    ${DuiHook} un_done_closed
  ${EndIf}
  !ifdef GTAG_MEASUREMENT_ID
    DuiInstaller::FlushAnalytics 1500
  !endif
  ; The Uninstall section deletes the installed copy itself, and that only works while this process
  ; runs from the %TEMP% copy - so nothing is needed here. Kept as a backstop for an abort path that
  ; skips the section: the file cannot be removed while it is the running image, hence the reboot
  ; fallback.
  ${If} ${FileExists} "$INSTDIR\uninstall.exe"
    Delete "$INSTDIR\uninstall.exe"  ; specs/015: no /REBOOTOK under $INSTDIR (it would delete a later reinstall)
  ${EndIf}
FunctionEnd

Section "Uninstall"
  ${If} $DuiNativeUi == "1"
    SetAutoClose true
  ${EndIf}
  ${If} ${Silent}
    ${DuiHook} un_before_progress   ; hook point 7 in silent mode (FR-023): nothing deleted yet
  ${EndIf}
  ; specs/008 FR-050..058: the product's own --uninstall command stops every process, waits 5 s and runs
  ; taskkill; we only wait for it (bounded) and run a fallback taskkill. Nothing is deleted yet.
  ${DuiUnStage} un.stage.stop
  ${DuiUnProgress} 0
  Call un.DuiStopProduct
  !ifndef BASELINE
    ; A product that is still running after the pre-uninstall step gets the usual prompt / silent exit.
    ${If} ${Silent}
      !insertmacro DuiRunningAppEnsureSilent
    ${Else}
      !insertmacro DuiRunningAppPrompt
    ${EndIf}
  !endif
  ${DuiHook} un_before_delete       ; hook point 8: the product is still complete
  ${DuiUnStage} un.stage.delete
  ${DuiUnProgress} 0
  Call un.DuiRemoveLogged  ; payload files (progress 0-80), then the folders the installer created (deepest-first)
  ${DuiHook} un_after_delete        ; hook point 9: product files are gone

  ${DuiUnStage} un.stage.shortcut
  ${DuiUnProgress} 85
  Delete "$SMPROGRAMS\${PRODUCT_NAME}.lnk"
  Delete "$DESKTOP\${PRODUCT_NAME}.lnk"

  ${DuiUnStage} un.stage.registry
  ${DuiUnProgress} 90
  SetRegView 64
  ${DuiDelUninstKey}
  ${DuiDelProductKey}
  ${DuiHook} un_after_registry      ; hook point 10

  ${DuiUnStage} un.stage.config
  ${DuiUnProgress} 95
  ${If} $KeepConfig == "0"
    !ifdef GTAG_MEASUREMENT_ID
      Call un.DuiAnalyticsScope
      !insertmacro DuiAnalyticsTrack "uninstaller_cleared_config" "install_scope=$DuiAnalyticsScopeTmp;clean_uninstall=1"
    !endif
    ; The data directories belong to the current user even for a machine install, where $APPDATA
    ; would otherwise resolve to ProgramData.
    SetShellVarContext current
    !ifdef PRODUCT_DATA_NSH
      !insertmacro DuiDeleteProductData
    !endif
    ; Template builds (no product config) use ~/.abcd-installer; product configs use their own
    ; PRODUCT_CLEAN_DIR (geekgeekrun: ~/.geekgeekrun), overridable in tests by ABCD_CLEAN_DIR.
    ${If} $CleanDataDir != ""
      RMDir /r "$CleanDataDir"
    ${EndIf}
    ${If} $InstallScope == "machine"
      SetShellVarContext all
    ${Else}
      SetShellVarContext current
    ${EndIf}
    ; ~/ABCD_INSTALLED_FLAG.txt goes with the configuration: kept ("保留所有程序配置、职位数据及缓存", and always when silent), the next
    ; install skips the agreement; deleted, it shows the agreement again.
    Delete "$InstalledFlag"
  ${EndIf}
  Delete "$INSTDIR\dui-install.log"
  Delete "$INSTDIR\dui-hooks-state.ini" ; lifecycle hooks install record (normally already removed with the payload)
  Delete "$INSTDIR\uninstall.exe" ; the uninstaller normally runs from a %TEMP% copy, so this succeeds
  ; specs/012-uninstall-clean-and-hidden-console: the install directory is the product's. An in-app
  ; update can add files the log does not know about, and the root is not logged when it already existed
  ; before the install, so the old conditional RMDir left the directory behind and the next install
  ; asked to overwrite. Remove it recursively, with the same safety boundaries as the installer's path
  ; validation (never a drive root / Windows / Program Files root or a Windows subfolder).
  ${If} $INSTDIR != ""
    ${GetRoot} "$INSTDIR" $0
    ${If} $INSTDIR != $0
    ${AndIf} $INSTDIR != "$WINDIR"
    ${AndIf} $INSTDIR != "$SYSDIR"
    ${AndIf} $INSTDIR != "$PROGRAMFILES"
    ${AndIf} $INSTDIR != "$PROGRAMFILES64"
    ${AndIf} $INSTDIR != "$COMMONFILES"
    ${AndIf} $INSTDIR != "$COMMONFILES64"
      StrCpy $1 "$WINDIR\"
      StrLen $2 $1
      StrCpy $3 "$INSTDIR\" $2
      ${If} $3 != $1
        RMDir /r "$INSTDIR"
        ; specs/015: never schedule $INSTDIR for reboot deletion; a path-based delete would remove a
        ; later reinstall. A locked file stays until the next uninstall / manual cleanup.
      ${EndIf}
    ${EndIf}
  ${EndIf}
  ; specs/018: clean the tombstone directory. Empty -> remove now; non-empty -> schedule only this
  ; unique directory (never $INSTDIR), so a reinstall to the original path is unaffected.
  ${If} $DuiTombstone != ""
    ${If} $DuiTombstoneUsed == "1"
      RMDir /r /REBOOTOK "$DuiTombstone"
    ${Else}
      RMDir /r "$DuiTombstone"
    ${EndIf}
  ${EndIf}
  !ifdef GTAG_MEASUREMENT_ID
    Call un.DuiAnalyticsScope
    Call un.DuiAnalyticsClean
    !insertmacro DuiAnalyticsTrack "uninstaller_completed" "install_scope=$DuiAnalyticsScopeTmp;clean_uninstall=$DuiAnalyticsCleanTmp"
  !endif
  ${DuiUnProgress} 100
SectionEnd

!ifdef GTAG_MEASUREMENT_ID
Function .onGUIEnd
  DuiInstaller::FlushAnalytics 1500
FunctionEnd

Function un.onGUIEnd
  DuiInstaller::FlushAnalytics 1500
FunctionEnd
!endif
