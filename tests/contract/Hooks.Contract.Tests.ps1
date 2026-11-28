# Contract tests for the lifecycle hooks (specs/003-lifecycle-hooks):
#   HookRunner.dll 1.0.0 (contracts/hookrunner-contract.md)          - T013
#   DuiInstaller 1.2.0 SetBusy / HookDialog / finish_shown callback   - T018, T035
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Invoke-Nsi.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot '..\smoke\helpers\Uia.psm1') -Force
    $script:hrDir = (Get-PluginDir) -replace '\\ui\\', '\hookrunner\'
    if (-not (Test-Path (Join-Path $script:hrDir 'HookRunner.dll'))) { throw "HookRunner.dll not built in $script:hrDir" }
    $script:hooks = (Resolve-Path (Join-Path $PSScriptRoot '..\hooks')).Path
    $script:ps = "$env:SystemRoot\SysWOW64\WindowsPowerShell\v1.0\powershell.exe"
    $script:work = Join-Path ([IO.Path]::GetTempPath()) "hr 合同 $([guid]::NewGuid().ToString('N').Substring(0, 6))"
    [IO.Directory]::CreateDirectory($script:work) | Out-Null
    $script:built = Build-ContractNsi hookrunner -Defines "/DHR_DIR=$script:hrDir"

    function New-Utf16Ini([string] $Path, [string] $Text) {
        [IO.File]::WriteAllText($Path, $Text, [Text.Encoding]::Unicode)  # UTF-16LE with BOM
    }
    function Invoke-Runner([string] $Cmd, [int] $TimeoutMs = 30000, [hashtable] $Extra = @{}) {
        $ctx = Join-Path $script:work 'context.ini'
        New-Utf16Ini $ctx "[context]`r`nhook=after_extract`r`ninstall_dir=$script:installDir`r`n"
        $env = @{
            HR_CMD = $Cmd; HR_CWD = $script:work; HR_TIMEOUT = "$TimeoutMs"; HR_CTX = $ctx
            HR_RESULT = (Join-Path $script:work 'result.ini'); HR_LOG = (Join-Path $script:work 'hook.log')
        }
        foreach ($k in $Extra.Keys) { $env[$k] = $Extra[$k] }
        if (Test-Path $env.HR_LOG) { Remove-Item -LiteralPath $env.HR_LOG }
        Invoke-ContractNsi $script:built -Arguments '/S' -Environment $env -TimeoutSec 60
    }
    function Read-Ini([string] $Path) {
        $map = @{}; $section = ''
        foreach ($line in [IO.File]::ReadAllLines($Path)) {   # detects the BOM
            if ($line -match '^\[(.+)\]$') { $section = $Matches[1]; continue }
            $i = $line.IndexOf('=')
            if ($i -gt 0) { $map["$section.$($line.Substring(0, $i))"] = $line.Substring($i + 1) }
        }
        $map
    }
    $script:installDir = 'D:\测试 目录\A&B %PATH%^x\abcd'
}

AfterAll {
    if ($script:work -and [IO.Directory]::Exists($script:work)) { [IO.Directory]::Delete($script:work, $true) }
}

Describe 'HookRunner::Run' {
    It 'reports version 1.0.0, the exit code and stdout, and passes context / work dir / args verbatim' {
        $r = Invoke-Runner "cmd.exe /d /c `"`"$script:hooks\echo-env.cmd`" `"参数 一`"`""
        $r.version | Should -Be '1.0.0'
        $r.status | Should -Be 'ok'
        $r.exit | Should -Be '0'
        $r.stdout_head | Should -Be 'hello from echo-env'
        $r.own_env | Should -BeNullOrEmpty                     # the installer's environment is untouched
        $res = Read-Ini (Join-Path $script:work 'result.ini')
        [IO.File]::ReadAllBytes((Join-Path $script:work 'result.ini'))[0..1] | Should -Be @(0xFF, 0xFE)
        $res['result.install_dir'] | Should -Be $script:installDir
        $res['result.cwd'] | Should -Be $script:work
        $res['result.arg1'] | Should -Be '参数 一'
        $res['result.context'] | Should -Be (Join-Path $script:work 'context.ini')
        # FR-020: same integrity level as the installer (this test process launched it unelevated).
        $own = (whoami /groups | Select-String 'S-1-16-\d+').Matches[0].Value
        $res['result.integrity'] | Should -Match ([regex]::Escape($own))
    }

    It 'returns any exit code' {
        (Invoke-Runner "cmd.exe /d /c `"`"$script:hooks\exit-code.cmd`" 7`"").exit | Should -Be '7'
    }

    It 'ends the whole process tree on timeout' {
        $pidFile = Join-Path $script:work 'child.pid'
        $r = Invoke-Runner "`"$script:ps`" -NoProfile -ExecutionPolicy Bypass -File `"$script:hooks\spawn-tree.ps1`" `"$pidFile`"" -TimeoutMs 3000
        $r.status | Should -Be 'timeout'
        $r.exit | Should -BeNullOrEmpty
        $r._elapsedMs | Should -BeLessThan 9000
        $childPid = [int](Get-Content -LiteralPath $pidFile)
        Start-Sleep -Milliseconds 500
        Get-Process -Id $childPid -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
    }

    It 'drains 1 MB of output without blocking and caps the log at 64 KB per stream' {
        $r = Invoke-Runner "`"$script:ps`" -NoProfile -ExecutionPolicy Bypass -File `"$script:hooks\big-output.ps1`""
        $r.status | Should -Be 'ok'
        [int]$r.stdout_len | Should -Be 1000
        $log = [IO.File]::ReadAllText((Join-Path $script:work 'hook.log'))
        $log | Should -Match '\[stdout\] \d+ bytes \(truncated at 64 KB\)'
        $log | Should -Match '\[stderr\] \d+ bytes'
        (Get-Item (Join-Path $script:work 'hook.log')).Length | Should -BeLessThan 400KB
    }

    It 'reports a command that cannot start as error:<code>, with the reason in the log (US5)' {
        (Invoke-Runner "`"$script:work\no-such-program.exe`"").status | Should -Be 'error:2'
        $log = [IO.File]::ReadAllText((Join-Path $script:work 'hook.log'))
        $log | Should -Match 'status: error:2'
        $log | Should -Match '  error: \S+'
    }

    It 'normalises a UTF-8 result file and merges it into the run INI' {
        $run = Join-Path $script:work 'run.ini'
        New-Utf16Ini $run ''
        $r = Invoke-Runner "`"$script:ps`" -NoProfile -ExecutionPolicy Bypass -File `"$script:hooks\utf8-result.ps1`"" -Extra @{
            HR_MERGE_RUN = $run; HR_MERGE_HOOK = 'after_extract'; HR_MERGE_KEEP = 'other' }
        $r.status | Should -Be 'ok'
        [int]$r.stdout_len | Should -Be 4                    # "输出中文" decoded from UTF-8
        (Read-Ini (Join-Path $script:work 'result.ini'))['result.note'] | Should -Be '中文结果'
        $m = Read-Ini $run
        $m['results.after_extract.note'] | Should -Be '中文结果'
        $m['results.after_extract.other'] | Should -Be 'v'
        $m['kept.license_id'] | Should -Be 'XYZ-123'
        $m['kept.other'] | Should -Be 'v'
        $m.ContainsKey('results.after_extract.keep.license_id') | Should -BeFalse
    }
}

Describe 'DuiInstaller 1.2.0 hook support' {
    BeforeAll { $script:ui = Build-ContractNsi hook-ui -Defines "/DHR_DIR=$script:hrDir" }

    It 'HookDialog ask returns retry / skip / exit (Esc) and info returns ok' {
        $r = Invoke-ContractNsi $script:ui -Environment @{ DUI_AUTOMATION = '1'; HOOKUI_CASE = 'dialogs' } -Driver {
            param($p)
            $w = Get-InstallerWindowElement -Process $p
            Find-UiaElement $w '第一次询问' -TimeoutSec 10 | Out-Null
            Invoke-UiaElement (Find-UiaElement $w '重试(R)')
            Find-UiaElement $w '第二次询问' -TimeoutSec 10 | Out-Null
            Invoke-UiaElement (Find-UiaElement $w '跳过(S)')
            Find-UiaElement $w '第三次询问' -TimeoutSec 10 | Out-Null
            Find-UiaElement $w '退出(X)' | Should -Not -BeNullOrEmpty
            Invoke-UiaElement (Find-UiaElement $w '关闭对话框')        # same as Esc
            Find-UiaElement $w '提示信息' -TimeoutSec 10 | Out-Null
            Invoke-UiaElement (Find-UiaElement $w '确定(O)')
        }
        $r.ask1 | Should -Be 'retry'
        $r.ask2 | Should -Be 'skip'
        $r.ask3 | Should -Be 'exit'
        $r.info | Should -Be 'ok'
    }

    It 'calls finish_shown once the page is visible; the callback may re-enter the plug-in; busy defers closing' {
        $r = Invoke-ContractNsi $script:ui -TimeoutSec 60 -Environment @{ DUI_AUTOMATION = '1'; HOOKUI_CASE = 'finish' } -Driver {
            param($p)
            $w = Get-InstallerWindowElement -Process $p
            Find-UiaElement $w '回调中的对话框' -TimeoutSec 15 | Out-Null
            Invoke-UiaElement (Find-UiaElement $w '确定(O)')
            # The finish page was already shown when the callback ran; it is disabled while busy.
            Test-UiaEnabled (Find-UiaElement $w '完成安装(F)' -TimeoutSec 5) | Should -BeFalse
            Invoke-UiaElement (Find-UiaElement $w '关闭')                             # deferred
            Start-Sleep -Milliseconds 800
            $p.HasExited | Should -BeFalse
        }
        $r.shown | Should -Be '1'
        $r.cb_dialog | Should -Be 'ok'
        $r.cb_wait | Should -Be 'ok'
        $r.busy_done | Should -Be '1'
        # The deferred close was applied after SetBusy 0; the X still reports "close" (specs/011).
        # The X ignores the finish options (FR-003), so both flags come back unchecked.
        $r.action | Should -Be 'close'
        $r.readme | Should -Be '0'
        $r.website | Should -Be '0'
    }
}
