# Native NSIS wizard fallback (USE_NSIS_NATIVE_UI=1, or modern UI init failure).
# Covers the native installer/uninstaller pages required by the product and the fallback from DuiInstaller.
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Smoke.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Uia.psm1') -Force
    $script:installer = Get-TestInstaller
    $script:AE = [System.Windows.Automation.AutomationElement]
    if (-not ('NativeUiTest.W' -as [type])) {
        Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices; using System.Text;
namespace NativeUiTest {
  public static class W {
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, string l);
    [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern IntPtr GetDlgItem(IntPtr h, int id);
    public const uint WM_SETTEXT = 0xC, BM_GETCHECK = 0xF0, BM_CLICK = 0xF5;
  }
}
'@
    }
    function script:Get-ProcessWindows([int] $ProcessId) {
        $cond = New-Object System.Windows.Automation.PropertyCondition ($script:AE::ProcessIdProperty, $ProcessId)
        @($script:AE::RootElement.FindAll([System.Windows.Automation.TreeScope]::Children, $cond))
    }
    function script:Wait-NativeWindow([int] $ProcessId, [string] $ControlName, [int] $TimeoutSec = 20) {
        $deadline = (Get-Date).AddSeconds($TimeoutSec)
        do {
            foreach ($w in Get-ProcessWindows $ProcessId) {
                if ($w.Current.ClassName -eq '#32770' -and (Find-Control $w $ControlName)) { return $w }
            }
            Start-Sleep -Milliseconds 150
        } while ((Get-Date) -lt $deadline)
        throw "Native NSIS window with '$ControlName' not found for pid $ProcessId"
    }
    function script:Get-Control($Window, [string] $Name) {
        foreach ($e in Get-UiaElements $Window) {
            if ($e.Current.Name -eq $Name) { return $e }
        }
        return $null
    }
    function script:Find-Control($Window, [string] $Name) { Get-Control $Window $Name }
    function script:ControlState($Window, [string] $Name) {
        $e = Get-Control $Window $Name
        if (-not $e) { throw "Native control '$Name' not found" }
        [int][NativeUiTest.W]::SendMessage([IntPtr]$e.Current.NativeWindowHandle, [NativeUiTest.W]::BM_GETCHECK, [IntPtr]::Zero, [IntPtr]::Zero)
    }
    function script:Click-Control($Window, [string] $Name) {
        $e = Get-Control $Window $Name
        if (-not $e) { throw "Native control '$Name' not found" }
        [void][NativeUiTest.W]::PostMessage([IntPtr]$e.Current.NativeWindowHandle, [NativeUiTest.W]::BM_CLICK, [IntPtr]::Zero, [IntPtr]::Zero)
    }
    function script:Click-MessageBoxButton([int] $ProcessId, [string] $NameLike) {
        $deadline = (Get-Date).AddSeconds(10)
        do {
            foreach ($w in Get-ProcessWindows $ProcessId) {
                foreach ($e in Get-UiaElements $w) {
                    if ($e.Current.ClassName -eq 'Button' -and $e.Current.Name -like $NameLike) {
                        [void][NativeUiTest.W]::PostMessage([IntPtr]$e.Current.NativeWindowHandle, [NativeUiTest.W]::BM_CLICK, [IntPtr]::Zero, [IntPtr]::Zero)
                        return
                    }
                }
            }
            Start-Sleep -Milliseconds 150
        } while ((Get-Date) -lt $deadline)
        throw "Message box button '$NameLike' not found"
    }
    function script:Set-EditText($Window, [string] $Text) {
        foreach ($e in Get-UiaElements $Window) {
            if ($e.Current.ClassName -eq 'Edit') {
                [void][NativeUiTest.W]::SendMessage([IntPtr]$e.Current.NativeWindowHandle, [NativeUiTest.W]::WM_SETTEXT, [IntPtr]::Zero, $Text)
                return
            }
        }
        throw 'Native path edit not found'
    }
    function script:Click-OkButton($Window) {
        $hwnd = [IntPtr]$Window.Current.NativeWindowHandle
        $ok = [NativeUiTest.W]::GetDlgItem($hwnd, 1)
        if ($ok -eq [IntPtr]::Zero) { throw 'Native IDOK button not found' }
        [void][NativeUiTest.W]::PostMessage($hwnd, 0x111, [IntPtr]1, $ok)
    }
    function script:Click-BackButton($Window) {
        $hwnd = [IntPtr]$Window.Current.NativeWindowHandle
        $back = [NativeUiTest.W]::GetDlgItem($hwnd, 3)
        if ($back -eq [IntPtr]::Zero) { throw 'Native Back button not found' }
        [void][NativeUiTest.W]::PostMessage($hwnd, 0x111, [IntPtr]3, $back)
    }
    function script:Click-CancelButton($Window) {
        $hwnd = [IntPtr]$Window.Current.NativeWindowHandle
        $cancel = [NativeUiTest.W]::GetDlgItem($hwnd, 2)
        if ($cancel -eq [IntPtr]::Zero) { throw 'Native Cancel button not found' }
        [void][NativeUiTest.W]::PostMessage($hwnd, 0x111, [IntPtr]2, $cancel)
    }
    function script:Click-CloseButton($Window) {
        foreach ($e in Get-UiaElements $Window) {
            if ($e.Current.ClassName -eq 'Button' -and ($e.Current.Name -like '关闭*' -or $e.Current.Name -like '完成*')) {
                [void][NativeUiTest.W]::PostMessage([IntPtr]$e.Current.NativeWindowHandle, [NativeUiTest.W]::BM_CLICK, [IntPtr]::Zero, [IntPtr]::Zero)
                return
            }
        }
        throw 'Native close/finish button not found'
    }
}

AfterAll {
    if ($env:USE_NSIS_NATIVE_UI) { $env:USE_NSIS_NATIVE_UI = $null }
    if ($env:ABCD_FORCE_UI_FAIL) { $env:ABCD_FORCE_UI_FAIL = $null }
}

Describe 'Native NSIS wizard' {
    It 'USE_NSIS_NATIVE_UI=1 keeps the required installer/uninstaller controls and finish actions' {
        $target = New-TestTarget 'native'
        $cfg = Join-Path ([IO.Path]::GetTempPath()) ('abcd-native-cfg-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Force $cfg | Out-Null
        Set-Content (Join-Path $cfg 'settings.ini') 'x'
        $finishOpen = Join-Path ([IO.Path]::GetTempPath()) 'abcd-finish-open.txt'
        $unUrl = Join-Path ([IO.Path]::GetTempPath()) 'abcd-uninstall-url.txt'
        $unShortcut = Join-Path ([IO.Path]::GetTempPath()) 'abcd-feedback.url'
        Remove-Item $finishOpen, $unUrl, $unShortcut -ErrorAction SilentlyContinue
        $env:USE_NSIS_NATIVE_UI = '1'
        $env:ABCD_CLEAN_DIR = $cfg
        $p = $null
        $un = $null
        try {
            $p = Start-ProcessDirect -FilePath $script:installer -Arguments @('/LANG=2052', "/D=$target") `
                -Environment @{ USE_NSIS_NATIVE_UI = '1'; ABCD_CLEAN_DIR = $cfg; ABCD_FLAG_DIR = (New-FlagDir); GGR_FLAG_DIR = (New-FlagDir) } -PassThru
            # Native wizard starts on MUI2's welcome page; Back from the directory page returns here.
            $welcome = Wait-NativeWindow $p.Id '下一步(N) >'
            @(Get-UiaElements $welcome | Where-Object { $_.Current.Name -like '*欢迎*' }) | Should -Not -BeNullOrEmpty
            (Get-Control $welcome '< 上一步(P)') | Should -BeNullOrEmpty
            # Cancel asks for confirmation; "否" keeps the wizard open.
            Click-CancelButton $welcome
            Click-MessageBoxButton $p.Id '否*'
            Start-Sleep -Milliseconds 300
            $p.HasExited | Should -BeFalse
            Click-OkButton $welcome
            # Directory page: path selection, browse, space required/available.
            $w = Wait-NativeWindow $p.Id '浏览(B)...'
            (Get-Control $w '安装目录') | Should -Not -BeNullOrEmpty
            # Back returns to the native welcome page instead of exiting.
            Click-BackButton $w
            $backToWelcome = Wait-NativeWindow $p.Id '下一步(N) >'
            $p.HasExited | Should -BeFalse
            @(Get-UiaElements $backToWelcome | Where-Object { $_.Current.Name -like '*欢迎*' }) | Should -Not -BeNullOrEmpty
            Click-OkButton $backToWelcome
            $w = Wait-NativeWindow $p.Id '浏览(B)...'
            @(Get-UiaElements $w | Where-Object { $_.Current.Name -like '*协议*' }) | Should -BeNullOrEmpty
            Set-EditText $w $target
            Click-OkButton $w
            # Native options page: shortcut + clean install checkboxes.
            $wo = Wait-NativeWindow $p.Id '创建桌面快捷方式(D)'
            (Get-Control $wo '进行干净安装(J)') | Should -Not -BeNullOrEmpty
            ControlState $wo '创建桌面快捷方式(D)' | Should -Be 1
            ControlState $wo '进行干净安装(J)' | Should -Be 0
            Click-Control $wo '进行干净安装(J)'
            Click-OkButton $wo
            Click-MessageBoxButton $p.Id '是*'
            $wf = Wait-NativeWindow $p.Id '安装完成后启动(L)' 20
            (Get-Control $wf '完成(F)') | Should -Not -BeNullOrEmpty
            (Get-Control $wf '< 上一步(P)') | Should -BeNullOrEmpty
            ControlState $wf '安装完成后启动(L)' | Should -Be 1
            ControlState $wf '访问项目首页(W)' | Should -Be 1
            Click-Control $wf '安装完成后启动(L)'
            Click-OkButton $wf
            $p.WaitForExit(15000) | Should -BeTrue
            Join-Path $target 'abcd.exe' | Should -Exist
            $cfg | Should -Not -Exist
            (Get-Content $finishOpen -Raw) | Should -Match 'website=1'

            # Native uninstaller: delete user data (uncheck + confirm), feedback checkbox default on, URL on close.
            New-Item -ItemType Directory -Force $cfg | Out-Null
            Set-Content (Join-Path $cfg 'settings.ini') 'x'
            $since = (Get-Date).AddSeconds(-1)
            Start-ProcessDirect -FilePath (Join-Path $target 'uninstall.exe') `
                -Environment @{ USE_NSIS_NATIVE_UI = '1'; ABCD_CLEAN_DIR = $cfg; ABCD_FLAG_DIR = $env:ABCD_FLAG_DIR; GGR_FLAG_DIR = $env:GGR_FLAG_DIR } | Out-Null
            $deadline = (Get-Date).AddSeconds(15)
            do {
                $un = Get-Process Un -ErrorAction SilentlyContinue | Where-Object { $_.StartTime -ge $since } | Select-Object -First 1
                Start-Sleep -Milliseconds 150
            } while (-not $un -and (Get-Date) -lt $deadline)
            $un | Should -Not -BeNullOrEmpty
            $wu = Wait-NativeWindow $un.Id '保留所有程序配置、职位数据及缓存(K)'
            ControlState $wu '保留所有程序配置、职位数据及缓存(K)' | Should -Be 1
            Click-Control $wu '保留所有程序配置、职位数据及缓存(K)'
            ControlState $wu '保留所有程序配置、职位数据及缓存(K)' | Should -Be 0
            Click-Control $wu '卸载(U)'
            Click-MessageBoxButton $un.Id '是*'
            $wd = Wait-NativeWindow $un.Id '我期望反馈卸载原因(R)' 40
            ControlState $wd '我期望反馈卸载原因(R)' | Should -Be 1
            Click-CloseButton $wd
            $un.WaitForExit(15000) | Should -BeTrue
            Join-Path $target 'abcd.exe' | Should -Not -Exist
            $cfg | Should -Not -Exist
            $url = (Get-Content $unUrl -Raw).Trim()
            $url | Should -Match 'uninstall-survey'
            $body = [Uri]::UnescapeDataString(($url -split 'body=', 2)[1].Replace('+', ' '))
            $body | Should -Match '^\n\n\n-----\n版本号：1\.0\.0\n操作系统信息: `Windows_NT` / `10\.0\.\d+` / `(x64|ia32|arm64)`$'
            $shortcut = @(Get-Content $unShortcut)
            $shortcut[0] | Should -Be '[InternetShortcut]'
            ($shortcut | Where-Object { $_ -like 'URL=*' }) | Should -Be "URL=$url"
        } finally {
            if ($p -and -not $p.HasExited) { $p.Kill() }
            if ($un -and -not $un.HasExited) { $un.Kill() }
            $env:USE_NSIS_NATIVE_UI = $null
            Remove-TestInstall $target
            Remove-Item -Recurse -Force $cfg -ErrorAction SilentlyContinue
        }
    }

    It 'falls back to the native wizard when the modern UI cannot initialise' {
        $target = New-TestTarget 'fb'
        $p = $null
        try {
            $p = Start-ProcessDirect -FilePath $script:installer -Arguments @('/LANG=2052', "/D=$target") `
                -Environment @{ ABCD_FORCE_UI_FAIL = '1'; ABCD_FLAG_DIR = (New-FlagDir); GGR_FLAG_DIR = (New-FlagDir) } -PassThru
            $w = Wait-NativeWindow $p.Id '下一步(N) >'
            $w.Current.ClassName | Should -Be '#32770'
            @(Get-UiaElements $w | Where-Object { $_.Current.Name -like '*欢迎*' }) | Should -Not -BeNullOrEmpty
        } finally {
            if ($p -and -not $p.HasExited) { $p.Kill() }
            Remove-Item -Recurse -Force (Split-Path $target -Parent) -ErrorAction SilentlyContinue
        }
    }
}
