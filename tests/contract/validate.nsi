; Contract: the "validate" callback's $R9 / $R8 drive the welcome page (data-model §2).
; Defines: CODE (ok|space|readonly|invalid|nonempty), DATA ($R8).
!include "common.nsh"
!ifndef CODE
  !define CODE "ok"
!endif
!ifndef DATA
  !define DATA ""
!endif

Function .onInit
  StrCpy $LANGUAGE 2052
FunctionEnd

Function .onGUIInit
  DuiInstaller::Init $LANGUAGE "ABCD" "abcd"
  Pop $0
  ${WriteResult} init $0
  GetFunctionAddress $0 FakeValidate
  DuiInstaller::RegisterCallback "validate" $0
FunctionEnd

Function FakeValidate
  StrCpy $R9 "${CODE}"
  StrCpy $R8 "${DATA}"
  ${WriteResult} validated "$INSTDIR"
FunctionEnd

Page custom WelcomeCreate

Function WelcomeCreate
  DuiInstaller::ShowWelcome
  Pop $0
  Pop $1
  ${WriteResult} welcome $0
  ${WriteResult} shortcut $1
  ${WriteResult} instdir "$INSTDIR"
  DuiInstaller::Close
FunctionEnd

Section
SectionEnd
