# Build-helper tests (specs/020-build-path-portability). No CMake, no NSIS: every case runs in a temp
# directory, and the encoding cases run in a Windows PowerShell 5.1 child process because PowerShell 7
# decodes UTF-8 correctly even without the fix (it cannot prove the regression).
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    $script:repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
    . (Join-Path $script:repoRoot 'scripts\lib\BuildEnv.ps1')
    $script:tmpRoot = Join-Path ([IO.Path]::GetTempPath()) ('ggr-buildenv-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $script:tmpRoot | Out-Null
    $script:logMessages = [System.Collections.Generic.List[string]]::new()
    $script:captureLog = { param($message) $script:logMessages.Add($message) }

    function New-CaseRoot {
        param([string] $Name)
        $dir = Join-Path $script:tmpRoot $Name
        New-Item -ItemType Directory -Path $dir | Out-Null
        return $dir
    }

    function New-FakeCache {
        param([string] $BuildDir, [string] $RecordedRoot)
        New-Item -ItemType Directory -Force -Path $BuildDir | Out-Null
        $lines = @(
            '# This is the CMakeCache file.',
            "CMAKE_HOME_DIRECTORY:INTERNAL=$RecordedRoot",
            'BUILD_TESTING:BOOL=ON'
        )
        [IO.File]::WriteAllLines((Join-Path $BuildDir 'CMakeCache.txt'), $lines, (New-Object System.Text.UTF8Encoding($false)))
    }
}

AfterAll {
    if ($script:tmpRoot -and (Test-Path -LiteralPath $script:tmpRoot)) {
        Remove-Item -LiteralPath $script:tmpRoot -Recurse -Force
    }
}

Describe 'Get-CMakeCacheRoot' {
    It 'returns the recorded source dir and ignores a cache without one' {
        $root = New-CaseRoot 'cache-read'
        $build = Join-Path $root 'build'
        New-FakeCache -BuildDir $build -RecordedRoot 'E:\repo'
        Get-CMakeCacheRoot -CacheFile (Join-Path $build 'CMakeCache.txt') | Should -Be 'E:\repo'

        $broken = Join-Path $root 'broken'
        New-Item -ItemType Directory -Force -Path $broken | Out-Null
        Set-Content -LiteralPath (Join-Path $broken 'CMakeCache.txt') -Value '# nothing useful'
        Get-CMakeCacheRoot -CacheFile (Join-Path $broken 'CMakeCache.txt') | Should -BeNullOrEmpty
        Get-CMakeCacheRoot -CacheFile (Join-Path $root 'missing\CMakeCache.txt') | Should -BeNullOrEmpty
    }
}

Describe 'Resolve-BuildDirForPath' {
    BeforeEach {
        $script:logMessages.Clear()
    }

    It 'keeps a cache recorded for this path, ignoring case and slash direction' {
        $root = New-CaseRoot 'same-path'
        $build = Join-Path $root 'build\win32-release'
        New-FakeCache -BuildDir $build -RecordedRoot ($root.ToUpperInvariant() -replace '\\', '/')

        $result = Resolve-BuildDirForPath -BuildDir $build -RepoRoot $root -Log $script:captureLog

        $result | Should -Be $build
        Test-Path -LiteralPath (Join-Path $build 'CMakeCache.txt') | Should -BeTrue
        $script:logMessages.Count | Should -Be 0
    }

    It 'leaves a missing build dir alone' {
        $root = New-CaseRoot 'no-build'
        $build = Join-Path $root 'build\win32-release'
        $result = Resolve-BuildDirForPath -BuildDir $build -RepoRoot $root
        $result | Should -Be $build
        Test-Path -LiteralPath $build | Should -BeFalse
    }

    It 'parks a cache recorded for another path under @hash8 and reports it' {
        $root = New-CaseRoot 'other-path'
        $build = Join-Path $root 'build\win32-release'
        $other = 'Y:\nsis-modern-ui-demo'
        New-FakeCache -BuildDir $build -RecordedRoot $other

        $result = Resolve-BuildDirForPath -BuildDir $build -RepoRoot $root -Log $script:captureLog

        $result | Should -Be $build
        Test-Path -LiteralPath $build | Should -BeFalse
        Test-Path -LiteralPath ('{0}@{1}' -f $build, (Get-PathFingerprint -Path $other)) | Should -BeTrue
        ($script:logMessages -join "`n") | Should -Match 'parked'
    }

    It 'restores the parked cache that belongs to this path' {
        $root = New-CaseRoot 'restore'
        $build = Join-Path $root 'build\win32-release'
        $mine = '{0}@{1}' -f $build, (Get-PathFingerprint -Path $root)
        New-Item -ItemType Directory -Force -Path $mine | Out-Null
        Set-Content -LiteralPath (Join-Path $mine 'marker.txt') -Value 'warm'

        $result = Resolve-BuildDirForPath -BuildDir $build -RepoRoot $root -Log $script:captureLog

        $result | Should -Be $build
        Test-Path -LiteralPath (Join-Path $build 'marker.txt') | Should -BeTrue
        Test-Path -LiteralPath $mine | Should -BeFalse
        ($script:logMessages -join "`n") | Should -Match 'restored'
    }

    It 'parks and restores in one call when both caches exist' {
        $root = New-CaseRoot 'swap'
        $build = Join-Path $root 'build\win32-release'
        $other = 'Y:\nsis-modern-ui-demo'
        New-FakeCache -BuildDir $build -RecordedRoot $other
        $mine = '{0}@{1}' -f $build, (Get-PathFingerprint -Path $root)
        New-Item -ItemType Directory -Force -Path $mine | Out-Null
        Set-Content -LiteralPath (Join-Path $mine 'marker.txt') -Value 'warm'

        Resolve-BuildDirForPath -BuildDir $build -RepoRoot $root | Out-Null

        Test-Path -LiteralPath (Join-Path $build 'marker.txt') | Should -BeTrue
        Test-Path -LiteralPath ('{0}@{1}' -f $build, (Get-PathFingerprint -Path $other)) | Should -BeTrue
    }

    It 'adds a timestamp instead of overwriting an existing parked cache' {
        $root = New-CaseRoot 'collision'
        $build = Join-Path $root 'build\win32-release'
        $other = 'Y:\nsis-modern-ui-demo'
        New-FakeCache -BuildDir $build -RecordedRoot $other
        $parked = '{0}@{1}' -f $build, (Get-PathFingerprint -Path $other)
        New-Item -ItemType Directory -Force -Path $parked | Out-Null
        Set-Content -LiteralPath (Join-Path $parked 'marker.txt') -Value 'older'

        Resolve-BuildDirForPath -BuildDir $build -RepoRoot $root | Out-Null

        @(Get-ChildItem -LiteralPath (Split-Path -Parent $build) -Directory |
            Where-Object Name -Like ('win32-release@' + (Get-PathFingerprint -Path $other) + '*')).Count | Should -Be 2
        Get-Content -LiteralPath (Join-Path $parked 'marker.txt') -Encoding utf8 | Should -Be 'older'
    }

    It 'treats a cache without CMAKE_HOME_DIRECTORY as no cache and keeps going' {
        $root = New-CaseRoot 'broken-cache'
        $build = Join-Path $root 'build\win32-release'
        New-Item -ItemType Directory -Force -Path $build | Out-Null
        Set-Content -LiteralPath (Join-Path $build 'CMakeCache.txt') -Value '# nothing useful'

        $result = Resolve-BuildDirForPath -BuildDir $build -RepoRoot $root -Log $script:captureLog

        $result | Should -Be $build
        Test-Path -LiteralPath (Join-Path $build 'CMakeCache.txt') | Should -BeTrue
        $script:logMessages.Count | Should -Be 0
    }
}

Describe 'Script file reads' {
    It 'reads every file with an explicit encoding in the build scripts' {
        $files = @(
            'scripts\build.ps1',
            'scripts\check-assets.ps1',
            'scripts\verify-manifest.ps1',
            'scripts\lib\BuildEnv.ps1'
        )
        $offenders = @()
        foreach ($rel in $files) {
            $path = Join-Path $script:repoRoot $rel
            $lineNo = 0
            foreach ($line in (Get-Content -LiteralPath $path -Encoding utf8)) {
                $lineNo++
                if ($line -match '^\s*#') { continue }
                if ($line -match '\bGet-Content\b' -and $line -notmatch '-Encoding\b') {
                    $offenders += ('{0}:{1}: {2}' -f $rel, $lineNo, $line.Trim())
                }
            }
        }
        $offenders | Should -BeNullOrEmpty -Because ('Get-Content without -Encoding decodes UTF-8 as ANSI under Windows PowerShell 5.1: ' + ($offenders -join ' | '))
    }
}

Describe 'UTF-8 decoding under Windows PowerShell 5.1' {
    It 'reads a BOM-less UTF-8 JSON with Chinese text' {
        $ps51 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        if (-not (Test-Path -LiteralPath $ps51)) {
            Set-ItResult -Skipped -Because 'Windows PowerShell 5.1 is not installed on this machine'
            return
        }
        $root = New-CaseRoot 'ps51-json'
        $json = Join-Path $root 'product.json'
        $expected = 'BOSS 炸弹 - 自动开聊BOSS，助力每位打工人求职！'
        [IO.File]::WriteAllText($json, ('{ "description": "' + $expected + '" }'), (New-Object System.Text.UTF8Encoding($false)))
        $out = Join-Path $root 'out.txt'
        $helper = Join-Path $script:repoRoot 'scripts\lib\BuildEnv.ps1'
        $cmd = @"
. '$helper'
`$o = Read-Utf8Text -Path '$json' | ConvertFrom-Json
[IO.File]::WriteAllText('$out', `$o.description, (New-Object System.Text.UTF8Encoding(`$false)))
"@
        & $ps51 -NoProfile -ExecutionPolicy Bypass -Command $cmd | Out-Null
        $LASTEXITCODE | Should -Be 0
        [IO.File]::ReadAllText($out, [Text.Encoding]::UTF8) | Should -Be $expected
    }

    It 'reads a BOM-less UTF-8 XML attribute with Chinese text' {
        $ps51 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        if (-not (Test-Path -LiteralPath $ps51)) {
            Set-ItResult -Skipped -Because 'Windows PowerShell 5.1 is not installed on this machine'
            return
        }
        $root = New-CaseRoot 'ps51-xml'
        $xml = Join-Path $root 'skin.xml'
        [IO.File]::WriteAllText($xml, '<Window text="安装程序" />', (New-Object System.Text.UTF8Encoding($false)))
        $out = Join-Path $root 'out.txt'
        $helper = Join-Path $script:repoRoot 'scripts\lib\BuildEnv.ps1'
        $cmd = @"
. '$helper'
`$t = Read-Utf8Text -Path '$xml'
[IO.File]::WriteAllText('$out', `$t, (New-Object System.Text.UTF8Encoding(`$false)))
"@
        & $ps51 -NoProfile -ExecutionPolicy Bypass -Command $cmd | Out-Null
        $LASTEXITCODE | Should -Be 0
        [IO.File]::ReadAllText($out, [Text.Encoding]::UTF8) | Should -Be '<Window text="安装程序" />'
    }
}
