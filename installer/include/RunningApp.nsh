; Running-product check (docs/plugin-contract.md 2.3.0).
;
; An install, reinstall or uninstall replaces or deletes the product's program files, so it must not start while
; the product is running: the copy would fail halfway and leave a broken installation. The probe is
; DuiInstaller::IsProductRunning - the same toolhelp walk the plug-in's 1 Hz dialog poll uses - so the script and
; the dialog always agree on what "running" means. Neither tasklist output (localised) nor a native box is
; involved: the plug-in draws its own dialog, and a silent run never shows anything.

!ifndef RUNNING_APP_NSH
!define RUNNING_APP_NSH

!include "LogicLib.nsh"

; Silent runs get no dialog. When the product cannot be stopped, exit without writing anything.
!define RUNNING_EXIT_CODE 6

Var DuiRunningPresent   ; "1" | "0", set by DuiRunningAppDetect

!macro DuiRunningAppDetect
  DuiInstaller::IsProductRunning "${PRODUCT_EXE}"
  Pop $DuiRunningPresent     ; running | gone
  ${If} $DuiRunningPresent == "running"
    StrCpy $DuiRunningPresent "1"
  ${Else}
    StrCpy $DuiRunningPresent "0"
  ${EndIf}
!macroend

; Silent: ask the product to quit, wait, then terminate it. Leaves $DuiRunningPresent = "1" when it still runs.
!macro DuiRunningAppStopSilent
  !insertmacro DuiRunningAppDetect
  ${If} $DuiRunningPresent == "1"
    ; 1. The product's own graceful quit, for products that implement it (build.ps1 defines
    ;    PRODUCT_QUIT_ARGS for the demo payload only; other payloads skip this step).
    !ifdef PRODUCT_QUIT_ARGS
      ${If} ${FileExists} "$INSTDIR\${PRODUCT_EXE}"
        Exec '"$INSTDIR\${PRODUCT_EXE}" ${PRODUCT_QUIT_ARGS}'
      ${EndIf}
    !endif
    ; 2. Close its windows: taskkill without /F posts WM_CLOSE to the process's windows.
    ;    No "USERNAME eq" filter - %USERNAME% is not expanded by CreateProcess, so it would match nothing.
    StrCpy $R2 '"$SYSDIR\taskkill.exe" /IM "${PRODUCT_EXE}"'
    !insertmacro DuiTaskkillHidden
    Sleep 2000
    !insertmacro DuiRunningAppDetect
    ; 3. Last resort.
    ${If} $DuiRunningPresent == "1"
      StrCpy $R2 '"$SYSDIR\taskkill.exe" /F /IM "${PRODUCT_EXE}"'
      !insertmacro DuiTaskkillHidden
      Sleep 1000
      !insertmacro DuiRunningAppDetect
    ${EndIf}
  ${EndIf}
!macroend

; Silent path: stop the product, or quit with RUNNING_EXIT_CODE before anything is written.
!macro DuiRunningAppEnsureSilent
  !insertmacro DuiRunningAppStopSilent
  ${If} $DuiRunningPresent == "1"
    SetErrorLevel ${RUNNING_EXIT_CODE}
    Quit
  ${EndIf}
!macroend

; Interactive path: the in-window dialog stays up until the product has exited; "cancel" closes the installer
; (nothing has been written yet at either call site). The script re-checks after "gone": the product may have
; been restarted while the dialog was fading out.
!macro DuiRunningAppPrompt
  ${If} $DuiNativeUi == "1"
    ${Do}
      !insertmacro DuiRunningAppDetect
      ${If} $DuiRunningPresent != "1"
        ${Break}
      ${EndIf}
      MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "$(native.running)" IDRETRY dui_native_running_retry
      Quit
      dui_native_running_retry:
      Sleep 500
    ${Loop}
  ${Else}
    Push $0
    !insertmacro DuiRunningAppDetect
    ${DoWhile} $DuiRunningPresent == "1"
      DuiInstaller::ShowRunningApp "${PRODUCT_EXE}"
      Pop $0                       ; gone | cancel
      ${If} $0 != "gone"
        DuiInstaller::Close
        Quit
      ${EndIf}
      ; "gone" means the probe no longer sees the process, but Windows may still be tearing down its image for a
      ; moment; copying over abcd.exe right then fails with NSIS's write error. Only reached when it was running.
      Sleep 500
      !insertmacro DuiRunningAppDetect
    ${Loop}
    Pop $0
  ${EndIf}
!macroend

!endif
