<#
.SYNOPSIS
  Fails when a plug-in DLL statically imports a Windows API that the oldest supported Windows 10 (1507, build
  10240) does not have. One such import stops the DLL from loading at all: NSIS then leaves the call's arguments
  on the stack ("无法加载安装界面： 2052"). Use GetProcAddress for these APIs (see ui/src/dpi/DpiController.cpp).
.EXAMPLE
  ./scripts/verify-imports.ps1 -Dll build/win32-release/ui/Release/DuiInstaller.dll
#>
param([Parameter(Mandatory)] [string[]] $Dll)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Toolchain.psm1') -Force

# Added after Windows 10 1507 (mostly 1607 / 1703 Per-Monitor-v2 APIs).
$newer = @{
    'USER32.dll' = @(
        'GetDpiForWindow', 'GetDpiForSystem', 'GetSystemDpiForProcess', 'GetSystemMetricsForDpi',
        'AdjustWindowRectExForDpi', 'SystemParametersInfoForDpi', 'EnableNonClientDpiScaling',
        'SetThreadDpiAwarenessContext', 'GetThreadDpiAwarenessContext', 'GetWindowDpiAwarenessContext',
        'GetAwarenessFromDpiAwarenessContext', 'AreDpiAwarenessContextsEqual', 'IsValidDpiAwarenessContext',
        'SetProcessDpiAwarenessContext', 'GetDpiFromDpiAwarenessContext', 'SetThreadDpiHostingBehavior',
        'LogicalToPhysicalPointForPerMonitorDPI', 'PhysicalToLogicalPointForPerMonitorDPI')
    'KERNEL32.dll' = @('SetThreadDescription', 'GetThreadDescription')
}

$vs = Get-VsInstall
$dumpbin = Join-Path $vs.Path "VC\Tools\MSVC\$($vs.Msvc)\bin\Hostx64\x86\dumpbin.exe"
if (-not (Test-Path $dumpbin)) { throw "dumpbin.exe not found: $dumpbin" }

$failed = $false
foreach ($path in $Dll) {
    $full = (Resolve-Path $path).Path
    $current = ''
    $bad = @()
    foreach ($line in & $dumpbin /nologo /imports $full) {
        if ($line -match '^\s{4}(\S+\.(dll|DLL))$') { $current = $Matches[1].ToUpper() -replace '\.DLL$', '.dll'; continue }
        if ($current -and $line -match '^\s+[0-9A-Fa-f]+\s+(\w+)$') {
            foreach ($k in $newer.Keys) {
                if ($k.ToUpper() -eq $current.ToUpper() -and $newer[$k] -contains $Matches[1]) { $bad += "$current!$($Matches[1])" }
            }
        }
    }
    if ($bad) {
        Write-Host "FAIL $([IO.Path]::GetFileName($full)) imports APIs missing on Windows 10 1507: $($bad -join ', ')" -ForegroundColor Red
        $failed = $true
    } else {
        Write-Host "OK  $([IO.Path]::GetFileName($full)): no imports newer than Windows 10 1507"
    }
}
if ($failed) { exit 1 }
exit 0
