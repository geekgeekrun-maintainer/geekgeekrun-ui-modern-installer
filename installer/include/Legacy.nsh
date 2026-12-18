; Legacy version detection and silent removal (specs/006-legacy-upgrade-cleanup).
;
; Two independent dimensions, both covered:
;   source : "early" (the electron-builder package) and "self" (our own previous version)
;   range  : HKLM (machine) and HKCU (user)
;
; Detection is READ ONLY (FR-011): it only reads registry values. Every destructive step lives in
; DuiLegacyCleanup, which installer.nsi calls from the Install section after the user said yes.
;
; Cleanup never aborts the install and never shows a box (FR-040/041): each outcome is appended to
; $LegacyLog as a "; legacy ..." comment line, which is written to dui-install.log and ignored by the
; uninstaller (it only understands F| and D| lines).
!ifndef LEGACY_NSH
!define LEGACY_NSH

!include LogicLib.nsh
!include FileFunc.nsh

; The previous package this installer upgrades. All three come from the product config
; (scripts/build.ps1 emits LEGACY_* from its "legacy" block); only a product that replaces a
; specific electron-builder package needs to name them. Empty means "no separate previous
; package": the product's own key (PRODUCT_GUID) is still scanned, and the executable name
; falls back to this product's.
!ifndef LEGACY_UNINST_KEY
  !define LEGACY_UNINST_KEY ""
!endif
!ifndef LEGACY_EXE
  !define LEGACY_EXE "${PRODUCT_EXE}"
!endif
!ifndef LEGACY_OLD_UNINSTALLER
  !define LEGACY_OLD_UNINSTALLER ""
!endif
; FR-027: one legacy cleanup must never block the install for longer than this.
!ifndef LEGACY_WAIT_MS
  !define LEGACY_WAIT_MS 60000
!endif

Var LegacyFound        ; "1" when at least one legacy install was detected
Var LegacyCount        ; how many were detected (drives the "(n/m)" stage text)
Var LegacyScope        ; "machine" | "user" | "" - range of the deciding record
Var LegacyDir          ; install dir of the deciding record
Var LegacyKeys         ; records as "source|hive|uninstallKey;" (one per detected install)
Var LegacyLog          ; "; legacy ..." comment lines collected for dui-install.log
Var DetectTiming       ; "0" unless ABCD_DETECT_TIMING is set (T021 / SC-004 measurement)
Var LegacyProductKey   ; companion key (Software\<GUID>) electron-builder writes
Var LegacyTempExe      ; %TEMP% copy of a legacy uninstaller, deleted on every exit path

; Stage text for the cleanup. Same plugin boundary rule as the rest of the script.
!macro _DuiLegacyStage TEXT
  !ifndef BASELINE
    ${IfNot} ${Silent}
      ${If} $DuiNativeUi != "1"
        DuiInstaller::SetStage "${TEXT}"
      ${EndIf}
    ${EndIf}
  !endif
  DetailPrint "${TEXT}"
!macroend
!define DuiLegacyStage "!insertmacro _DuiLegacyStage"


; Registry commands need a literal root key, so hive strings are dispatched here.
; In: $2 = "HKLM" | "HKCU", $R0 = key path, $R3 = value name. Out: $R4.
Function DuiLegacyReadStr
  ${If} $2 == "HKLM"
    ReadRegStr $R4 HKLM "$R0" "$R3"
  ${Else}
    ReadRegStr $R4 HKCU "$R0" "$R3"
  ${EndIf}
FunctionEnd

; In: $2 = "HKLM" | "HKCU", $R0 = key path.
Function DuiLegacyDelKey
  ${If} $2 == "HKLM"
    DeleteRegKey HKLM "$R0"
  ${Else}
    DeleteRegKey HKCU "$R0"
  ${EndIf}
FunctionEnd

; The electron-builder package writes InstallLocation only to its companion key (Software\<GUID>), not
; to the uninstall entry, so reading the entry alone misses every install that did not use the default
; directory. In: $2 = hive, $R0 = uninstall key. Out: $R4 = directory ("" when unknown).
Function DuiLegacyReadInstallDir
  Push $R0
  Push $R3
  StrCpy $R3 "InstallLocation"
  Call DuiLegacyReadStr              ; -> $R4
  ${If} $R4 == ""
  ${AndIf} $LegacyProductKey != ""
    StrCpy $R0 "$LegacyProductKey"
    Call DuiLegacyReadStr            ; -> $R4
  ${EndIf}
  Pop $R3
  Pop $R0
FunctionEnd

; Splits a value like  "C:\Path\un.exe" /S  ->  C:\Path\un.exe  (in/out: $0)
Function DuiLegacyUnquote
  Push $1
  Push $2
  StrCpy $1 0
  StrCpy $2 $0 1
  ${If} $2 == '$\"'
    StrCpy $0 $0 "" 1          ; drop the opening quote
    ${Do}
      StrCpy $2 $0 1 $1
      ${If} $2 == ""
      ${OrIf} $2 == '$\"'
        ${Break}
      ${EndIf}
      IntOp $1 $1 + 1
    ${Loop}
    StrCpy $0 $0 $1            ; keep everything before the closing quote
  ${Else}
    ${Do}
      StrCpy $2 $0 1 $1        ; unquoted: drop a trailing argument list
      ${If} $2 == ""
        ${Break}
      ${EndIf}
      ${If} $2 == " "
      ${OrIf} $2 == "$\t"
        StrCpy $0 $0 $1
        ${Break}
      ${EndIf}
      IntOp $1 $1 + 1
    ${Loop}
  ${EndIf}
  Pop $2
  Pop $1
FunctionEnd

; DuiLegacyDetect: read-only scan. Sets $LegacyFound / $LegacyCount / $LegacyScope / $LegacyDir /
; $LegacyKeys. Never fails the install: an unreadable key is treated as "no legacy version" (FR-013).
Function DuiLegacyDetect
  Push $R0
  Push $R1
  Push $R2
  Push $R3
  Push $R4
  Push $R5

  ; SC-004: detection must stay under 100 ms on a clean machine. Measuring it needs a hook, since
  ; the number is invisible from outside - set ABCD_DETECT_TIMING to have the cost written to %TEMP%\${PRODUCT_DIR}-detect-ms.txt.
  Push $0
  Push $1
  StrCpy $DetectTiming "0"
  !ifdef TEST_HOOKS
    ReadEnvStr $0 ABCD_DETECT_TIMING
    ${If} $0 != ""
      System::Call 'kernel32::GetTickCount() i .r1'
      StrCpy $DetectTiming "$1"
    ${EndIf}
  !endif
  Pop $1
  Pop $0

  ; The records this product writes live in the 64-bit view (SetRegView 64, see the install and
  ; rollback paths). Without this, a 32-bit installer reads HKLM\Software\WOW6432Node and misses a
  ; machine-level copy of our own previous release entirely - HKCU\Software is not redirected, which
  ; is why only the HKCU half ever worked.
  SetRegView 64

  ; The companion key is where electron-builder records the install directory. Test builds point it at
  ; a scratch key; leaving it empty by default keeps them from ever touching a real one.
  !ifdef TEST_HOOKS
    ReadEnvStr $LegacyProductKey ABCD_LEGACY_PRODUCT_KEY
  !else
    !if "${LEGACY_UNINST_KEY}" != ""
      StrCpy $LegacyProductKey "Software\${LEGACY_UNINST_KEY}"
    !endif
  !endif

  StrCpy $LegacyFound "0"
  StrCpy $LegacyCount "0"
  StrCpy $LegacyScope ""
  StrCpy $LegacyDir ""
  StrCpy $LegacyKeys ""
  StrCpy $LegacyLog ""

  !ifdef TEST_HOOKS
    ; Tests must never touch the real uninstall keys: point the scan at scratch keys instead.
    ; Two hooks: FR-007 is the case where a machine install also finds a user-level copy, and that
    ; needs a machine-side record the test could never create in the real HKLM uninstall list.
    ReadEnvStr $R4 ABCD_LEGACY_UNINST_KEY_HKLM
    ReadEnvStr $R3 ABCD_LEGACY_UNINST_KEY
    ReadEnvStr $R5 ABCD_LEGACY_UNINST_KEY_2
  !else
    StrCpy $R4 ""
    StrCpy $R3 ""
    StrCpy $R5 ""
  !endif
  ${If} $R4 != ""
  ${OrIf} $R3 != ""
  ${OrIf} $R5 != ""
    ; Same order as production: the machine record comes first and decides the range (FR-006).
    ${If} $R4 != ""
      StrCpy $R0 "HKLM"
      StrCpy $R1 "machine"
      StrCpy $R2 "$R4"
      Call DuiLegacyRecord
    ${EndIf}
    ${If} $R3 != ""
      StrCpy $R0 "HKCU"
      StrCpy $R1 "user"
      StrCpy $R2 "$R3"
      Call DuiLegacyRecord
    ${EndIf}
    ; A second key in the same hive: production finds two there (the early package and ours), and a
    ; test needs two records to reach the "(n/m)" form of the stage text.
    ${If} $R5 != ""
      StrCpy $R0 "HKCU"
      StrCpy $R1 "user"
      StrCpy $R2 "$R5"
      Call DuiLegacyRecord
    ${EndIf}
  ${Else}
    ; Machine range first: when both exist, the machine record decides the scope (FR-006).
    StrCpy $R0 "HKLM"
    StrCpy $R1 "machine"
    Call DuiLegacyScanHive
    StrCpy $R0 "HKCU"
    StrCpy $R1 "user"
    Call DuiLegacyScanHive
  ${EndIf}

  ${If} $DetectTiming != "0"
    Push $0
    Push $1
    System::Call 'kernel32::GetTickCount() i .r1'
    IntOp $1 $1 - $DetectTiming
    FileOpen $0 "$TEMP\${PRODUCT_DIR}-detect-ms.txt" w
    FileWrite $0 "$1"
    FileClose $0
    Pop $1
    Pop $0
  ${EndIf}

  Pop $R5
  Pop $R4
  Pop $R3
  Pop $R2
  Pop $R1
  Pop $R0
FunctionEnd

; One hive. In: $R0 = HKLM|HKCU, $R1 = machine|user.
Function DuiLegacyScanHive
  !ifdef PRODUCT_GUID
    ; Our own entry is registered under the GUID as well, so the marker (not the key path) separates
    ; a modern install from the electron-builder one.
    StrCpy $R2 "Software\Microsoft\Windows\CurrentVersion\Uninstall\${PRODUCT_GUID}"
    Call DuiLegacyRecord
    !if "${LEGACY_UNINST_KEY}" != ""
      !if "${PRODUCT_GUID}" != "${LEGACY_UNINST_KEY}"
        StrCpy $R2 "Software\Microsoft\Windows\CurrentVersion\Uninstall\${LEGACY_UNINST_KEY}"
        Call DuiLegacyRecord
      !endif
    !endif
  !else
    ; One early-installer key and one of ours: a fixed pair, so there is no list to iterate.
    !if "${LEGACY_UNINST_KEY}" != ""
      StrCpy $R2 "Software\Microsoft\Windows\CurrentVersion\Uninstall\${LEGACY_UNINST_KEY}"
      Call DuiLegacyRecord
    !endif
    StrCpy $R2 "Software\Microsoft\Windows\CurrentVersion\Uninstall\${PRODUCT_NAME}"
    Call DuiLegacyRecord
  !endif
FunctionEnd

; In: $R0 = hive, $R1 = scope, $R2 = uninstall key path. Records it when the key is a real install.
Function DuiLegacyRecord
  Push $0
  Push $1
  Push $2
  Push $3

  ${If} $R0 == "HKLM"
    ReadRegStr $3 HKLM "$R2" "DisplayName"
  ${Else}
    ReadRegStr $3 HKCU "$R2" "DisplayName"
  ${EndIf}
  ${If} $3 != ""
    !ifdef PRODUCT_GUID
      ${If} $R2 == "Software\Microsoft\Windows\CurrentVersion\Uninstall\${PRODUCT_GUID}"
        ; Same key path for both packages when the GUID was reused: the marker written by this
        ; installer is the only reliable discriminator.
        ${If} $R0 == "HKLM"
          ReadRegStr $3 HKLM "$R2" "InstallSource"
        ${Else}
          ReadRegStr $3 HKCU "$R2" "InstallSource"
        ${EndIf}
        ${If} $3 == "dui"
          StrCpy $1 "self"
        ${Else}
          StrCpy $1 "early"
        ${EndIf}
      ${Else}
        StrCpy $1 "early"
      ${EndIf}
    !else
      ${If} $R2 == "Software\Microsoft\Windows\CurrentVersion\Uninstall\${PRODUCT_NAME}"
        StrCpy $1 "self"
      ${Else}
        StrCpy $1 "early"
      ${EndIf}
    !endif
    StrCpy $LegacyKeys "$LegacyKeys$1|$R0|$R2;"
    IntOp $LegacyCount $LegacyCount + 1
    StrCpy $LegacyFound "1"
    ${If} $LegacyScope == ""
      StrCpy $LegacyScope "$R1"
      ; The electron-builder entry usually has no InstallLocation; the companion key does.
      Push $2
      Push $R0
      StrCpy $2 "$R0"        ; helper: hive
      StrCpy $R0 "$R2"       ; helper: key
      Call DuiLegacyReadInstallDir
      Pop $R0
      Pop $2
      ${If} $R4 != ""
        StrCpy $LegacyDir "$R4"
      ${EndIf}
    ${EndIf}
  ${EndIf}

  Pop $3
  Pop $2
  Pop $1
  Pop $0
FunctionEnd

; DuiLegacyCleanup: removes every detected legacy install. Appends one line per outcome to $LegacyLog.
; MUST NOT Abort, MUST NOT SetErrorLevel, MUST NOT MessageBox.
Function DuiLegacyCleanup
  Push $0
  Push $1
  Push $2
  Push $R0
  Push $R1

  ${If} $LegacyFound != "1"
    Goto done
  ${EndIf}

  ; Bounded by the record count: WordFind is not reliable as a loop condition on its own (an
  ; out-of-range index can return the last token instead of setting the error flag, which made this
  ; spin forever).
  StrCpy $R1 0
  ${Do}
    ${If} $R1 >= $LegacyCount
      ${Break}
    ${EndIf}
    IntOp $R1 $R1 + 1
    ${WordFind} "$LegacyKeys" ";" "+$R1" $0
    ${If} $0 == ""
      ${Break}
    ${EndIf}
    ${WordFind} "$0" "|" "+1" $1      ; source
    ${WordFind} "$0" "|" "+2" $2      ; hive
    ${WordFind} "$0" "|" "+3" $R0     ; uninstall key
    ${If} $LegacyCount > 1
      ${DuiLegacyStage} "$(stage.legacy) ($R1/$LegacyCount)"
    ${EndIf}
    Call DuiLegacyCleanOne
  ${Loop}

done:
  Pop $R1
  Pop $R0
  Pop $2
  Pop $1
  Pop $0
FunctionEnd

; In: $1 = source, $2 = hive, $R0 = uninstall key path.
Function DuiLegacyCleanOne
  Push $0
  Push $3
  Push $4
  Push $5
  Push $R1
  Push $R2
  Push $R3
  Push $R4
  Push $R5

  StrCpy $3 ""                        ; uninstaller path
  StrCpy $5 ""                        ; process image to terminate
  StrCpy $R5 ""                       ; install directory, read before the entry is deleted
  StrCpy $LegacyTempExe ""

  StrCpy $R3 "UninstallString"
  Call DuiLegacyReadStr               ; -> $R4
  StrCpy $3 "$R4"
  ${If} $3 == ""
    ; The record is there but nothing to run: drop it, that is not a failure (FR-042).
    Call DuiLegacyDelKey
    ${If} $1 == "early"
    ${AndIf} $LegacyProductKey != ""
      StrCpy $R0 "$LegacyProductKey"
      Call DuiLegacyDelKey
    ${EndIf}
    StrCpy $LegacyLog "$LegacyLog; legacy $1 $2 dead-key (no UninstallString)$\r$\n"
    Goto done
  ${EndIf}
  StrCpy $0 "$3"                      ; DuiLegacyUnquote works on $0
  Call DuiLegacyUnquote
  StrCpy $3 "$0"                      ; $3 = executable only, quotes and arguments gone

  ${IfNot} ${FileExists} "$3"
    Call DuiLegacyDelKey
    ${If} $1 == "early"
    ${AndIf} $LegacyProductKey != ""
      StrCpy $R0 "$LegacyProductKey"
      Call DuiLegacyDelKey
    ${EndIf}
    StrCpy $LegacyLog "$LegacyLog; legacy $1 $2 dead-key (uninstaller missing)$\r$\n"
    Goto done
  ${EndIf}

  ; Read the install directory while the entry still exists: the uninstaller removes it, and both
  ; _?= and the empty-directory cleanup need the value.
  Call DuiLegacyReadInstallDir        ; -> $R4
  StrCpy $R5 "$R4"

  ; --- stop the product so its files can be replaced (FR-024: never ask)
  ${If} $1 == "self"
    StrCpy $5 "${PRODUCT_EXE}"
  ${Else}
    StrCpy $5 "${LEGACY_EXE}"
  ${EndIf}
  ${If} $5 != ""
    ; Fire and forget: waiting on a task that may take seconds buys nothing here, and the silent
    ; uninstaller below fails predictably if the process is still holding its files.
    ; FR-024: ask it to close first, and force only what is still running. Both calls go through
    ; Exec (CreateProcess) - the shell is what puts blocking prompts in front of files, and this runs
    ; before anything could be answered in a silent upgrade.
    ; NSIS has no $USERNAME variable and does not expand %USERNAME%, so the name is read from the
    ; environment; a literal filter would match nothing and leave the product running.
    !ifndef BASELINE
      ${If} $R5 != ""
        DuiInstaller::StopProductAtPath "$R5\$5" close
        Sleep 1500
        DuiInstaller::StopProductAtPath "$R5\$5" force
        Sleep 700
      ${EndIf}
    !else
      ReadEnvStr $0 USERNAME
      StrCpy $R2 '"$SYSDIR\taskkill.exe" /IM "$5" /FI "USERNAME eq $0"'
      !insertmacro DuiTaskkillHidden
      Sleep 1500
      StrCpy $R2 '"$SYSDIR\taskkill.exe" /F /IM "$5" /FI "USERNAME eq $0"'
      !insertmacro DuiTaskkillHidden
      Sleep 700
    !endif
  ${EndIf}

  ; --- run it silently from a copy, so it can delete itself afterwards.
  ; A folder of our own rather than $PLUGINSDIR: asking NSIS for its plug-in directory extracts
  ; plug-ins into %TEMP% and pops a native "Error writing temporary file" box when that fails, and
  ; the cleanup runs before any plug-in is needed anyway.
  ; The name is unique per attempt. With a fixed one, a copy left by an earlier run is still on
  ; disk; if that copy is also still running it cannot be overwritten, the copy silently fails, the
  ; file exists anyway, and the stale binary is what runs next - which is how a hung fixture from an
  ; earlier test made a later upgrade wait out two 60 s caps.
  System::Call 'kernel32::GetTickCount() i .r4'
  StrCpy $R4 "$TEMP\${PRODUCT_DIR}-legacy\old-$4.exe"
  StrCpy $5 "$TEMP\${PRODUCT_DIR}-legacy"
  CreateDirectory "$5"
  ClearErrors
  CopyFiles /SILENT "$3" "$R4"
  ; Decide by what is on disk, not by the error flag: a false negative here means running the
  ; original in place, which is not what the rest of this function expects.
  ${If} ${FileExists} "$R4"
    StrCpy $3 "$R4"
    StrCpy $LegacyTempExe "$R4"
  ${EndIf}

  ; Windows asks "do you want to run this file?" for anything that still carries the zone marker it
  ; copied along with the file, and that prompt has nobody to answer it in a silent run - the
  ; install simply stops. Dropping the marker is what keeps this step unattended.
  Delete "$3:Zone.Identifier"

  Call DuiLegacyRun                    ; -> $R2 = ok | exit=<code> | open-failed

  ${If} $R2 != "ok"
    StrCpy $LegacyLog "$LegacyLog; legacy $1 $2 $R2$\r$\n"
    Goto done
  ${EndIf}

  ; A finished uninstaller is not proof: the entry has to be gone (data-model §4).
  StrCpy $R3 "DisplayName"
  Call DuiLegacyReadStr
  ${If} $R4 != ""
    StrCpy $LegacyLog "$LegacyLog; legacy $1 $2 still present$\r$\n"
    Goto done
  ${EndIf}
  ; The old uninstaller removes its own uninstall entry, but not the companion key or its own image.
  ${If} $1 == "early"
    ${If} $LegacyProductKey != ""
      StrCpy $R0 "$LegacyProductKey"
      Call DuiLegacyDelKey
    ${EndIf}
    !if "${LEGACY_OLD_UNINSTALLER}" != ""
      ${If} $R5 != ""
        Delete "$R5\${LEGACY_OLD_UNINSTALLER}"
      ${EndIf}
    !endif
  ${EndIf}

  ; FR-025: an old install directory that is now empty goes away; one still holding the user's files
  ; stays. RMDir without /r is exactly that rule - it only succeeds on an empty directory.
  ${If} $R5 != ""
    RMDir "$R5"
  ${EndIf}

  StrCpy $LegacyLog "$LegacyLog; legacy $1 $2 cleaned$\r$\n"

done:
  ; The copy is deleted on every path (the success path used to delete the DisplayName value, which
  ; $R4 held by then, and leaked the executable).
  ${If} $LegacyTempExe != ""
    Delete "$LegacyTempExe"
  ${EndIf}
  RMDir "$TEMP\${PRODUCT_DIR}-legacy"       ; only when empty; other attempts' copies may still be here
  Pop $R5
  Pop $R4
  Pop $R3
  Pop $R2
  Pop $R1
  Pop $5
  Pop $4
  Pop $3
  Pop $0
FunctionEnd

; Runs the copy with /S and waits for it, capped at LEGACY_WAIT_MS (FR-027): a hung legacy
; uninstaller must not block the install. ShellExecuteEx + WaitForSingleObject is used rather than
; ExecWait because ExecWait has no timeout, and rather than a poll loop because the exit code is
; worth having in the log.
; Only $0 / $3..$5 and $R1..$R3 are touched: $1 and $2 belong to the caller (source and hive), and
; writing a System::Call result into them used to scramble this record's log line. The caller keeps
; $3 on its own stack and does not read it again after this returns.
; In: $1 = source, $2 = hive, $3 = executable, $R5 = install directory ("" when unknown).
; Out: $R1 = exit code, $R2 = ok | exit=<n> | timeout | open-failed.
Function DuiLegacyRun
  Push $0
  Push $4
  Push $5

  StrCpy $4 "$3"                        ; the executable
  StrCpy $R1 -1
  StrCpy $R2 "open-failed"

  ; Same arguments electron-builder uses for its own upgrade: the scope switch picks the registry
  ; hive, --updated keeps the old uninstaller from treating this as a fresh install, and our own
  ; uninstaller keeps the data by default (FR-022).
  ${If} $1 == "early"
    ${If} $2 == "HKLM"
      StrCpy $5 "/S /KEEP_APP_DATA /allusers --updated"
    ${Else}
      StrCpy $5 "/S /KEEP_APP_DATA /currentuser --updated"
    ${EndIf}
  ${Else}
    StrCpy $5 "/S"
  ${EndIf}
  ; A %TEMP% copy has no installed location of its own: without _?= the old uninstaller falls back to
  ; its compile-time directory and removes the wrong place.
  ${If} $R5 != ""
    StrCpy $5 "$5 _?=$R5"
  ${EndIf}

  ; CreateProcess, never ShellExecute. The shell hands the file to the attachment manager, which puts
  ; a "do you want to run this file?" prompt in front of anything still carrying the zone marker; in
  ; a silent run nobody answers it, so the install stops until the cap expires and the whole upgrade
  ; looks hung. CreateProcess starts the image directly and shows nothing.
  ; STARTUPINFO is 68 bytes on x86 (cbSize first); PROCESS_INFORMATION is 16 (hProcess, hThread, ids).
  System::Alloc 68
  Pop $0
  System::Call '*$0(i 68)'
  System::Alloc 16
  Pop $3                              ; PROCESS_INFORMATION; p r3 is $3, not $R3
  StrCpy $5 '"$4" $5'                 ; command line: quoted image, then the silent switch
  ClearErrors
  ; CREATE_NO_WINDOW (134217728): no console window for a console-shaped uninstaller.
  System::Call 'kernel32::CreateProcessW(w r4, w r5, i 0, i 0, i 0, i 134217728, i 0, p 0, p r0, p r3) i .R3'
  ${If} $R3 != 0
    System::Call '*$3(p .r4, p .r5)'                ; hProcess, hThread
    System::Free $3
    System::Call 'kernel32::CloseHandle(p r5)'      ; the thread handle is of no use
    System::Call 'kernel32::WaitForSingleObject(p r4, i ${LEGACY_WAIT_MS}) i .R3'
    ${If} $R3 == 258
      StrCpy $R2 "timeout"
    ${Else}
      System::Call 'kernel32::GetExitCodeProcess(p r4, *i .R1) i .R3'
      ; 0 = success; 3010 / 1641 = success, reboot required.
      ${If} $R1 == 0
      ${OrIf} $R1 == 3010
      ${OrIf} $R1 == 1641
        StrCpy $R2 "ok"
      ${Else}
        StrCpy $R2 "exit=$R1"
      ${EndIf}
    ${EndIf}
    System::Call 'kernel32::CloseHandle(p r4)'
  ${Else}
    System::Free $3
  ${EndIf}
  System::Free $0

  Pop $5
  Pop $4
  Pop $0
FunctionEnd

!endif
