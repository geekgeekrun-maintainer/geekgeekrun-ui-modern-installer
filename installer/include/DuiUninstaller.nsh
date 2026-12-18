; DuiInstaller integration macros for the uninstaller (specs/002-modern-uninstaller-ui/contracts/nsis-integration-delta.md).
; Same rule as DuiInstaller.nsh: the uninstall Section never calls DuiInstaller::* directly, only through these
; macros, which skip the plug-in in silent mode so /S never loads it (Constitution principle I).
!ifndef DUIUNINSTALLER_NSH
!define DUIUNINSTALLER_NSH

!include LogicLib.nsh

; ${DuiUnStage} <un.LangStringName> - status text "正在<stage>(n%)" + detail print.
!macro _DuiUnStage NAME
  !ifndef BASELINE
    ${IfNot} ${Silent}
      ${If} $DuiNativeUi != "1"
        DuiInstaller::SetStage "$(${NAME})"
      ${EndIf}
    ${EndIf}
  !endif
  DetailPrint "$(${NAME})"
!macroend
!define DuiUnStage "!insertmacro _DuiUnStage"

; ${DuiUnProgress} <percent 0-100, literal or register>
!macro _DuiUnProgress PERCENT
  !ifndef BASELINE
    ${IfNot} ${Silent}
      ${If} $DuiNativeUi != "1"
        DuiInstaller::SetProgress ${PERCENT}
      ${EndIf}
    ${EndIf}
  !endif
!macroend
!define DuiUnProgress "!insertmacro _DuiUnProgress"

!endif
