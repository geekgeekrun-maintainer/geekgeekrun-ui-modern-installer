; Contract 2.3.0: IsProductRunning / ShowRunningApp.
; EXE_NAME names a process that runs in this session (the test passes its own host's), ABSENT_EXE one that does not.
!include "common.nsh"
!insertmacro ContractGuiInit

Section
  DuiInstaller::IsProductRunning "${ABSENT_EXE}"
  Pop $0
  ${WriteResult} absent $0

  DuiInstaller::IsProductRunning "${EXE_NAME}"
  Pop $0
  ${WriteResult} present $0

  ; Silent: no dialog is possible, so the call returns at once. With a UI: modal, until the driver cancels.
  DuiInstaller::ShowRunningApp "${EXE_NAME}"
  Pop $0
  ${WriteResult} result $0
SectionEnd
