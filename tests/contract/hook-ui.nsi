; Contract: DuiInstaller 1.2.0+ hook support (specs/003-lifecycle-hooks/contracts/plugin-contract-delta.md).
;   HOOKUI_CASE=dialogs : HookDialog ask x3 (driver answers retry / skip / Esc) and info
;   HOOKUI_CASE=finish  : ShowFinish with a finish_shown callback that re-enters the plug-in (SetBusy,
;                         HookDialog) and waits in HookRunner::Run while the driver tries to close.
!include "common.nsh"
!addplugindir /x86-unicode "${HR_DIR}"
Page custom DialogCase
Page custom FinishCase

Function .onInit
  StrCpy $LANGUAGE 2052
FunctionEnd

Function .onGUIInit
  DuiInstaller::Init $LANGUAGE "ABCD" "abcd"
  Pop $0
  ${WriteResult} init $0
  GetFunctionAddress $0 OnFinishShown
  DuiInstaller::RegisterCallback "finish_shown" $0
FunctionEnd

Function DialogCase
  ReadEnvStr $0 HOOKUI_CASE
  ${If} $0 == "dialogs"
    DuiInstaller::HookDialog ask "第一次询问"
    Pop $1
    ${WriteResult} ask1 $1
    DuiInstaller::HookDialog ask "第二次询问"
    Pop $1
    ${WriteResult} ask2 $1
    DuiInstaller::HookDialog ask "第三次询问"
    Pop $1
    ${WriteResult} ask3 $1
    DuiInstaller::HookDialog info "提示信息"
    Pop $1
    ${WriteResult} info $1
    DuiInstaller::Close
    Quit
  ${EndIf}
FunctionEnd

Function FinishCase
  DuiInstaller::ShowFinish
  Pop $0
  Pop $1
  Pop $2
  ${WriteResult} action $0
  ${WriteResult} readme $1
  ${WriteResult} website $2
  DuiInstaller::Close
FunctionEnd

; Runs inside ShowFinish (re-entrancy): must not touch $0 / $1 of FinishCase.
Function OnFinishShown
  ${WriteResult} shown 1
  DuiInstaller::SetBusy 1
  DuiInstaller::HookDialog info "回调中的对话框"
  Pop $5
  ${WriteResult} cb_dialog $5
  HookRunner::Run '"$SYSDIR\PING.EXE" -n 6 127.0.0.1' "$TEMP" 20000 "" "" ""
  Pop $6
  Pop $7
  Pop $8
  ${WriteResult} cb_wait $6
  DuiInstaller::SetBusy 0
  ${WriteResult} busy_done 1
FunctionEnd

Section
SectionEnd
