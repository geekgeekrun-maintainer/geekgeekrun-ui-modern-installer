# T069 (US5): keyboard-only operation (FR-051, SC-006).
# Keys are *posted to the installer window* (WM_KEYDOWN / WM_SYSCHAR) instead of being typed system-wide:
# that exercises the plug-in's real keyboard path (GetMessage hook -> DuiLib pre-translation -> Tab /
# Enter / Alt+X handling) without needing the foreground and without ever typing into other applications.
# Keyboard focus is read from the MSAA focused state (UIA HasKeyboardFocus).
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Smoke.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Uia.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Win32.psm1') -Force

    $script:target = New-TestTarget 'keyboard'
    $script:p = Start-Installer (Get-TestInstaller)
    $script:w = Get-InstallerWindowElement -Process $script:p
    $script:h = Wait-InstallerWindow -Process $script:p
    Set-UiaValue (Find-UiaElement $script:w '安装路径') $script:target

    function Post-Key([int] $vk) {
        [void][DuiTest.Win32]::PostMessage($script:h, 0x0100, [IntPtr]$vk, [IntPtr]1)            # WM_KEYDOWN
        [void][DuiTest.Win32]::PostMessage($script:h, 0x0101, [IntPtr]$vk, [IntPtr]0xC0000001)   # WM_KEYUP
        Start-Sleep -Milliseconds 200
    }
    function Post-Alt([char] $ch) {
        [void][DuiTest.Win32]::PostMessage($script:h, 0x0106, [IntPtr][int][char]::ToLower($ch), [IntPtr]0x20000001)  # WM_SYSCHAR
        Start-Sleep -Milliseconds 300
    }
    function Get-FocusedName {
        foreach ($e in Get-UiaElements $script:w) {
            if (-not $e.Current.HasKeyboardFocus) { continue }
            # A focused DuiLib edit is backed by a native popup EDIT whose UIA name is its text.
            if ($e.Current.ControlType -eq [System.Windows.Automation.ControlType]::Edit -or
                $e.Current.Name -eq $script:target) { return '安装路径' }
            return $e.Current.Name
        }
        return $null
    }
}

AfterAll {
    if ($script:p -and -not $script:p.HasExited) { $script:p.Kill(); $script:p.WaitForExit(5000) | Out-Null }
    Remove-TestInstall $script:target
}

Describe 'Keyboard' {
    It 'Tab walks path -> browse -> agreement -> licence link -> install' {
        $expected = @('安装路径', '浏览(B)', '我已阅读并接受用户协议', '用户协议', '开始安装(I)')
        $seen = @(foreach ($i in 1..5) { Post-Key 0x09; Get-FocusedName })
        # The cycle may start anywhere: rotate it so it begins at the path box.
        $start = [array]::IndexOf($seen, '安装路径')
        $start | Should -BeGreaterOrEqual 0
        $rotated = @($seen[$start..4]) + @(if ($start -gt 0) { $seen[0..($start - 1)] })
        ($rotated -join '>') | Should -Be ($expected -join '>')
        Post-Key 0x09
        Get-FocusedName | Should -Be $seen[0]  # wraps around
    }

    It 'Alt+A toggles the agreement' {
        $chk = Find-UiaElement $script:w '我已阅读并接受用户协议'
        $before = Get-UiaToggle $chk
        Post-Alt 'A'
        Get-UiaToggle $chk | Should -Be (-not $before)
        if (-not (Get-UiaToggle $chk)) { Post-Alt 'A' }
        Get-UiaToggle $chk | Should -BeTrue
    }

    It 'Alt+L (a hidden page''s mnemonic) does nothing on the welcome page' {
        # On the welcome page Alt+L (finish page's "立刻启动") must do nothing.
        Post-Alt 'L'
        $script:p.HasExited | Should -BeFalse
        Find-UiaElement $script:w '开始安装(I)' | Should -Not -BeNullOrEmpty
    }

    It 'Enter in the path box starts the install; Alt+F finishes' {
        # Tab until the path box has focus (Enter on a focused button would activate that button instead).
        for ($i = 0; $i -lt 10 -and (Get-FocusedName) -ne '安装路径'; $i++) { Post-Key 0x09 }
        Get-FocusedName | Should -Be '安装路径'
        Post-Key 0x0D
        Find-UiaElement $script:w '完成安装(F)' -TimeoutSec 60 | Should -Not -BeNullOrEmpty
        Set-UiaToggle (Find-UiaElement $script:w '创建桌面快捷方式(D)') $false
        Post-Alt 'F'
        $script:p.WaitForExit(10000) | Should -BeTrue
        Join-Path $script:target 'abcd.exe' | Should -Exist
    }
}
