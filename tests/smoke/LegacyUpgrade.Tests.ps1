# Legacy cleanup on upgrade (specs/006-legacy-upgrade-cleanup, US2 / US4 / US6).
# A scratch uninstall key stands in for a legacy install; TEST_HOOKS builds read
# ABCD_LEGACY_UNINST_KEY and never touch the real uninstall keys.
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Smoke.psm1') -Force
    $script:installer = Get-TestInstaller

    function Invoke-Silent {
        param([string[]] $Arguments, [hashtable] $Env = @{})
        # CreateProcess, not ShellExecute: Windows' attachment prompt would block the run.
        return Start-ProcessDirect -FilePath $script:installer -Arguments $Arguments -Environment $Env -TimeoutMs 120000
    }

    function New-LegacyTarget {
        param([string] $Name = 'legacy')
        # A real install left behind by an earlier suite would be detected as a second old version,
        # and cleaning that one can take its own 60 s. Each scenario starts with only its fixture.
        Remove-Item (Get-UninstallKeyPath) -Recurse -Force -ErrorAction SilentlyContinue
        $base = Join-Path ([IO.Path]::GetTempPath()) ("abcd-$Name-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
        $dir = Join-Path $base 'old'
        New-Item -ItemType Directory -Force $dir | Out-Null
        $dir
    }
}

Describe 'US2 - a successful upgrade' {
    AfterEach { Remove-LegacyFixture }
    BeforeAll {
        $script:dir = New-LegacyTarget 'upgrade-ok'
        $script:marker = Join-Path $script:dir 'cleaned.txt'
        Get-ChildItem env:ABCD_FIXTURE_MARKER -ErrorAction SilentlyContinue | Remove-Item
        $env:ABCD_FIXTURE_MARKER = $script:marker
        'my settings' | Set-Content (Join-Path $script:dir 'config.ini')
        New-LegacyFixture -InstallDir $script:dir -Uninstaller (Get-FixtureUninstaller 'ok')
        $script:p = Invoke-Silent @('/S')
    }
    AfterAll {
        Remove-TestInstall $script:dir
        Remove-Item (Split-Path $script:dir -Parent) -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'succeeds' { $script:p.ExitCode | Should -Be 0 }

    It 'removed the legacy uninstall entry' { Test-LegacyKey | Should -BeFalse }

    It 'ran the legacy uninstaller' { $script:marker | Should -Exist }

    It 'reports the cleanup as its own progress stage before anything of the new version is written' {
        # The progress page shows it at run time; a silent install shows nothing, and no test hook exists
        # to capture SetStage. What is checkable is that the stage is wired in ahead of the extraction,
        # that both languages carry its text, and that the cleanup really did run first.
        $root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
        $nsi = Get-Content (Join-Path $root 'installer\installer.nsi') -Raw
        $nsi.IndexOf('stage.legacy') | Should -BeLessThan $nsi.IndexOf('stage.extract')
        foreach ($lang in 'English.nsh', 'SimpChinese.nsh') {
            Get-Content (Join-Path $root "installer\lang\$lang") -Raw | Should -Match 'stage\.legacy'
        }
        (Get-Content (Join-Path $script:dir 'dui-install.log')) -join "`n" | Should -Match 'legacy .* cleaned'
    }

    It 'kept the user configuration' {
        Join-Path $script:dir 'config.ini' | Should -Exist
        Get-Content (Join-Path $script:dir 'config.ini') | Should -Be 'my settings'
    }

    It 'installed the new version into the legacy location' {
        Join-Path $script:dir 'abcd.exe' | Should -Exist
        (Get-ItemProperty (Get-UninstallKeyPath)).InstallLocation | Should -Be $script:dir
    }

    It 'leaves a single entry and a log line saying it was cleaned' {
        (Get-Content (Join-Path $script:dir 'dui-install.log')) -join "`n" | Should -Match 'legacy .* cleaned'
    }
}

Describe 'US6 - cleanup failures are silent and never block the install' {
    AfterEach { Remove-LegacyFixture }

    It 'keeps going when the legacy uninstaller exits non-zero' {
        $dir = New-LegacyTarget 'upgrade-fail'
        New-LegacyFixture -InstallDir $dir -Uninstaller (Get-FixtureUninstaller 'fail')
        try {
            $p = Invoke-Silent @('/S')
            $p.ExitCode | Should -Be 0                       # FR-041: the exit code is unchanged
            Join-Path $dir 'abcd.exe' | Should -Exist         # the new version is installed
            Test-LegacyKey | Should -BeTrue                   # the leftover is left alone
            (Get-Content (Join-Path $dir 'dui-install.log')) -join "`n" | Should -Match 'exit=1'
        } finally {
            Remove-TestInstall $dir
            Remove-Item (Split-Path $dir -Parent) -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'drops a dead uninstall entry without deleting anything' {
        $dir = New-LegacyTarget 'upgrade-dead'
        $missing = Join-Path (Split-Path $dir -Parent) 'gone-uninstaller.exe'
        New-LegacyFixture -InstallDir $dir -Uninstaller $missing
        'still here' | Set-Content (Join-Path $dir 'config.ini')
        try {
            $p = Invoke-Silent @('/S')
            $p.ExitCode | Should -Be 0
            Test-LegacyKey | Should -BeFalse                  # the stale record is gone (FR-042)
            Join-Path $dir 'config.ini' | Should -Exist       # nothing was deleted
            (Get-Content (Join-Path $dir 'dui-install.log')) -join "`n" | Should -Match 'dead-key'
        } finally {
            Remove-TestInstall $dir
            Remove-Item (Split-Path $dir -Parent) -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'gives up after 60 seconds and installs anyway' -Skip:(-not $env:ABCD_SLOW_TESTS) {
        $dir = New-LegacyTarget 'upgrade-hang'
        New-LegacyFixture -InstallDir $dir -Uninstaller (Get-FixtureUninstaller 'hang')
        try {
            $started = Get-Date
            $p = Invoke-Silent @('/S')
            $elapsed = (Get-Date) - $started
            $p.ExitCode | Should -Be 0
            $elapsed.TotalSeconds | Should -BeLessThan 180
            Join-Path $dir 'abcd.exe' | Should -Exist
            (Get-Content (Join-Path $dir 'dui-install.log')) -join "`n" | Should -Match 'timeout'
        } finally {
            # The fixture sleeps for 90 s and the installer gave up at 60, so it is still running and
            # still holding its copy in %TEMP%. Left alone it outlives the test and interferes with
            # whatever runs next.
            Get-Process uninstall-hang -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
            Remove-Item (Join-Path $env:TEMP 'abcd-legacy') -Recurse -Force -ErrorAction SilentlyContinue
            Remove-TestInstall $dir
            Remove-Item (Split-Path $dir -Parent) -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

Describe 'US4 - nothing is touched before the user says yes' {
    AfterEach { Remove-LegacyFixture }

    It 'leaves the legacy install alone when the system requirements reject the run' {
        $dir = New-LegacyTarget 'upgrade-preflight'
        New-LegacyFixture -InstallDir $dir -Uninstaller (Get-FixtureUninstaller 'ok')
        'my settings' | Set-Content (Join-Path $dir 'config.ini')
        try {
            $p = Invoke-Silent @('/S') @{ ABCD_FAKE_RAM_MB = '512' }
            $p.ExitCode | Should -Be 3                        # refused by the preflight check
            Test-LegacyKey | Should -BeTrue                   # the legacy entry survives
            Join-Path $dir 'config.ini' | Should -Exist
            Join-Path $dir 'abcd.exe' | Should -Not -Exist
        } finally {
            Remove-Item (Split-Path $dir -Parent) -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

Describe 'FR-007 - a per-machine install also clears a leftover per-user copy' {
    # Both records live in scratch keys (ABCD_LEGACY_UNINST_KEY*), but the machine-side one really is
    # under HKLM, so creating it needs an elevated session - as does the install it drives.
    It 'removes both records and leaves one install' -Tag Elevation -Skip:(-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        $base = Join-Path $env:TEMP ('abcd-fr007-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
        $machineDir = Join-Path $base 'machine'
        $userDir = Join-Path $base 'user'
        New-Item -ItemType Directory -Force $machineDir, $userDir | Out-Null
        New-LegacyFixture -Machine -InstallDir $machineDir -Uninstaller (Get-FixtureUninstaller 'ok') | Out-Null
        New-LegacyFixture -InstallDir $userDir -Uninstaller (Get-FixtureUninstaller 'ok') | Out-Null
        try {
            # No /allusers: the machine record decides the range (FR-006), and both records go.
            $p = Start-ProcessDirect -FilePath $script:installer -Arguments @('/S') -TimeoutMs 120000
            $p.ExitCode | Should -Be 0
            Test-Path (Get-MachineLegacyKeyPath) | Should -BeFalse
            Test-Path (Get-LegacyKeyPath) | Should -BeFalse
            Join-Path $machineDir 'abcd.exe' | Should -Exist
            Join-Path $userDir 'abcd.exe' | Should -Not -Exist
        } finally {
            Remove-LegacyFixture
            Remove-Item $base -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item (Get-UninstallKeyPath) -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

Describe 'FR-026 - the cleanup stage says which record it is working on' {
    BeforeAll { Import-Module (Join-Path $PSScriptRoot 'helpers\Uia.psm1') -Force }
    AfterEach { Remove-LegacyFixture }

    It 'numbers the stage when more than one old version was found' {
        $base = Join-Path $env:TEMP ('abcd-stage-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
        $first = Join-Path $base 'first'
        $second = Join-Path $base 'second'
        New-Item -ItemType Directory -Force $first, $second | Out-Null
        # Two user-level records, which is what an early-package install next to ours looks like.
        New-LegacyFixture -InstallDir $first -Uninstaller (Get-FixtureUninstaller 'ok') | Out-Null
        New-LegacyFixture -Second -InstallDir $second -Uninstaller (Get-FixtureUninstaller 'ok') | Out-Null
        $log = Join-Path $env:TEMP ('abcd-stage-' + [guid]::NewGuid().ToString('N').Substring(0, 6) + '.txt')
        Remove-Item $log -ErrorAction SilentlyContinue
        $p = Start-Installer $script:installer -Environment @{ ABCD_STAGE_LOG = $log }
        try {
            $w = Get-InstallerWindowElement -Process $p
            Wait-WelcomeReady $w
            Set-UiaToggle (Find-UiaElement $w '创建桌面快捷方式(D)') $false
            Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
            Find-UiaElement $w '完成安装(F)' -TimeoutSec 90 | Should -Not -BeNullOrEmpty
            # The log has no BOM; the default decoding would turn the Chinese into noise.
            $text = [IO.File]::ReadAllText($log, [Text.Encoding]::UTF8)
            $text | Should -Match '\(1/2\)'
            $text | Should -Match '\(2/2\)'
        } finally {
            if (-not $p.HasExited) { $p.Kill() }
            Remove-Item $log -ErrorAction SilentlyContinue
            Remove-TestInstall $first
            Remove-TestInstall $second
            Remove-Item $base -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

Describe 'FR-013 - an unreadable legacy record counts as no legacy at all' {
    AfterEach { Remove-LegacyFixture }

    It 'continues when the record cannot be read' {
        $target = New-TestTarget 'fr013'
        # A key of its own: if this run is interrupted between the deny and its removal, the shared
        # fixture keys stay usable and only this one needs cleaning up.
        $rel = 'Software\ABCDTest2\Fr013\Uninstall'
        $key = 'HKCU:\' + $rel
        Remove-ScratchKey 'HKCU:\Software\ABCDTest2\Fr013'
        New-Item -Path $key -Force | Out-Null
        New-ItemProperty -Path $key -Name DisplayName -Value 'Old ABCD' -PropertyType String -Force | Out-Null
        # A deny ACE for this user is what "cannot read the record" looks like in practice: the value
        # is there, the installer is simply not allowed to see it.
        $acl = Get-Acl $key
        $deny = New-Object System.Security.AccessControl.RegistryAccessRule($env:USERNAME, 'ReadKey', 'Deny')
        $acl.AddAccessRule($deny)
        Set-Acl -Path $key -AclObject $acl
        $env:ABCD_LEGACY_UNINST_KEY = $rel
        try {
            $p = Start-ProcessDirect -FilePath $script:installer -Arguments @('/S', "/D=$target") -TimeoutMs 120000
            $p.ExitCode | Should -Be 0
            Join-Path $target 'abcd.exe' | Should -Exist
        } finally {
            $acl.RemoveAccessRule($deny) | Out-Null
            Set-Acl -Path $key -AclObject $acl
            Remove-ScratchKey 'HKCU:\Software\ABCDTest2\Fr013'
            Remove-TestInstall $target
        }
    }
}

Describe 'FR-025 - the old install directory' {
    AfterEach { Remove-LegacyFixture }

    It 'keeps the directory when it still holds the user files' {
        $old = Join-Path (Split-Path (New-TestTarget 'fr025') -Parent) 'old'
        New-Item -ItemType Directory -Force $old | Out-Null
        Set-Content -LiteralPath (Join-Path $old 'mydata.bin') -Value 'user data' -NoNewline
        New-LegacyFixture -InstallDir $old -Uninstaller (Get-FixtureUninstaller 'ok') | Out-Null
        try {
            $p = Start-ProcessDirect -FilePath $script:installer -Arguments @('/S') -TimeoutMs 120000
            $p.ExitCode | Should -Be 0
            # The cleanup removes an emptied directory but must never take the user's files with it.
            Get-Content (Join-Path $old 'mydata.bin') -Raw | Should -Be 'user data'
            Join-Path $old 'abcd.exe' | Should -Exist
        } finally { Remove-TestInstall $old }
    }
}
