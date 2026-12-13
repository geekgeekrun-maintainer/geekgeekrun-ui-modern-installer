; Contract 3.0.0: the uninstaller feedback exports and WaitMs work without UI (/S).
!include "common.nsh"
SilentInstall silent

Section
  DuiInstaller::InitUninstaller 2052 "ABCD" "abcd"
  Pop $0
  ${WriteResult} init $0
  DuiInstaller::SetUninstallFeedbackEnabled 0
  DuiInstaller::GetUninstallFeedback
  Pop $0
  ${WriteResult} feedback $0
  DuiInstaller::WaitMs 50
  DuiInstaller::GetVersion
  Pop $0
  ${WriteResult} version $0
SectionEnd
