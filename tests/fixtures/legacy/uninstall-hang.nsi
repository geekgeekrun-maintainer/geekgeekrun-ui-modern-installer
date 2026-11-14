; Test fixture: a legacy uninstaller that hangs, so the installer's 60 second timeout is exercised.
; Deletes its key only after the installer has already given up waiting.
Unicode true
!include LogicLib.nsh

Name "fixture-uninstall-hang"
OutFile "..\..\..\dist\fixtures\uninstall-hang.exe"
RequestExecutionLevel user
SilentInstall silent

Function .onInit
  Sleep 90000
  ReadEnvStr $0 ABCD_FIXTURE_KEY
  ${If} $0 != ""
    DeleteRegKey HKCU "$0"
  ${EndIf}
FunctionEnd

Section
SectionEnd
