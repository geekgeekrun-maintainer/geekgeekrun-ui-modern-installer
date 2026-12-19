; Contract: GetVersion -> "3.7.0" (works without any UI, also in silent mode).
!include "common.nsh"
SilentInstall silent

Section
  DuiInstaller::GetVersion
  Pop $0
  ${WriteResult} version $0
SectionEnd
