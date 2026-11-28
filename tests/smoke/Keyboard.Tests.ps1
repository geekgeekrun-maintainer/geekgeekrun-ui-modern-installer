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
    Wait-WelcomeReady $script:w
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
    function Post-Char([char] $ch) {
        [void][DuiTest.Win32]::PostMessage($script:h, 0x0102, [IntPtr][int][char]::ToLower($ch), [IntPtr]1)  # WM_CHAR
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
    Stop-TestProcesses
    Remove-TestInstall $script:target
}

Describe 'Keyboard' {
    It 'Tab walks path -> browse -> desktop shortcut -> install' {
        $expected = @('安装路径', '浏览(B)', '创建桌面快捷方式(D)', '开始安装(I)')
        $seen = @(foreach ($i in 1..4) { Post-Key 0x09; Get-FocusedName })
        # The cycle may start anywhere: rotate it so it begins at the path box.
        $start = [array]::IndexOf($seen, '安装路径')
        $start | Should -BeGreaterOrEqual 0
        $rotated = @($seen[$start..3]) + @(if ($start -gt 0) { $seen[0..($start - 1)] })
        ($rotated -join '>') | Should -Be ($expected -join '>')
        Post-Key 0x09
        Get-FocusedName | Should -Be $seen[0]  # wraps around
    }

    It 'Alt+D toggles the desktop shortcut (checked by default)' {
        $chk = Find-UiaElement $script:w '创建桌面快捷方式(D)'
        Get-UiaToggle $chk | Should -BeTrue
        Post-Alt 'D'
        Get-UiaToggle $chk | Should -BeFalse     # left unchecked: the install below creates no desktop shortcut
    }

    It 'Alt+L (a hidden page''s mnemonic) does nothing on the welcome page' {
        # On the welcome page Alt+L (finish page's "立刻启动") must do nothing.
        Post-Alt 'L'
        $script:p.HasExited | Should -BeFalse
        Find-UiaElement $script:w '开始安装(I)' | Should -Not -BeNullOrEmpty
    }

    It 'Esc asks to exit with "否(N)" as the default; N (without Alt) answers it' {
        Post-Key 0x1B
        Find-UiaElement $script:w '确定要退出 ABCD 的安装吗？' -TimeoutSec 5 | Should -Not -BeNullOrEmpty
        Get-FocusedName | Should -Be '否(N)'
        Post-Char 'N'
        Wait-Until { -not (Find-UiaElement $script:w '确定要退出*' -Like -TimeoutSec 1 -Optional) } -TimeoutSec 5 -Message 'exit dialog closed'
        $script:p.HasExited | Should -BeFalse
    }

    It 'Esc and the dialog close button both dismiss the exit question' {
        Post-Key 0x1B
        Find-UiaElement $script:w '确定要退出*' -Like -TimeoutSec 5 | Out-Null
        Post-Key 0x1B
        Wait-Until { -not (Find-UiaElement $script:w '确定要退出*' -Like -TimeoutSec 1 -Optional) } -TimeoutSec 5 -Message 'closed by Esc'
        Post-Key 0x1B
        Invoke-UiaElement (Find-UiaElement $script:w '关闭对话框' -TimeoutSec 5)
        Wait-Until { -not (Find-UiaElement $script:w '确定要退出*' -Like -TimeoutSec 1 -Optional) } -TimeoutSec 5 -Message 'closed by X'
        $script:p.HasExited | Should -BeFalse
    }

    It 'Enter opens the agreement window; Esc in it declines and keeps the welcome page' {
        for ($i = 0; $i -lt 10 -and (Get-FocusedName) -ne '安装路径'; $i++) { Post-Key 0x09 }
        Post-Key 0x0D
        $a = Get-AgreementWindow $script:w
        $ah = [IntPtr]$a.Current.NativeWindowHandle
        Start-Sleep -Milliseconds 500
        [void][DuiTest.Win32]::PostMessage($ah, 0x0100, [IntPtr]0x1B, [IntPtr]1)            # Esc to the agreement window
        [void][DuiTest.Win32]::PostMessage($ah, 0x0101, [IntPtr]0x1B, [IntPtr]0xC0000001)
        Wait-Until { -not (Get-AgreementWindow $script:w -TimeoutSec 0 -Optional) } -TimeoutSec 5 -Message 'agreement declined'
        # specs/014 FR-004: declining asks whether to quit; "否" goes back to the welcome page.
        Invoke-UiaElement (Find-UiaElement $script:w '否(N)' -TimeoutSec 10)
        Find-UiaElement $script:w '开始安装(I)' | Should -Not -BeNullOrEmpty
        Join-Path $script:target 'abcd.exe' | Should -Not -Exist
    }

    It 'Enter in the path box starts the install; Alt+F finishes' -Tag NonElevated {
        # Tab until the path box has focus (Enter on a focused button would activate that button instead).
        for ($i = 0; $i -lt 10 -and (Get-FocusedName) -ne '安装路径'; $i++) { Post-Key 0x09 }
        Get-FocusedName | Should -Be '安装路径'
        Post-Key 0x0D
        Complete-Agreement $script:w
        Find-UiaElement $script:w '完成安装(F)' -TimeoutSec 60 | Should -Not -BeNullOrEmpty
        Post-Alt 'F'
        $script:p.WaitForExit(10000) | Should -BeTrue
        Join-Path $script:target 'abcd.exe' | Should -Exist
    }
}
