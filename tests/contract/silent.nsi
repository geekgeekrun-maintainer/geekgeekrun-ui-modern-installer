; Contract: in silent mode (/S) every export returns its documented default without showing UI.
!include "common.nsh"
Page instfiles

Section
  DuiInstaller::Init 2052 "ABCD" "abcd"
  Pop $0
  ${WriteResult} init $0
  DuiInstaller::ShowWelcome
  Pop $0
  Pop $1
  ${WriteResult} welcome $0
  ${WriteResult} welcome_shortcut $1
  DuiInstaller::SetStage "x"
  DuiInstaller::AskRetry "reason"
  Pop $0
  ${WriteResult} retry $0
  DuiInstaller::ShowFinish
  Pop $0
  Pop $1
  Pop $2
  ${WriteResult} action $0
  ${WriteResult} readme $1
  ${WriteResult} website $2
  DuiInstaller::ShowError "x"
  DuiInstaller::Close
  ${WriteResult} done 1
SectionEnd
