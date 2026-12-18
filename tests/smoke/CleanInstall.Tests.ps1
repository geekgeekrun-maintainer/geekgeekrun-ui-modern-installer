# Clean-install checkbox on the welcome page (plugin contract 3.1.0):
# only offered when the product clean-install dir exists (template ~/.abcd-installer, geekgeekrun
# ~/.geekgeekrun; TEST_HOOKS redirects it with ABCD_CLEAN_DIR); checking it asks for confirmation like
# the uninstaller's keep-config box; the directory is removed during the install after legacy cleanup.
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Smoke.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Uia.psm1') -Force
    $script:installer = Get-TestInstaller
    function script:New-Dir([switch] $WithFlag) {
        $dir = Join-Path ([IO.Path]::GetTempPath()) ('abcd-clean-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Force $dir | Out-Null
        if ($WithFlag) {
            New-Item -ItemType Directory -Force (Join-Path $dir 'storage') | Out-Null
            Set-Content (Join-Path $dir 'storage\ui-first-launch-notice-flag') '0.1'
        }
        $dir
    }
}

AfterAll { Stop-TestProcesses }

Describe 'Clean install option' {
    It 'is hidden when the product clean-install directory does not exist' {
        $clean = New-FlagDir
        $flagHome = New-FlagDir
        $p = Start-Installer $script:installer -Environment @{ ABCD_CLEAN_DIR = $clean; GGR_FLAG_DIR = $flagHome }
        try {
            $w = Get-InstallerWindowElement -Process $p
            Wait-WelcomeReady $w
            Find-UiaElement $w '进行干净安装(C)' -TimeoutSec 1 -Optional | Should -BeNullOrEmpty
        } finally { if (-not $p.HasExited) { $p.Kill(); $p.WaitForExit(5000) | Out-Null } }
    }

    It 'asks for confirmation and reverts to unchecked when cancelled' {
        $clean = New-Dir
        $flagHome = New-FlagDir
        $p = Start-Installer $script:installer -Environment @{ ABCD_CLEAN_DIR = $clean; GGR_FLAG_DIR = $flagHome }
        try {
            $w = Get-InstallerWindowElement -Process $p
            Wait-WelcomeReady $w
            $chk = Find-UiaElement $w '进行干净安装(C)'
            Get-UiaToggle $chk | Should -BeFalse
            Invoke-UiaElement $chk
            Find-UiaElement $w '清除配置和记录' -TimeoutSec 5 | Out-Null
            Invoke-UiaElement (Find-UiaElement $w '取消*' -Like)
            Wait-Until { -not (Get-UiaToggle (Find-UiaElement $w '进行干净安装(C)')) } -TimeoutSec 5 -Message 'clean unchecked after cancel'
        } finally {
            if (-not $p.HasExited) { $p.Kill(); $p.WaitForExit(5000) | Out-Null }
            Remove-Item $clean -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item $flagHome -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'deletes the product clean-install directory during the install when confirmed' {
        $target = New-TestTarget 'clean'
        $clean = New-Dir
        Set-Content (Join-Path $clean 'old-config.ini') 'old'
        $flagHome = New-Dir -WithFlag      # skips the agreement so the install reaches the finish page directly
        $p = Start-Installer $script:installer -Environment @{ ABCD_CLEAN_DIR = $clean; GGR_FLAG_DIR = $flagHome }
        try {
            $w = Get-InstallerWindowElement -Process $p
            Wait-WelcomeReady $w
            Set-UiaValue (Find-UiaElement $w '安装路径') $target
            $chk = Find-UiaElement $w '进行干净安装(C)'
            Invoke-UiaElement $chk
            Find-UiaElement $w '清除配置和记录' -TimeoutSec 5 | Out-Null
            Invoke-UiaElement (Find-UiaElement $w '确认*' -Like)
            Wait-Until { Get-UiaToggle (Find-UiaElement $w '进行干净安装(C)') } -TimeoutSec 5 -Message 'clean checked after confirm'
            Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
            Find-UiaElement $w '完成安装(F)' -TimeoutSec 60 | Out-Null
            $clean | Should -Not -Exist
            $flagHome | Should -Exist       # the agreement flag directory is not the clean-install dir
            Invoke-UiaElement (Find-UiaElement $w '完成安装(F)')
            $p.WaitForExit(15000) | Should -BeTrue
            Join-Path $target 'abcd.exe' | Should -Exist
        } finally {
            if ($p -and -not $p.HasExited) { $p.Kill(); $p.WaitForExit(5000) | Out-Null }
            Stop-TestProcesses
            Remove-TestInstall $target
            Remove-Item $clean -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item $flagHome -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'runs legacy cleanup before clean-data deletion and extraction' {
        $root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
        $nsi = Get-Content (Join-Path $root 'installer\installer.nsi') -Raw
        $nsi | Should -Match ([regex]::Escape('!define PRODUCT_CLEAN_DIR "$PROFILE\.abcd-installer"'))
        $legacy = $nsi.IndexOf('Call DuiLegacyCleanup')
        $clean = $nsi.IndexOf('RMDir /r "$CleanDataDir"')
        $extract = $nsi.IndexOf('stage.extract')
        $legacy | Should -BeGreaterThan 0
        $clean | Should -BeGreaterThan $legacy
        $extract | Should -BeGreaterThan $clean
    }

    It 'keeps the product clean-install directory when the box stays unchecked' {
        $target = New-TestTarget 'clean-off'
        $clean = New-Dir
        Set-Content (Join-Path $clean 'old-config.ini') 'keep'
        $flagHome = New-Dir -WithFlag
        $p = Start-Installer $script:installer -Environment @{ ABCD_CLEAN_DIR = $clean; GGR_FLAG_DIR = $flagHome }
        try {
            $w = Get-InstallerWindowElement -Process $p
            Wait-WelcomeReady $w
            Set-UiaValue (Find-UiaElement $w '安装路径') $target
            Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
            Find-UiaElement $w '完成安装(F)' -TimeoutSec 60 | Out-Null
            Join-Path $clean 'old-config.ini' | Should -Exist
            Invoke-UiaElement (Find-UiaElement $w '完成安装(F)')
            $p.WaitForExit(15000) | Should -BeTrue
        } finally {
            if ($p -and -not $p.HasExited) { $p.Kill(); $p.WaitForExit(5000) | Out-Null }
            Stop-TestProcesses
            Remove-TestInstall $target
            Remove-Item $clean -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item $flagHome -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
