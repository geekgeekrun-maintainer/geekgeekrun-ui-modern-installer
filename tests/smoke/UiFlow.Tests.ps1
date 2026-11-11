# T039 / T086: full UI path through UI Automation, plus start-up time (SC-007).
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Smoke.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Uia.psm1') -Force
    $script:installer = Get-TestInstaller
}

Describe 'Welcome page' {
    It 'refuses to start without the agreement and shows the hint' {
        $p = Start-Installer $script:installer
        try {
            $w = Get-InstallerWindowElement -Process $p
            Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
            Find-UiaElement $w '请先阅读并接受用户协议' -TimeoutSec 5 | Should -Not -BeNullOrEmpty
            Find-UiaElement $w '产品介绍' -TimeoutSec 1 -Optional | Should -BeNullOrEmpty  # still on the welcome page
            Invoke-UiaElement (Find-UiaElement $w '关闭')
            Invoke-UiaElement (Find-UiaElement $w '是(Y)')
            $p.WaitForExit(10000) | Should -BeTrue
        } finally { if (-not $p.HasExited) { $p.Kill() } }
    }

    It 'opens the licence in an in-window dialog and returns' {
        $p = Start-Installer $script:installer
        try {
            $w = Get-InstallerWindowElement -Process $p
            Invoke-UiaElement (Find-UiaElement $w '用户协议' -TimeoutSec 5)
            Find-UiaElement $w 'ABCD 软件用户协议*' -Like -TimeoutSec 5 | Should -Not -BeNullOrEmpty
            Invoke-UiaElement (Find-UiaElement $w '关闭(C)')
            Wait-Until { -not (Find-UiaElement $w 'ABCD 软件用户协议*' -Like -TimeoutSec 1 -Optional) } -TimeoutSec 5 -Message 'licence closed'
            Find-UiaElement $w '开始安装(I)' | Should -Not -BeNullOrEmpty
        } finally { if (-not $p.HasExited) { $p.Kill() } }
    }
}

Describe 'Install through the UI' {
    BeforeAll { $script:target = New-TestTarget 'ui' }
    AfterAll { Remove-TestInstall $script:target }

    BeforeEach { Remove-Item (Join-Path $env:TEMP 'abcd-finish-open.txt') -ErrorAction SilentlyContinue }

    It 'installs without a desktop shortcut (welcome page), finishes without opening the readme / website' {
        $p = Start-Installer $script:installer
        $w = Get-InstallerWindowElement -Process $p
        Set-UiaValue (Find-UiaElement $w '安装路径') $script:target
        Set-UiaToggle (Find-UiaElement $w '我已阅读并接受用户协议') $true
        Set-UiaToggle (Find-UiaElement $w '创建桌面快捷方式(D)') $false
        Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
        $finish = Find-UiaElement $w '完成安装(F)' -TimeoutSec 60
        Get-DesktopShortcut | Should -Not -Exist                   # decided on the welcome page
        Get-UiaToggle (Find-UiaElement $w '查看Readme (R)') | Should -BeTrue
        Get-UiaToggle (Find-UiaElement $w '访问 example.com (W)') | Should -BeTrue
        Set-UiaToggle (Find-UiaElement $w '查看Readme (R)') $false
        Set-UiaToggle (Find-UiaElement $w '访问 example.com (W)') $false
        Invoke-UiaElement $finish
        $p.WaitForExit(15000) | Should -BeTrue
        Join-Path $script:target 'abcd.exe' | Should -Exist
        Get-DesktopShortcut | Should -Not -Exist
        Get-StartMenuShortcut | Should -Exist
        # Test builds record what would be opened instead of starting an editor / browser.
        (Get-Content (Join-Path $env:TEMP 'abcd-finish-open.txt')) -join ',' | Should -Be 'readme=0,website=0'
    }

    It '"立刻启动" starts the product within 5 s and opens the readme / website (overwrite install, default shortcut)' {
        $p = Start-Installer $script:installer
        $w = Get-InstallerWindowElement -Process $p
        Set-UiaValue (Find-UiaElement $w '安装路径') $script:target
        Set-UiaToggle (Find-UiaElement $w '我已阅读并接受用户协议') $true
        Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
        Invoke-UiaElement (Find-UiaElement $w '是(Y)' -TimeoutSec 10)  # folder not empty -> overwrite
        $launch = Find-UiaElement $w '立刻启动(L)' -TimeoutSec 60
        Invoke-UiaElement $launch
        $p.WaitForExit(15000) | Should -BeTrue
        Wait-Until { Get-Process abcd -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq (Join-Path $script:target 'abcd.exe') } } -TimeoutSec 5 -Message 'abcd.exe running'
        Get-DesktopShortcut | Should -Exist
        (Get-Content (Join-Path $env:TEMP 'abcd-finish-open.txt')) -join ',' | Should -Be 'readme=1,website=1'
        Get-Process abcd -ErrorAction SilentlyContinue | Stop-Process -Force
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
