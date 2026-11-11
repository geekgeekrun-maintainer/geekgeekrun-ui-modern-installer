; Spike (research R2, task T014): a page hook that waits ~10 s on the UI thread, once with NSIS's nsExec and
; once with HookRunner. scripts/spike-page-wait.ps1 samples the window's responsiveness meanwhile.
;   SPIKE_MODE=nsexec | hookrunner
!include "common.nsh"
!addplugindir /x86-unicode "${HR_DIR}"
Page custom FinishCase

Function .onInit
  StrCpy $LANGUAGE 2052
FunctionEnd

Function .onGUIInit
  DuiInstaller::Init $LANGUAGE "ABCD" "abcd"
  Pop $0
  GetFunctionAddress $0 OnShown
  DuiInstaller::RegisterCallback "finish_shown" $0
FunctionEnd

Function FinishCase
  DuiInstaller::ShowFinish
  Pop $0
  Pop $1
  DuiInstaller::Close
FunctionEnd

Function OnShown
  ${WriteResult} wait_start 1
  ReadEnvStr $5 SPIKE_MODE
  ${If} $5 == "nsexec"
    nsExec::Exec '"$SYSDIR\PING.EXE" -n 11 127.0.0.1'
    Pop $6
  ${Else}
    HookRunner::Run '"$SYSDIR\PING.EXE" -n 11 127.0.0.1' "$TEMP" 30000 "" "" ""
    Pop $6
    Pop $7
    Pop $8
  ${EndIf}
  ${WriteResult} wait_end $6
  ; Leave the finish page so the script ends.
  DuiInstaller::HookDialog info "done"
  Pop $6
FunctionEnd

Section
SectionEnd
