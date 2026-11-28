# The product-still-running check (docs/plugin-contract.md 2.3.0): an install / reinstall / uninstall must not run
# while abcd.exe does. Interactive runs show the in-window dialog and wait; silent runs stop the product (graceful
# quit, then taskkill) or exit with code 6.
# Needs dist/setup-hooks.exe (scripts/build.ps1 -TestHooks).
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Smoke.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Uia.psm1') -Force
    $script:installer = Get-TestInstaller
    $script:launchedAt = Get-Date

    function script:Install-Silent([string] $Target) {
        $p = Start-ProcessDirect -FilePath $script:installer -Arguments @('/S', "/D=$Target") -TimeoutMs 120000
        $p.ExitCode | Should -Be 0
    }

    # The product refuses WM_CLOSE with --ignore-installer-request-quit, the flag the dialog's "关闭程序" hits first.
    function script:Start-Product([string] $Target, [string[]] $Arguments = @()) {
        $p = Start-ProcessDirect -FilePath (Join-Path $Target 'abcd.exe') -Arguments $Arguments -PassThru
        Wait-Until { $p.Refresh(); $p.MainWindowHandle -ne 0 } -TimeoutSec 15 -Message 'product window'
        $p
    }

    # Reinstall over the silent install above: the record makes this an upgrade and gives the welcome page a
    # locked path. The silent install never wrote ui-first-launch-notice-flag, so specs/013 shows the agreement;
    # the running check comes right after it.
    function script:Start-UiInstaller {
        Start-ProcessDirect -FilePath $script:installer -Environment @{
            DUI_AUTOMATION = '1'; ABCD_FLAG_DIR = New-FlagDir; GGR_FLAG_DIR = New-FlagDir
        } -PassThru
    }

    function script:Open-RunningDialog([System.Diagnostics.Process] $Process) {
        $w = Get-InstallerWindowElement -Process $Process
        Wait-WelcomeReady $w
        Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
        Complete-Agreement $w   # specs/012: dui-install.log -> no overwrite prompt; specs/013: flag missing -> show
        Find-UiaElement $w 'ABCD 正在运行' -TimeoutSec 15 | Should -Not -BeNullOrEmpty
        $w
    }

    function script:Get-OurUn { Get-Process Un -ErrorAction SilentlyContinue | Where-Object { $_.StartTime -ge $script:launchedAt } }

    function script:Start-Uninstaller([string] $Target) {
        Get-OurUn | Stop-Process -Force
        $env:DUI_AUTOMATION = '1'
        $script:launchedAt = (Get-Date).AddSeconds(-1)
        # uninstall.exe copies itself to %TEMP% and relaunches as Un.exe; find that process.
        Start-ProcessDirect -FilePath (Join-Path $Target 'uninstall.exe') | Out-Null
        $deadline = (Get-Date).AddSeconds(15)
        do {
            $p = Get-OurUn | Select-Object -First 1
            Start-Sleep -Milliseconds 150
        } while (-not $p -and (Get-Date) -lt $deadline)
        if (-not $p) { throw 'Uninstaller process did not start' }
        $p
    }

    function script:Wait-DialogGone($Window, [int] $TimeoutSec = 10) {
        Wait-Until { -not (Find-UiaElement $Window 'ABCD 正在运行' -TimeoutSec 0 -Optional) } -TimeoutSec $TimeoutSec -Message 'running dialog closed'
    }
}

AfterAll {
    Stop-TestProcesses
}

Describe 'Installer: the product is running' {
    BeforeEach {
        $script:target = New-TestTarget 'run'
        Install-Silent $script:target
        $script:product = Start-Product $script:target
    }
    AfterEach {
        if ($script:product -and -not $script:product.HasExited) { $script:product.Kill() }
        Stop-TestProcesses
        Remove-TestInstall $script:target
    }

    It '重试 keeps the dialog up while the product still runs; 取消 closes the installer untouched' {
        $p = Start-UiInstaller
        $w = Open-RunningDialog $p
        Invoke-UiaElement (Find-UiaElement $w '重试*' -Like)
        Start-Sleep -Milliseconds 1800   # two poll ticks: the dialog stays because the product is still there
        Find-UiaElement $w 'ABCD 正在运行' -TimeoutSec 1 | Should -Not -BeNullOrEmpty
        $script:product.HasExited | Should -BeFalse
        Invoke-UiaElement (Find-UiaElement $w '取消*' -Like)
        $p.WaitForExit(10000) | Should -BeTrue
        $p.ExitCode | Should -Be 0
        $script:product.HasExited | Should -BeFalse
        Join-Path $script:target 'abcd.exe' | Should -Exist
        Test-UninstallKey | Should -BeTrue
    }

    It '关闭程序 quits the product by itself and the install goes on' {
        $p = Start-UiInstaller
        $w = Open-RunningDialog $p
        Invoke-UiaElement (Find-UiaElement $w '关闭程序*' -Like)
        $script:product.WaitForExit(8000) | Should -BeTrue
        Wait-DialogGone $w
        Invoke-UiaElement (Find-UiaElement $w '完成安装(F)' -TimeoutSec 30)
        $p.WaitForExit(15000) | Should -BeTrue
        Join-Path $script:target 'abcd.exe' | Should -Exist
    }

    It '终止进程 ends the product and the install goes on' {
        $p = Start-UiInstaller
        $w = Open-RunningDialog $p
        Invoke-UiaElement (Find-UiaElement $w '终止进程*' -Like)
        Wait-Until { $script:product.HasExited } -TimeoutSec 10 -Message 'product killed'
        Wait-DialogGone $w
        Invoke-UiaElement (Find-UiaElement $w '完成安装(F)' -TimeoutSec 30)
        $p.WaitForExit(15000) | Should -BeTrue
        Join-Path $script:target 'abcd.exe' | Should -Exist
    }
}

Describe 'Silent runs' {
    It 'a silent reinstall stops a running product' {
        $target = New-TestTarget 'run-silent'
        $product = $null
        try {
            Install-Silent $target
            $product = Start-Product $target
            $p = Start-ProcessDirect -FilePath $script:installer -Arguments @('/S', "/D=$target") -TimeoutMs 120000
            $p.ExitCode | Should -Be 0
            $product.HasExited | Should -BeTrue
            Join-Path $target 'abcd.exe' | Should -Exist
        } finally {
            if ($product -and -not $product.HasExited) { $product.Kill() }
            Remove-TestInstall $target
        }
    }

    It 'falls back to /F when the product ignores WM_CLOSE' {
        $target = New-TestTarget 'run-ignore'
        $product = $null
        try {
            Install-Silent $target
            $product = Start-Product $target -Arguments @('--ignore-installer-request-quit')
            $p = Start-ProcessDirect -FilePath $script:installer -Arguments @('/S', "/D=$target") -TimeoutMs 120000
            $p.ExitCode | Should -Be 0
            $product.HasExited | Should -BeTrue
        } finally {
            if ($product -and -not $product.HasExited) { $product.Kill() }
            Remove-TestInstall $target
        }
    }

    It 'a silent uninstall stops a running product' {
        $target = New-TestTarget 'run-un-silent'
        $product = $null
        try {
            Install-Silent $target
            $product = Start-Product $target
            $since = (Get-Date).AddSeconds(-1)
            Start-ProcessDirect -FilePath (Join-Path $target 'uninstall.exe') -Arguments @('/S') | Out-Null
            Wait-Until { $product.HasExited } -TimeoutSec 30 -Message 'product stopped'
            Get-Process Un -ErrorAction SilentlyContinue | Where-Object { $_.StartTime -ge $since } |
                ForEach-Object { $_.WaitForExit(120000) | Out-Null }
            Join-Path $target 'abcd.exe' | Should -Not -Exist
            Test-UninstallKey | Should -BeFalse
        } finally {
            if ($product -and -not $product.HasExited) { $product.Kill() }
            Remove-TestInstall $target
        }
    }
}

Describe 'Uninstaller: the product is running' {
    It 'asks before deleting and proceeds after 终止进程' {
        $target = New-TestTarget 'run-un'
        Install-Silent $target
        $product = Start-Product $target
        try {
            $p = Start-Uninstaller $target
            $w = Get-InstallerWindowElement -Process $p
            Invoke-UiaElement (Find-UiaElement $w '开始卸载(U)')
            Find-UiaElement $w 'ABCD 正在运行' -TimeoutSec 15 | Should -Not -BeNullOrEmpty
            Invoke-UiaElement (Find-UiaElement $w '终止进程*' -Like)
            Wait-Until { $product.HasExited } -TimeoutSec 10 -Message 'product killed'
            Wait-DialogGone $w
            Wait-Until { Test-UiaEnabled (Find-UiaElement $w '下一步(N)') } -TimeoutSec 60 -Message '下一步 enabled'
            Invoke-UiaElement (Find-UiaElement $w '下一步(N)')
            Invoke-UiaElement (Find-UiaElement $w '关闭(C)' -TimeoutSec 5)
            $p.WaitForExit(10000) | Should -BeTrue
            Join-Path $target 'abcd.exe' | Should -Not -Exist
        } finally {
            if (-not $product.HasExited) { $product.Kill() }
            Get-OurUn | Stop-Process -Force
            Remove-TestInstall $target
        }
    }
}
