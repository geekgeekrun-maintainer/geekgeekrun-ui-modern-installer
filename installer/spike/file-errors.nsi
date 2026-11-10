; Spike R8 (T011): which File write failures only set the error flag under SetOverwrite try,
; and which ones show NSIS's native Abort/Retry/Ignore dialog?
; Build: makensis /DOUTFILE=<out.exe> /DPAYLOAD=<file> file-errors.nsi
; Run:   out.exe /D=<target dir>   (non-silent, so a native dialog would actually appear)
Unicode true
Target x86-unicode
RequestExecutionLevel user
OutFile "${OUTFILE}"
InstallDir "$TEMP\dui-file-errors"
AutoCloseWindow true
ShowInstDetails nevershow
Page instfiles

Section
  SetOutPath "$INSTDIR"
  ClearErrors
  SetOverwrite try
  File "/oname=payload.txt" "${PAYLOAD}"
  StrCpy $0 "noerror"
  IfErrors 0 +2
    StrCpy $0 "errorflag"
  FileOpen $1 "$EXEPATH.txt" w
  FileWrite $1 "result=$0$\r$\n"
  FileClose $1
SectionEnd
