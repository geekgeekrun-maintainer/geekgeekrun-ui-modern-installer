; DuiInstaller integration macros (contracts/nsis-integration.md).
; Rule: Sections never call DuiInstaller::* directly - only through these macros, which skip the plug-in
; in silent mode so a /S install never extracts or loads DuiInstaller.dll (Constitution principle I).
!ifndef DUIINSTALLER_NSH
!define DUIINSTALLER_NSH

!include LogicLib.nsh

Var DuiLog      ; dui-install.log file handle (open during the Install section)
Var DuiTmp

; ${DuiStage} <LangStringName> - status text "正在<stage>(n%)" + detail print.
!macro _DuiStage NAME
  !ifndef BASELINE
    ${IfNot} ${Silent}
      ${If} $DuiNativeUi != "1"
        DuiInstaller::SetStage "$(${NAME})"
      ${EndIf}
    ${EndIf}
  !endif
  DetailPrint "$(${NAME})"
!macroend
!define DuiStage "!insertmacro _DuiStage"

; ${DuiLogDir} <relative dir> - creates $INSTDIR\<dir> if missing and records it for rollback / uninstall.
!macro _DuiLogDir DIR
  ${IfNot} ${FileExists} "$INSTDIR\${DIR}\*.*"
    CreateDirectory "$INSTDIR\${DIR}"
    FileWrite $DuiLog "D|${DIR}$\r$\n"
  ${EndIf}
!macroend
!define DuiLogDir "!insertmacro _DuiLogDir"

; ${DuiFile} <source path> <relative destination>
; Extracts one file. On failure (file locked / read-only / folder not writable, research R8) asks the user
; to retry or exit inside the modern UI; exit aborts the install, which triggers the rollback.
!macro _DuiFile SRC DEST
  ${Do}
    ; specs/019: if the destination already exists and cannot be written, move it to a unique
    ; tombstone first; the original path is then free for the new file.
    !ifndef BASELINE
      StrCpy $DuiInstallPreCleanFile "$INSTDIR\${DEST}"
      StrCpy $DuiInstallPreCleanRel "${DEST}"
      Call DuiInstallPreClean
    !endif
    ClearErrors
    SetOverwrite try
    File "/oname=$INSTDIR\${DEST}" "${SRC}"
    ${IfNot} ${Errors}
      FileWrite $DuiLog "F|${DEST}$\r$\n"
      ${Break}
    ${EndIf}
    DetailPrint "$(err.write) $INSTDIR\${DEST}"
    ${If} ${Silent}
      Abort "$(err.write) $INSTDIR\${DEST}"
    ${EndIf}
    !ifdef BASELINE
      MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "$(err.write)$\r$\n$INSTDIR\${DEST}" IDRETRY +2
      Abort "$(err.write) $INSTDIR\${DEST}"
    !else
      ${If} $DuiNativeUi == "1"
        MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "$(err.write)$\r$\n$INSTDIR\${DEST}" IDRETRY +2
        Abort "$(err.write) $INSTDIR\${DEST}"
      ${Else}
        DuiInstaller::AskRetry "$(err.write)$\r$\n$INSTDIR\${DEST}"
        Pop $DuiTmp
        ${If} $DuiTmp != "retry"
          Abort "$(err.write) $INSTDIR\${DEST}"
        ${EndIf}
      ${EndIf}
    !endif
  ${Loop}
  !ifdef SLOW_PAYLOAD
    Sleep 600
  !endif
!macroend
!define DuiFile "!insertmacro _DuiFile"

!endif
