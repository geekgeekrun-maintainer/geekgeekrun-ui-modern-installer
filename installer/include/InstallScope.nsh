; Install scope: one package that installs per-user by default and per-machine on request
; (specs/006-legacy-upgrade-cleanup).
;
; Decisions are made once, in DuiScopeInit, before the UI loads:
;   legacy version found -> follow its range, ignore parameters and the scope selector (FR-006)
;   else explicit parameter (/allusers, /currentuser) wins
;   else the default, current user (FR-002)
; A machine-level target needs elevation: we re-launch ourselves with ShellExecute "runas" and a
; marker, and the elevated child starts again from the top with /INSTSCOPE= already decided.
!ifndef INSTALLSCOPE_NSH
!define INSTALLSCOPE_NSH

!include LogicLib.nsh
!include FileFunc.nsh

; Compile-time default path. A different $INSTDIR at .onInit means the user passed /D=.
!ifndef SCOPE_COMPILE_DIR
  !define SCOPE_COMPILE_DIR "$LOCALAPPDATA\Programs\${PRODUCT_DIR}"
!endif
!define SCOPE_EXIT_ELEVATE 4
!define SCOPE_EXIT_PATHLOCKED 5

Var InstallScope        ; "machine" | "user" - the single source of truth for the whole run
Var InstallScopeUi      ; "1" = show the range selector on the welcome page
Var InstallScopeParam   ; "machine" | "user" | "" - what the command line asked for
Var InstallScopeFixed   ; "1" = the scope came from an existing install; parameters are ignored
Var ScopeElevated       ; "1" = this process is elevated
Var ScopeUserDir        ; the /D= value, when the user gave one
Var ScopeDefaultDir     ; default path for the chosen scope
Var UninstRoot          ; HKLM | HKCU
Var ShellCtx            ; all | current

; --- helpers shared by the installer and the uninstaller ----------------------------------------

!macro DuiScopeApplyFunc UN
Function ${UN}DuiScopeApply
  ; SetShellVarContext only accepts a literal, so the branch is spelled out.
  ${If} $InstallScope == "machine"
    SetShellVarContext all
    StrCpy $ShellCtx "all"
    StrCpy $UninstRoot "HKLM"
    StrCpy $ScopeDefaultDir "$PROGRAMFILES64\${PRODUCT_DIR}"
  ${Else}
    SetShellVarContext current
    StrCpy $ShellCtx "current"
    StrCpy $UninstRoot "HKCU"
    StrCpy $ScopeDefaultDir "$LOCALAPPDATA\Programs\${PRODUCT_DIR}"
  ${EndIf}
  SetRegView 64
FunctionEnd
!macroend
!insertmacro DuiScopeApplyFunc ""
!insertmacro DuiScopeApplyFunc "un."

; Registry commands need a literal root key, so every write into the uninstall entry goes through
; these. They read $InstallScope, which both the installer and the uninstaller set before use.
!macro _DuiRegWriteStr NAME VALUE
  ${If} $InstallScope == "machine"
    WriteRegStr HKLM "${UNINST_KEY}" "${NAME}" "${VALUE}"
  ${Else}
    WriteRegStr HKCU "${UNINST_KEY}" "${NAME}" "${VALUE}"
  ${EndIf}
!macroend
!define DuiRegWriteStr "!insertmacro _DuiRegWriteStr"

!macro _DuiRegWriteDWORD NAME VALUE
  ${If} $InstallScope == "machine"
    WriteRegDWORD HKLM "${UNINST_KEY}" "${NAME}" ${VALUE}
  ${Else}
    WriteRegDWORD HKCU "${UNINST_KEY}" "${NAME}" ${VALUE}
  ${EndIf}
!macroend
!define DuiRegWriteDWORD "!insertmacro _DuiRegWriteDWORD"

!macro _DuiDelUninstKey
  ${If} $InstallScope == "machine"
    DeleteRegKey HKLM "${UNINST_KEY}"
  ${Else}
    DeleteRegKey HKCU "${UNINST_KEY}"
  ${EndIf}
!macroend
!define DuiDelUninstKey "!insertmacro _DuiDelUninstKey"

; electron-builder's companion key (Software\<GUID>). The old app's updater and uninstaller read
; InstallLocation from here, so an upgraded install has to keep it. Only meaningful with a GUID; the
; demo builds compile this out.
!macro _DuiDelProductKey
  !ifdef PRODUCT_GUID
    ${If} $InstallScope == "machine"
      DeleteRegKey HKLM "Software\${PRODUCT_GUID}"
    ${Else}
      DeleteRegKey HKCU "Software\${PRODUCT_GUID}"
    ${EndIf}
  !endif
!macroend
!define DuiDelProductKey "!insertmacro _DuiDelProductKey"

; --- installer only ------------------------------------------------------------------------------

; $ScopeElevated <- "1" | "0". TEST_HOOKS can fake it (ABCD_SCOPE_TEST=all|current).
Function DuiScopeIsElevated
  Push $0
  Push $1
  StrCpy $ScopeElevated "0"
  System::Call 'shell32::IsUserAnAdmin() i .r0'
  ${If} $0 != 0
    StrCpy $ScopeElevated "1"
  ${EndIf}
  !ifdef TEST_HOOKS
    ReadEnvStr $1 ABCD_SCOPE_TEST
    ${If} $1 == "all"
    ${OrIf} $1 == "current"
      StrCpy $ScopeElevated "1"
    ${ElseIf} $1 == "deny"
      ; Tests simulate a refused prompt; force the decision so this works from an elevated shell too.
      StrCpy $ScopeElevated "0"
    ${EndIf}
  !endif
  Pop $1
  Pop $0
FunctionEnd

; Re-launch elevated with the decision already made. Does not return.
; ABCD_SCOPE_TEST=deny fakes a refused UAC prompt so tests can assert the exit code.
Function DuiScopeElevate
  Push $0
  Push $1

  StrCpy $0 "1"                     ; "1" = try to elevate
  !ifdef TEST_HOOKS
    ReadEnvStr $1 ABCD_SCOPE_TEST
    ${If} $1 == "deny"
      StrCpy $0 "0"                 ; pretend the user said no
    ${EndIf}
  !endif

  ${If} $0 == "1"
    StrCpy $1 ""
    ${If} ${Silent}
      StrCpy $1 "/S"
    ${EndIf}
    StrCpy $1 "$1 /LANG=$LANGUAGE /INSTSCOPE=$InstallScope /DUIELEVATED"
    ${If} $InstallScopeUi == "1"
      ; The child must still offer the selector: it is what triggered the elevation.
      StrCpy $1 "$1 /choose-install-scope"
    ${EndIf}
    ${If} $ScopeUserDir != ""
      ; /D= must stay last and unquoted, otherwise NSIS ignores it.
      StrCpy $1 "$1 /D=$ScopeUserDir"
    ${EndIf}
    ; ExecShell does not report a cancelled UAC prompt; ShellExecuteW's return value does.
    System::Call 'shell32::ShellExecuteW(i 0, w "runas", w "$EXEPATH", w "$1", w "$EXEDIR", i 1) i .r0'
    ${If} $0 > 32
      Quit
    ${EndIf}
  ${EndIf}

  !ifndef BASELINE
    ${IfNot} ${Silent}
      MessageBox MB_OK|MB_ICONSTOP "$(err.elevate)" /SD IDOK
    ${EndIf}
  !endif
  SetErrorLevel ${SCOPE_EXIT_ELEVATE}
  Quit
FunctionEnd

; Resolves $InstallScope. May quit (elevation). Leaves the rest of the script with a decided scope.
Function DuiScopeInit
  Push $0
  Push $1
  Push $2

  StrCpy $InstallScope "user"
  StrCpy $InstallScopeUi "0"
  StrCpy $InstallScopeParam ""
  StrCpy $InstallScopeFixed "0"
  StrCpy $ScopeUserDir ""

  ; /D= is applied by NSIS before .onInit, so anything other than the compile-time default is one.
  ${If} $INSTDIR != "${SCOPE_COMPILE_DIR}"
    StrCpy $ScopeUserDir "$INSTDIR"
  ${EndIf}

  ; Asking whether we are elevated means calling into the System plug-in, and that makes NSIS extract
  ; it into %TEMP% at the very start. A plain per-user install never needs the answer, and a machine
  ; that cannot write the plug-in there would fail with a native "Error writing temporary file" box
  ; before doing anything at all, so the check is deferred to the only branch that uses it.
  StrCpy $ScopeElevated "0"

  ${GetParameters} $0
  ${GetOptions} $0 "/INSTSCOPE=" $1
  ${IfNot} ${Errors}
    ; We are the elevated child: the scope is already decided, do not re-derive it.
    StrCpy $InstallScope "$1"
    StrCpy $InstallScopeFixed "1"
  ${EndIf}
  ${GetOptions} $0 "/allusers" $1
  ${IfNot} ${Errors}
    StrCpy $InstallScopeParam "machine"
  ${EndIf}
  ${GetOptions} $0 "/currentuser" $1
  ${IfNot} ${Errors}
    StrCpy $InstallScopeParam "user"
  ${EndIf}
  ${GetOptions} $0 "/choose-install-scope" $1
  ${IfNot} ${Errors}
    StrCpy $InstallScopeUi "1"
  ${EndIf}
  !ifdef TEST_HOOKS
    ReadEnvStr $1 ABCD_SCOPE_TEST
    ${If} $1 == "current"
      StrCpy $InstallScopeParam "user"
    ${EndIf}
  !endif
  !ifdef TEST_HOOKS
    ReadEnvStr $1 ABCD_SHOW_INSTALL_SCOPE_UI
    ${If} $1 == "1"
      StrCpy $InstallScopeUi "1"
    ${EndIf}
  !endif

  Call DuiLegacyDetect

  ${If} $InstallScopeFixed != "1"
    ${If} $LegacyFound == "1"
      ; An existing install decides both the range and the location (FR-006).
      StrCpy $InstallScope "$LegacyScope"
      StrCpy $ScopeUserDir ""
      ${If} $InstallScopeParam != ""
      ${OrIf} $InstallScopeUi == "1"
        StrCpy $LegacyLog "$LegacyLog; scope param ignored (legacy upgrade)$\r$\n"
        StrCpy $InstallScopeUi "0"
      ${EndIf}
    ${ElseIf} $InstallScopeParam != ""
      StrCpy $InstallScope "$InstallScopeParam"
    ${EndIf}

    ; A machine target needs admin rights; the selector may still choose one, so elevate for it too.
    ${If} $InstallScope == "machine"
    ${OrIf} $InstallScopeUi == "1"
      Call DuiScopeIsElevated
      ${If} $ScopeElevated != "1"
        Call DuiScopeElevate         ; does not return
      ${EndIf}
    ${EndIf}
  ${EndIf}

  Call DuiScopeApply
  Call DuiScopeResolvePath

  ; A locked path cannot be changed, so validate it before the user fills in anything (FR-032).
  ${If} $LegacyFound == "1"
    Call DuiValidateLockedPath
    ${If} $R9 != "ok"
      !ifndef BASELINE
        ${IfNot} ${Silent}
          MessageBox MB_OK|MB_ICONSTOP "$(err.pathlocked)$\r$\n$INSTDIR" /SD IDOK
        ${EndIf}
      !endif
      SetErrorLevel ${SCOPE_EXIT_PATHLOCKED}
      Quit
    ${EndIf}
  ${EndIf}

  Pop $2
  Pop $1
  Pop $0
FunctionEnd

; $INSTDIR <- legacy location, else /D=, else the scope default.
Function DuiScopeResolvePath
  ${If} $LegacyFound == "1"
  ${AndIf} $LegacyDir != ""
    StrCpy $INSTDIR "$LegacyDir"
  ${ElseIf} $ScopeUserDir != ""
    StrCpy $INSTDIR "$ScopeUserDir"
  ${Else}
    StrCpy $INSTDIR "$ScopeDefaultDir"
  ${EndIf}
FunctionEnd

; Validates a path the user cannot change. Like DuiValidate, but the write probe goes into the
; PARENT directory: during an upgrade $INSTDIR holds the old version and must stay untouched (FR-011).
; Out: $R9 = ok | space | readonly | invalid.
Function DuiValidateLockedPath
  Push $0
  Push $1
  Push $2
  Push $3

  StrCpy $R9 "ok"

  ; FR-032: a drive root or a system directory is never a usable install location, whatever the
  ; legacy record claims. A typed path goes through the UI's own rules, but a locked one does not -
  ; without this a record pointing at C:\ would be accepted and the product installed into it.
  ${GetRoot} "$INSTDIR" $1
  ${If} $INSTDIR == $1
    StrCpy $R9 "invalid"
    Goto done
  ${EndIf}
  StrCpy $0 "$INSTDIR"
  StrCpy $2 "$0" 1 -1
  ${If} $2 == "\"
    StrCpy $0 "$0" -1
  ${EndIf}
  ${If} $0 == "$WINDIR"
  ${OrIf} $0 == "$SYSDIR"
  ${OrIf} $0 == "$PROGRAMFILES"
  ${OrIf} $0 == "$PROGRAMFILES64"
  ${OrIf} $0 == "$COMMONFILES"
  ${OrIf} $0 == "$COMMONFILES64"
    StrCpy $R9 "invalid"
    Goto done
  ${EndIf}
  ; Anything inside the Windows directory is off limits too (C:\Windows\abcd is not an install target).
  StrCpy $1 "$WINDIR\"
  StrLen $2 $1
  StrCpy $3 "$0\" $2
  ${If} $3 == $1
    StrCpy $R9 "invalid"
    Goto done
  ${EndIf}

  ${GetRoot} "$INSTDIR" $0
  ${IfNot} ${FileExists} "$0\*.*"
    StrCpy $R9 "invalid"
    Goto done
  ${EndIf}

  ClearErrors
  ${DriveSpace} "$0\" "/D=F /S=K" $1
  ${If} ${Errors}
    StrCpy $R9 "invalid"
    Goto done
  ${EndIf}
  SectionGetSize 0 $2
  IntOp $2 $2 + 1024          ; uninstaller, log, shortcuts
  IntOp $0 $2 / 10
  IntOp $2 $2 + $0            ; +10 % margin
  ${If} $1 < $2
    StrCpy $R9 "space"
    Goto done
  ${EndIf}

  ; FR-011: detection is read-only. The probe may have to create the target for a moment, so it is
  ; removed again - an exit code 5 must not leave a directory behind that was not there before.
  StrCpy $2 "0"
  ${If} ${FileExists} "$INSTDIR\*.*"
    ${GetParent} "$INSTDIR" $0
  ${Else}
    StrCpy $0 "$INSTDIR"
    StrCpy $2 "1"
  ${EndIf}
  ClearErrors
  CreateDirectory "$0"
  CreateDirectory "$INSTDIR"
  ClearErrors
  FileOpen $1 "$0\.dui-write-probe" w
  ${If} ${Errors}
    StrCpy $R9 "readonly"
  ${Else}
    FileClose $1
    Delete "$0\.dui-write-probe"
  ${EndIf}
  ${If} $2 == "1"
    RMDir "$INSTDIR"      ; only if empty, which it is when this function created it
  ${EndIf}

done:
  Pop $3
  Pop $2
  Pop $1
  Pop $0
FunctionEnd

; Records the range next to the uninstall entry, so the uninstaller does not depend on arguments.
Function DuiScopeWriteRecord
  ${If} $InstallScope == "machine"
    ${DuiRegWriteStr} "InstallScope" "all"
  ${Else}
    ${DuiRegWriteStr} "InstallScope" "current"
  ${EndIf}
FunctionEnd

; The companion key electron-builder writes (Software\<GUID>). Its shape is what the old app's
; updater and uninstaller expect: InstallLocation, KeepShortcuts and ShortcutName.
Function DuiScopeWriteProductKey
  !ifdef PRODUCT_GUID
    ${If} $InstallScope == "machine"
      WriteRegStr HKLM "Software\${PRODUCT_GUID}" "InstallLocation" "$INSTDIR"
      WriteRegStr HKLM "Software\${PRODUCT_GUID}" "KeepShortcuts" "true"
      WriteRegStr HKLM "Software\${PRODUCT_GUID}" "ShortcutName" "${PRODUCT_NAME}"
    ${Else}
      WriteRegStr HKCU "Software\${PRODUCT_GUID}" "InstallLocation" "$INSTDIR"
      WriteRegStr HKCU "Software\${PRODUCT_GUID}" "KeepShortcuts" "true"
      WriteRegStr HKCU "Software\${PRODUCT_GUID}" "ShortcutName" "${PRODUCT_NAME}"
    ${EndIf}
  !endif
FunctionEnd

; --- uninstaller ---------------------------------------------------------------------------------

; Reads back the range written at install time. Falls back to "which hive holds our uninstall key".
Function un.DuiScopeRead
  Push $0

  StrCpy $InstallScope "user"
  ReadRegStr $0 HKLM "${UNINST_KEY}" "InstallLocation"
  ${If} $0 == "$INSTDIR"
    ReadRegStr $0 HKLM "${UNINST_KEY}" "InstallScope"
    ${If} $0 == "all"
      StrCpy $InstallScope "machine"
    ${EndIf}
    Goto done
  ${EndIf}
  ReadRegStr $0 HKCU "${UNINST_KEY}" "InstallLocation"
  ${If} $0 == "$INSTDIR"
    ReadRegStr $0 HKCU "${UNINST_KEY}" "InstallScope"
    ${If} $0 == "all"
      StrCpy $InstallScope "machine"
    ${EndIf}
    Goto done
  ${EndIf}
  ; Unknown: the hive that still holds our entry is the better guess.
  ReadRegStr $0 HKLM "${UNINST_KEY}" "DisplayName"
  ${If} $0 != ""
    StrCpy $InstallScope "machine"
  ${EndIf}

done:
  Pop $0
FunctionEnd

; A machine-level uninstall needs admin rights; ask for them rather than half-deleting.
Function un.DuiScopeEnsureElevated
  Push $0
  ${If} $InstallScope != "machine"
    Goto done
  ${EndIf}
  System::Call 'shell32::IsUserAnAdmin() i .r0'
  ${If} $0 != 0
    Goto done
  ${EndIf}
  !ifdef TEST_HOOKS
    ReadEnvStr $0 ABCD_SCOPE_TEST
    ${If} $0 == "all"
      Goto done
    ${EndIf}
    ${If} $0 == "deny"
      SetErrorLevel ${SCOPE_EXIT_ELEVATE}
      Quit
    ${EndIf}
  !endif
  Call un.DuiScopeElevate
done:
  Pop $0
FunctionEnd

Function un.DuiScopeElevate
  Push $0
  Push $1

  ; Elevate the running image, which is the %TEMP% copy NSIS made for this uninstall. Launching the
  ; installed copy instead would keep that file locked for the whole elevated run, so the uninstall
  ; could no longer delete it (it does that in the Uninstall section).
  StrCpy $1 "$EXEPATH"

  ; `_?=` carries the install directory into the elevated child. Without it the child falls back to
  ; the compile-time default - the per-user directory - and uninstalls the wrong place, which is why
  ; a machine-level uninstall only worked when it was started already elevated.
  StrCpy $0 "/DUIELEVATED _?=$INSTDIR"
  ${If} ${Silent}
    StrCpy $0 "/S /DUIELEVATED _?=$INSTDIR"
  ${EndIf}
  System::Call 'shell32::ShellExecuteW(i 0, w "runas", w "$1", w "$0", w "$EXEDIR", i 1) i .r0'
  ${If} $0 > 32
    Quit
  ${EndIf}

  Pop $1
  Pop $0
  SetErrorLevel ${SCOPE_EXIT_ELEVATE}
  Quit
FunctionEnd

!endif
