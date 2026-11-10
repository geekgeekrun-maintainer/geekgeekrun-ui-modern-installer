; DuiValidate: NSIS-side pre-install checks called by the plug-in through RegisterCallback "validate"
; (FR-015, research R9, data-model §2). In: $INSTDIR. Out: $R9 = ok|space|readonly|invalid|nonempty,
; $R8 = "<neededKB>:<freeKB>" for space. Leaves no trace on disk.
!ifndef VALIDATE_NSH
!define VALIDATE_NSH

!include LogicLib.nsh
!include FileFunc.nsh

Function DuiValidate
  Push $0
  Push $1
  Push $2
  Push $3
  Push $4
  StrCpy $R9 "ok"
  StrCpy $R8 ""

  ; Drive / share must exist.
  ${GetRoot} "$INSTDIR" $0
  ${IfNot} ${FileExists} "$0\*.*"
    StrCpy $R9 "invalid"
    Goto done
  ${EndIf}

  ; Free space vs. required size (+10 % margin).
  ClearErrors
  ${DriveSpace} "$0\" "/D=F /S=K" $1
  ${If} ${Errors}
    StrCpy $R9 "invalid"
    Goto done
  ${EndIf}
  SectionGetSize 0 $2
  IntOp $3 $2 / 10
  IntOp $2 $2 + $3
  IntOp $2 $2 + 1024 ; uninstaller, log, shortcuts
  ${If} $1 < $2
    StrCpy $R9 "space"
    StrCpy $R8 "$2:$1"
    Goto done
  ${EndIf}

  ; Writable? Find the deepest existing ancestor, create the folder chain, write a probe file, undo.
  ${DirState} "$INSTDIR" $4 ; -1 missing, 0 empty, 1 not empty
  StrCpy $3 "$INSTDIR"
  ${Do}
    ${If} ${FileExists} "$3\*.*"
      ${Break}
    ${EndIf}
    ${GetParent} "$3" $3
    ${If} $3 == ""
      ${Break}
    ${EndIf}
  ${Loop}
  ClearErrors
  CreateDirectory "$INSTDIR"
  ${If} ${Errors}
    StrCpy $R9 "readonly"
  ${Else}
    ClearErrors
    FileOpen $1 "$INSTDIR\.dui-write-probe" w
    ${If} ${Errors}
      StrCpy $R9 "readonly"
    ${Else}
      FileClose $1
      Delete "$INSTDIR\.dui-write-probe"
    ${EndIf}
  ${EndIf}
  ; Remove only the folders created by this probe (empty ones, deepest first).
  StrCpy $1 "$INSTDIR"
  ${Do}
    ${If} $1 == $3
    ${OrIf} $1 == ""
      ${Break}
    ${EndIf}
    RMDir "$1"
    ${GetParent} "$1" $1
  ${Loop}
  ${If} $R9 != "ok"
    Goto done
  ${EndIf}

  ${If} $4 == 1
    StrCpy $R9 "nonempty"
  ${EndIf}

done:
  Pop $4
  Pop $3
  Pop $2
  Pop $1
  Pop $0
FunctionEnd

!endif
