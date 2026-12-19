# T078 (US4): close is disabled while installing (FR-004) and on the finish/done pages; minimise keeps
# installing; welcome close asks and leaves no trace (FR-005).
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Smoke.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Uia.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Win32.psm1') -Force
}

Describe 'Welcome close' {
    It 'asks for confirmation; "否" stays, "是" exits without installing anything' {
        $target = New-TestTarget 'caption-exit'
        $p = Start-Installer (Get-TestInstaller)
        try {
            $w = Get-InstallerWindowElement -Process $p
            Wait-WelcomeReady $w
            Set-UiaValue (Find-UiaElement $w '安装路径') $target
            Invoke-UiaElement (Find-UiaElement $w '关闭')
            Find-UiaElement $w '确定要退出 ABCD 的安装吗？' | Should -Not -BeNullOrEmpty
            Invoke-UiaElement (Find-UiaElement $w '否(N)')
            Start-Sleep -Milliseconds 500
            $p.HasExited | Should -BeFalse
            Invoke-UiaElement (Find-UiaElement $w '关闭')
            Invoke-UiaElement (Find-UiaElement $w '是(Y)')
            $p.WaitForExit(10000) | Should -BeTrue
            $target | Should -Not -Exist
            Test-UninstallKey | Should -BeFalse
        } finally { if (-not $p.HasExited) { $p.Kill() }; Remove-TestInstall $target }
    }
}

Describe 'While installing' {
    BeforeAll {
        $script:target = New-TestTarget 'caption'
        $script:p = Start-Installer (Get-TestInstaller -Slow)
        $script:w = Get-InstallerWindowElement -Process $script:p
        Wait-WelcomeReady $script:w
        Set-UiaValue (Find-UiaElement $script:w '安装路径') $script:target
        Set-UiaToggle (Find-UiaElement $script:w '创建桌面快捷方式(D)') $false
        Invoke-UiaElement (Find-UiaElement $script:w '开始安装(I)')
        Complete-Agreement $script:w
        Find-UiaElement $script:w '产品介绍' -TimeoutSec 10 | Out-Null
    }
    AfterAll {
        if ($script:p -and -not $script:p.HasExited) { $script:p.Kill(); $script:p.WaitForExit(5000) | Out-Null }
        Remove-TestInstall $script:target
    }

    It 'disables the close button' {
        Test-UiaEnabled (Find-UiaElement $script:w '关闭') | Should -BeFalse
    }

    It 'ignores Alt+F4 / WM_CLOSE' {
        $h = Wait-InstallerWindow -Process $script:p
        [void][DuiTest.Win32]::PostMessage($h, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)  # WM_CLOSE
        Start-Sleep -Milliseconds 800
        $script:p.HasExited | Should -BeFalse
        Find-UiaElement $script:w '产品介绍' -TimeoutSec 2 | Should -Not -BeNullOrEmpty
    }

    It 'can be minimised and keeps installing' {
        $h = Wait-InstallerWindow -Process $script:p
        Invoke-UiaElement (Find-UiaElement $script:w '最小化')
        Wait-Until { [DuiTest.Win32]::IsIconic($h) } -TimeoutSec 5 -Message 'minimised'
        Wait-Until { Find-UiaElement $script:w '完成安装(F)' -TimeoutSec 1 } -TimeoutSec 90 -Message 'finish page'
        [DuiTest.Win32]::IsIconic($h) | Should -BeTrue      # the finish page did not steal focus
        [void][DuiTest.Win32]::ShowWindow($h, 9)            # SW_RESTORE
        Test-UiaEnabled (Find-UiaElement $script:w '关闭') | Should -BeFalse
        Invoke-UiaElement (Find-UiaElement $script:w '完成安装(F)')
        $script:p.WaitForExit(10000) | Should -BeTrue
        Join-Path $script:target 'abcd.exe' | Should -Exist
    }
}
