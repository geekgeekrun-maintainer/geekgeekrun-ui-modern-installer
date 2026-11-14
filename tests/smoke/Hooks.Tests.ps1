# specs/003-lifecycle-hooks: the 12 hook points through real installs and uninstalls (UI and silent).
# Uses dist/setup-hooks-withhooks.exe (scripts/build.ps1 -TestHooks
# -Hooks installer/hooks/test-hooks.nsh): every hook point runs tests/hooks/record-hook.ps1, which appends what
# it received to %TEMP%\abcd-hooks-record.txt and behaves as told by ABCD_HOOK_* environment variables.
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Smoke.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Uia.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Win32.psm1') -Force
    $script:installer = Get-TestInstaller -Hooks
    $script:all = @('before_progress', 'before_extract', 'after_extract', 'after_registry', 'finish_shown', 'finish_closed',
        'un_before_progress', 'un_before_delete', 'un_after_delete', 'un_after_registry', 'un_done_shown', 'un_done_closed')
    if (-not ('HookTest.Win' -as [type])) {
        Add-Type -Namespace HookTest -Name Win -MemberDefinition @'
[DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
'@
    }

    function script:Set-HookEnv([hashtable] $Vars) {
        foreach ($k in $Vars.Keys) { [Environment]::SetEnvironmentVariable($k, $Vars[$k]) }
    }
    function script:Clear-HookEnv {
        foreach ($k in 'ABCD_HOOK_FAIL', 'ABCD_HOOK_FAIL_ONCE', 'ABCD_HOOK_EXIT', 'ABCD_HOOK_SLEEP', 'ABCD_HOOK_RESULT',
            'ABCD_HOOK_ABORT', 'ABCD_HOOK_ABORT_ONCE', 'ABCD_HOOK_BIG', 'ABCD_HOOK_DECISION') {
            [Environment]::SetEnvironmentVariable($k, $null)
        }
    }
    function script:Hooks { @(Read-HookRecord | ForEach-Object hook) }
    function script:Rec([string] $Name) { @(Read-HookRecord | Where-Object hook -eq $Name) | Select-Object -Last 1 }

    function script:Install-Silent([string] $Target) {
        # A record left by an earlier case would make this an upgrade: the path and range would come
        # from the old install and the agreement would be skipped (specs/006 FR-006 / FR-023).
        Remove-Item (Get-UninstallKeyPath) -Recurse -Force -ErrorAction SilentlyContinue
        $p = Start-ProcessDirect -FilePath $script:installer -Arguments @('/S', "/D=$Target") -TimeoutMs 120000
        $p.ExitCode
    }
    # uninstall.exe copies itself to %TEMP% and continues as Un.exe: wait for that one and return its exit code.
    function script:Start-Un([string] $Target, [string[]] $Arguments = @()) {
        $since = (Get-Date).AddSeconds(-1)
        Start-ProcessDirect -FilePath (Join-Path $Target 'uninstall.exe') -Arguments $Arguments `
            -Environment @{ DUI_AUTOMATION = '1' } -PassThru | Out-Null
        $deadline = (Get-Date).AddSeconds(15)
        do {
            $un = Get-Process Un -ErrorAction SilentlyContinue | Where-Object { $_.StartTime -ge $since } | Select-Object -First 1
            if (-not $un) { Start-Sleep -Milliseconds 150 }
        } while (-not $un -and (Get-Date) -lt $deadline)
        if ($un) { [void]$un.Handle }   # keep a handle so ExitCode is readable after it exits
        $un
    }
    function script:Uninstall-Silent([string] $Target) {
        $un = Start-Un $Target @('/S')
        $un.WaitForExit(120000) | Out-Null
        Start-Sleep -Milliseconds 500
        $un.ExitCode
    }
    function script:Start-UiInstall([string] $Target, [switch] $NoShortcut) {
        Remove-Item (Get-UninstallKeyPath) -Recurse -Force -ErrorAction SilentlyContinue
        $p = Start-Installer $script:installer
        $w = Get-InstallerWindowElement -Process $p
        Set-UiaValue (Find-UiaElement $w '安装路径') $Target
        if ($NoShortcut) { Set-UiaToggle (Find-UiaElement $w '创建桌面快捷方式(D)') $false }
        Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
        Complete-Agreement $w
        [pscustomobject]@{ P = $p; W = $w }
    }
    function script:Finish-UiInstall($s, [switch] $NoOpen) {
        $finish = Find-UiaElement $s.W '完成安装(F)' -TimeoutSec 90
        Wait-Until { Test-UiaEnabled (Find-UiaElement $s.W '完成安装(F)') } -TimeoutSec 30 -Message 'finish page usable'
        if ($NoOpen) { Set-UiaToggle (Find-UiaElement $s.W '查看Readme (R)') $false }
        Invoke-UiaElement $finish
        $s.P.WaitForExit(60000) | Should -BeTrue
    }
    function script:Uninstall-Ui([string] $Target) {
        $un = Start-Un $Target
        $w = Get-InstallerWindowElement -Process $un
        Invoke-UiaElement (Find-UiaElement $w '开始卸载(U)')
        Wait-Until { Test-UiaEnabled (Find-UiaElement $w '下一步(N)') } -TimeoutSec 90 -Message '下一步 enabled'
        Invoke-UiaElement (Find-UiaElement $w '下一步(N)')
        $close = Find-UiaElement $w '关闭(C)' -TimeoutSec 10
        Wait-Until { Test-UiaEnabled (Find-UiaElement $w '关闭(C)') } -TimeoutSec 30 -Message 'done page usable'
        Invoke-UiaElement $close
        $un.WaitForExit(60000) | Should -BeTrue
        $un.ExitCode
    }
    function script:Measure-Responsive($Process, [int] $Seconds) {
        $h = Wait-InstallerWindow -Process $Process
        $slow = 0; $n = 0
        $sw = [Diagnostics.Stopwatch]::StartNew()
        while ($sw.Elapsed.TotalSeconds -lt $Seconds) {
            $t = [Diagnostics.Stopwatch]::StartNew(); $out = [IntPtr]::Zero
            $ok = [HookTest.Win]::SendMessageTimeout($h, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 1000, [ref]$out)
            $n++
            if ($ok -eq [IntPtr]::Zero -or $t.ElapsedMilliseconds -ge 100) { $slow++ }
            Start-Sleep -Milliseconds 500
        }
        [pscustomobject]@{ Samples = $n; Slow = $slow }
    }
    # A failed test must not leave its installer / uninstaller window running into the next test.
    function script:Stop-TestProcesses {
        Get-Process 'setup-hooks-withhooks', 'Un' -ErrorAction SilentlyContinue |
            Where-Object { $_.StartTime -ge $script:testStart } | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 300
    }
    function script:Get-HookPowerShell {
        @(Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" | Where-Object { $_.CommandLine -like '*record-hook.ps1*' })
    }
}

AfterAll { Clear-HookEnv }

Describe 'Install section hooks (US1)' {
    BeforeEach { $script:testStart = Get-Date; Clear-HookEnv; Clear-HookRecord; $script:target = New-TestTarget 'hk1' }
    AfterEach { Stop-TestProcesses; Clear-HookEnv; Remove-TestInstall $script:target }

    It 'runs hook points 2-4 in the progress page, with files / registry in the expected state' {
        $s = Start-UiInstall $script:target
        Finish-UiInstall $s
        $h = Hooks
        ($h | Where-Object { $_ -in 'before_extract', 'after_extract', 'after_registry' }) -join ',' | Should -Be 'before_extract,after_extract,after_registry'
        (Rec before_extract).exe_exists | Should -BeFalse
        (Rec after_extract).exe_exists | Should -BeTrue
        (Rec after_extract).key_exists | Should -BeFalse
        (Rec after_registry).key_exists | Should -BeTrue
    }

    It 'aborting at hook point <_> rolls everything back with exit code 2 (silent)' -ForEach @('before_extract', 'after_extract', 'after_registry') {
        Set-HookEnv @{ ABCD_HOOK_FAIL = $_ }
        Install-Silent $script:target | Should -Be 2
        Join-Path $script:target 'abcd.exe' | Should -Not -Exist
        Join-Path $script:target 'dui-hooks-state.ini' | Should -Not -Exist
        Test-UninstallKey | Should -BeFalse
        Get-StartMenuShortcut | Should -Not -Exist
    }

    It 'shows the failure, rolls back and exits with 2 when hook point 4 aborts in the UI' {
        Set-HookEnv @{ ABCD_HOOK_FAIL = 'after_registry' }
        $s = Start-UiInstall $script:target
        Find-UiaElement $s.W '附加的安装步骤未能完成。' -TimeoutSec 60 | Should -Not -BeNullOrEmpty
        Invoke-UiaElement (Find-UiaElement $s.W '确定(O)')
        $s.P.WaitForExit(30000) | Should -BeTrue
        $s.P.ExitCode | Should -Be 2
        Join-Path $script:target 'abcd.exe' | Should -Not -Exist
        Test-UninstallKey | Should -BeFalse
    }

    It 'ends a hook that exceeds its 5 s timeout, with its whole process tree' {
        Set-HookEnv @{ ABCD_HOOK_SLEEP = 'after_extract:60' }
        $sw = [Diagnostics.Stopwatch]::StartNew()
        Install-Silent $script:target | Should -Be 2
        $sw.Elapsed.TotalSeconds | Should -BeLessThan 30
        Start-Sleep -Milliseconds 500
        Get-HookPowerShell | Should -BeNullOrEmpty
        Get-Content (Get-HookLogPath setup) -Encoding Unicode -Raw | Should -Match 'status: timeout'
    }

    It 'keeps the window responsive and shows the stage text while a section hook runs' {
        Set-HookEnv @{ ABCD_HOOK_SLEEP = 'after_registry:10' }
        $s = Start-UiInstall $script:target
        Find-UiaElement $s.W '正在执行安装任务(*%)' -Like -TimeoutSec 60 | Should -Not -BeNullOrEmpty
        $m = Measure-Responsive $s.P 6
        $m.Slow | Should -BeLessOrEqual 1
        Finish-UiInstall $s
    }
}

Describe 'Uninstall section hooks (US2)' {
    BeforeEach {
        $script:testStart = Get-Date
        Clear-HookEnv; Clear-HookRecord
        $script:target = New-TestTarget 'hk2'
        Install-Silent $script:target | Should -Be 0
        Clear-HookRecord
    }
    AfterEach { Stop-TestProcesses; Clear-HookEnv; Remove-TestInstall $script:target }

    It 'runs hook points 8-10 with the install record in the context' {
        Uninstall-Ui $script:target | Should -Be 0
        (Rec un_before_delete).exe_exists | Should -BeTrue
        (Rec un_before_delete).key_exists | Should -BeTrue
        (Rec un_after_delete).exe_exists | Should -BeFalse
        (Rec un_after_delete).key_exists | Should -BeTrue
        (Rec un_after_registry).key_exists | Should -BeFalse
        $c = (Rec un_after_delete).context
        $c.'context.install_dir' | Should -Be $script:target
        $c.'context.install_mode' | Should -Be 'user'
        $c.'context.agreed' | Should -Be '1'
        $c.'context.finish_action' | Should -Be 'finish'      # recorded by the (silent) install
        Join-Path $script:target 'dui-hooks-state.ini' | Should -Not -Exist
    }

    It 'stops before deleting anything when hook point 8 aborts' {
        Set-HookEnv @{ ABCD_HOOK_FAIL = 'un_before_delete' }
        Uninstall-Silent $script:target | Should -Be 2
        Join-Path $script:target 'abcd.exe' | Should -Exist
        Test-UninstallKey | Should -BeTrue
        Get-StartMenuShortcut | Should -Exist
    }

    It 'stops after the files when hook point 9 aborts' {
        Set-HookEnv @{ ABCD_HOOK_FAIL = 'un_after_delete' }
        Uninstall-Silent $script:target | Should -Be 2
        Join-Path $script:target 'abcd.exe' | Should -Not -Exist
        Test-UninstallKey | Should -BeTrue
    }

    It 'stops after the registry when hook point 10 aborts; hook point 11 does not run' {
        Set-HookEnv @{ ABCD_HOOK_FAIL = 'un_after_registry' }
        Uninstall-Silent $script:target | Should -Be 2
        Join-Path $script:target 'abcd.exe' | Should -Not -Exist
        Test-UninstallKey | Should -BeFalse
        Hooks | Should -Not -Contain 'un_done_shown'
    }
}

Describe 'Page hooks (US3)' {
    BeforeEach { $script:testStart = Get-Date; Clear-HookEnv; Clear-HookRecord; $script:target = New-TestTarget 'hk3' }
    AfterEach { Stop-TestProcesses; Clear-HookEnv; Remove-TestInstall $script:target }

    It 'runs all 12 hook points once, in order, through the UI' {
        $s = Start-UiInstall $script:target -NoShortcut
        Finish-UiInstall $s -NoOpen
        Uninstall-Ui $script:target | Should -Be 0
        (Hooks) -join ',' | Should -Be ($script:all -join ',')
        $c = (Rec finish_closed).context
        $c.'context.finish_action' | Should -Be 'finish'
        $c.'context.desktop_shortcut' | Should -Be '0'
        $c.'context.open_readme' | Should -Be '0'
        $c.'context.open_website' | Should -Be '1'
        (Rec before_progress).context.'context.desktop_shortcut' | Should -Be '0'   # known from the welcome page on
        (Rec finish_shown).context.'context.finish_action' | Should -Be 'unknown'
        (Rec finish_shown).context.'context.open_readme' | Should -Be 'unknown'
        (Rec un_before_progress).context.'context.keep_config' | Should -Be '1'
        (Rec un_before_progress).context.'context.desktop_shortcut' | Should -Be '0'
    }

    It 'stays on the welcome page when hook point 1 asks to abort, and installs on the next try' {
        Set-HookEnv @{ ABCD_HOOK_ABORT_ONCE = 'before_progress:检测到冲突软件' }
        $s = Start-UiInstall $script:target
        Find-UiaElement $s.W '检测到冲突软件' -TimeoutSec 20 | Should -Not -BeNullOrEmpty
        Invoke-UiaElement (Find-UiaElement $s.W '确定(O)')
        $start = Find-UiaElement $s.W '开始安装(I)' -TimeoutSec 10
        Join-Path $script:target 'abcd.exe' | Should -Not -Exist
        Wait-Until { Test-UiaEnabled (Find-UiaElement $s.W '开始安装(I)') } -TimeoutSec 10 -Message 'welcome usable'
        Invoke-UiaElement $start
        Get-AgreementWindow $s.W -TimeoutSec 2 -Optional | Should -BeNullOrEmpty   # accepted once per run (004 FR-003)
        Finish-UiInstall $s
        $s.P.ExitCode | Should -Be 0
        @(Hooks | Where-Object { $_ -eq 'before_progress' }).Count | Should -Be 2
    }

    It 'keeps the window responsive and the page busy while hook point 1 runs' {
        Set-HookEnv @{ ABCD_HOOK_SLEEP = 'before_progress:10' }
        $s = Start-UiInstall $script:target
        Start-Sleep -Seconds 2
        Test-UiaEnabled (Find-UiaElement $s.W '开始安装(I)') | Should -BeFalse
        $m = Measure-Responsive $s.P 6
        $m.Slow | Should -BeLessOrEqual 1
        Finish-UiInstall $s
    }

    It 'runs hook point 6 only after hook point 5, even when the finish button is clicked meanwhile' {
        Set-HookEnv @{ ABCD_HOOK_SLEEP = 'finish_shown:6' }
        $s = Start-UiInstall $script:target
        $finish = Find-UiaElement $s.W '完成安装(F)' -TimeoutSec 90
        Wait-Until { (Hooks) -contains 'finish_shown' } -TimeoutSec 20 -Message 'finish_shown started'
        try { Invoke-UiaElement $finish } catch { }   # the page is busy (disabled): the click has no effect
        Start-Sleep -Seconds 1
        $s.P.HasExited | Should -BeFalse
        Finish-UiInstall $s
        $h = Hooks
        [array]::IndexOf($h, 'finish_closed') | Should -BeGreaterThan ([array]::IndexOf($h, 'finish_shown'))
    }

    It 'shows the message and exits with 3 when hook point 6 aborts after a successful install' {
        Set-HookEnv @{ ABCD_HOOK_ABORT = 'finish_closed:收尾失败' }
        $s = Start-UiInstall $script:target
        $finish = Find-UiaElement $s.W '完成安装(F)' -TimeoutSec 90
        Wait-Until { Test-UiaEnabled (Find-UiaElement $s.W '完成安装(F)') } -TimeoutSec 30 -Message 'finish page usable'
        Invoke-UiaElement $finish
        Find-UiaElement $s.W '收尾失败' -TimeoutSec 20 | Should -Not -BeNullOrEmpty
        Invoke-UiaElement (Find-UiaElement $s.W '确定(O)')
        $s.P.WaitForExit(30000) | Should -BeTrue
        $s.P.ExitCode | Should -Be 3
        Join-Path $script:target 'abcd.exe' | Should -Exist
    }

    It 'uninstall side: hook point 7 abort stays on the confirm page; 11 before 12; 12 abort exits with 3' {
        Install-Silent $script:target | Should -Be 0
        Clear-HookRecord
        Set-HookEnv @{ ABCD_HOOK_ABORT_ONCE = 'un_before_progress:请先关闭 ABCD'; ABCD_HOOK_SLEEP = 'un_done_shown:5'; ABCD_HOOK_ABORT = 'un_done_closed:清理未完成' }
        $un = Start-Un $script:target
        $w = Get-InstallerWindowElement -Process $un
        Invoke-UiaElement (Find-UiaElement $w '开始卸载(U)')
        Find-UiaElement $w '请先关闭 ABCD' -TimeoutSec 20 | Should -Not -BeNullOrEmpty
        Invoke-UiaElement (Find-UiaElement $w '确定(O)')
        Join-Path $script:target 'abcd.exe' | Should -Exist
        Wait-Until { Test-UiaEnabled (Find-UiaElement $w '开始卸载(U)') } -TimeoutSec 10 -Message 'confirm usable'
        Invoke-UiaElement (Find-UiaElement $w '开始卸载(U)')
        Wait-Until { Test-UiaEnabled (Find-UiaElement $w '下一步(N)') } -TimeoutSec 90 -Message '下一步 enabled'
        Invoke-UiaElement (Find-UiaElement $w '下一步(N)')
        Wait-Until { (Hooks) -contains 'un_done_shown' } -TimeoutSec 20 -Message 'un_done_shown started'
        try { Invoke-UiaElement (Find-UiaElement $w '关闭(C)') } catch { }   # busy: no effect yet
        Start-Sleep -Seconds 1
        $un.HasExited | Should -BeFalse
        # A click on the disabled button is simply ignored; once hook point 11 is done the user clicks again.
        Wait-Until { Test-UiaEnabled (Find-UiaElement $w '关闭(C)') } -TimeoutSec 30 -Message 'done page usable'
        if (-not (Find-UiaElement $w '清理未完成' -TimeoutSec 1 -Optional)) { Invoke-UiaElement (Find-UiaElement $w '关闭(C)') }
        Find-UiaElement $w '清理未完成' -TimeoutSec 30 | Should -Not -BeNullOrEmpty
        Invoke-UiaElement (Find-UiaElement $w '确定(O)')
        $un.WaitForExit(30000) | Should -BeTrue
        $un.ExitCode | Should -Be 3
        $h = Hooks
        [array]::IndexOf($h, 'un_done_closed') | Should -BeGreaterThan ([array]::IndexOf($h, 'un_done_shown'))
        Join-Path $script:target 'abcd.exe' | Should -Not -Exist
    }
}

Describe 'Silent hooks (US3, FR-023)' {
    BeforeEach { $script:testStart = Get-Date; Clear-HookEnv; Clear-HookRecord; $script:target = New-TestTarget 'hk4' }
    AfterEach { Stop-TestProcesses; Clear-HookEnv; Remove-TestInstall $script:target }

    It 'runs all 12 hook points in order with the silent defaults, and leaves nothing behind' {
        $since = Get-Date
        Install-Silent $script:target | Should -Be 0
        Uninstall-Silent $script:target | Should -Be 0
        $r = Read-HookRecord
        ($r | ForEach-Object hook) -join ',' | Should -Be ($script:all -join ',')
        foreach ($e in $r) {
            $e.context.'context.silent' | Should -Be '1'
            $e.context.'context.agreed' | Should -Be '1'
        }
        (Rec finish_closed).context.'context.finish_action' | Should -Be 'finish'
        (Rec finish_closed).context.'context.desktop_shortcut' | Should -Be '1'
        (Rec finish_closed).context.'context.open_readme' | Should -Be '0'     # silent: nothing is opened
        (Rec finish_closed).context.'context.open_website' | Should -Be '0'
        # Constitution V: no residue after the silent uninstall.
        $script:target | Should -Not -Exist
        Test-UninstallKey | Should -BeFalse
        Get-StartMenuShortcut | Should -Not -Exist
        Get-DesktopShortcut | Should -Not -Exist
        @(Get-ChildItem ([IO.Path]::GetTempPath()) -Directory -Filter 'ns*.tmp' | Where-Object {
            $_.CreationTime -ge $since -and (Test-Path (Join-Path $_.FullName 'hooks')) }) | Should -BeNullOrEmpty
    }

    It 'hook point 1 abort: exit 2, nothing written' {
        Set-HookEnv @{ ABCD_HOOK_ABORT = 'before_progress:x' }
        Install-Silent $script:target | Should -Be 2
        Join-Path $script:target 'abcd.exe' | Should -Not -Exist
        Test-UninstallKey | Should -BeFalse
    }

    It 'hook point 1 failure with the default "ignore" policy still installs' {
        Set-HookEnv @{ ABCD_HOOK_FAIL = 'before_progress' }
        Install-Silent $script:target | Should -Be 0
        Join-Path $script:target 'abcd.exe' | Should -Exist
    }

    It 'hook point 6 abort: installed, exit 3; hook point 12 abort: uninstalled, exit 3' {
        Set-HookEnv @{ ABCD_HOOK_ABORT = 'finish_closed:x' }
        Install-Silent $script:target | Should -Be 3
        Join-Path $script:target 'abcd.exe' | Should -Exist
        Set-HookEnv @{ ABCD_HOOK_ABORT = 'un_done_closed:x' }
        Uninstall-Silent $script:target | Should -Be 3
        Join-Path $script:target 'abcd.exe' | Should -Not -Exist
    }
}

Describe 'Context and results (US4)' {
    BeforeEach {
        $script:testStart = Get-Date
        Clear-HookEnv; Clear-HookRecord
        $base = Join-Path ([IO.Path]::GetTempPath()) ("abcd-hk5-" + [guid]::NewGuid().ToString('N').Substring(0, 6))
        $script:target = Join-Path $base '测试 目录\A&B %PATH%^x\abcd'
    }
    AfterEach { Stop-TestProcesses; Clear-HookEnv; Remove-TestInstall $script:target; $b = $script:target -replace '\\测试 目录.*$', ''; if ([IO.Directory]::Exists($b)) { [IO.Directory]::Delete($b, $true) } }

    It 'passes the install path verbatim and carries results / kept values to later hooks and the uninstaller' {
        Set-HookEnv @{ ABCD_HOOK_RESULT = "after_extract:keep.license_id=XYZ;note=$([char]0x4E2D)$([char]0x6587);token=t1" }
        Install-Silent $script:target | Should -Be 0
        Uninstall-Silent $script:target | Should -Be 0
        $r = Read-HookRecord
        $r.Count | Should -Be 12
        foreach ($e in $r) {
            $e.context.'context.install_dir' | Should -Be $script:target
            $e.env_install_dir | Should -Be $script:target
        }
        $c = (Rec after_registry).context
        $c.'kept.license_id' | Should -Be 'XYZ'
        $c.'kept.token' | Should -Be 't1'                      # HOOK_after_extract_KEEP
        $c.'results.after_extract.note' | Should -Be '中文'
        $c.'results.after_extract.status' | Should -Be 'ok'
        (Rec un_after_registry).context.'kept.license_id' | Should -Be 'XYZ'
    }

    It 'shows the message the hook gave when it asks to abort' {
        Set-HookEnv @{ ABCD_HOOK_ABORT = 'after_registry:自定义提示' }
        $s = Start-UiInstall $script:target
        Find-UiaElement $s.W '自定义提示' -TimeoutSec 60 | Should -Not -BeNullOrEmpty
        Invoke-UiaElement (Find-UiaElement $s.W '确定(O)')
        $s.P.WaitForExit(30000) | Should -BeTrue
        $s.P.ExitCode | Should -Be 2
    }

    It 'lets the handler accept exit code 3, and copes with 1 MB of output' {
        Set-HookEnv @{ ABCD_HOOK_EXIT = 'after_extract:3'; ABCD_HOOK_BIG = 'after_extract' }
        Install-Silent $script:target | Should -Be 0
        (Rec after_registry).context.'results.after_extract.exit_code' | Should -Be '3'
        Get-Content (Get-HookLogPath setup) -Encoding Unicode -Raw | Should -Match 'truncated at 64 KB'
    }

    It '"ask": retry runs the hook again' {
        Set-HookEnv @{ ABCD_HOOK_FAIL_ONCE = 'after_extract'; ABCD_HOOK_DECISION = 'ask' }
        $s = Start-UiInstall $script:target
        Invoke-UiaElement (Find-UiaElement $s.W '重试(R)' -TimeoutSec 60)
        Finish-UiInstall $s
        $s.P.ExitCode | Should -Be 0
        @(Hooks | Where-Object { $_ -eq 'after_extract' }).Count | Should -Be 2
    }

    It '"ask": skip continues with the hook marked failed' {
        Set-HookEnv @{ ABCD_HOOK_FAIL = 'after_extract'; ABCD_HOOK_DECISION = 'ask' }
        $s = Start-UiInstall $script:target
        Invoke-UiaElement (Find-UiaElement $s.W '跳过(S)' -TimeoutSec 60)
        Finish-UiInstall $s
        $s.P.ExitCode | Should -Be 0
        (Rec after_registry).context.'results.after_extract.status' | Should -Be 'failed'
    }

    It '"ask": exit rolls back' {
        Set-HookEnv @{ ABCD_HOOK_FAIL = 'after_extract'; ABCD_HOOK_DECISION = 'ask' }
        $s = Start-UiInstall $script:target
        Invoke-UiaElement (Find-UiaElement $s.W '退出(X)' -TimeoutSec 60)
        Invoke-UiaElement (Find-UiaElement $s.W '确定(O)' -TimeoutSec 10)
        $s.P.WaitForExit(30000) | Should -BeTrue
        $s.P.ExitCode | Should -Be 2
        Join-Path $script:target 'abcd.exe' | Should -Not -Exist
    }
}

Describe 'Hook log (US5)' {
    BeforeAll {
        Clear-HookEnv; Clear-HookRecord
        $script:target = New-TestTarget 'hk6'
        foreach ($f in (Get-HookLogPath setup), (Get-HookLogPath uninstall)) { if (Test-Path $f) { Remove-Item -LiteralPath $f } }
        Install-Silent $script:target | Should -Be 0
        Uninstall-Silent $script:target | Should -Be 0
    }
    AfterAll { Remove-TestInstall $script:target }

    It 'has one complete record per hook execution in each log' {
        foreach ($flow in 'setup', 'uninstall') {
            $log = Get-Content (Get-HookLogPath $flow) -Encoding Unicode -Raw
            ([regex]::Matches($log, '(?m)^#\d+ \w+  \d\d:\d\d:\d\d')).Count | Should -Be 6
            ([regex]::Matches($log, '(?m)^  command: ')).Count | Should -Be 6
            ([regex]::Matches($log, '(?m)^  work_dir: ')).Count | Should -Be 6
            ([regex]::Matches($log, '(?m)^  status: ok  exit code: 0  time: \d+ ms')).Count | Should -Be 6
            ([regex]::Matches($log, '(?m)^  \[stdout\] ')).Count | Should -Be 6
            ([regex]::Matches($log, '(?m)^  \[stderr\] ')).Count | Should -Be 6
            ([regex]::Matches($log, '(?m)^  outcome: ok  decision: continue -> continue')).Count | Should -Be 6
        }
    }
}
