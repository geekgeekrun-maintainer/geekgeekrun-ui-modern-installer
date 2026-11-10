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
            Set-UiaValue (Find-UiaElement $w '安装路径') $s.Target
            Set-UiaToggle (Find-UiaElement $w '我已阅读并接受用户协议') $true
            Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
            Invoke-UiaElement (Find-UiaElement $w '是(Y)' -TimeoutSec 10)            # folder not empty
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
            $p = Start-Process (Get-TestInstaller -Slow) -ArgumentList '/S', "/D=$($s.Target)" -PassThru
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
            $p = Start-Process $script:installer -ArgumentList '/S', "/D=$($s.Target)" -PassThru
            $p.WaitForExit(60000) | Should -BeTrue
            $s.Lock.Dispose()
            Assert-RolledBack $s.Target
        } finally { $s.Lock.Dispose(); Remove-TestInstall $s.Target }
    }
}
