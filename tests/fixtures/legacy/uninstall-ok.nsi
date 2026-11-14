; Test fixture: a legacy uninstaller that does its job.
; Reads its targets from the environment so one fixture serves every test:
;   ABCD_FIXTURE_KEY     registry key to delete (e.g. Software\ABCDTest\Legacy\Uninstall)
;   ABCD_FIXTURE_MARKER  file to write, proving the uninstaller actually ran
Unicode true
!include LogicLib.nsh

Name "fixture-uninstall-ok"
OutFile "..\..\..\dist\fixtures\uninstall-ok.exe"
RequestExecutionLevel user
SilentInstall silent

Function .onInit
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
  ReadEnvStr $1 ABCD_FIXTURE_MARKER
  ${If} $1 != ""
    FileOpen $2 "$1" w
    FileWrite $2 "cleaned"
    FileClose $2
  ${EndIf}
FunctionEnd

Section
SectionEnd
