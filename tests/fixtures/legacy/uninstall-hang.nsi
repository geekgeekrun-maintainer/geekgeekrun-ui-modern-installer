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
  ; Both hives: a per-machine upgrade may have to clean a machine record and a leftover user one, and
  ; deleting a key that is not there costs nothing.
  ; The installer writes its records in the 64-bit view; a 32-bit fixture would delete the wrong one.
  SetRegView 64
  ReadEnvStr $0 ABCD_FIXTURE_KEY
  ReadEnvStr $4 ABCD_FIXTURE_KEY_2
  ${If} $0 != ""
    DeleteRegKey HKCU "$0"
    DeleteRegKey HKLM "$0"
  ${EndIf}
  ; A second record can exist at the same time (the early package next to ours).
  ${If} $4 != ""
    DeleteRegKey HKCU "$4"
    DeleteRegKey HKLM "$4"
  ${EndIf}
FunctionEnd

Section
SectionEnd
