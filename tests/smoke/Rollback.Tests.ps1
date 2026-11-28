# T040: a write failure followed by "退出" (or /S) rolls back exactly what this install wrote (FR-030).
# User files in the target folder and files that could not be overwritten stay untouched.
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Smoke.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Uia.psm1') -Force
    $script:installer = Get-TestInstaller

    function New-LockedTarget {
        $t = New-TestTarget 'rollback'
        [IO.Directory]::CreateDirectory($t) | Out-Null
        Set-Content -LiteralPath (Join-Path $t 'keep.txt') -Value 'user data' -NoNewline
        Set-Content -LiteralPath (Join-Path $t 'readme.txt') -Value 'old readme' -NoNewline
        $lock = [IO.File]::Open((Join-Path $t 'readme.txt'), 'Open', 'ReadWrite', 'None')
        [pscustomobject]@{ Target = $t; Lock = $lock }
    }

    # The failure box is a native MessageBox owned by the installer process, so it is not under the
    # DuiLib window element. Walk the desktop's top-level windows for this process instead.
    function script:Get-FailureText([int] $ProcessId, [int] $TimeoutSec = 15) {
        Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes -ErrorAction SilentlyContinue
        $root = [System.Windows.Automation.AutomationElement]::RootElement
        # #32770 is the native dialog class: it tells the message box apart from the installer window,
        # which is still fading out and would otherwise be read first.
        $isDialog = New-Object System.Windows.Automation.PropertyCondition(
            [System.Windows.Automation.AutomationElement]::ClassNameProperty, '#32770')
        $textCond = New-Object System.Windows.Automation.PropertyCondition(
            [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
            [System.Windows.Automation.ControlType]::Text)
        $deadline = (Get-Date).AddSeconds($TimeoutSec)
        do {
            foreach ($win in $root.FindAll([System.Windows.Automation.TreeScope]::Children, $isDialog)) {
                $joined = ($win.FindAll([System.Windows.Automation.TreeScope]::Descendants, $textCond) |
                    ForEach-Object { $_.Current.Name }) -join ' '
                if ($joined) { return $joined }
            }
            Start-Sleep -Milliseconds 200
        } while ((Get-Date) -lt $deadline)
        return ''
    }

    function Assert-RolledBack($t) {
        Get-Content -LiteralPath (Join-Path $t 'keep.txt') -Raw | Should -Be 'user data'
        Get-Content -LiteralPath (Join-Path $t 'readme.txt') -Raw | Should -Be 'old readme'
        foreach ($f in 'abcd.exe', 'uninstall.exe', 'dui-install.log') { Join-Path $t $f | Should -Not -Exist }
        Test-UninstallKey | Should -BeFalse
        $t | Should -Exist  # still holds the user's files
    }
}

Describe 'Rollback after a write failure' {
    It 'UI: retry fails again, exit rolls back' {
        $s = New-LockedTarget
        try {
            $p = Start-Installer $script:installer
            $w = Get-InstallerWindowElement -Process $p
            Wait-WelcomeReady $w
            Set-UiaValue (Find-UiaElement $w '安装路径') $s.Target
            Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
            Invoke-UiaElement (Find-UiaElement $w '是(Y)' -TimeoutSec 10)            # folder not empty
            Complete-Agreement $w
            Invoke-UiaElement (Find-UiaElement $w '重试(R)' -TimeoutSec 20)          # still locked
            Start-Sleep -Milliseconds 500
            Invoke-UiaElement (Find-UiaElement $w '退出(X)' -TimeoutSec 20)
            $p.WaitForExit(30000) | Should -BeTrue
            $s.Lock.Dispose()
            Assert-RolledBack $s.Target
        } finally { $s.Lock.Dispose(); Remove-TestInstall $s.Target }
    }

    It 'removes the sub folders it created (slow payload: filler\ is written before readme.txt fails)' {
        $s = New-LockedTarget
        try {
            $p = Start-ProcessDirect -FilePath (Get-TestInstaller -Slow) -Arguments @('/S', "/D=$($s.Target)") -PassThru
            $p.WaitForExit(120000) | Should -BeTrue
            $s.Lock.Dispose()
            Assert-RolledBack $s.Target
            Join-Path $s.Target 'filler' | Should -Not -Exist
            @(Get-ChildItem -LiteralPath $s.Target -Recurse).Count | Should -Be 2  # keep.txt + readme.txt only
        } finally { $s.Lock.Dispose(); Remove-TestInstall $s.Target }
    }

    It 'silent: aborts and rolls back' {
        $s = New-LockedTarget
        try {
            $p = Start-ProcessDirect -FilePath $script:installer -Arguments @('/S', "/D=$($s.Target)") -PassThru
            $p.WaitForExit(60000) | Should -BeTrue
            $s.Lock.Dispose()
            Assert-RolledBack $s.Target
        } finally { $s.Lock.Dispose(); Remove-TestInstall $s.Target }
    }
}

Describe 'Rollback on an upgrade (specs/006 FR-043)' {
    # The old version is gone by the time the new install fails, so the ordinary rollback message would
    # leave the user wondering where their program went. A native box says it instead.
    It 'chooses the legacy-specific failure message (FR-043)' {
        $target = Join-Path ([IO.Path]::GetTempPath()) ('abcd-rb-legacy-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Force $target | Out-Null
        Set-Content -LiteralPath (Join-Path $target 'readme.txt') -Value 'old readme' -NoNewline
        Set-Content -LiteralPath (Join-Path $target 'keep.txt') -Value 'user data' -NoNewline
        $lock = [IO.File]::Open((Join-Path $target 'readme.txt'), 'Open', 'ReadWrite', 'None')
        $record = Join-Path $env:TEMP 'abcd-install-failed.txt'
        Remove-Item $record -ErrorAction SilentlyContinue
        New-LegacyFixture -InstallDir $target -Uninstaller (Get-FixtureUninstaller 'ok') | Out-Null
        try {
            # Silent: the same write failure and the same .onInstFailed, without a box to dismiss.
            $p = Start-ProcessDirect -FilePath $script:installer -Arguments @('/S', "/D=$target") -TimeoutMs 120000
            $lock.Dispose()
            Assert-RolledBack $target
            Test-LegacyKey | Should -BeFalse
            # Which message the installer picked: the legacy one, not the ordinary failure text.
            (Get-Content $record -Raw).Trim() | Should -Be 'err.legacy'
        } finally {
            $lock.Dispose()
            Remove-Item $record -ErrorAction SilentlyContinue
            Remove-LegacyFixture
            Remove-TestInstall $target
        }
    }
}
