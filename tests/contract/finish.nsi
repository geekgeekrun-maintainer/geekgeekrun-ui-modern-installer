; Contract 2.0.0: ShowFinish pushes the website flag, the readme slot (always 0 in this product build),
; then the action: Pop yields action, readme, website.
!include "common.nsh"
!insertmacro ContractGuiInit
Page custom FinishCreate

Function FinishCreate
  DuiInstaller::ShowFinish
  Pop $0
  Pop $1
  Pop $2
  ${WriteResult} action $0
  ${WriteResult} readme $1
  ${WriteResult} website $2
  DuiInstaller::Close
FunctionEnd

Section
SectionEnd
