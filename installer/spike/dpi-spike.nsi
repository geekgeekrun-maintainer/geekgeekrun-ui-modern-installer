; Spike R2 (T009): can !packhdr + mt.exe merge a PerMonitorV2 manifest into the NSIS exehead?
; Build: makensis /DMT_EXE=<mt.exe> /DOUTFILE=<out.exe> [/DBASELINE_TRUE] dpi-spike.nsi
; Run:   out.exe /S   -> writes <out.exe>.txt with the runtime DPI awareness.
Unicode true
Target x86-unicode
RequestExecutionLevel user
SilentInstall silent
OutFile "${OUTFILE}"

!ifdef BASELINE_TRUE
  ManifestDPIAware true
!else
  ManifestDPIAware notset
!endif
ManifestSupportedOS all

!packhdr "$%TEMP%\dpi-spike-exehead.tmp" 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "${__FILEDIR__}\..\tools\merge-manifest.ps1" -ExeHead "$%TEMP%\dpi-spike-exehead.tmp" -Mt "${MT_EXE}" -Manifest "${__FILEDIR__}\..\manifest\dpi.manifest" -Log "$%TEMP%\dui-spike\merge.log"'

Section
SectionEnd

Function .onInit
  ; DPI_AWARENESS: 0 unaware, 1 system, 2 per-monitor. PMv2 context handle is (DPI_AWARENESS_CONTEXT)-4.
  System::Call 'user32::GetThreadDpiAwarenessContext()p.r0'
  System::Call 'user32::GetAwarenessFromDpiAwarenessContext(pr0)i.r1'
  System::Call 'user32::AreDpiAwarenessContextsEqual(pr0, p -4)i.r2'
  FileOpen $3 "$EXEPATH.txt" w
  FileWrite $3 "awareness=$1$\r$\npmv2=$2$\r$\n"
  FileClose $3
FunctionEnd
