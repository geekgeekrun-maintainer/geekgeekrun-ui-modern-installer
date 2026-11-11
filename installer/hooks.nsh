; Lifecycle hook configuration (specs/003-lifecycle-hooks, docs/hooks.md).
; Build with:  ./scripts/build.ps1 -Hooks installer/hooks.nsh
;
; Every hook point is off until HOOK_<name>_CMD is defined. Hook points:
;   install:   before_progress  before_extract  after_extract  after_registry  finish_shown  finish_closed
;   uninstall: un_before_progress  un_before_delete  un_after_delete  un_after_registry  un_done_shown  un_done_closed
;
; Per hook point (only _CMD is required):
;   !define HOOK_<name>_CMD      '<command line>'   ; may use $INSTDIR $SYSDIR $DuiHookCtx $DuiHookResult $DuiHookDir ...
;   !define HOOK_<name>_TIMEOUT  60000              ; ms; default 120000 in sections (2-4, 8-10), 15000 on pages
;   !define HOOK_<name>_OK       "0,3"              ; success exit codes; default "0"
;   !define HOOK_<name>_ONFAIL   abort              ; abort | ignore | ask; default abort in sections, ignore on pages
;   !define HOOK_<name>_STAGE    hook.stage.foo     ; LangString shown on the progress page; default hook.stage.default
;   !define HOOK_<name>_KEEP     "license_id"       ; result keys kept for later hooks and the uninstaller
;   !define HOOK_<name>_HANDLER  OnFoo              ; your own function (un. prefix for uninstall hook points)
; Global:
;   !define HOOK_FILES_DIR       "${__FILEDIR__}\hooks\bin"   ; helper files carried by setup and uninstaller -> $DuiHookDir
;
; Example (commented out):
; !define HOOK_after_extract_CMD     '"$INSTDIR\abcd.exe" --hook "$DuiHookCtx" "$DuiHookResult"'
; !define HOOK_un_before_delete_CMD  '"$INSTDIR\abcd.exe" --hook "$DuiHookCtx" "$DuiHookResult"'
