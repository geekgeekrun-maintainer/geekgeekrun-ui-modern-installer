; Pre-UI system requirement checks (specs/005-preflight-checks). Called from .onGUIInit (UI) or .onInit (silent),
; before the lifecycle hooks and before DuiInstaller.dll is loaded:
;   - Windows 10 1507 (build 10240) or later
;   - an x86_64 (AMD64) processor, or an ARM64 one whose Windows runs x64 programs (x64 emulation: Windows 11 on ARM);
;     x86 machines and ARM64 without x64 emulation (Windows 10 on ARM) are refused
;   - at least 1 GB of physical memory
; Every unmet requirement is listed in one native message box (also its detected value); the installer then quits
; with exit code 3. Silent installs (/S) skip the box and only exit with code 3.
; Test builds (TEST_HOOKS) can fake the detected values: ABCD_FAKE_WINVER=<major.minor.build>,
; ABCD_FAKE_CPU=x86|x64|arm64|arm64-x64emu, ABCD_FAKE_RAM_MB=<n> (tests/smoke/Preflight.Tests.ps1).
!ifndef PREFLIGHT_NSH
!define PREFLIGHT_NSH

!include LogicLib.nsh
!include WinVer.nsh
!include x64.nsh
!include WordFunc.nsh

!define PREFLIGHT_MIN_RAM_MB 1024
!define PREFLIGHT_EXIT_CODE 3
Var DuiPreflightReason

; Installed physical memory in MB -> $0 (GetPhysicallyInstalledSystemMemory: what the machine has, not what Windows
; can use; falls back to GlobalMemoryStatusEx's total).
Function DuiPreflightRamMB
  Push $1
  Push $2
  System::Call 'kernel32::GetPhysicallyInstalledSystemMemory(*l .r1) i .r2'
  ${If} $2 <> 0
    System::Int64Op $1 / 1024   ; KB -> MB
    Pop $0
  ${Else}
    ; MEMORYSTATUSEX: dwLength, dwMemoryLoad, ullTotalPhys, ... (64 bytes)
    System::Call '*(i 64, i 0, l 0, l 0, l 0, l 0, l 0, l 0, l 0) p .r2'
    System::Call 'kernel32::GlobalMemoryStatusEx(p r2) i .r1'
    System::Call '*$2(i, i, l .r1)'
    System::Free $2
    System::Int64Op $1 / 1048576   ; bytes -> MB
    Pop $0
  ${EndIf}
  Pop $2
  Pop $1
FunctionEnd

Function DuiPreflight
  Push $0
  Push $1
  Push $2
  Push $3
  Push $4
  StrCpy $DuiPreflightReason ""
  StrCpy $4 ""   ; collected problems

  ; --- operating system
  ${WinVerGetMajor} $1
  ${WinVerGetMinor} $2
  ${WinVerGetBuild} $3
  !ifdef TEST_HOOKS
    ReadEnvStr $0 ABCD_FAKE_WINVER
    ${If} $0 != ""
      ${WordFind} "$0" "." "+1" $1
      ${WordFind} "$0" "." "+2" $2
      ${WordFind} "$0" "." "+3" $3
    ${EndIf}
  !endif
  ; Windows 10 1507 = 10.0.10240 (Windows 11 also reports major version 10).
  ${If} $1 < 10
  ${OrIf} $3 < 10240
    StrCpy $4 "$4$\r$\n- $(preflight.os) $1.$2 ($3)"
    StrCpy $DuiPreflightReason "preflight_os"
  ${EndIf}

  ; --- processor: x64, or ARM64 that can run x64 programs
  ${If} ${IsNativeAMD64}
    StrCpy $0 "x64"
  ${ElseIf} ${IsNativeARM64}
    StrCpy $0 "arm64"
    ; IsWow64GuestMachineSupported(IMAGE_FILE_MACHINE_AMD64): Windows 10 1709+; System::Call resolves it at run time,
    ; so on older systems the call just fails ($2 stays 0 = no x64 emulation) instead of breaking the installer.
    StrCpy $2 0
    System::Call 'kernel32::IsWow64GuestMachineSupported(i 0x8664, *i .r2) i .r1'
    ${If} $1 == 0
    ${AndIf} $2 <> 0
      StrCpy $0 "arm64-x64emu"
    ${EndIf}
  ${Else}
    StrCpy $0 "x86"
  ${EndIf}
  !ifdef TEST_HOOKS
    ReadEnvStr $1 ABCD_FAKE_CPU
    ${If} $1 != ""
      StrCpy $0 $1
    ${EndIf}
  !endif
  ${If} $0 == "x86"
    StrCpy $4 "$4$\r$\n- $(preflight.cpu) x86"
    ${If} $DuiPreflightReason == ""
      StrCpy $DuiPreflightReason "preflight_cpu"
    ${Else}
      StrCpy $DuiPreflightReason "$DuiPreflightReason+preflight_cpu"
    ${EndIf}
  ${ElseIf} $0 == "arm64"
    StrCpy $4 "$4$\r$\n- $(preflight.cpu) $(preflight.cpu.arm64)"
    ${If} $DuiPreflightReason == ""
      StrCpy $DuiPreflightReason "preflight_cpu"
    ${Else}
      StrCpy $DuiPreflightReason "$DuiPreflightReason+preflight_cpu"
    ${EndIf}
  ${EndIf}

  ; --- memory
  Call DuiPreflightRamMB
  !ifdef TEST_HOOKS
    ReadEnvStr $1 ABCD_FAKE_RAM_MB
    ${If} $1 != ""
      StrCpy $0 $1
    ${EndIf}
  !endif
  ${If} $0 < ${PREFLIGHT_MIN_RAM_MB}
    StrCpy $4 "$4$\r$\n- $(preflight.ram) $0 MB"
    ${If} $DuiPreflightReason == ""
      StrCpy $DuiPreflightReason "preflight_ram"
    ${Else}
      StrCpy $DuiPreflightReason "$DuiPreflightReason+preflight_ram"
    ${EndIf}
  ${EndIf}

  ${If} $4 != ""
    MessageBox MB_OK|MB_ICONSTOP "$(preflight.title)$\r$\n$4" /SD IDOK
    SetErrorLevel ${PREFLIGHT_EXIT_CODE}
    !ifndef BASELINE
    !ifdef GTAG_MEASUREMENT_ID
      Call DuiAnalyticsPreflightFailed
    !endif
    !endif
    Quit
  ${EndIf}
  Pop $4
  Pop $3
  Pop $2
  Pop $1
  Pop $0
FunctionEnd

!endif
