; Lifecycle hooks (specs/003-lifecycle-hooks; contracts/hook-config.md, contracts/hook-io.md, research R1–R10).
;
; Include AFTER the hook configuration (HOOKS_FILE). Usage in installer.nsi:
;   ${DuiHook} <name>                  run hook point <name> (no code at all when HOOK_<name>_CMD is undefined)
;   !insertmacro DuiHookPoint <name> $1  same, and $1 = "abort" | "continue" (page loops of hook points 1 and 7)
;   ${DuiHookSetShortcut} <1|0>, ${DuiHookSetFinish} <action> <readme> <website>, ${DuiHookSaveState}, ${DuiHookInit}
;   !insertmacro DuiHookFunctions "" / "un."   (after the script's own Var declarations)
;
; NSIS owns every decision (Constitution I); HookRunner.dll only starts the command and reports what it left.
; DuiInstaller::* is never called in silent mode (it must not even be loaded then).
!ifndef DUIHOOKS_NSH
!define DUIHOOKS_NSH

!include LogicLib.nsh
!include FileFunc.nsh

; --- Hook point table (data-model §1) ----------------------------------------------------------------
; kind: section = runs inside the install / uninstall section (progress page);
;       stay    = page hook whose abort keeps the user on the page (1, 7);
;       done    = page hook after the work is finished (5, 6, 11, 12).
!define DUIHOOK_IDX_before_progress 1
!define DUIHOOK_KIND_before_progress stay
!define DUIHOOK_IDX_before_extract 2
!define DUIHOOK_KIND_before_extract section
!define DUIHOOK_IDX_after_extract 3
!define DUIHOOK_KIND_after_extract section
!define DUIHOOK_IDX_after_registry 4
!define DUIHOOK_KIND_after_registry section
!define DUIHOOK_IDX_finish_shown 5
!define DUIHOOK_KIND_finish_shown done
!define DUIHOOK_IDX_finish_closed 6
!define DUIHOOK_KIND_finish_closed done
!define DUIHOOK_IDX_un_before_progress 7
!define DUIHOOK_KIND_un_before_progress stay
!define DUIHOOK_IDX_un_before_delete 8
!define DUIHOOK_KIND_un_before_delete section
!define DUIHOOK_IDX_un_after_delete 9
!define DUIHOOK_KIND_un_after_delete section
!define DUIHOOK_IDX_un_after_registry 10
!define DUIHOOK_KIND_un_after_registry section
!define DUIHOOK_IDX_un_done_shown 11
!define DUIHOOK_KIND_un_done_shown done
!define DUIHOOK_IDX_un_done_closed 12
!define DUIHOOK_KIND_un_done_closed done

; --- Compile-time checks; DUIHOOKS_ANY when at least one hook is configured -------------------------------
!macro _DuiHookCheck NAME
  !ifdef HOOK_${NAME}_CMD
    !ifndef DUIHOOKS_ANY
      !define DUIHOOKS_ANY
    !endif
    !ifdef HOOK_${NAME}_ONFAIL
      !if "${HOOK_${NAME}_ONFAIL}" != "abort"
        !if "${HOOK_${NAME}_ONFAIL}" != "ignore"
          !if "${HOOK_${NAME}_ONFAIL}" != "ask"
            !error "HOOK_${NAME}_ONFAIL must be abort, ignore or ask (got ${HOOK_${NAME}_ONFAIL})"
          !endif
        !endif
      !endif
    !endif
  !else
    !ifdef HOOK_${NAME}_TIMEOUT
      !warning "HOOK_${NAME}_TIMEOUT is set but HOOK_${NAME}_CMD is not: hook point ${NAME} is off"
    !endif
    !ifdef HOOK_${NAME}_ONFAIL
      !warning "HOOK_${NAME}_ONFAIL is set but HOOK_${NAME}_CMD is not: hook point ${NAME} is off"
    !endif
    !ifdef HOOK_${NAME}_HANDLER
      !warning "HOOK_${NAME}_HANDLER is set but HOOK_${NAME}_CMD is not: hook point ${NAME} is off"
    !endif
  !endif
!macroend
!insertmacro _DuiHookCheck before_progress
!insertmacro _DuiHookCheck before_extract
!insertmacro _DuiHookCheck after_extract
!insertmacro _DuiHookCheck after_registry
!insertmacro _DuiHookCheck finish_shown
!insertmacro _DuiHookCheck finish_closed
!insertmacro _DuiHookCheck un_before_progress
!insertmacro _DuiHookCheck un_before_delete
!insertmacro _DuiHookCheck un_after_delete
!insertmacro _DuiHookCheck un_after_registry
!insertmacro _DuiHookCheck un_done_shown
!insertmacro _DuiHookCheck un_done_closed
!ifdef BASELINE
  !ifdef DUIHOOKS_ANY
    !undef DUIHOOKS_ANY   ; the classic MUI2 size baseline never runs hooks
  !endif
!endif

!ifdef DUIHOOKS_ANY
Var DuiHookCtx        ; context file (contracts/hook-io.md)
Var DuiHookResult     ; result file
Var DuiHookDir        ; helper files (HOOK_FILES_DIR)
Var DuiHookLog        ; hook log
Var DuiHookRun        ; results / kept values of this run
Var DuiHookMode       ; install range for the hook context ("machine" | "user")
Var DuiHookStatus     ; ok | timeout | error:<n>
Var DuiHookExit       ; exit code
Var DuiHookOutput     ; first 1000 characters of stdout
Var DuiHookDecision   ; continue | abort | ask (handlers may change it) -> continue | abort | retry
Var DuiHookMessage    ; message for the user (result file, or a generic one)
Var DuiHookName
Var DuiHookIndex
Var DuiHookKind
Var DuiHookTimeout
Var DuiHookOk
Var DuiHookOnFail
Var DuiHookKeep
Var DuiHookCmd
Var DuiHookWork
Var DuiHookOutcome    ; ok | failed
Var DuiHookDefault    ; decision before the handler
Var DuiHookChoice     ; dialog answer
Var DuiHookAgreed
Var DuiHookShortcut
Var DuiHookAction
Var DuiHookReadme     ; finish page readme slot (always 0 in this product build; unknown before hook point 6)
Var DuiHookWebsite    ; finish page "访问 example.com" (1|0|unknown)
Var DuiHookInstDir    ; uninstaller: install_dir from the install record
!endif

; --- ${DuiHook} <name> --------------------------------------------------------------------------------
!macro _DuiHook NAME
!ifdef DUIHOOKS_ANY
!ifdef HOOK_${NAME}_CMD
  !ifdef __UNINSTALL__
    !define /redef _DH_UN "un."
  !else
    !define /redef _DH_UN ""
  !endif
  !define /redef _DH_KIND "${DUIHOOK_KIND_${NAME}}"
  !ifdef HOOK_${NAME}_TIMEOUT
    !define /redef _DH_TIMEOUT "${HOOK_${NAME}_TIMEOUT}"
  !else if "${_DH_KIND}" == "section"
    !define /redef _DH_TIMEOUT 120000
  !else
    !define /redef _DH_TIMEOUT 15000
  !endif
  !ifdef HOOK_${NAME}_OK
    !define /redef _DH_OK "${HOOK_${NAME}_OK}"
  !else
    !define /redef _DH_OK "0"
  !endif
  !ifdef HOOK_${NAME}_ONFAIL
    !define /redef _DH_ONFAIL "${HOOK_${NAME}_ONFAIL}"
  !else if "${_DH_KIND}" == "section"
    !define /redef _DH_ONFAIL abort
  !else
    !define /redef _DH_ONFAIL ignore
  !endif
  !ifdef HOOK_${NAME}_KEEP
    !define /redef _DH_KEEP "${HOOK_${NAME}_KEEP}"
  !else
    !define /redef _DH_KEEP ""
  !endif
  !ifdef HOOK_${NAME}_STAGE
    !define /redef _DH_STAGE "${HOOK_${NAME}_STAGE}"
  !else
    !define /redef _DH_STAGE "${_DH_UN}hook.stage.default"
  !endif

  StrCpy $DuiHookName "${NAME}"
  StrCpy $DuiHookIndex "${DUIHOOK_IDX_${NAME}}"
  StrCpy $DuiHookKind "${_DH_KIND}"
  StrCpy $DuiHookTimeout "${_DH_TIMEOUT}"
  StrCpy $DuiHookOk "${_DH_OK}"
  StrCpy $DuiHookOnFail "${_DH_ONFAIL}"
  StrCpy $DuiHookKeep "${_DH_KEEP}"
  !if "${_DH_KIND}" == "section"
    !ifdef __UNINSTALL__
      ${DuiUnStage} ${_DH_STAGE}
    !else
      ${DuiStage} ${_DH_STAGE}
    !endif
  !else
    ${IfNot} ${Silent}
      ${If} $DuiNativeUi != "1"
        DuiInstaller::SetBusy 1
      ${EndIf}
    ${EndIf}
  !endif
  ${Do}
    StrCpy $DuiHookCmd '${HOOK_${NAME}_CMD}'
    Call ${_DH_UN}DuiHookBegin
    Call ${_DH_UN}DuiHookRunCmd
    !ifdef HOOK_${NAME}_HANDLER
      Call ${HOOK_${NAME}_HANDLER}
    !endif
    Call ${_DH_UN}DuiHookResolve
  ${LoopWhile} $DuiHookDecision == "retry"
  !if "${_DH_KIND}" != "section"
    ${IfNot} ${Silent}
      ${If} $DuiNativeUi != "1"
        DuiInstaller::SetBusy 0
      ${EndIf}
    ${EndIf}
  !endif

  ${If} $DuiHookDecision == "abort"
    !ifdef GTAG_MEASUREMENT_ID
    !ifndef __UNINSTALL__
      StrCpy $DuiAnalyticsFailureReason "hook_abort"
      ${If} $DuiHookStatus == "timeout"
        StrCpy $DuiAnalyticsFailureReason "hook_timeout"
      ${EndIf}
    !endif
    !endif
    !if "${_DH_KIND}" == "section"
      ; Install: .onInstFailed rolls back; uninstall: un.onUninstFailed (no rollback). FR-017
      ${IfNot} ${Silent}
        ${If} $DuiNativeUi == "1"
          MessageBox MB_OK|MB_ICONSTOP "$DuiHookMessage" /SD IDOK
          StrCpy $DuiHookChoice "ok"
        ${Else}
          DuiInstaller::HookDialog fatal "$DuiHookMessage"
          Pop $DuiHookChoice
        ${EndIf}
      ${EndIf}
      SetErrorLevel 2
      Abort "$DuiHookMessage"
    !else if "${_DH_KIND}" == "stay"
      ${If} ${Silent}
        ; Silent: hook points 1 / 7 run at the start of the section, before anything is written or deleted.
        SetErrorLevel 2
        Abort "$DuiHookMessage"
      ${Else}
        ${If} $DuiNativeUi == "1"
          MessageBox MB_OK|MB_ICONINFORMATION "$DuiHookMessage" /SD IDOK
          StrCpy $DuiHookChoice "ok"
        ${Else}
          DuiInstaller::HookDialog info "$DuiHookMessage"
          Pop $DuiHookChoice
        ${EndIf}
      ${EndIf}
    !else
      ${IfNot} ${Silent}
        ${If} $DuiNativeUi == "1"
          MessageBox MB_OK|MB_ICONINFORMATION "$DuiHookMessage" /SD IDOK
          StrCpy $DuiHookChoice "ok"
        ${Else}
          DuiInstaller::HookDialog info "$DuiHookMessage"
          Pop $DuiHookChoice
        ${EndIf}
      ${EndIf}
      SetErrorLevel 3   ; installed / uninstalled, but a later hook failed
    !endif
  ${EndIf}
!endif
!endif
!macroend
!define DuiHook "!insertmacro _DuiHook"

; !insertmacro DuiHookPoint <name> <out var>: like ${DuiHook}; <out var> = abort | continue.
!macro DuiHookPoint NAME OUT
  !define /redef _DH_POINT_DONE 0
  !ifdef DUIHOOKS_ANY
    !ifdef HOOK_${NAME}_CMD
      ${DuiHook} ${NAME}
      StrCpy ${OUT} $DuiHookDecision
      !define /redef _DH_POINT_DONE 1
    !endif
  !endif
  !if ${_DH_POINT_DONE} == 0
    StrCpy ${OUT} "continue"
  !endif
!macroend

; ${DuiHookSetShortcut} <1|0>: the welcome page's desktop shortcut choice, for the context (hook point 1 on).
!macro _DuiHookSetShortcut SHORTCUT
  !ifdef DUIHOOKS_ANY
    StrCpy $DuiHookShortcut "${SHORTCUT}"
  !endif
!macroend
!define DuiHookSetShortcut "!insertmacro _DuiHookSetShortcut"

; ${DuiHookSetFinish} <launch|finish> <readme 1|0> <website 1|0>: the finish page choices (hook point 6 on).
!macro _DuiHookSetFinish ACTION README WEBSITE
  !ifdef DUIHOOKS_ANY
    StrCpy $DuiHookAction "${ACTION}"
    StrCpy $DuiHookReadme "${README}"
    StrCpy $DuiHookWebsite "${WEBSITE}"
  !endif
!macroend
!define DuiHookSetFinish "!insertmacro _DuiHookSetFinish"

; ${DuiHookSaveState}: (re)writes the install record $INSTDIR\dui-hooks-state.ini (data-model §5).
!macro _DuiHookSaveState
  !ifdef DUIHOOKS_ANY
    Call DuiHookWriteState
  !endif
!macroend
!define DuiHookSaveState "!insertmacro _DuiHookSaveState"

; ${DuiHookInit}: .onInit / un.onInit.
!macro _DuiHookInit
  !ifdef DUIHOOKS_ANY
    !ifdef __UNINSTALL__
      Call un.DuiHookInit
    !else
      Call DuiHookInit
    !endif
  !endif
!macroend
!define DuiHookInit "!insertmacro _DuiHookInit"

; --- Functions (inserted once for the installer and once with "un.") ------------------------------------
!macro DuiHookFunctions UN
!ifdef DUIHOOKS_ANY

; Appends one UTF-16LE line block to the hook log (creates the file with a BOM).
Function ${UN}DuiHookLogWrite
  Exch $R0
  Push $R1
  ${IfNot} ${FileExists} "$DuiHookLog"
    FileOpen $R1 "$DuiHookLog" w
    FileWriteWord $R1 0xFEFF
  ${Else}
    FileOpen $R1 "$DuiHookLog" a
    FileSeek $R1 0 END
  ${EndIf}
  FileWriteUTF16LE $R1 "$R0"
  FileClose $R1
  Pop $R1
  Pop $R0
FunctionEnd

; Creates an empty UTF-16LE INI file (BOM only), so the Windows INI API keeps it Unicode.
Function ${UN}DuiHookNewIni
  Exch $R0
  Push $R1
  FileOpen $R1 "$R0" w
  FileWriteWord $R1 0xFEFF
  FileClose $R1
  Pop $R1
  Pop $R0
FunctionEnd

Function ${UN}DuiHookInit
  Push $R0
  Push $R1
  Push $R2
  Push $R3
  Push $R4
  Push $R5
  Push $R6
  InitPluginsDir
  CreateDirectory "$PLUGINSDIR\hooks"
  StrCpy $DuiHookCtx "$PLUGINSDIR\hooks\context.ini"
  StrCpy $DuiHookResult "$PLUGINSDIR\hooks\result.ini"
  StrCpy $DuiHookRun "$PLUGINSDIR\hooks\run.ini"
  StrCpy $DuiHookDir ""
  !ifdef HOOK_FILES_DIR
    SetOutPath "$PLUGINSDIR\hooks\bin"
    File /r "${HOOK_FILES_DIR}\*.*"
    StrCpy $DuiHookDir "$PLUGINSDIR\hooks\bin"
    ; SetOutPath also changes the process's current directory. Park it in $TEMP: inside $PLUGINSDIR NSIS cannot
    ; remove that folder at exit, and the uninstaller's initial directory is $INSTDIR, which it must delete.
    SetOutPath $TEMP
  !endif
  StrCpy $DuiHookAgreed "unknown"
  StrCpy $DuiHookShortcut "unknown"
  StrCpy $DuiHookAction "unknown"
  StrCpy $DuiHookReadme "unknown"
  StrCpy $DuiHookWebsite "unknown"
  StrCpy $DuiHookInstDir ""
  !if "${UN}" == "un."
    StrCpy $DuiHookLog "$TEMP\${PRODUCT_NAME}-uninstall-hooks.log"
    ; Install record (research R8): copied now, the install folder is emptied at hook point 9.
    ${If} ${FileExists} "$INSTDIR\dui-hooks-state.ini"
      CopyFiles /SILENT /FILESONLY "$INSTDIR\dui-hooks-state.ini" "$DuiHookRun"
      ReadINIStr $DuiHookInstDir "$DuiHookRun" "install" "install_dir"
      ReadINIStr $DuiHookAgreed "$DuiHookRun" "install" "agreed"
      ReadINIStr $DuiHookShortcut "$DuiHookRun" "install" "desktop_shortcut"
      ReadINIStr $DuiHookAction "$DuiHookRun" "install" "finish_action"
      DeleteINISec "$DuiHookRun" "install"
    ${Else}
      Push "$DuiHookRun"
      Call ${UN}DuiHookNewIni
    ${EndIf}
  !else
    StrCpy $DuiHookLog "$TEMP\${PRODUCT_NAME}-setup-hooks.log"
    Push "$DuiHookRun"
    Call ${UN}DuiHookNewIni
  !endif
  ${GetTime} "" "L" $R0 $R1 $R2 $R3 $R4 $R5 $R6
  ${If} ${Silent}
    StrCpy $R3 "silent"
  ${Else}
    StrCpy $R3 "ui"
  ${EndIf}
  Push "==== ${PRODUCT_NAME} ${PRODUCT_VERSION} ${UN}install  $R2-$R1-$R0 $R4:$R5:$R6  ($R3)  $EXEPATH$\r$\n"
  Call ${UN}DuiHookLogWrite
  Pop $R6
  Pop $R5
  Pop $R4
  Pop $R3
  Pop $R2
  Pop $R1
  Pop $R0
FunctionEnd

; Writes the context file and the log header of one execution (data-model §3).
Function ${UN}DuiHookBegin
  Push $R0
  Push $R1
  Push $R2
  Push $R3
  Push $R4
  Push $R5
  Push $R6
  ${If} ${FileExists} "$INSTDIR\*.*"
    StrCpy $DuiHookWork "$INSTDIR"
  ${Else}
    StrCpy $DuiHookWork "$PLUGINSDIR\hooks"
  ${EndIf}
  Delete "$DuiHookCtx"
  CopyFiles /SILENT /FILESONLY "$DuiHookRun" "$DuiHookCtx"   ; [results] and [kept] of this run
  StrCpy $R0 "$DuiHookCtx"
  WriteINIStr $R0 "context" "hook" "$DuiHookName"
  WriteINIStr $R0 "context" "hook_index" "$DuiHookIndex"
  ${If} ${Silent}
    WriteINIStr $R0 "context" "silent" "1"
  ${Else}
    WriteINIStr $R0 "context" "silent" "0"
  ${EndIf}
  WriteINIStr $R0 "context" "program" "$EXEPATH"
  WriteINIStr $R0 "context" "cmdline" "$CMDLINE"
  ${If} $InstallScope == "machine"
    StrCpy $DuiHookMode "machine"
  ${Else}
    StrCpy $DuiHookMode "user"
  ${EndIf}
  WriteINIStr $R0 "context" "install_mode" "$DuiHookMode"
  WriteINIStr $R0 "context" "language" "$LANGUAGE"
  WriteINIStr $R0 "context" "product_name" "${PRODUCT_NAME}"
  WriteINIStr $R0 "context" "product_version" "${PRODUCT_VERSION}"
  !if "${UN}" == "un."
    WriteINIStr $R0 "context" "flow" "uninstall"
    ${If} $DuiHookInstDir != ""
      WriteINIStr $R0 "context" "install_dir" "$DuiHookInstDir"
    ${Else}
      WriteINIStr $R0 "context" "install_dir" "$INSTDIR"
    ${EndIf}
    WriteINIStr $R0 "context" "keep_config" "$KeepConfig"
    WriteINIStr $R0 "context" "uninstaller_original" "$INSTDIR\uninstall.exe"
    ${If} $DuiHookAgreed == ""
      StrCpy $DuiHookAgreed "unknown"
    ${EndIf}
    WriteINIStr $R0 "context" "agreed" "$DuiHookAgreed"
  !else
    WriteINIStr $R0 "context" "flow" "install"
    WriteINIStr $R0 "context" "install_dir" "$INSTDIR"
    WriteINIStr $R0 "context" "agreed" "1"   ; every install hook point is after the agreement was accepted
  !endif
  ${If} $DuiHookShortcut == ""
    StrCpy $DuiHookShortcut "unknown"
  ${EndIf}
  ${If} $DuiHookAction == ""
    StrCpy $DuiHookAction "unknown"
  ${EndIf}
  WriteINIStr $R0 "context" "desktop_shortcut" "$DuiHookShortcut"
  WriteINIStr $R0 "context" "finish_action" "$DuiHookAction"
  !if "${UN}" != "un."
    WriteINIStr $R0 "context" "open_readme" "$DuiHookReadme"
    WriteINIStr $R0 "context" "open_website" "$DuiHookWebsite"
  !endif
  WriteINIStr $R0 "context" "work_dir" "$DuiHookWork"
  WriteINIStr $R0 "context" "hook_dir" "$DuiHookDir"
  WriteINIStr $R0 "context" "result_file" "$DuiHookResult"
  WriteINIStr $R0 "context" "log" "$DuiHookLog"
  FlushINI $R0
  ${GetTime} "" "L" $R0 $R1 $R2 $R3 $R4 $R5 $R6
  Push "#$DuiHookIndex $DuiHookName  $R4:$R5:$R6$\r$\n  command: $DuiHookCmd$\r$\n  work_dir: $DuiHookWork$\r$\n"
  Call ${UN}DuiHookLogWrite
  Pop $R6
  Pop $R5
  Pop $R4
  Pop $R3
  Pop $R2
  Pop $R1
  Pop $R0
FunctionEnd

; Is the exit code in the comma separated success list? Stack: value, list -> 1 | 0
Function ${UN}DuiHookInList
  Exch $R0   ; value
  Exch
  Exch $R1   ; list
  Push $R2
  Push $R3
  Push $R4
  Push $R5
  StrCpy $R2 0      ; position
  StrCpy $R3 ""     ; current item
  StrCpy $R4 0      ; found
  ${Do}
    StrCpy $R5 $R1 1 $R2
    ${If} $R5 == ""
    ${OrIf} $R5 == ","
      ${If} $R3 != ""
      ${AndIf} $R3 == $R0
        StrCpy $R4 1
      ${EndIf}
      StrCpy $R3 ""
      ${If} $R5 == ""
        ${Break}
      ${EndIf}
    ${ElseIf} $R5 != " "
      StrCpy $R3 "$R3$R5"
    ${EndIf}
    IntOp $R2 $R2 + 1
  ${Loop}
  StrCpy $R0 $R4
  Pop $R5
  Pop $R4
  Pop $R3
  Pop $R2
  Pop $R1
  Exch $R0
FunctionEnd

; Runs $DuiHookCmd and derives the default decision (FR-015, FR-016).
Function ${UN}DuiHookRunCmd
  Push $R0
  Push $R1
  HookRunner::Run "$DuiHookCmd" "$DuiHookWork" "$DuiHookTimeout" "$DuiHookCtx" "$DuiHookResult" "$DuiHookLog"
  Pop $DuiHookStatus
  Pop $DuiHookExit
  Pop $DuiHookOutput
  ClearErrors
  ReadINIStr $DuiHookMessage "$DuiHookResult" "result" "message"
  ReadINIStr $R0 "$DuiHookResult" "result" "action"
  StrCpy $DuiHookOutcome "ok"
  ${If} $DuiHookStatus != "ok"
    StrCpy $DuiHookOutcome "failed"
  ${Else}
    Push "$DuiHookOk"
    Push "$DuiHookExit"
    Call ${UN}DuiHookInList
    Pop $R1
    ${If} $R1 != "1"
      StrCpy $DuiHookOutcome "failed"
    ${EndIf}
  ${EndIf}
  ${If} $R0 == "abort"
    StrCpy $DuiHookOutcome "failed"
  ${EndIf}
  WriteINIStr "$DuiHookRun" "results" "$DuiHookName.status" "$DuiHookOutcome"
  WriteINIStr "$DuiHookRun" "results" "$DuiHookName.exit_code" "$DuiHookExit"
  HookRunner::MergeResult "$DuiHookResult" "$DuiHookRun" "$DuiHookName" "$DuiHookKeep"
  FlushINI "$DuiHookRun"
  ${If} $R0 == "abort"
    StrCpy $DuiHookDecision "abort"           ; the command asked for it: any policy (FR-016)
  ${ElseIf} $DuiHookOutcome == "failed"
    ${If} $DuiHookOnFail == "ignore"
      StrCpy $DuiHookDecision "continue"
    ${Else}
      StrCpy $DuiHookDecision "$DuiHookOnFail"
    ${EndIf}
  ${Else}
    StrCpy $DuiHookDecision "continue"
  ${EndIf}
  StrCpy $DuiHookDefault "$DuiHookDecision"
  Pop $R1
  Pop $R0
FunctionEnd

; After the handler: "ask" dialog, fallback message, log tail. Leaves continue | abort | retry.
Function ${UN}DuiHookResolve
  StrCpy $DuiHookChoice ""
  ${If} $DuiHookDecision == "ask"
    ${If} ${Silent}
      StrCpy $DuiHookDecision "abort"
    ${Else}
      Call ${UN}DuiHookFallbackMessage
      ${If} $DuiNativeUi == "1"
        MessageBox MB_YESNO|MB_ICONQUESTION "$DuiHookMessage" /SD IDNO IDYES dui_hook_ask_retry
        StrCpy $DuiHookChoice "abort"
        Goto dui_hook_ask_done
        dui_hook_ask_retry:
        StrCpy $DuiHookChoice "retry"
        dui_hook_ask_done:
      ${Else}
        DuiInstaller::HookDialog ask "$DuiHookMessage"
        Pop $DuiHookChoice
      ${EndIf}
      ${If} $DuiHookChoice == "retry"
        StrCpy $DuiHookDecision "retry"
      ${ElseIf} $DuiHookChoice == "skip"
        StrCpy $DuiHookDecision "continue"
      ${Else}
        StrCpy $DuiHookDecision "abort"
      ${EndIf}
    ${EndIf}
  ${EndIf}
  ${If} $DuiHookDecision != "continue"
  ${AndIf} $DuiHookDecision != "abort"
  ${AndIf} $DuiHookDecision != "retry"
    StrCpy $DuiHookDecision "abort"            ; unknown value from a handler: be safe
  ${EndIf}
  ${If} $DuiHookDecision == "abort"
    Call ${UN}DuiHookFallbackMessage
  ${EndIf}
  ${If} $DuiHookChoice != ""
    Push "  outcome: $DuiHookOutcome  decision: $DuiHookDefault -> $DuiHookDecision  (dialog: $DuiHookChoice)$\r$\n  message: $DuiHookMessage$\r$\n$\r$\n"
  ${Else}
    Push "  outcome: $DuiHookOutcome  decision: $DuiHookDefault -> $DuiHookDecision$\r$\n  message: $DuiHookMessage$\r$\n$\r$\n"
  ${EndIf}
  Call ${UN}DuiHookLogWrite
FunctionEnd

Function ${UN}DuiHookFallbackMessage
  ${If} $DuiHookMessage == ""
    StrCpy $DuiHookMessage "$(${UN}hook.err.generic)"
    ${If} $DuiHookStatus == "timeout"
      StrCpy $DuiHookMessage "$(${UN}hook.err.timeout)"
    ${Else}
      StrCpy $DuiHookMessage $DuiHookStatus 6
      ${If} $DuiHookMessage == "error:"
        StrCpy $DuiHookMessage "$(${UN}hook.err.start)"
      ${Else}
        StrCpy $DuiHookMessage "$(${UN}hook.err.generic)"
      ${EndIf}
    ${EndIf}
  ${EndIf}
FunctionEnd

!if "${UN}" == ""
; Install record for the uninstaller (data-model §5).
Function DuiHookWriteState
  Push $R0
  Push $R1
  Push $R2
  Push $R3
  Push $R4
  Push $R5
  Push $R6
  Push $R7
  StrCpy $R7 "$INSTDIR\dui-hooks-state.ini"
  Delete "$R7"
  CopyFiles /SILENT /FILESONLY "$DuiHookRun" "$R7"
  DeleteINISec "$R7" "results"
  WriteINIStr "$R7" "install" "install_dir" "$INSTDIR"
  ${If} $InstallScope == "machine"
    StrCpy $DuiHookMode "machine"
  ${Else}
    StrCpy $DuiHookMode "user"
  ${EndIf}
  WriteINIStr "$R7" "install" "install_mode" "$DuiHookMode"
  WriteINIStr "$R7" "install" "language" "$LANGUAGE"
  WriteINIStr "$R7" "install" "agreed" "1"
  WriteINIStr "$R7" "install" "desktop_shortcut" "$DuiHookShortcut"
  WriteINIStr "$R7" "install" "finish_action" "$DuiHookAction"
  WriteINIStr "$R7" "install" "product_version" "${PRODUCT_VERSION}"
  ${GetTime} "" "L" $R0 $R1 $R2 $R3 $R4 $R5 $R6
  WriteINIStr "$R7" "install" "installed_at" "$R2-$R1-$R0 $R4:$R5:$R6"
  FlushINI "$R7"
  Pop $R7
  Pop $R6
  Pop $R5
  Pop $R4
  Pop $R3
  Pop $R2
  Pop $R1
  Pop $R0
FunctionEnd
!endif

!endif
!macroend

!endif
