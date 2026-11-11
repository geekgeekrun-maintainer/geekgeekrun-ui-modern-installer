# Test hook command (installer/hooks/test-hooks.nsh): records what it received and behaves as told by
# environment variables, so smoke tests can drive every hook point (specs/003-lifecycle-hooks tasks T023).
#   ABCD_HOOK_FAIL=<name>[,<name>]   exit 1
#   ABCD_HOOK_FAIL_ONCE=<name>       exit 1 the first time only (marker in %TEMP%)
#   ABCD_HOOK_EXIT=<name>:<n>        exit n
#   ABCD_HOOK_SLEEP=<name>:<sec>     sleep first
#   ABCD_HOOK_RESULT=<name>:<k>=<v>[;<k>=<v>]   write these to the result file (UTF-8, no BOM)
#   ABCD_HOOK_ABORT=<name>:<message> result file action=abort + message
#   ABCD_HOOK_ABORT_ONCE=<name>:<message>  the same, the first time only (marker in %TEMP%)
#   ABCD_HOOK_BIG=<name>             1 MB to stdout, 64 KB to stderr
param([Parameter(Mandatory)] [string] $Name)
$ErrorActionPreference = 'Stop'

function Get-Spec([string] $var) {
    $v = [Environment]::GetEnvironmentVariable($var)
    if (-not $v) { return $null }
    $i = $v.IndexOf(':')
    if ($i -lt 0) { if (($v -split ',') -contains $Name) { return '' } else { return $null } }
    if ($v.Substring(0, $i) -ne $Name) { return $null }
    return $v.Substring($i + 1)
}

$ctx = [ordered]@{}
$section = ''
foreach ($line in [IO.File]::ReadAllLines($env:DUI_HOOK_CONTEXT, [Text.Encoding]::Unicode)) {
    if ($line -match '^\[(.+)\]$') { $section = $Matches[1]; continue }
    $i = $line.IndexOf('=')
    if ($i -gt 0) { $ctx["$section.$($line.Substring(0, $i))"] = $line.Substring($i + 1) }
}
$dir = $ctx['context.install_dir']
$entry = [ordered]@{
    hook            = $Name
    time            = (Get-Date).ToString('o')
    env_install_dir = $env:DUI_HOOK_INSTALL_DIR
    env_silent      = $env:DUI_HOOK_SILENT
    cwd             = (Get-Location).Path
    exe_exists      = [bool]($dir -and (Test-Path -LiteralPath (Join-Path $dir 'abcd.exe')))
    key_exists      = Test-Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\ABCD'
    context         = $ctx
}
$record = Join-Path $env:TEMP 'abcd-hooks-record.txt'
Add-Content -LiteralPath $record -Value ($entry | ConvertTo-Json -Compress -Depth 4) -Encoding utf8

$sleep = Get-Spec 'ABCD_HOOK_SLEEP'
if ($sleep) { Start-Sleep -Seconds ([int]$sleep) }

if ($null -ne (Get-Spec 'ABCD_HOOK_BIG')) {
    $line = 'x' * 1023
    for ($i = 0; $i -lt 1024; $i++) { [Console]::Out.WriteLine($line) }
    for ($i = 0; $i -lt 64; $i++) { [Console]::Error.WriteLine($line) }
}

$utf8 = New-Object Text.UTF8Encoding $false
$result = Get-Spec 'ABCD_HOOK_RESULT'
$abort = Get-Spec 'ABCD_HOOK_ABORT'
$abortOnce = Get-Spec 'ABCD_HOOK_ABORT_ONCE'
if ($abortOnce) {
    $marker = Join-Path $env:TEMP "abcd-hook-failed-once-abort-$Name.txt"
    if (-not (Test-Path $marker)) { Set-Content $marker 'x'; $abort = $abortOnce }
}
if ($result -or $abort) {
    $text = "[result]`r`n"
    if ($result) { foreach ($kv in $result -split ';') { $text += "$kv`r`n" } }
    if ($abort) { $text += "action=abort`r`nmessage=$abort`r`n" }
    [IO.File]::WriteAllText($env:DUI_HOOK_RESULT, $text, $utf8)
}

if ($null -ne (Get-Spec 'ABCD_HOOK_FAIL')) { exit 1 }
if ($null -ne (Get-Spec 'ABCD_HOOK_FAIL_ONCE')) {
    $marker = Join-Path $env:TEMP "abcd-hook-failed-once-$Name.txt"
    if (-not (Test-Path $marker)) { Set-Content $marker 'x'; exit 1 }
}
$code = Get-Spec 'ABCD_HOOK_EXIT'
if ($code) { exit ([int]$code) }
exit 0
