; Example 2 (docs/hooks.md): a program that ships with Windows (reg.exe).
;   ./scripts/build.ps1 -Hooks installer/hooks/examples/system-exe.nsh
; $INSTDIR may appear in the command line (quoted: Windows paths cannot contain double quotes); anything the
; user typed besides the path belongs in the context file / DUI_HOOK_* variables, not in the command line.

; Hook point 4: registry written -> add one more value for the product.
!define HOOK_after_registry_CMD    '"$SYSDIR\reg.exe" add "HKCU\Software\${PRODUCT_NAME}" /v InstallDir /t REG_SZ /d "$INSTDIR" /f'

; Hook point 10: the uninstall entry is gone -> remove our value too. A missing key is not a reason to stop.
!define HOOK_un_after_registry_CMD '"$SYSDIR\reg.exe" delete "HKCU\Software\${PRODUCT_NAME}" /f'
!define HOOK_un_after_registry_ONFAIL ignore
