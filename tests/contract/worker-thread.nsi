; Contract: SetStage / AskRetry are callable from the NSIS install (worker) thread without deadlocking.
!include "common.nsh"
!insertmacro ContractGuiInit
Page instfiles "" InstShow

Function InstShow
  DuiInstaller::AttachProgress
FunctionEnd

Section
  StrCpy $1 0
  ${While} $1 < 200
    DuiInstaller::SetStage "stage $1"
    IntOp $1 $1 + 1
  ${EndWhile}
  ${WriteResult} stages $1
  DuiInstaller::AskRetry "contract test"
  Pop $0
  ${WriteResult} retry $0
SectionEnd

Function .onInstSuccess
  DuiInstaller::Close
FunctionEnd
