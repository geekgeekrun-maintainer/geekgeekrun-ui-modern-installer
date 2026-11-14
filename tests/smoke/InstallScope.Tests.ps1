# Install range (specs/006-legacy-upgrade-cleanup, US1 + US3).
# The package is one file: per-user by default, per-machine on request. Tests that really write HKLM
# need an elevated session and are skipped otherwise; the decision logic itself is covered through
# ABCD_SCOPE_TEST, which fakes the elevation check (contracts/install-scope.md).
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Smoke.psm1') -Force
    $script:installer = Get-TestInstaller

    function Invoke-Silent {
        param([string[]] $Arguments, [hashtable] $Env = @{})
        $saved = @{}
        foreach ($k in $Env.Keys) {
            $saved[$k] = [Environment]::GetEnvironmentVariable($k)
            [Environment]::SetEnvironmentVariable($k, $Env[$k])
        }
        try { return Start-Process $script:installer -ArgumentList $Arguments -PassThru -Wait }
        finally {
            foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) }
        }
    }
}

Describe 'US1 - a fresh install defaults to the current user' {
    AfterEach { Remove-LegacyFixture }
    BeforeAll {
        # A leftover install would turn this into an upgrade, and an upgrade keeps the old location
        # (FR-006), so the "fresh install" assertions below would be meaningless.
        Remove-Item (Get-UninstallKeyPath) -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item (Join-Path $env:LOCALAPPDATA 'Programs\abcd') -Recurse -Force -ErrorAction SilentlyContinue
        $script:target = New-TestTarget 'scope-default'
        $script:p = Invoke-Silent @('/S', "/D=$script:target")
    }
    AfterAll { Remove-TestInstall $script:target }

    It 'succeeds without elevation' { $script:p.ExitCode | Should -Be 0 }

    It 'registers under HKCU with InstallScope=current' {
        Test-UninstallKey | Should -BeTrue
        (Get-ItemProperty (Get-UninstallKeyPath)).InstallScope | Should -Be 'current'
    }

    It 'puts the files where it was told' {
        Join-Path $script:target 'abcd.exe' | Should -Exist
    }

    It 'writes no machine-level entry' {
        Test-Path 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\ABCD' | Should -BeFalse
    }
}

Describe 'US3 - explicit range parameters' {
    AfterEach { Remove-LegacyFixture }

    It 'exits with code 4 when elevation is refused, leaving everything untouched' {
        # No legacy record: with one, /allusers is ignored (FR-006) and the install stays per-user,
        # so there would be nothing to elevate and nothing to refuse.
        $base = Join-Path ([IO.Path]::GetTempPath()) ('abcd-scope-denied-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        $target = Join-Path $base 'abcd'
        try {
            $p = Invoke-Silent @('/S', '/allusers', "/D=$target") @{ ABCD_SCOPE_TEST = 'deny' }
            # SC-009: a refused elevation changes nothing at all.
            $p.ExitCode | Should -Be 4
            Join-Path $target 'abcd.exe' | Should -Not -Exist
            Test-UninstallKey | Should -BeFalse
        } finally {
            Remove-Item $base -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'follows the legacy range and ignores /allusers' {
        $base = Join-Path ([IO.Path]::GetTempPath()) ('abcd-scope-legacy-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        $legacyDir = Join-Path $base 'old'
        New-Item -ItemType Directory -Force $legacyDir | Out-Null
        New-LegacyFixture -InstallDir $legacyDir -Uninstaller (Get-FixtureUninstaller 'ok')
        try {
            # The legacy record lives in HKCU, so the upgrade must stay per-user even though
            # /allusers was requested (FR-006).
            $p = Invoke-Silent @('/S', '/allusers') @{ ABCD_SCOPE_TEST = 'all' }
            $p.ExitCode | Should -Be 0
            (Get-ItemProperty (Get-UninstallKeyPath)).InstallScope | Should -Be 'current'
            Join-Path $legacyDir 'dui-install.log' | Should -Exist
            (Get-Content (Join-Path $legacyDir 'dui-install.log')) -join "`n" | Should -Match 'scope param ignored'
            Join-Path $legacyDir 'abcd.exe' | Should -Exist
        } finally {
            Remove-TestInstall $legacyDir
            Remove-Item $base -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'installs per-machine with /allusers in an elevated session' -Skip:(-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        $target = New-TestTarget 'scope-all'
        $key = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\ABCD'
        try {
            $p = Invoke-Silent @('/S', '/allusers', "/D=$target") @{ ABCD_SCOPE_TEST = 'all' }
            $p.ExitCode | Should -Be 0
            Test-Path $key | Should -BeTrue
            (Get-ItemProperty $key).InstallScope | Should -Be 'all'
        } finally {
            Remove-Item $key -Recurse -Force -ErrorAction SilentlyContinue
            Remove-TestInstall $target
        }
    }
}
