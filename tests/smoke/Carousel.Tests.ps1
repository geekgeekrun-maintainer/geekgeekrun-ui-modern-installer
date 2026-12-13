# T060 (US2): the carousel is time-driven (FR-021): it advances every 4 s and wraps after the last
# slide; there are no arrows or dot indicator (FR-022..024 removed). Uses the slow test installer
# (~25 s of visible progress), which is long enough for the 4 slides plus a wrap.
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Smoke.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Uia.psm1') -Force
    $script:target = New-TestTarget 'carousel'
    $script:p = Start-Installer (Get-TestInstaller -Slow)
    $script:w = Get-InstallerWindowElement -Process $script:p
    Wait-WelcomeReady $script:w
    Set-UiaValue (Find-UiaElement $script:w '安装路径') $script:target
    Invoke-UiaElement (Find-UiaElement $script:w '开始安装(I)')
    Complete-Agreement $script:w
    $script:slide = Find-UiaElement $script:w '产品介绍' -TimeoutSec 10
    $script:firstValue = Get-UiaValue $script:slide

    # Sample (slide, elapsed seconds) until the finish page appears.
    $script:samples = [System.Collections.Generic.List[object]]::new()
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt 90) {
        if (Find-UiaElement $script:w '完成安装(F)' -TimeoutSec 0 -Optional) { break }
        $value = try { Get-UiaValue $script:slide } catch { $null }
        if ($value -match '^(\d+)/') {
            $script:samples.Add([pscustomobject]@{ Slide = [int]$Matches[1]; At = $sw.Elapsed.TotalSeconds })
        }
        Start-Sleep -Milliseconds 100
    }

    function script:Get-SlideChanges {
        $changes = @()
        for ($i = 1; $i -lt $script:samples.Count; $i++) {
            if ($script:samples[$i].Slide -ne $script:samples[$i - 1].Slide) { $changes += $script:samples[$i] }
        }
        $changes
    }
}

AfterAll {
    if ($script:p -and -not $script:p.HasExited) { $script:p.Kill(); $script:p.WaitForExit(5000) | Out-Null }
    Stop-TestProcesses
    Remove-TestInstall $script:target
}

Describe 'Carousel' {
    It 'starts on slide 1 of 4' {
        $script:firstValue | Should -Be '1/4'
    }

    It 'has no arrows or dot indicator' {
        Find-UiaElement $script:w '上一张' -TimeoutSec 0 -Optional | Should -BeNullOrEmpty
        Find-UiaElement $script:w '下一张' -TimeoutSec 0 -Optional | Should -BeNullOrEmpty
        Find-UiaElement $script:w '第 1 张' -TimeoutSec 0 -Optional | Should -BeNullOrEmpty
    }

    It 'advances in order and wraps after slide 4' {
        $changes = @(Get-SlideChanges)
        $changes.Count | Should -BeGreaterOrEqual 4
        for ($i = 1; $i -lt $changes.Count; $i++) {
            $expected = ($changes[$i - 1].Slide % 4) + 1
            $changes[$i].Slide | Should -Be $expected
        }
        ($changes | ForEach-Object Slide) -join ',' | Should -Match '(^|,)4,1(,|$)'
    }

    It 'switches every 4 s' {
        $changes = @(Get-SlideChanges)
        $changes.Count | Should -BeGreaterOrEqual 4
        for ($i = 1; $i -lt $changes.Count; $i++) {
            $delta = $changes[$i].At - $changes[$i - 1].At
            $delta | Should -BeGreaterThan 3.5
            $delta | Should -BeLessThan 4.5
        }
    }
}
