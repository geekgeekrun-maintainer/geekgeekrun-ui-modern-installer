<#
.SYNOPSIS
  Replaces RCDATA resource IDR_SKIN_ZIP (101) of a DuiInstaller.dll copy without recompiling.
  Used by the prebuilt packaging mode: the product agreement page changes per packaging, so the skin.zip
  must be rebuilt and injected into the precompiled plug-in.
#>
param(
    [Parameter(Mandatory)] [string] $Dll,
    [Parameter(Mandatory)] [string] $SkinZip
)
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Dll -PathType Leaf)) { throw "Plug-in DLL not found: $Dll" }
if (-not (Test-Path -LiteralPath $SkinZip -PathType Leaf)) { throw "skin.zip not found: $SkinZip" }

if (-not ('DuiResUpdate.Native' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace DuiResUpdate {
  public static class Native {
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern IntPtr BeginUpdateResourceW(string fileName, bool deleteExistingResources);
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool UpdateResourceW(IntPtr update, IntPtr type, IntPtr name, ushort language,
                                              byte[] data, uint size);
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool EndUpdateResourceW(IntPtr update, bool discard);
  }
}
'@
}

$dllPath = (Resolve-Path -LiteralPath $Dll).Path
$zipPath = (Resolve-Path -LiteralPath $SkinZip).Path
$bytes = [IO.File]::ReadAllBytes($zipPath)
$RT_RCDATA = [IntPtr]10
$IDR_SKIN_ZIP = [IntPtr]101
$LANG_NEUTRAL = [uint16]0

$handle = [DuiResUpdate.Native]::BeginUpdateResourceW($dllPath, $false)
if ($handle -eq [IntPtr]::Zero) {
    throw "BeginUpdateResource failed for ${dllPath}: Win32 error $([Runtime.InteropServices.Marshal]::GetLastWin32Error())"
}
$ok = $false
try {
    if (-not [DuiResUpdate.Native]::UpdateResourceW($handle, $RT_RCDATA, $IDR_SKIN_ZIP, $LANG_NEUTRAL, $bytes, [uint32]$bytes.Length)) {
        throw "UpdateResource failed for ${dllPath}: Win32 error $([Runtime.InteropServices.Marshal]::GetLastWin32Error())"
    }
    $ok = $true
} finally {
    $endArgs = if ($ok) { $false } else { $true }
    if (-not [DuiResUpdate.Native]::EndUpdateResourceW($handle, $endArgs)) {
        if ($ok) { throw "EndUpdateResource failed for ${dllPath}: Win32 error $([Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
    }
}
Write-Host "injected skin.zip ($($bytes.Length) bytes) into $([IO.Path]::GetFileName($dllPath))"
