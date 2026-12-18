# specs/008-uninstaller-retention-feedback: the uninstaller runs the product's --uninstall command before it
# deletes anything. The fixture makes the demo product ignore the graceful quit, so the command stays running;
# the installer's timeout must then run the fallback taskkill and continue.
#Needs dist/setup-preuninstall-test.exe (built in BeforeAll from tests/fixtures/product/geekgeekrun.json).
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Smoke.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Uia.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Win32.psm1') -Force

    $script:root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
    $script:fixture = Join-Path $PSScriptRoot '..\fixtures\product\geekgeekrun.json'
    $script:build = Join-Path $script:root 'scripts\build.ps1'
    & powershell -NoProfile -ExecutionPolicy Bypass -File $script:build -ProductConfig $script:fixture `
        -TestHooks -InstallerOnly -NoBaseline -Sign -OutName setup-preuninstall-test.exe | Out-Host
    if ($LASTEXITCODE) { throw "pre-uninstall build failed ($LASTEXITCODE)" }
    # A process whose image lives inside the repository cannot unpack its plug-ins into %TEMP% in a
    # sandboxed session (NSIS exits 2); stage it outside before running it.
    $staged = Join-Path ([IO.Path]::GetTempPath()) 'abcd-preuninstall'
    New-Item -ItemType Directory -Force $staged | Out-Null
    $script:installer = Join-Path $staged 'setup-preuninstall-test.exe'
    Copy-Item (Join-Path $script:root 'dist\setup-preuninstall-test.exe') $script:installer -Force
    try { Unblock-File -LiteralPath $script:installer -ErrorAction Stop } catch { }
    $script:launchedAt = Get-Date
    # A failed earlier run can leave this product's uninstall key behind; it would turn the next install into
    # an upgrade locked to a deleted temp path.
    Remove-Item 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\GeekGeekRun' -Recurse -Force -ErrorAction SilentlyContinue
    Get-Process abcd -ErrorAction SilentlyContinue | Stop-Process -Force

    function script:Get-OurUn { Get-Process Un -ErrorAction SilentlyContinue | Where-Object { $_.StartTime -ge $script:launchedAt } }
    function script:Start-Uninstaller([string] $Target) {
        Get-OurUn | Stop-Process -Force
        $env:DUI_AUTOMATION = '1'
        $script:launchedAt = (Get-Date).AddSeconds(-1)
        Start-ProcessDirect -FilePath (Join-Path $Target 'uninstall.exe') | Out-Null
        $deadline = (Get-Date).AddSeconds(15)
        do {
            $p = Get-OurUn | Select-Object -First 1
            Start-Sleep -Milliseconds 150
        } while (-not $p -and (Get-Date) -lt $deadline)
        $p
    }
}

AfterAll {
    Stop-TestProcesses
    Remove-Item 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\GeekGeekRun' -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Pre-uninstall product command' {
    It 'runs the product command, taskkills a product that ignores it, and only then deletes' {
        $target = New-TestTarget 'preun'
        $product = $null
        try {
            $p = Start-ProcessDirect -FilePath $script:installer -Arguments @('/S', "/D=$target") -TimeoutMs 120000
            $p.ExitCode | Should -Be 0
            $product = Start-ProcessDirect -FilePath (Join-Path $target 'abcd.exe') -PassThru
            Wait-Until { $product.Refresh(); $product.MainWindowHandle -ne 0 } -TimeoutSec 15 -Message 'product window'

            $un = Start-Uninstaller $target
            $w = Get-InstallerWindowElement -Process $un
            Invoke-UiaElement (Find-UiaElement $w '开始卸载(U)')
            Find-UiaElement $w '*感谢你的陪伴*' -Like -TimeoutSec 10 | Out-Null   # the placeholder page is on screen
            # The pre-uninstall command ignores the quit flag, so the installer's timeout runs taskkill.
            Wait-Until { $product.Refresh(); $product.HasExited } -TimeoutSec 20 -Message 'product stopped before deletion'
            Find-UiaElement $w 'GeekGeekRun 正在运行' -TimeoutSec 1 -Optional | Should -BeNullOrEmpty
            $close = Find-UiaElement $w '关闭(C)' -TimeoutSec 90
            Find-UiaElement $w 'GeekGeekRun' -TimeoutSec 5 | Should -Not -BeNullOrEmpty
            Find-UiaElement $w '牛人快跑' -TimeoutSec 5 | Should -Not -BeNullOrEmpty
            Find-UiaElement $w '卸载成功，祝你顺利' -TimeoutSec 5 | Should -Not -BeNullOrEmpty
            Invoke-UiaElement $close
            $un.WaitForExit(15000) | Should -BeTrue
            Join-Path $target 'abcd.exe' | Should -Not -Exist
        } finally {
            if ($product -and -not $product.HasExited) { $product.Kill() }
            Get-OurUn | Stop-Process -Force
            Remove-TestInstall $target
        }
    }
}
