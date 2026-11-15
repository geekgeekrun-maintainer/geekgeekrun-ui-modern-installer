; Hidden process execution (specs/012-uninstall-clean-and-hidden-console).
;
; taskkill.exe is a console program: starting it with NSIS's Exec creates a console window for a moment.
; The installer already needs the System plug-in for the pre-flight checks, so CreateProcessW is called
; directly with CREATE_NO_WINDOW (0x08000000). This mirrors the hidden legacy-uninstaller launch in
; Legacy.nsh; no extra plug-in is extracted, which matters for the early/silent paths.
;
; Usage:
;   StrCpy $R2 '"$SYSDIR\taskkill.exe" /IM "foo.exe" [/F]'
;   !insertmacro DuiTaskkillHidden
; $R2 is read only; the macro preserves $0-$3 and $R0-$R5.
!ifndef HIDDENEXEC_NSH
!define HIDDENEXEC_NSH

!include LogicLib.nsh

!macro DuiTaskkillHidden
  Push $0
  Push $1
  Push $2
  Push $3
  Push $R0
  Push $R1
  Push $R3
  Push $R4
  Push $R5

  StrCpy $2 "$SYSDIR\taskkill.exe"       ; lpApplicationName
  System::Alloc 68                        ; STARTUPINFO (x86)
  Pop $R0
  System::Call '*$R0(i 68)'               ; cb = sizeof(STARTUPINFO)
  System::Alloc 16                        ; PROCESS_INFORMATION (x86)
  Pop $R1
  ClearErrors
  ; CREATE_NO_WINDOW = 134217728: no console window for the console-shaped taskkill.
  System::Call 'kernel32::CreateProcessW(w r2, w R2, i 0, i 0, i 0, i 134217728, i 0, p 0, p R0, p R1) i .R3'
  ${If} $R3 != 0
    System::Call '*$R1(p .R4, p .R5)'     ; hProcess, hThread
    System::Call 'kernel32::CloseHandle(p R5)'
    System::Call 'kernel32::WaitForSingleObject(p R4, i 10000)'
    System::Call 'kernel32::CloseHandle(p R4)'
  ${EndIf}
  System::Free $R1
  System::Free $R0

  Pop $R5
  Pop $R4
  Pop $R3
  Pop $R1
  Pop $R0
  Pop $3
  Pop $2
  Pop $1
  Pop $0
!macroend

!endif
