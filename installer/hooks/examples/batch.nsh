; Example 3 (docs/hooks.md): a batch file carried by the installer and the uninstaller (HOOK_FILES_DIR).
;   ./scripts/build.ps1 -Hooks installer/hooks/examples/batch.nsh
; The files of HOOK_FILES_DIR are extracted to $DuiHookDir by setup.exe AND by uninstall.exe, so they also work
; at hook points 1-2 (nothing installed yet) and 9-12 (product files already deleted).
!define HOOK_FILES_DIR "${__FILEDIR__}\bin"

; Hook point 9: product files are gone -> clean up what the product left in the user profile.
!define HOOK_un_after_delete_CMD    '"$SYSDIR\cmd.exe" /d /c ""$DuiHookDir\cleanup.bat""'
!define HOOK_un_after_delete_ONFAIL ask    ; let the user retry / skip / exit
!define HOOK_un_after_delete_STAGE  un.hook.stage.cleanup

; Stage text for the progress page (uninstaller strings need the un. prefix). LangStrings and handler functions go
; into this macro: installer.nsi expands it after the languages and the hook variables exist.
!macro DuiHookHandlers
  LangString un.hook.stage.cleanup ${LANG_SIMPCHINESE} "清理缓存"
  LangString un.hook.stage.cleanup ${LANG_ENGLISH} "Cleaning caches"
!macroend
