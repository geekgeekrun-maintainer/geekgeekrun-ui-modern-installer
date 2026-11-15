# specs/019-install-preclean-locked-files: a destination that cannot be written is moved to a unique
# install-side tombstone before extraction. The success path uses GGR_INSTALL_TOMBSTONE_TEST so the test
# does not depend on a particular share mode; the failure path uses a real FileShare.Read handle.
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Smoke.psm1') -Force
    $script:installer = Get-TestInstaller
    $script:startedAt = Get-Date
    function script:New-Log {
        Join-Path ([IO.Path]::GetTempPath()) ('install-lock-' + [guid]::NewGuid().ToString('N') + '.txt')
    }
    function script:Wait-Install([Diagnostics.Process] $Process) {
        $Process.WaitForExit(120000) | Should -BeTrue
    }
    function script:PendingUnder([string] $Path) {
        $pending = @()
        try {
            $pending = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' `
                -Name PendingFileRenameOperations -ErrorAction Stop).PendingFileRenameOperations
        } catch { }
        @($pending | Where-Object { $_ -like "*$Path*" }).Count
    }
}

AfterAll { Stop-TestProcesses }

Describe 'Install-side preclean' {
    It 'moves a destination that cannot be written to a unique tombstone and installs' {
        $target = New-TestTarget 'preclean'
        $log = New-Log
        try {
            New-Item -ItemType Directory -Force $target | Out-Null
            Set-Content (Join-Path $target 'abcd.exe') 'old'
            $before = (Get-Item (Join-Path $target 'abcd.exe')).Length
            $p = Start-ProcessDirect -FilePath $script:installer `
                -Arguments @('/S', "/D=$target") `
                -Environment @{ GGR_INSTALL_TOMBSTONE_TEST = 'abcd.exe'; GGR_INSTALL_LOCK_LOG = $log } `
                -PassThru
            Wait-Install $p
            $p.ExitCode | Should -Be 0
            (Join-Path $target 'abcd.exe') | Should -Exist
            (Get-Item (Join-Path $target 'abcd.exe')).Length | Should -BeGreaterThan $before
            (Get-Content (Join-Path $target 'abcd.exe') -Raw) | Should -Not -Be 'old'
            $log | Should -Exist
            (Get-Content -LiteralPath $log -Raw) | Should -Match 'tombstoned: .*abcd\.exe'
            @(Get-ChildItem -LiteralPath (Split-Path $target -Parent) -Directory -Filter '.ggr-install-*' `
                -ErrorAction SilentlyContinue).Count | Should -Be 0
            PendingUnder $target | Should -Be 0
        } finally {
            Remove-TestInstall $target
            Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
        }
    }

    It 'moves a read-only destination out of the way before extraction' {
        $target = New-TestTarget 'preclean-readonly'
        $log = New-Log
        try {
            New-Item -ItemType Directory -Force $target | Out-Null
            $old = Join-Path $target 'abcd.exe'
            Set-Content $old 'old'
            Set-ItemProperty -LiteralPath $old -Name IsReadOnly -Value $true
            $before = (Get-Item $old).Length
            $p = Start-ProcessDirect -FilePath $script:installer `
                -Arguments @('/S', "/D=$target") `
                -Environment @{ GGR_INSTALL_LOCK_LOG = $log } `
                -PassThru
            Wait-Install $p
            $p.ExitCode | Should -Be 0
            (Join-Path $target 'abcd.exe') | Should -Exist
            (Get-Item (Join-Path $target 'abcd.exe')).Length | Should -BeGreaterThan $before
            $log | Should -Exist
            (Get-Content -LiteralPath $log -Raw) | Should -Match 'tombstoned: .*abcd\.exe'
            PendingUnder $target | Should -Be 0
        } finally {
            Remove-TestInstall $target
            Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
        }
    }

    It 'keeps an un-renamable locked file, logs its holder, and aborts a silent install' {
        $target = New-TestTarget 'preclean-locked'
        $log = New-Log
        New-Item -ItemType Directory -Force $target | Out-Null
        $lockPath = Join-Path $target 'abcd.exe'
        Set-Content $lockPath 'old'
        $lock = [IO.File]::Open($lockPath, 'Open', 'Read', 'Read')   # denies write and delete
        try {
            $p = Start-ProcessDirect -FilePath $script:installer `
                -Arguments @('/S', "/D=$target") `
                -Environment @{ GGR_INSTALL_LOCK_LOG = $log } `
                -PassThru
            Wait-Install $p
            $p.ExitCode | Should -Not -Be 0
            $lockPath | Should -Exist
            $log | Should -Exist
            $text = Get-Content -LiteralPath $log -Raw
            $text | Should -Match 'locked: .*abcd\.exe'
            $text | Should -Match 'holders: \d+\|'
            PendingUnder $target | Should -Be 0
        } finally {
            $lock.Dispose()
            Remove-TestInstall $target
            Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
        }
    }
}
