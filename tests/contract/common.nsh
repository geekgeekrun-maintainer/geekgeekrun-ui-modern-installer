; Shared setup for the contract test scripts (tests/contract/*.nsi).
; Defines from Invoke-Nsi.psm1: PLUGIN_DIR, OUTFILE, RESULT.
Unicode true
Target x86-unicode
RequestExecutionLevel user
OutFile "${OUTFILE}"
Name "ABCD"
InstallDir "$TEMP\dui-contract\install"
ShowInstDetails nevershow
AutoCloseWindow true
!addplugindir /x86-unicode "${PLUGIN_DIR}"
!include LogicLib.nsh

LoadLanguageFile "${NSISDIR}\Contrib\Language files\English.nlf"
LoadLanguageFile "${NSISDIR}\Contrib\Language files\SimpChinese.nlf"

; Appends "key=value" (ASCII) to the result file read back by the Pester test.
!macro WriteResult KEY VALUE
  FileOpen $9 "${RESULT}" a
  FileSeek $9 0 END
  FileWrite $9 "${KEY}=${VALUE}$\r$\n"
  FileClose $9
!macroend
!define WriteResult "!insertmacro WriteResult"

!macro ContractGuiInit
  Function .onInit
    StrCpy $LANGUAGE 2052 ; deterministic UI language for UIA name lookups
  FunctionEnd
  Function .onGUIInit
    DuiInstaller::Init $LANGUAGE "ABCD" "abcd"
    Pop $0
    ${WriteResult} init $0
  FunctionEnd
!macroend
