# T039 / T086: full UI path through UI Automation, plus start-up time (SC-007).
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Smoke.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Uia.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Win32.psm1') -Force
    $script:installer = Get-TestInstaller
}

Describe 'Welcome page' {
    It 'has no agreement check box or licence link any more (004 FR-001)' {
        $p = Start-Installer $script:installer
        try {
            $w = Get-InstallerWindowElement -Process $p
            Find-UiaElement $w '开始安装(I)' | Should -Not -BeNullOrEmpty
            Find-UiaElement $w '我已阅读并接受用户协议' -TimeoutSec 1 -Optional | Should -BeNullOrEmpty
            Find-UiaElement $w '用户协议' -TimeoutSec 1 -Optional | Should -BeNullOrEmpty
            Get-UiaToggle (Find-UiaElement $w '创建桌面快捷方式(D)') | Should -BeTrue
        } finally { if (-not $p.HasExited) { $p.Kill() } }
    }
}

Describe 'Install through the UI' {
    BeforeAll { $script:target = New-TestTarget 'ui' }
    AfterAll { Remove-TestInstall $script:target }

    BeforeEach { Remove-Item (Join-Path $env:TEMP 'abcd-finish-open.txt') -ErrorAction SilentlyContinue }

    It 'installs without a desktop shortcut (welcome page), finishes without opening the website' {
        $p = Start-Installer $script:installer
        $w = Get-InstallerWindowElement -Process $p
        Wait-WelcomeReady $w
        Set-UiaValue (Find-UiaElement $w '安装路径') $script:target
        Set-UiaToggle (Find-UiaElement $w '创建桌面快捷方式(D)') $false
        Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
        Complete-Agreement $w
        $finish = Find-UiaElement $w '完成安装(F)' -TimeoutSec 60
        Get-DesktopShortcut | Should -Not -Exist                   # decided on the welcome page
        Get-UiaToggle (Find-UiaElement $w '访问项目主页 (W)') | Should -BeTrue
        Set-UiaToggle (Find-UiaElement $w '访问项目主页 (W)') $false
        Invoke-UiaElement $finish
        $p.WaitForExit(15000) | Should -BeTrue
        Join-Path $script:target 'abcd.exe' | Should -Exist
        Get-DesktopShortcut | Should -Not -Exist
        Get-StartMenuShortcut | Should -Exist
        # Test builds record what would be opened instead of starting an editor / browser.
        (Get-Content (Join-Path $env:TEMP 'abcd-finish-open.txt')) -join ',' | Should -Be 'readme=0,website=0'
    }

    It '"立刻启动" starts the product within 5 s and opens the website (overwrite install, default shortcut)' {
        $p = Start-Installer $script:installer
        $w = Get-InstallerWindowElement -Process $p
        Wait-WelcomeReady $w
        Set-UiaValue (Find-UiaElement $w '安装路径') $script:target
        Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
        # specs/012: the previous install left dui-install.log, so there is no overwrite prompt.
        Complete-Agreement $w
        $launch = Find-UiaElement $w '立刻启动(L)' -TimeoutSec 60
        Invoke-UiaElement $launch
        $p.WaitForExit(15000) | Should -BeTrue
        Wait-Until { Get-Process abcd -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq (Join-Path $script:target 'abcd.exe') } } -TimeoutSec 5 -Message 'abcd.exe running'
        Get-DesktopShortcut | Should -Exist
        (Get-Content (Join-Path $env:TEMP 'abcd-finish-open.txt')) -join ',' | Should -Be 'readme=0,website=1'
        Get-Process abcd -ErrorAction SilentlyContinue | Stop-Process -Force
    }
}

# Finish page caption close is disabled; only the explicit finish actions leave the page.
Describe 'Finish page close' {
    BeforeAll { $script:closeTarget = New-TestTarget 'ui-close' }
    AfterAll { Remove-TestInstall $script:closeTarget }

    It 'keeps the caption close button disabled and ignores WM_CLOSE until a finish action is used' {
        Remove-Item (Join-Path $env:TEMP 'abcd-finish-open.txt') -ErrorAction SilentlyContinue
        $p = Start-Installer $script:installer
        try {
            $w = Get-InstallerWindowElement -Process $p
            Wait-WelcomeReady $w
            Set-UiaValue (Find-UiaElement $w '安装路径') $script:closeTarget
            Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
            Complete-Agreement $w
            Find-UiaElement $w '完成安装(F)' -TimeoutSec 60 | Should -Not -BeNullOrEmpty
            Test-UiaEnabled (Find-UiaElement $w '关闭') | Should -BeFalse
            $h = Wait-InstallerWindow -Process $p
            [void][DuiTest.Win32]::PostMessage($h, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)  # WM_CLOSE
            Start-Sleep -Milliseconds 800
            $p.HasExited | Should -BeFalse
            Find-UiaElement $w '完成安装(F)' -TimeoutSec 2 | Should -Not -BeNullOrEmpty
            Get-UiaToggle (Find-UiaElement $w '访问项目主页 (W)') | Should -BeTrue
            Set-UiaToggle (Find-UiaElement $w '访问项目主页 (W)') $false
            Invoke-UiaElement (Find-UiaElement $w '完成安装(F)' -TimeoutSec 5)
            $p.WaitForExit(15000) | Should -BeTrue
            Join-Path $script:closeTarget 'abcd.exe' | Should -Exist
            (Get-Content (Join-Path $env:TEMP 'abcd-finish-open.txt')) -join ',' | Should -Be 'readme=0,website=0'
            @(Get-Process abcd -ErrorAction SilentlyContinue |
                Where-Object { $_.Path -eq (Join-Path $script:closeTarget 'abcd.exe') }).Count | Should -Be 0
        } finally {
            if (-not $p.HasExited) { $p.Kill() }
        }
    }
}

# specs/015/017-reboot-safe-uninstall
Describe 'Pending reboot delete' {
    It 'offers to clear the scheduled deletes and then installs' {
        $target = New-TestTarget 'reboot-pending'
        $p = Start-Installer $script:installer -Environment @{ GGR_PENDING_DELETE_TEST = $target }
        try {
            $w = Get-InstallerWindowElement -Process $p
            Wait-WelcomeReady $w
            $edit = Find-UiaElement $w '安装路径'
            Wait-Until { Set-UiaValue $edit $target; (Get-UiaValue $edit) -eq $target } -TimeoutSec 10 -Message 'path set'
            Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
            Find-UiaElement $w '重启删除计划' -TimeoutSec 10 | Should -Not -BeNullOrEmpty
            (Find-UiaElement $w '检测到上一次卸载安排了*' -Like -TimeoutSec 5) | Should -Not -BeNullOrEmpty
            Invoke-UiaElement (Find-UiaElement $w '是(Y)')   # clear (the test hook models the elevated child)
            Complete-Agreement $w
            $finish = Find-UiaElement $w '完成安装(F)' -TimeoutSec 60
            Invoke-UiaElement $finish
            $p.WaitForExit(15000) | Should -BeTrue
            Join-Path $target 'abcd.exe' | Should -Exist
        } finally {
            if (-not $p.HasExited) { $p.Kill() }
            Remove-TestInstall $target
        }
    }
}

Describe 'Start-up time (SC-007)' {
    It 'shows an interactive welcome page within 1.5 s (median of 5)' {
        $times = foreach ($i in 1..5) {
            $sw = [Diagnostics.Stopwatch]::StartNew()
            $p = Start-Installer $script:installer -Environment @{}
            try {
                $w = Get-InstallerWindowElement -Process $p
                Find-UiaElement $w '开始安装(I)' -TimeoutSec 10 | Out-Null
                $sw.ElapsedMilliseconds
            } finally { if (-not $p.HasExited) { $p.Kill(); $p.WaitForExit(5000) | Out-Null } }
        }
        $median = ($times | Sort-Object)[2]
        Write-Host "start-up times (ms): $($times -join ', ') -> median $median"
        $median | Should -BeLessOrEqual 1500
    }
}

Describe 'Upgrade: the install location is fixed (006 FR-030)' {
    AfterEach { Remove-LegacyFixture }

    It 'shows the reason under a read-only path box and refuses to take a typed path' {
        $old = Join-Path (Split-Path (New-TestTarget 'upgrade-ui') -Parent) 'old'
        New-Item -ItemType Directory -Force $old | Out-Null
        New-LegacyFixture -InstallDir $old -Uninstaller (Get-FixtureUninstaller 'ok')
        # The fixture has to survive this one install; the install would otherwise clean it up.
        $p = Start-Installer $script:installer
        try {
            $w = Get-InstallerWindowElement -Process $p
            $note = Find-UiaElement $w '将自动卸载已安装的旧版本*' -Like -TimeoutSec 20
            $note | Should -Not -BeNullOrEmpty

            # The path is locked to the old location: typing into it changes nothing.
            $pathBox = Find-UiaElement $w '安装路径'
            Get-UiaValue $pathBox | Should -Be $old
            $typed = $true
            try { Set-UiaValue $pathBox 'C:\definitely-not-this' } catch { $typed = $false }
            $typed | Should -BeFalse -Because 'a locked path must not accept a typed value'
            Get-UiaValue $pathBox | Should -Be $old
        } finally { if (-not $p.HasExited) { $p.Kill(); $p.WaitForExit(5000) | Out-Null } }
    }
}

AfterAll { Stop-TestProcesses }
