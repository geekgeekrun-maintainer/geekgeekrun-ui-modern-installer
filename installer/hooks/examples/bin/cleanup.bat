@echo off
rem Example hook (installer/hooks/examples/batch.nsh): removes the product cache from the user profile.
rem Read installer values from DUI_HOOK_* variables with delayed expansion (!VAR!), so characters such as
rem ^& % ^^ in a path stay literal. Write a result with key=value lines to "!DUI_HOOK_RESULT!".
setlocal EnableDelayedExpansion
set "CACHE=!LOCALAPPDATA!\!DUI_HOOK_PRODUCT_NAME!\cache"
if exist "!CACHE!" rd /s /q "!CACHE!"
if exist "!CACHE!" (
  > "!DUI_HOOK_RESULT!" echo [result]
  >> "!DUI_HOOK_RESULT!" echo message=Could not remove !CACHE!
  exit /b 1
)
echo removed "!CACHE!"
exit /b 0
