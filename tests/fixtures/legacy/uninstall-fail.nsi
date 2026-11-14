; Test fixture: a legacy uninstaller that fails. Leaves its registry key in place and exits with 1,
; so the installer must log a failure, keep going and still report success.
Unicode true
Name "fixture-uninstall-fail"
OutFile "..\..\..\dist\fixtures\uninstall-fail.exe"
RequestExecutionLevel user
SilentInstall silent

Function .onInit
  SetErrorLevel 1
  Quit
FunctionEnd

Section
SectionEnd
