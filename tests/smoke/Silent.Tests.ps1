# T038: silent install -> verify -> silent uninstall -> nothing left (Constitution V).
# /S loads DuiInstaller.dll only for the running-product probe (specs/007); it never draws a window and
# never needs the UI thread (Constitution I).
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Smoke.psm1') -Force
    $script:installer = Get-TestInstaller
    $script:target = New-TestTarget 'silent'
    $script:listing = Join-Path ([IO.Path]::GetTempPath()) 'abcd-plugins.txt'
    if (Test-Path $script:listing) { Remove-Item -LiteralPath $script:listing -Force }
    $p = Start-ProcessDirect -FilePath $script:installer -Arguments @('/S', "/D=$script:target") -TimeoutMs 120000
    $script:exitCode = $p.ExitCode
}

AfterAll { Remove-TestInstall $script:target }

Describe 'Silent install' {
    It 'exits with code 0' { $script:exitCode | Should -Be 0 }

    It 'installs the payload, uninstaller and install log' {
        foreach ($f in 'abcd.exe', 'readme.txt', 'uninstall.exe', 'dui-install.log') {
            Join-Path $script:target $f | Should -Exist
        }
    }

    It 'registers the uninstall entry' {
        Test-UninstallKey | Should -BeTrue
        $k = Get-ItemProperty (Get-UninstallKeyPath)
        $k.DisplayName | Should -Be 'ABCD'
        $k.InstallLocation | Should -Be $script:target
        $k.UninstallString | Should -Match 'uninstall\.exe'
    }

    It 'creates the start menu and (default) desktop shortcuts' {
        Get-StartMenuShortcut | Should -Exist
        Get-DesktopShortcut | Should -Exist
    }

    It 'loads the plug-in for the running-product probe, never to draw a window (specs/007 FR-010)' {
        # A silent run calls DuiInstaller::IsProductRunning in .onInit, so the DLL is extracted even
        # though no window is ever created; the probe answers "running" or "gone" and nothing else.
        $script:listing | Should -Exist
        (Get-Content $script:listing) -join ',' | Should -Match 'DuiInstaller\.dll'
    }

    It 'contains no lifecycle hook runner when no hook is configured (specs/003 FR-025)' {
        (Get-Content $script:listing) -join ',' | Should -Not -Match 'HookRunner'
        (Get-Content $script:listing) -join ',' | Should -Not -Match '^hooks$|,hooks,|,hooks$|^hooks,'
    }
}

Describe 'Silent uninstall' {
    BeforeAll {
        Start-ProcessDirect -FilePath (Join-Path $script:target 'uninstall.exe') -Arguments @('/S') | Out-Null
        Start-Sleep -Milliseconds 1500  # the uninstaller re-launches itself from %TEMP%
    }

    It 'removes the install folder' { $script:target | Should -Not -Exist }
    It 'removes the uninstall entry' { Test-UninstallKey | Should -BeFalse }
    It 'removes both shortcuts' {
        Get-StartMenuShortcut | Should -Not -Exist
        Get-DesktopShortcut | Should -Not -Exist
    }
}
