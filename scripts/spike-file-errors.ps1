<#
  Spike R8 (T011): prepares each write-failure scenario, runs installer/spike/file-errors.nsi
  non-silently, and records whether the error flag was set and whether NSIS showed a native dialog.
  Scenario (d) "disk full" needs an elevated shell (diskpart VHD) and is skipped otherwise.
#>
param([switch] $IncludeDiskFull)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Toolchain.psm1') -Force

Add-Type -Namespace Spike -Name Win -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
public delegate bool EnumProc(IntPtr h, IntPtr p);
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
[DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, System.Text.StringBuilder s, int n);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
[DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
public static System.Collections.Generic.List<IntPtr> Dialogs(uint pid) {
  var list = new System.Collections.Generic.List<IntPtr>();
  EnumWindows((h, p) => { uint wp; GetWindowThreadProcessId(h, out wp);
    var sb = new System.Text.StringBuilder(64); GetClassName(h, sb, 64);
    if (wp == pid && sb.ToString() == "#32770" && IsWindowVisible(h)) list.Add(h); return true; }, IntPtr.Zero);
  return list;
}
'@

$root = Get-RepoRoot
$work = Join-Path $env:TEMP 'dui-file-errors'
New-Item -ItemType Directory -Force $work | Out-Null
$payload = Join-Path $work 'payload-src.txt'
Set-Content -Path $payload -Value ('x' * 4096)
$exe = Join-Path $work 'file-errors.exe'
& (Get-MakeNsisExe) /V1 "/DOUTFILE=$exe" "/DPAYLOAD=$payload" (Join-Path $root 'installer\spike\file-errors.nsi')
if ($LASTEXITCODE) { throw 'makensis failed' }

function Invoke-Scenario([string] $name, [scriptblock] $setup, [scriptblock] $cleanup) {
    $target = Join-Path $work $name
    if (Test-Path $target) { & icacls $target /reset /T /Q | Out-Null; Get-ChildItem $target -Force | ForEach-Object { $_.Attributes = 'Normal' }; Remove-Item $target -Recurse -Force }
    New-Item -ItemType Directory -Path $target | Out-Null
    $state = & $setup $target
    $resultFile = "$exe.txt"
    if (Test-Path $resultFile) { Remove-Item $resultFile -Force }
    $p = Start-Process $exe -ArgumentList "/D=$target" -PassThru
    $dialog = $false
    $deadline = (Get-Date).AddSeconds(15)
    while (-not $p.HasExited -and (Get-Date) -lt $deadline) {
        $dlgs = [Spike.Win]::Dialogs([uint32]$p.Id)
        if ($dlgs.Count -gt 0) {
            $dialog = $true
            # WM_COMMAND IDABORT (3) closes NSIS's Abort/Retry/Ignore box.
            foreach ($d in $dlgs) { [void][Spike.Win]::SendMessage($d, 0x0111, [IntPtr]3, [IntPtr]::Zero) }
        }
        Start-Sleep -Milliseconds 200
    }
    if (-not $p.HasExited) { $p.Kill(); $status = 'timeout' } else { $status = "exit=$($p.ExitCode)" }
    $result = if (Test-Path $resultFile) { (Get-Content $resultFile) -join '' } else { 'result=(section aborted)' }
    & $cleanup $target $state
    [pscustomobject]@{ Scenario = $name; Result = $result; NativeDialog = $dialog; Process = $status }
}

$results = @()
$results += Invoke-Scenario 'a-locked' {
    param($t) Set-Content "$t\payload.txt" 'old'; [IO.File]::Open("$t\payload.txt", 'Open', 'ReadWrite', 'None')
} { param($t, $s) $s.Dispose() }
$results += Invoke-Scenario 'b-readonly' {
    param($t) Set-Content "$t\payload.txt" 'old'; (Get-Item "$t\payload.txt").Attributes = 'ReadOnly'; $null
} { param($t, $s) (Get-Item "$t\payload.txt").Attributes = 'Normal' }
$results += Invoke-Scenario 'c-dir-deny-write' {
    param($t) & icacls $t /deny "${env:USERNAME}:(W,AD)" /Q | Out-Null; $null
} { param($t, $s) & icacls $t /reset /Q | Out-Null }

if ($IncludeDiskFull) {
    throw 'Scenario d (disk full) requires an elevated shell with diskpart; run manually as documented in research R8.'
}
else {
    $results += [pscustomobject]@{ Scenario = 'd-disk-full'; Result = 'not run (needs elevation for a diskpart VHD)'; NativeDialog = $null; Process = '-' }
}
$results | Format-Table -AutoSize | Out-String -Width 200
