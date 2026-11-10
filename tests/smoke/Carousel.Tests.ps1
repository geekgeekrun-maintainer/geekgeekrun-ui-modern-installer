# T060 (US2): automatic rotation every 5 s dwell + 0.4 s slide (FR-021, SC-003), wrap-around, manual next
# with timer restart (FR-022/024). Uses the slow test installer and DUI_MOTION=on so it does not depend on
# the machine's "Animation effects" setting.
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Smoke.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Uia.psm1') -Force
    $script:target = New-TestTarget 'carousel'
    $script:p = Start-Installer (Get-TestInstaller -Slow) -Environment @{ DUI_AUTOMATION = '1'; DUI_MOTION = 'on' }
    $script:w = Get-InstallerWindowElement -Process $script:p
    Set-UiaValue (Find-UiaElement $script:w '安装路径') $script:target
    Set-UiaToggle (Find-UiaElement $script:w '我已阅读并接受用户协议') $true
    Invoke-UiaElement (Find-UiaElement $script:w '开始安装(I)')
    $script:slide = Find-UiaElement $script:w '产品介绍' -TimeoutSec 10

    function Wait-SlideChange([string] $from, [int] $timeoutSec = 8) {
        $sw = [Diagnostics.Stopwatch]::StartNew()
        while ($sw.Elapsed.TotalSeconds -lt $timeoutSec) {
            $v = Get-UiaValue $script:slide
            if ($v -ne $from) { return [pscustomobject]@{ Value = $v; Seconds = $sw.Elapsed.TotalSeconds } }
            Start-Sleep -Milliseconds 25
        }
        throw "slide did not change from $from within $timeoutSec s"
    }
}

AfterAll {
    if ($script:p -and -not $script:p.HasExited) { $script:p.Kill(); $script:p.WaitForExit(5000) | Out-Null }
    Remove-TestInstall $script:target
}

Describe 'Carousel' {
    It 'starts on slide 1 of 4' {
        Get-UiaValue $script:slide | Should -Be '1/4'
    }

    It 'advances automatically with a 5.4 s period (5 s dwell + 0.4 s slide)' {
        $first = Wait-SlideChange '1/4'
        $first.Value | Should -Be '2/4'
        $second = Wait-SlideChange '2/4'
        $second.Value | Should -Be '3/4'
        $second.Seconds | Should -BeGreaterThan 5.1
        $second.Seconds | Should -BeLessThan 5.7
    }

    It 'responds to "下一张" immediately and restarts the 5 s timer' {
        $before = Get-UiaValue $script:slide
        $sw = [Diagnostics.Stopwatch]::StartNew()
        Invoke-UiaElement (Find-UiaElement $script:w '下一张')
        $changed = Wait-SlideChange $before 2
        $changed.Seconds | Should -BeLessThan 1.0
        $after = Wait-SlideChange $changed.Value 8
        $sw.Elapsed.TotalSeconds | Should -BeGreaterThan 5.1   # not the old schedule
    }

    It 'wraps from the last slide to the first' {
        Invoke-UiaElement (Find-UiaElement $script:w '第 4 张')
        Wait-Until { (Get-UiaValue $script:slide) -eq '4/4' } -TimeoutSec 3 -Message 'slide 4'
        Invoke-UiaElement (Find-UiaElement $script:w '下一张')
        Wait-Until { (Get-UiaValue $script:slide) -eq '1/4' } -TimeoutSec 3 -Message 'wrap to slide 1'
    }
}
