; Contract: ShowFinish pushes the shortcut flag first and the action last, so Pop yields the action first.
!include "common.nsh"
!insertmacro ContractGuiInit
Page custom FinishCreate

Function FinishCreate
  DuiInstaller::ShowFinish
  Pop $0
  Pop $1
  ${WriteResult} action $0
  ${WriteResult} shortcut $1
  DuiInstaller::Close
FunctionEnd

Section
SectionEnd
