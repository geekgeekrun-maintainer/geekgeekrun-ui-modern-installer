# specs/021-installer-analytics: GA4 Measurement Protocol events from Modern UI, Native UI and silent runs.
# Needs dist/setup-hooks-analytics.exe (built by scripts/test.ps1 from tests/fixtures/product/analytics.json with
# dummy measurement_id/api_secret; DUI_GTAG_RECORD writes each request as "url=..." / "body=..." lines).
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Smoke.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Uia.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Win32.psm1') -Force
    $script:AE = [System.Windows.Automation.AutomationElement]
    $script:agreeName = '我已经阅读，并接受上方所提及的相关风险，并决定继续使用本程序(A)'
    $analyticsDir = if ($env:ABCD_INSTALLER_DIR) { $env:ABCD_INSTALLER_DIR } else { Join-Path $PSScriptRoot '..\..\dist' }
    $script:analyticsInstaller = Join-Path $analyticsDir 'setup-hooks-analytics.exe'
    $script:plainInstaller = Get-TestInstaller
    $script:installerCommit = '50c291029ac809820f45cf4e9d78622bfd1e6488'
    try {
        $head = & git -C (Join-Path $PSScriptRoot '..\..') rev-parse HEAD 2>$null
        if ($LASTEXITCODE -eq 0 -and $head) { $script:installerCommit = ([string]$head).Trim() }
    } catch { }
    if (-not (Test-Path -LiteralPath $script:analyticsInstaller)) {
        throw "setup-hooks-analytics.exe not found: run scripts/test.ps1 -Rebuild or build it with -ProductConfig tests/fixtures/product/analytics.json"
    }
    if (-not ('AnalyticsTest.W' -as [type])) {
        Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
namespace AnalyticsTest {
  public static class W {
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, string l);
    [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern IntPtr GetDlgItem(IntPtr h, int id);
    public const uint WM_SETTEXT = 0xC, BM_GETCHECK = 0xF0, BM_CLICK = 0xF5;
  }
}
'@
    }

    function script:New-RecordPath {
        $path = Join-Path ([IO.Path]::GetTempPath()) ('abcd-analytics-' + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.txt')
        Remove-Item -LiteralPath $path -ErrorAction SilentlyContinue
        $path
    }

    function script:Read-Events([string] $Path) {
        if (-not (Test-Path -LiteralPath $Path)) { return @() }
        $lines = @(Get-Content -LiteralPath $Path -Encoding utf8)
        $out = @()
        for ($i = 0; $i + 1 -lt $lines.Count; $i += 2) {
            $url = $lines[$i] -replace '^url=', ''
            $obj = (($lines[$i + 1] -replace '^body=', '') | ConvertFrom-Json)
            $out += [pscustomobject]@{
                Url = $url; ClientId = $obj.client_id; Name = $obj.events[0].name; Params = $obj.events[0].params
            }
        }
        return $out
    }

    function script:Start-ModernUninstaller([string] $Target, [string] $Record, [hashtable] $ExtraEnv = @{}) {
        $since = (Get-Date).AddSeconds(-1)
        $envMap = @{ DUI_AUTOMATION = '1'; DUI_GTAG_RECORD = $Record; ABCD_FLAG_DIR = $env:ABCD_FLAG_DIR; GGR_FLAG_DIR = $env:GGR_FLAG_DIR }
        foreach ($k in $ExtraEnv.Keys) { $envMap[$k] = $ExtraEnv[$k] }
        Start-ProcessDirect -FilePath (Join-Path $Target 'uninstall.exe') -Environment $envMap | Out-Null
        $deadline = (Get-Date).AddSeconds(15)
        do {
            $un = Get-Process Un -ErrorAction SilentlyContinue | Where-Object { $_.StartTime -ge $since } | Select-Object -First 1
            Start-Sleep -Milliseconds 150
        } while (-not $un -and (Get-Date) -lt $deadline)
        if (-not $un) { throw 'Un.exe did not start' }
        $un
    }

    function script:Get-ProcessWindows([int] $ProcessId) {
        $cond = New-Object System.Windows.Automation.PropertyCondition ($script:AE::ProcessIdProperty, $ProcessId)
        @($script:AE::RootElement.FindAll([System.Windows.Automation.TreeScope]::Children, $cond))
    }
    function script:Wait-NativeWindow([int] $ProcessId, [string] $ControlName, [int] $TimeoutSec = 20) {
        $deadline = (Get-Date).AddSeconds($TimeoutSec)
        do {
            foreach ($w in Get-ProcessWindows $ProcessId) {
                if ($w.Current.ClassName -eq '#32770' -and (Get-NativeControl $w $ControlName)) { return $w }
            }
            Start-Sleep -Milliseconds 150
        } while ((Get-Date) -lt $deadline)
        throw "Native NSIS window with '$ControlName' not found for pid $ProcessId"
    }
    function script:Get-NativeControl($Window, [string] $Name) {
        foreach ($e in Get-UiaElements $Window) { if ($e.Current.Name -eq $Name) { return $e } }
        return $null
    }
    function script:NativeState($Window, [string] $Name) {
        $e = Get-NativeControl $Window $Name
        if (-not $e) { throw "Native control '$Name' not found" }
        [int][AnalyticsTest.W]::SendMessage([IntPtr]$e.Current.NativeWindowHandle, [AnalyticsTest.W]::BM_GETCHECK, [IntPtr]::Zero, [IntPtr]::Zero)
    }
    function script:Click-NativeControl($Window, [string] $Name) {
        $e = Get-NativeControl $Window $Name
        if (-not $e) { throw "Native control '$Name' not found" }
        [void][AnalyticsTest.W]::PostMessage([IntPtr]$e.Current.NativeWindowHandle, [AnalyticsTest.W]::BM_CLICK, [IntPtr]::Zero, [IntPtr]::Zero)
    }
    function script:Click-MessageBoxButton([int] $ProcessId, [string] $NameLike) {
        $deadline = (Get-Date).AddSeconds(10)
        do {
            foreach ($w in Get-ProcessWindows $ProcessId) {
                foreach ($e in Get-UiaElements $w) {
                    if ($e.Current.ClassName -eq 'Button' -and $e.Current.Name -like $NameLike) {
                        [void][AnalyticsTest.W]::PostMessage([IntPtr]$e.Current.NativeWindowHandle, [AnalyticsTest.W]::BM_CLICK, [IntPtr]::Zero, [IntPtr]::Zero)
                        return
                    }
                }
            }
            Start-Sleep -Milliseconds 150
        } while ((Get-Date) -lt $deadline)
        throw "Message box button '$NameLike' not found"
    }
    function script:Set-NativePath($Window, [string] $Text) {
        foreach ($e in Get-UiaElements $Window) {
            if ($e.Current.ClassName -eq 'Edit') {
                [void][AnalyticsTest.W]::SendMessage([IntPtr]$e.Current.NativeWindowHandle, [AnalyticsTest.W]::WM_SETTEXT, [IntPtr]::Zero, $Text)
                return
            }
        }
        throw 'Native path edit not found'
    }
    function script:Click-NativeOk($Window) {
        $hwnd = [IntPtr]$Window.Current.NativeWindowHandle
        $ok = [AnalyticsTest.W]::GetDlgItem($hwnd, 1)
        if ($ok -eq [IntPtr]::Zero) { throw 'Native IDOK not found' }
        [void][AnalyticsTest.W]::PostMessage($hwnd, 0x111, [IntPtr]1, $ok)
    }
    function script:Click-NativeCancel($Window) {
        $hwnd = [IntPtr]$Window.Current.NativeWindowHandle
        $cancel = [AnalyticsTest.W]::GetDlgItem($hwnd, 2)
        if ($cancel -eq [IntPtr]::Zero) { throw 'Native IDCANCEL not found' }
        [void][AnalyticsTest.W]::PostMessage($hwnd, 0x111, [IntPtr]2, $cancel)
    }
    function script:Click-NativeFinish($Window) {
        foreach ($e in Get-UiaElements $Window) {
            if ($e.Current.ClassName -eq 'Button' -and ($e.Current.Name -like '完成*' -or $e.Current.Name -like '关闭*')) {
                [void][AnalyticsTest.W]::PostMessage([IntPtr]$e.Current.NativeWindowHandle, [AnalyticsTest.W]::BM_CLICK, [IntPtr]::Zero, [IntPtr]::Zero)
                return
            }
        }
        throw 'Native finish button not found'
    }
    function script:Wait-AgreementClosed($w) {
        Wait-Until { -not (Get-AgreementWindow $w -TimeoutSec 0 -Optional) } -TimeoutSec 10 -Message 'agreement closed'
    }
    function script:Start-ModernAgreement([string] $Target, [string] $Record) {
        $p = Start-Installer $script:analyticsInstaller -Environment @{ DUI_AUTOMATION = '1'; DUI_GTAG_RECORD = $Record }
        $w = Get-InstallerWindowElement -Process $p
        Wait-WelcomeReady $w
        Set-UiaValue (Find-UiaElement $w '安装路径') $Target
        Set-UiaToggle (Find-UiaElement $w '创建桌面快捷方式(D)') $false
        Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
        [pscustomobject]@{ P = $p; W = $w; A = (Get-AgreementWindow $w) }
    }
}

Describe 'Analytics: Modern UI' {
    AfterEach {
        Get-Process abcd -ErrorAction SilentlyContinue |
            Where-Object { $_.Path -like (Join-Path ([IO.Path]::GetTempPath()) 'abcd-analytics-*') } | Stop-Process -Force
    }

    It 'records agreement read-not-finished, accepted, completed, and the Modern finish button/website choice' {
        $record = New-RecordPath
        $target = New-TestTarget 'analytics-modern'
        $p = $null
        try {
            $p = Start-Installer $script:analyticsInstaller -Environment @{ DUI_AUTOMATION = '1'; DUI_GTAG_RECORD = $record }
            $w = Get-InstallerWindowElement -Process $p
            Wait-WelcomeReady $w
            Set-UiaValue (Find-UiaElement $w '安装路径') $target
            Set-UiaToggle (Find-UiaElement $w '创建桌面快捷方式(D)') $false
            Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
            $a = Get-AgreementWindow $w
            Get-AgreementCheckBoxes $a | Out-Null
            $agree = Find-UiaElement $a $script:agreeName
            Invoke-UiaElement $agree
            Wait-Until { @(Read-Events $record | Where-Object Name -eq 'installer_agreement_read_not_finished').Count -ge 1 } `
                -TimeoutSec 10 -Message 'read_not_finished event'
            Set-AgreementClauses $a
            Invoke-UiaElement $agree
            Wait-AgreementClosed $w
            Find-UiaElement $w '完成安装(F)' -TimeoutSec 60 | Out-Null
            Get-UiaToggle (Find-UiaElement $w '访问项目主页 (W)') | Should -BeTrue
            Invoke-UiaElement (Find-UiaElement $w '完成安装(F)')
            $p.WaitForExit(15000) | Should -BeTrue
            $events = @(Read-Events $record)
            $events.Name -join ',' | Should -Be 'installer_started,installer_agreement_read_not_finished,installer_agreement_accepted,installer_install_completed,installer_finish_clicked'
            foreach ($e in $events) {
                $e.Url | Should -Be 'https://www.google-analytics.com/mp/collect?measurement_id=test-measurement-id&api_secret=test-api-secret'
                $e.ClientId | Should -Match '^[0-9a-f]{64}$'
                $e.Params.app_version | Should -Be '1.0.0'
                $e.Params.app_build_hash | Should -Be '50c291029ac809820f45cf4e9d78622bfd1e6488'
                $e.Params.installer_version | Should -Be '1.0.0'
                $e.Params.installer_commit_hash | Should -Be $script:installerCommit
                $e.Params.os_info | Should -Match '^Windows_NT \| \d+\.\d+\.\d+ \| (x64|ia32|arm64)$'
                $e.Params.ui_mode | Should -Be 'modern'
                $e.Params.install_type | Should -Be 'fresh'
                $e.Params.install_scope | Should -Be 'current'
                $e.Params.session_id | Should -Be $events[0].Params.session_id
            }
            $events[1].Params.unchecked_count | Should -Be 7
            $events[3].Params.clean_install | Should -Be 0
            $events[3].Params.duration_msec | Should -BeGreaterOrEqual 0
            $events[4].Params.finish_action | Should -Be 'finish'
            $events[4].Params.open_website | Should -Be 1
        } finally {
            if ($p -and -not $p.HasExited) { $p.Kill() }
            Remove-TestInstall $target
            Remove-Item -LiteralPath $record -Force -ErrorAction SilentlyContinue
        }
    }

    It 'records Launch + unchecked website on the Modern finish page' {
        $record = New-RecordPath
        $target = New-TestTarget 'analytics-launch'
        $p = $null
        try {
            $p = Start-Installer $script:analyticsInstaller -Environment @{ DUI_AUTOMATION = '1'; DUI_GTAG_RECORD = $record }
            $w = Get-InstallerWindowElement -Process $p
            Wait-WelcomeReady $w
            Set-UiaValue (Find-UiaElement $w '安装路径') $target
            Set-UiaToggle (Find-UiaElement $w '创建桌面快捷方式(D)') $false
            Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
            Complete-Agreement $w
            $launch = Find-UiaElement $w '立刻启动(L)' -TimeoutSec 60
            Set-UiaToggle (Find-UiaElement $w '访问项目主页 (W)') $false
            Invoke-UiaElement $launch
            $p.WaitForExit(15000) | Should -BeTrue
            Join-Path $target 'abcd.exe' | Should -Exist
            $events = @(Read-Events $record)
            $finish = @($events | Where-Object Name -eq 'installer_finish_clicked')
            $finish.Count | Should -Be 1
            $finish[0].Params.finish_action | Should -Be 'launch'
            $finish[0].Params.open_website | Should -Be 0
        } finally {
            if ($p -and -not $p.HasExited) { $p.Kill() }
            Get-Process abcd -ErrorAction SilentlyContinue |
                Where-Object { $_.Path -eq (Join-Path $target 'abcd.exe') } | Stop-Process -Force
            Remove-TestInstall $target
            Remove-Item -LiteralPath $record -Force -ErrorAction SilentlyContinue
        }
    }

    It 'emits declined only for agreement decline and cancelled for closing the welcome page' {
        $record = New-RecordPath
        $target = New-TestTarget 'analytics-cancel'
        $s = $null
        try {
            $s = Start-ModernAgreement $target $record
            Find-UiaElement $s.A '我不同意上方协议(D)' | Out-Null
            Invoke-UiaElement (Find-UiaElement $s.A '我不同意上方协议(D)')
            Wait-AgreementClosed $s.W
            (Find-UiaElement $s.W '退出安装' -TimeoutSec 1 -Optional) | Should -BeNullOrEmpty
            $events = @(Read-Events $record)
            @($events | Where-Object Name -eq 'installer_agreement_declined').Count | Should -Be 1
            @($events | Where-Object Name -eq 'installer_cancelled').Count | Should -Be 0
            Find-UiaElement $s.W '开始安装(I)' | Should -Not -BeNullOrEmpty
            Invoke-UiaElement (Find-UiaElement $s.W '关闭')
            Invoke-UiaElement (Find-UiaElement $s.W '是(Y)' -TimeoutSec 5)
            $s.P.WaitForExit(10000) | Should -BeTrue
            $events = @(Read-Events $record)
            $cancelled = @($events | Where-Object Name -eq 'installer_cancelled')
            $cancelled.Count | Should -Be 1
            $cancelled[0].Params.cancel_stage | Should -Be 'welcome'
            $cancelled[0].Params.clean_install | Should -Be 0
            $cancelled[0].Params.ui_mode | Should -Be 'modern'
        } finally {
            if ($s -and -not $s.P.HasExited) { $s.P.Kill() }
            Remove-TestInstall $target
            Remove-Item -LiteralPath $record -Force -ErrorAction SilentlyContinue
        }
    }

    It 'records feedback_checked=0 when the Modern uninstaller closes with feedback unchecked' {
        $record = New-RecordPath
        $target = New-TestTarget 'analytics-unmod'
        try {
            Start-ProcessDirect -FilePath $script:analyticsInstaller -Arguments @('/S', "/D=$target") `
                -Environment @{ ABCD_FLAG_DIR = (New-FlagDir); GGR_FLAG_DIR = (New-FlagDir) } | Out-Null
            $un = Start-ModernUninstaller $target $record
            $w = Get-InstallerWindowElement -Process $un
            Invoke-UiaElement (Find-UiaElement $w '开始卸载(U)')
            Find-UiaElement $w '关闭(C)' -TimeoutSec 90 | Out-Null
            $feedback = Find-UiaElement $w '我期望反馈卸载原因(F)'
            Get-UiaToggle $feedback | Should -BeTrue
            Set-UiaToggle $feedback $false
            Invoke-UiaElement (Find-UiaElement $w '关闭(C)')
            $un.WaitForExit(10000) | Should -BeTrue
            $events = @(Read-Events $record)
            $events.Name -join ',' | Should -Be 'uninstaller_completed,uninstaller_feedback_clicked'
            $events[0].Params.clean_uninstall | Should -Be 0
            $events[0].Params.install_scope | Should -Be 'current'
            $events[0].Params.installer_version | Should -Be '1.0.0'
            $events[0].Params.installer_commit_hash | Should -Be $script:installerCommit
            $events[1].Params.installer_version | Should -Be '1.0.0'
            $events[1].Params.installer_commit_hash | Should -Be $script:installerCommit
            $events[1].Params.feedback_checked | Should -Be 0
            $events[1].Params.clean_uninstall | Should -Be 0
            $events[1].Params.ui_mode | Should -Be 'modern'
        } finally {
            Get-Process Un -ErrorAction SilentlyContinue |
                Where-Object { $_.Path -like (Join-Path ([IO.Path]::GetTempPath()) 'abcd-*') -or $_.StartTime -gt (Get-Date).AddMinutes(-1) } |
                ForEach-Object { try { $_.Kill() } catch { } }
            Remove-TestInstall $target
            Remove-Item -LiteralPath $record -Force -ErrorAction SilentlyContinue
        }
    }
}

Describe 'Analytics: Native UI and silent' {
    It 'records Native finish checkboxes and native uninstaller feedback_checked=1' {
        $record = New-RecordPath
        $target = New-TestTarget 'analytics-native'
        $p = $null
        $un = $null
        try {
            $p = Start-ProcessDirect -FilePath $script:analyticsInstaller -Arguments @('/LANG=2052', "/D=$target") `
                -Environment @{ USE_NSIS_NATIVE_UI = '1'; DUI_AUTOMATION = '1'; DUI_GTAG_RECORD = $record; ABCD_FLAG_DIR = (New-FlagDir); GGR_FLAG_DIR = (New-FlagDir) } -PassThru
            $welcome = Wait-NativeWindow $p.Id '下一步(N) >'
            Click-NativeOk $welcome
            $wd = Wait-NativeWindow $p.Id '浏览(B)...'
            Set-NativePath $wd $target
            Click-NativeOk $wd
            $wo = Wait-NativeWindow $p.Id '创建桌面快捷方式(D)'
            Click-NativeOk $wo
            $wf = Wait-NativeWindow $p.Id '安装完成后启动(L)' 20
            NativeState $wf '安装完成后启动(L)' | Should -Be 1
            NativeState $wf '访问项目首页(W)' | Should -Be 1
            Click-NativeControl $wf '安装完成后启动(L)'     # unchecked
            Click-NativeControl $wf '访问项目首页(W)'        # unchecked
            Click-NativeOk $wf
            $p.WaitForExit(15000) | Should -BeTrue
            $events = @(Read-Events $record)
            $events.Name -join ',' | Should -Be 'installer_started,installer_install_completed,installer_finish_clicked'
            $events[0].Params.ui_mode | Should -Be 'native'
            $events[2].Params.ui_mode | Should -Be 'native'
            $events[2].Params.finish_action | Should -Be 'finish'
            $events[2].Params.open_website | Should -Be 0

            Remove-Item -LiteralPath $record -Force
            $since = (Get-Date).AddSeconds(-1)
            Start-ProcessDirect -FilePath (Join-Path $target 'uninstall.exe') `
                -Environment @{ USE_NSIS_NATIVE_UI = '1'; DUI_AUTOMATION = '1'; DUI_GTAG_RECORD = $record; ABCD_FLAG_DIR = $env:ABCD_FLAG_DIR; GGR_FLAG_DIR = $env:GGR_FLAG_DIR } | Out-Null
            $deadline = (Get-Date).AddSeconds(15)
            do {
                $un = Get-Process Un -ErrorAction SilentlyContinue | Where-Object { $_.StartTime -ge $since } | Select-Object -First 1
                Start-Sleep -Milliseconds 150
            } while (-not $un -and (Get-Date) -lt $deadline)
            $un | Should -Not -BeNullOrEmpty
            $wu = Wait-NativeWindow $un.Id '保留所有程序配置、职位数据及缓存(K)'
            Click-NativeControl $wu '卸载(U)'
            Find-UiaElement (Wait-NativeWindow $un.Id '我期望反馈卸载原因(R)' 40) '我期望反馈卸载原因(R)' | Out-Null
            $done = Wait-NativeWindow $un.Id '我期望反馈卸载原因(R)' 10
            NativeState $done '我期望反馈卸载原因(R)' | Should -Be 1
            Click-NativeFinish $done
            $un.WaitForExit(15000) | Should -BeTrue
            $events = @(Read-Events $record)
            $events.Name -join ',' | Should -Be 'uninstaller_completed,uninstaller_feedback_clicked'
            $events[0].Params.ui_mode | Should -Be 'native'
            $events[0].Params.clean_uninstall | Should -Be 0
            $events[1].Params.feedback_checked | Should -Be 1
        } finally {
            if ($p -and -not $p.HasExited) { $p.Kill() }
            if ($un -and -not $un.HasExited) { $un.Kill() }
            Remove-TestInstall $target
            Remove-Item -LiteralPath $record -Force -ErrorAction SilentlyContinue
        }
    }

    It 'records Native launch checkbox as finish_action=launch' {
        $record = New-RecordPath
        $target = New-TestTarget 'analytics-native-launch'
        $p = $null
        try {
            $p = Start-ProcessDirect -FilePath $script:analyticsInstaller -Arguments @('/LANG=2052', "/D=$target") `
                -Environment @{ USE_NSIS_NATIVE_UI = '1'; DUI_AUTOMATION = '1'; DUI_GTAG_RECORD = $record; ABCD_FLAG_DIR = (New-FlagDir); GGR_FLAG_DIR = (New-FlagDir) } -PassThru
            Click-NativeOk (Wait-NativeWindow $p.Id '下一步(N) >')
            $wd = Wait-NativeWindow $p.Id '浏览(B)...'
            Set-NativePath $wd $target
            Click-NativeOk $wd
            Click-NativeOk (Wait-NativeWindow $p.Id '创建桌面快捷方式(D)')
            $wf = Wait-NativeWindow $p.Id '安装完成后启动(L)' 20
            NativeState $wf '安装完成后启动(L)' | Should -Be 1
            Click-NativeControl $wf '访问项目首页(W)'
            Click-NativeOk $wf
            $p.WaitForExit(15000) | Should -BeTrue
            $events = @(Read-Events $record)
            $finish = @($events | Where-Object Name -eq 'installer_finish_clicked')
            $finish.Count | Should -Be 1
            $finish[0].Params.ui_mode | Should -Be 'native'
            $finish[0].Params.finish_action | Should -Be 'launch'
            $finish[0].Params.open_website | Should -Be 0
        } finally {
            if ($p -and -not $p.HasExited) { $p.Kill() }
            Get-Process abcd -ErrorAction SilentlyContinue |
                Where-Object { $_.Path -eq (Join-Path $target 'abcd.exe') } | Stop-Process -Force
            Remove-TestInstall $target
            Remove-Item -LiteralPath $record -Force -ErrorAction SilentlyContinue
        }
    }

    It 'records Native cancel with stage welcome' {
        $record = New-RecordPath
        $target = New-TestTarget 'analytics-native-cancel'
        $p = $null
        try {
            $p = Start-ProcessDirect -FilePath $script:analyticsInstaller -Arguments @('/LANG=2052', "/D=$target") `
                -Environment @{ USE_NSIS_NATIVE_UI = '1'; DUI_AUTOMATION = '1'; DUI_GTAG_RECORD = $record; ABCD_FLAG_DIR = (New-FlagDir); GGR_FLAG_DIR = (New-FlagDir) } -PassThru
            $welcome = Wait-NativeWindow $p.Id '下一步(N) >'
            Click-NativeCancel $welcome
            Click-MessageBoxButton $p.Id '是*'
            $p.WaitForExit(10000) | Should -BeTrue
            $events = @(Read-Events $record)
            $events.Name -join ',' | Should -Be 'installer_started,installer_cancelled'
            $events[1].Params.ui_mode | Should -Be 'native'
            $events[1].Params.cancel_stage | Should -Be 'welcome'
        } finally {
            if ($p -and -not $p.HasExited) { $p.Kill() }
            Remove-TestInstall $target
            Remove-Item -LiteralPath $record -Force -ErrorAction SilentlyContinue
        }
    }

    It 'records silent install/uninstall basic events and preflight failure reasons' {
        $record = New-RecordPath
        $target = New-TestTarget 'analytics-silent'
        try {
            Start-ProcessDirect -FilePath $script:analyticsInstaller -Arguments @('/S', "/D=$target") `
                -Environment @{ DUI_GTAG_RECORD = $record; ABCD_FLAG_DIR = (New-FlagDir); GGR_FLAG_DIR = (New-FlagDir) } | Out-Null
            $events = @(Read-Events $record)
            $events.Name -join ',' | Should -Be 'installer_started,installer_install_completed'
            $events[0].Params.ui_mode | Should -Be 'silent'
            Remove-Item -LiteralPath $record -Force
            Start-ProcessDirect -FilePath (Join-Path $target 'uninstall.exe') -Arguments @('/S') `
                -Environment @{ DUI_GTAG_RECORD = $record; ABCD_FLAG_DIR = $env:ABCD_FLAG_DIR; GGR_FLAG_DIR = $env:GGR_FLAG_DIR } | Out-Null
            Wait-Until { -not (Test-Path -LiteralPath (Join-Path $target 'abcd.exe')) } -TimeoutSec 20 -Message 'silent uninstall'
            Start-Sleep -Milliseconds 300
            $events = @(Read-Events $record)
            $events.Name -join ',' | Should -Be 'uninstaller_completed'
            $events[0].Params.ui_mode | Should -Be 'silent'
            $events[0].Params.clean_uninstall | Should -Be 0
            $events[0].Params.installer_version | Should -Be '1.0.0'
            $events[0].Params.installer_commit_hash | Should -Be $script:installerCommit

            Remove-Item -LiteralPath $record -Force
            $bad = New-TestTarget 'analytics-preflight'
            $p = Start-ProcessDirect -FilePath $script:analyticsInstaller -Arguments @('/S', "/D=$bad") -PassThru `
                -Environment @{ DUI_GTAG_RECORD = $record; ABCD_FAKE_WINVER = '6.3.9600'; ABCD_FAKE_CPU = 'x86'; ABCD_FAKE_RAM_MB = '512' }
            $p.WaitForExit(15000) | Should -BeTrue
            $p.ExitCode | Should -Be 3
            $events = @(Read-Events $record)
            $events.Name -join ',' | Should -Be 'installer_started,installer_install_failed'
            $events[1].Params.failure_reason | Should -Be 'preflight_os+preflight_cpu+preflight_ram'
            $events[1].Params.ui_mode | Should -Be 'silent'
        } finally {
            Remove-TestInstall $target
            Remove-Item -LiteralPath $record -Force -ErrorAction SilentlyContinue
        }
    }

    It 'does not record events when the build has no gtag keys' {
        $record = New-RecordPath
        $target = New-TestTarget 'analytics-nokey'
        try {
            Start-ProcessDirect -FilePath $script:plainInstaller -Arguments @('/S', "/D=$target") `
                -Environment @{ DUI_GTAG_RECORD = $record; ABCD_FLAG_DIR = (New-FlagDir); GGR_FLAG_DIR = (New-FlagDir) } | Out-Null
            Test-Path -LiteralPath $record | Should -BeFalse
        } finally {
            Remove-TestInstall $target
            Remove-Item -LiteralPath $record -Force -ErrorAction SilentlyContinue
        }
    }
}

AfterAll { Stop-TestProcesses }
