; Pre-uninstall product command (specs/008-uninstaller-retention-feedback).
;
; The product's own `--uninstall` command (headless, runAsNode) stops every geekgeekrun process, waits five
; seconds and runs taskkill once more - including on itself. This script only starts it, waits for it with a
; bounded timeout, and runs its own taskkill as a fallback when the command cannot start, exits non-zero or
; never returns. No files or registry keys are touched here: deletion still happens in the Uninstall section.

!ifndef PREUNINSTALL_NSH
!define PREUNINSTALL_NSH

!include LogicLib.nsh

!ifndef PRODUCT_PRE_UNINSTALL_TIMEOUT_MS
  !define PRODUCT_PRE_UNINSTALL_TIMEOUT_MS 60000
!endif

!ifmacrondef DuiPreUninstallWait
  ; Message-pumping wait: prevents the progress window from turning "not responding" while the product command
  ; runs. Silent / baseline runs have no plug-in UI, so they use a plain Sleep.
  !macro DuiPreUninstallWait MS
    !ifdef BASELINE
      Sleep ${MS}
    !else
      ${If} ${Silent}
        Sleep ${MS}
      ${ElseIf} $DuiNativeUi == "1"
        Sleep ${MS}
      ${Else}
        DuiInstaller::WaitMs ${MS}
      ${EndIf}
    !endif
  !macroend
!endif

; In: $INSTDIR, PRODUCT_EXE, PRODUCT_PRE_UNINSTALL_ARGS (compile-time).
; Out: none. Failures only go to the detail log.
Function un.DuiStopProduct
  !ifdef PRODUCT_PRE_UNINSTALL_ARGS
    Push $0
    Push $1
    Push $2
    Push $3
    Push $4
    Push $R0
    Push $R1
    Push $R2
    Push $R3

    StrCpy $R3 "0"                 ; 1 = the command failed / timed out; run the fallback taskkill
    !ifdef TEST_HOOKS
      Push $9
      FileOpen $9 "$TEMP\abcd-preuninstall.txt" w
      FileWrite $9 "enter args=${PRODUCT_PRE_UNINSTALL_ARGS}$\r$\n"
      FileClose $9
      Pop $9
    !endif
    ${If} ${FileExists} "$INSTDIR\${PRODUCT_EXE}"
      ; STARTUPINFO is 68 bytes on x86 (cbSize first); PROCESS_INFORMATION is 16.
      System::Alloc 68
      Pop $0
      System::Call '*$0(i 68)'
      System::Alloc 16
      Pop $3
      StrCpy $4 "$INSTDIR\${PRODUCT_EXE}"
      StrCpy $1 '"$4" ${PRODUCT_PRE_UNINSTALL_ARGS}'
      ClearErrors
      ; CREATE_NO_WINDOW (134217728): the command is a headless runAsNode process, never a console flash.
      System::Call 'kernel32::CreateProcessW(w r4, w r1, i 0, i 0, i 0, i 134217728, i 0, p 0, p r0, p r3) i .R0'
      ${If} $R0 != 0
        System::Call '*$3(p .r1, p .r2)'   ; hProcess, hThread
        System::Free $3
        System::Call 'kernel32::CloseHandle(p r2)'
        StrCpy $R1 "259"              ; STILL_ACTIVE until GetExitCodeProcess says otherwise
        StrCpy $R2 "0"
        ${Do}
          System::Call 'kernel32::GetExitCodeProcess(p r1, *i .R1) i .R0'
          ${If} $R1 != 259            ; STILL_ACTIVE
            ${Break}
          ${EndIf}
          ${If} $R2 >= ${PRODUCT_PRE_UNINSTALL_TIMEOUT_MS}
            StrCpy $R3 "1"            ; timed out
            ${Break}
          ${EndIf}
          !insertmacro DuiPreUninstallWait 100
          IntOp $R2 $R2 + 100
        ${Loop}
        ${If} $R1 != 259
        ${AndIf} $R1 != 0
          StrCpy $R3 "1"              ; exited non-zero: do not trust that its taskkill ran
        ${EndIf}
        !ifdef TEST_HOOKS
          Push $9
          FileOpen $9 "$TEMP\abcd-preuninstall.txt" a
          FileSeek $9 0 END
          FileWrite $9 "loop code=$R1 elapsed=$R2 fallback=$R3$\r$\n"
          FileClose $9
          Pop $9
        !endif
        System::Call 'kernel32::CloseHandle(p r1)'
      ${Else}
        System::Free $3
        StrCpy $R3 "1"                ; could not start it
      ${EndIf}
      System::Free $0
    ${Else}
      StrCpy $R3 "1"                  ; the product executable is missing
    ${EndIf}

    ${If} $R3 == "1"
      DetailPrint "$(un.stage.stop): stop ${PRODUCT_EXE}"
      !ifdef TEST_HOOKS
        Push $9
        FileOpen $9 "$TEMP\abcd-preuninstall.txt" a
        FileSeek $9 0 END
        FileWrite $9 "fallback stop$\r$\n"
        FileClose $9
        Pop $9
      !endif
      !ifdef BASELINE
        System::Alloc 68
        Pop $0
        System::Call '*$0(i 68)'
        System::Alloc 16
        Pop $3
        StrCpy $4 "$SYSDIR\taskkill.exe"
        StrCpy $1 '"$4" /F /IM "${PRODUCT_EXE}"'
        ClearErrors
        System::Call 'kernel32::CreateProcessW(w r4, w r1, i 0, i 0, i 0, i 134217728, i 0, p 0, p r3) i .R0'
        ${If} $R0 != 0
          System::Call '*$3(p .r1, p .r2)'
          System::Free $3
          System::Call 'kernel32::CloseHandle(p r2)'
          System::Call 'kernel32::WaitForSingleObject(p r1, i 2000) i .R0'
          System::Call 'kernel32::CloseHandle(p r1)'
        ${Else}
          System::Free $3
        ${EndIf}
        System::Free $0
      !else
        ; Path-scoped: stop only the installed copy at $INSTDIR, not other same-named processes.
        DuiInstaller::StopProductAtPath "$INSTDIR\${PRODUCT_EXE}" force
      !endif
      !insertmacro DuiPreUninstallWait 1000
    ${EndIf}

    Pop $R3
    Pop $R2
    Pop $R1
    Pop $R0
    Pop $4
    Pop $3
    Pop $2
    Pop $1
    Pop $0
  !endif
FunctionEnd

!endif
