@echo off
rem Contract test (T013): writes what it received to the result file. Delayed expansion keeps & % ^ in values literal.
setlocal EnableDelayedExpansion
> "!DUI_HOOK_RESULT!" echo [result]
>> "!DUI_HOOK_RESULT!" echo install_dir=!DUI_HOOK_INSTALL_DIR!
>> "!DUI_HOOK_RESULT!" echo cwd=!CD!
>> "!DUI_HOOK_RESULT!" echo arg1=%~1
>> "!DUI_HOOK_RESULT!" echo context=!DUI_HOOK_CONTEXT!
for /f "delims=" %%L in ('whoami /groups ^| findstr /c:"Mandatory Label"') do >> "!DUI_HOOK_RESULT!" echo integrity=%%L
echo hello from echo-env
exit /b 0
