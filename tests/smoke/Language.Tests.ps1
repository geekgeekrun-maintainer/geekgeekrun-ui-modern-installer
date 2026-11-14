# T070 (US5): English and Simplified Chinese UI (FR-053). /LANG= is a test-only override in .onInit.
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Smoke.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Uia.psm1') -Force
}

Describe 'UI language' {
    It '<lang> shows "<install>" and the title "<title>"' -TestCases @(
        @{ lang = '1033'; install = 'Install'; title = 'ABCD Setup'; browse = 'Browse' }
        @{ lang = '2052'; install = '开始安装(I)'; title = 'ABCD 安装程序'; browse = '浏览(B)' }
        @{ lang = '1041'; install = 'Install'; title = 'ABCD Setup'; browse = 'Browse' }  # Japanese: no pack -> English
    ) {
        $p = Start-Installer (Get-TestInstaller) -Arguments "/LANG=$lang"
        try {
            $w = Get-InstallerWindowElement -Process $p
            Find-UiaElement $w $install | Should -Not -BeNullOrEmpty
            Find-UiaElement $w $browse | Should -Not -BeNullOrEmpty
            $w.Current.Name | Should -Be $title
        } finally { if (-not $p.HasExited) { $p.Kill(); $p.WaitForExit(5000) | Out-Null } }
    }
}

AfterAll { Stop-TestProcesses }
