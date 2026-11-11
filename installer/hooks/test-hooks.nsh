; Test configuration: all 12 hook points run tests/hooks/record-hook.ps1 (specs/003-lifecycle-hooks T024).
; Build: ./scripts/build.ps1 -InstallMode user -TestHooks -Hooks installer/hooks/test-hooks.nsh
;   -> dist/setup-user-hooks-withhooks.exe
!define HOOK_FILES_DIR "${__FILEDIR__}\..\..\tests\hooks"
!define _TH '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$DuiHookDir\record-hook.ps1"'

!define HOOK_before_progress_CMD    '${_TH} before_progress'
!define HOOK_before_extract_CMD     '${_TH} before_extract'
!define HOOK_after_extract_CMD      '${_TH} after_extract'
!define HOOK_after_extract_TIMEOUT  5000             ; T026: timeout case
!define HOOK_after_extract_KEEP     "token"
!define HOOK_after_extract_HANDLER  TestHookAfterExtract
!define HOOK_after_registry_CMD     '${_TH} after_registry'
!define HOOK_finish_shown_CMD       '${_TH} finish_shown'
!define HOOK_finish_closed_CMD      '${_TH} finish_closed'
!define HOOK_un_before_progress_CMD '${_TH} un_before_progress'
!define HOOK_un_before_delete_CMD   '${_TH} un_before_delete'
!define HOOK_un_after_delete_CMD    '${_TH} un_after_delete'
!define HOOK_un_after_registry_CMD  '${_TH} un_after_registry'
!define HOOK_un_done_shown_CMD      '${_TH} un_done_shown'
!define HOOK_un_done_closed_CMD     '${_TH} un_done_closed'

; Handlers reference the hook variables, so they live in this macro (expanded after the variables exist).
!macro DuiHookHandlers
; T048: exit code 3 = "done, reboot needed" -> continue; ABCD_HOOK_DECISION=ask turns a failure into "ask" (T045).
Function TestHookAfterExtract
  Push $R9
  ${If} $DuiHookExit == "3"
    StrCpy $DuiHookDecision "continue"
    SetRebootFlag true
  ${EndIf}
  ReadEnvStr $R9 ABCD_HOOK_DECISION
  ${If} $R9 == "ask"
  ${AndIf} $DuiHookOutcome == "failed"
    StrCpy $DuiHookDecision "ask"
  ${EndIf}
  Pop $R9
FunctionEnd
!macroend
