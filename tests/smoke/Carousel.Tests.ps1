# T060 (US2): the carousel follows install progress (FR-021): 4 slides switch at 25 / 50 / 75 %,
# in order, and stay on the last one (no wrap); there are no arrows or dot indicator (FR-022..024 removed).
# Uses the slow test installer (~25 s of visible progress).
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

    # Sample (slide, percent) pairs until the finish page appears.
    $script:samples = [System.Collections.Generic.List[object]]::new()
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt 90) {
        if (Find-UiaElement $script:w '完成安装(F)' -TimeoutSec 0 -Optional) { break }
        $status = Find-UiaElement $script:w '正在*' -Like -TimeoutSec 0 -Optional
        $value = try { Get-UiaValue $script:slide } catch { $null }
        if ($status -and $value -and $status.Current.Name -match '\((\d+)%\)') {
            $script:samples.Add([pscustomobject]@{ Slide = [int]($value -split '/')[0]; Percent = [int]$Matches[1] })
        }
        Start-Sleep -Milliseconds 100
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

    It 'shows every slide in order, without wrapping, ending on slide 4' {
        $script:samples.Count | Should -BeGreaterThan 20
        $order = @($script:samples | ForEach-Object Slide | Select-Object -Unique)
        ($order -join ',') | Should -Be '1,2,3,4'
        for ($i = 1; $i -lt $script:samples.Count; $i++) {
            $script:samples[$i].Slide | Should -BeGreaterOrEqual $script:samples[$i - 1].Slide
        }
    }

    It 'switches at 25 / 50 / 75 %' {
        foreach ($s in $script:samples) {
            # Slide k is shown from (k-1) x 25 % on; the two reads are not atomic, so allow 1 % of skew.
            $s.Percent | Should -BeGreaterOrEqual ((($s.Slide - 1) * 25) - 1) -Because "slide $($s.Slide) at $($s.Percent)%"
            if ($s.Slide -lt 4) {
                $s.Percent | Should -BeLessThan (($s.Slide * 25) + 2) -Because "slide $($s.Slide) at $($s.Percent)%"
            }
        }
    }
}
