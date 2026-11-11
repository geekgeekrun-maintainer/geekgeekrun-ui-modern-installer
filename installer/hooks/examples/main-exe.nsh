; Example 1 (docs/hooks.md): the product's own command line does the work.
;   ./scripts/build.ps1 -Hooks installer/hooks/examples/main-exe.nsh
; abcd.exe --hook <context> <result> reads the context and writes a result (demo-app/main.cpp).

; Hook point 3: files are in place -> let the product initialise itself; failure rolls the install back.
!define HOOK_after_extract_CMD     '"$INSTDIR\abcd.exe" --hook "$DuiHookCtx" "$DuiHookResult"'
!define HOOK_after_extract_TIMEOUT 30000
; keep.first_run=1 written by abcd.exe is kept automatically (keep.* keys); it reaches the uninstall hooks.

; Hook point 8: before anything is deleted -> the product can still clean up after itself.
; Hook points 9-12 cannot use abcd.exe any more: it has been deleted by then.
!define HOOK_un_before_delete_CMD  '"$INSTDIR\abcd.exe" --hook "$DuiHookCtx" "$DuiHookResult"'
!define HOOK_un_before_delete_ONFAIL ignore   ; never block an uninstall because of this
