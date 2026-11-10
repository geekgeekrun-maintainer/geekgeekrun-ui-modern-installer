# Contract test harness (T032): compiles a minimal .nsi that drives DuiInstaller.dll exports, runs it
# (optionally with a UIA "driver" acting on the UI), and returns the key=value results the script wrote.
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot '..\..\..\scripts\Toolchain.psm1') -Force

$script:Root = Get-RepoRoot
$script:Work = Join-Path ([IO.Path]::GetTempPath()) 'dui-contract'

function Get-PluginDir {
    foreach ($cfg in 'Release', 'Debug') {
        $d = Join-Path $script:Root "build\win32-$($cfg.ToLower())\ui\$cfg"
        if (Test-Path (Join-Path $d 'DuiInstaller.dll')) { return $d }
    }
    throw 'DuiInstaller.dll not built: run scripts/build.ps1 first'
}

function Build-ContractNsi {
    param([Parameter(Mandatory)] [string] $Name, [string[]] $Defines = @(), [string] $Tag = '')
    New-Item -ItemType Directory -Force $script:Work | Out-Null
    $id = if ($Tag) { "$Name-$Tag" } else { $Name }
    $exe = Join-Path $script:Work "$id.exe"
    $result = Join-Path $script:Work "$id.txt"
    $nsi = Join-Path $PSScriptRoot "..\$Name.nsi"
    $all = @("/DPLUGIN_DIR=$(Get-PluginDir)", "/DOUTFILE=$exe", "/DRESULT=$result") + $Defines
    $out = & (Get-MakeNsisExe) /V1 /INPUTCHARSET UTF8 @all (Resolve-Path $nsi).Path 2>&1
    if ($LASTEXITCODE) { throw "makensis $Name failed:`n$out" }
    [pscustomobject]@{ Exe = $exe; Result = $result }
}

function Invoke-ContractNsi {
    <# Runs the compiled script; -Driver gets the Process and runs while the installer is alive. #>
    param([Parameter(Mandatory)] $Built, [string[]] $Arguments = @(), [scriptblock] $Driver,
          [int] $TimeoutSec = 30, [hashtable] $Environment = @{})
    if (Test-Path $Built.Result) { Remove-Item -LiteralPath $Built.Result -Force }
    $saved = @{}
    foreach ($k in $Environment.Keys) { $saved[$k] = [Environment]::GetEnvironmentVariable($k); [Environment]::SetEnvironmentVariable($k, $Environment[$k]) }
    try {
        $psi = @{ FilePath = $Built.Exe; PassThru = $true }
        if ($Arguments.Count) { $psi.ArgumentList = $Arguments }
        $p = Start-Process @psi
    } finally {
        foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) }
    }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try {
        if ($Driver) { & $Driver $p }
        if (-not $p.WaitForExit($TimeoutSec * 1000)) { $p.Kill(); throw "Timed out after $TimeoutSec s" }
    } catch {
        if (-not $p.HasExited) { $p.Kill() }
        throw
    }
    $values = [ordered]@{ '_elapsedMs' = $sw.ElapsedMilliseconds; '_exitCode' = $p.ExitCode }
    if (Test-Path $Built.Result) {
        foreach ($line in Get-Content -LiteralPath $Built.Result -Encoding utf8) {
            $i = $line.IndexOf('=')
            if ($i -gt 0) { $values[$line.Substring(0, $i)] = $line.Substring($i + 1) }
        }
    }
    $values
}

Export-ModuleMember -Function Get-PluginDir, Build-ContractNsi, Invoke-ContractNsi
