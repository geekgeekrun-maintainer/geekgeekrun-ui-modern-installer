# specs/002-modern-uninstaller-ui: uninstaller UI through UI Automation (confirm -> survey/progress -> done),
# survey delivery, configuration keep / delete, quitting without a dialog, silent uninstall.
# Needs dist/setup-hooks-slow.exe (scripts/build.ps1 -TestHooks -Slow): the uninstall of the
# slow build pauses 250 ms per file so the progress page stays up for a few seconds.
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Smoke.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Uia.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Win32.psm1') -Force
    $script:installer = Get-TestInstaller -Slow
    $script:launchedAt = Get-Date
    $script:cfgDir = Join-Path $env:LOCALAPPDATA 'ABCD'
    $script:listener = Join-Path $PSScriptRoot '..\..\scripts\survey-listener.ps1'
    $script:urlFile = Join-Path ([IO.Path]::GetTempPath()) 'abcd-uninstall-url.txt'   # test builds write the URL here instead of opening a browser

    if (-not ('UnTestMouse' -as [type])) {
        Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public static class UnTestMouse {
  [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] static extern void mouse_event(uint f, uint x, uint y, uint d, IntPtr e);
  [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr c);
  [DllImport("user32.dll")] static extern bool GetCursorInfo(ref CI c);
  [DllImport("user32.dll")] static extern IntPtr LoadCursor(IntPtr i, IntPtr n);
  [StructLayout(LayoutKind.Sequential)] struct PT { public int x, y; }
  [StructLayout(LayoutKind.Sequential)] struct CI { public int cbSize, flags; public IntPtr h; public PT p; }
  public static void MoveTo(double x, double y) {
    IntPtr old = SetThreadDpiAwarenessContext((IntPtr)(-4)); SetCursorPos((int)x, (int)y); SetThreadDpiAwarenessContext(old);
  }
  public static void Click() { mouse_event(2, 0, 0, 0, IntPtr.Zero); mouse_event(4, 0, 0, 0, IntPtr.Zero); }
  // HAND (pointer) / NO (not-allowed) / ARROW / IBEAM / other
  public static string Cursor() {
    CI c = new CI(); c.cbSize = Marshal.SizeOf(typeof(CI)); GetCursorInfo(ref c);
    if (c.h == LoadCursor(IntPtr.Zero, (IntPtr)32649)) return "HAND";
    if (c.h == LoadCursor(IntPtr.Zero, (IntPtr)32648)) return "NO";
    if (c.h == LoadCursor(IntPtr.Zero, (IntPtr)32512)) return "ARROW";
    if (c.h == LoadCursor(IntPtr.Zero, (IntPtr)32513)) return "IBEAM";
    return "other";
  }
}
'@
    }
    function script:Hover($e) {
        $b = $e.Current.BoundingRectangle
        [UnTestMouse]::MoveTo($b.X + $b.Width / 2, $b.Y + $b.Height / 2)
        Start-Sleep -Milliseconds 400
    }
    # ~/ABCD_INSTALLED_FLAG.txt of the silent test installs (session folder from Smoke.psm1, ABCD_FLAG_DIR).
    function script:Flag { Join-Path $env:ABCD_FLAG_DIR 'ABCD_INSTALLED_FLAG.txt' }
    function script:Install-Target {
        $target = New-TestTarget 'un'
        Start-ProcessDirect -FilePath $script:installer -Arguments @('/S', "/D=$target") | Out-Null
        New-Item -ItemType Directory -Force $script:cfgDir | Out-Null
        Set-Content (Join-Path $script:cfgDir 'settings.ini') 'x'
        $target
    }
    # Only processes this test started: other NSIS uninstallers on the machine are also called Un.exe.
    function script:Get-OurUn { Get-Process Un -ErrorAction SilentlyContinue | Where-Object { $_.StartTime -ge $script:launchedAt } }
    function script:Start-Uninstaller([string] $Target) {
        Remove-Item $script:urlFile -ErrorAction SilentlyContinue
        # uninstall.exe copies itself to %TEMP% and relaunches as Un.exe; find that process.
        Get-OurUn | Stop-Process -Force
        $env:DUI_AUTOMATION = '1'
        $script:launchedAt = (Get-Date).AddSeconds(-1)
        Start-ProcessDirect -FilePath (Join-Path $Target 'uninstall.exe') | Out-Null
        $deadline = (Get-Date).AddSeconds(15)
        do {
            $p = Get-OurUn | Select-Object -First 1
            Start-Sleep -Milliseconds 150
        } while (-not $p -and (Get-Date) -lt $deadline)
        $p
    }
    function script:Walk-ToProgress($w) {
        Invoke-UiaElement (Find-UiaElement $w '开始卸载(U)')
        Find-UiaElement $w '下一步(N)' -TimeoutSec 10
    }
}

AfterAll {
    Stop-TestProcesses
    Remove-Item $script:cfgDir -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Confirm page' {
    BeforeEach { $script:target = Install-Target }
    AfterEach {
        Get-OurUn | Stop-Process -Force
        Remove-TestInstall $script:target
    }

    It '"暂不卸载" quits at once, without any dialog, and changes nothing' {
        $p = Start-Uninstaller $script:target
        $w = Get-InstallerWindowElement -Process $p
        $sw = [Diagnostics.Stopwatch]::StartNew()
        Invoke-UiaElement (Find-UiaElement $w '暂不卸载(C)')
        $p.WaitForExit(3000) | Should -BeTrue
        $script:urlFile | Should -Not -Exist   # nothing opened when the user declines
        $sw.Elapsed.TotalSeconds | Should -BeLessThan 2
        Join-Path $script:target 'abcd.exe' | Should -Exist
        Test-UninstallKey | Should -BeTrue
    }

    It 'the close button behaves the same (no confirmation)' {
        $p = Start-Uninstaller $script:target
        $w = Get-InstallerWindowElement -Process $p
        Invoke-UiaElement (Find-UiaElement $w '关闭')
        $p.WaitForExit(3000) | Should -BeTrue
        Join-Path $script:target 'abcd.exe' | Should -Exist
    }

    It 'shows a hand cursor over clickable controls and not-allowed over disabled ones' {
        $p = Start-Uninstaller $script:target
        $w = Get-InstallerWindowElement -Process $p
        [void][DuiTest.Win32]::SetForegroundWindow([DuiTest.Win32]::FindWindowOf([uint32]$p.Id, 'DuiInstallerWindow'))
        Start-Sleep -Milliseconds 500
        foreach ($name in '开始卸载(U)', '暂不卸载(C)', '保留所有配置 (K)', '最小化') {
            Hover (Find-UiaElement $w $name)
            [UnTestMouse]::Cursor() | Should -Be 'HAND' -Because $name
        }
        Invoke-UiaElement (Find-UiaElement $w '开始卸载(U)')
        Start-Sleep -Milliseconds 1200
        foreach ($name in '下一步(N)', '关闭') {   # both disabled while the uninstall runs
            Hover (Find-UiaElement $w $name)
            [UnTestMouse]::Cursor() | Should -Be 'NO' -Because $name
        }
    }

    It 'every button carries a mnemonic and the keep-config box is checked by default' {
        $p = Start-Uninstaller $script:target
        $w = Get-InstallerWindowElement -Process $p
        Get-UiaToggle (Find-UiaElement $w '保留所有配置 (K)') | Should -BeTrue
        foreach ($name in '开始卸载(U)', '暂不卸载(C)') { Find-UiaElement $w $name | Should -Not -BeNullOrEmpty }
    }
}

Describe 'Uninstall flow' {
    BeforeEach { $script:target = Install-Target }
    AfterEach {
        Get-OurUn | Stop-Process -Force
        Remove-TestInstall $script:target
    }

    It 'locks "下一步" until the uninstall is done, then reaches the done page; keeps the configuration' {
        $p = Start-Uninstaller $script:target
        $w = Get-InstallerWindowElement -Process $p
        $next = Walk-ToProgress $w
        Test-UiaEnabled $next | Should -BeFalse
        Find-UiaElement $w '正在删除文件(*%)' -Like -TimeoutSec 5 | Should -Not -BeNullOrEmpty
        Wait-Until { Test-UiaEnabled (Find-UiaElement $w '下一步(N)') } -TimeoutSec 40 -Message '下一步 enabled'
        # Bar at 100 % and the last shimmer sweep over: the status text becomes "卸载完成".
        Find-UiaElement $w '卸载完成' -TimeoutSec 5 | Should -Not -BeNullOrEmpty
        Invoke-UiaElement (Find-UiaElement $w '下一步(N)')
        $close = Find-UiaElement $w '关闭(C)' -TimeoutSec 5
        Find-UiaElement $w 'ABCD 已卸载成功' -TimeoutSec 5 | Should -Not -BeNullOrEmpty
        Invoke-UiaElement $close
        $p.WaitForExit(10000) | Should -BeTrue
        (Get-Content $script:urlFile -Raw).Trim() |   # opened only after the done page
            Should -Match '^http://example\.com/uninstall-survey\?os=Windows%201[01]%20%2810\.0\.\d+%2C%20(x64|x86|arm64)%29&version=1\.0\.0&product=ABCD$'
        Join-Path $script:target 'abcd.exe' | Should -Not -Exist
        Test-Path $script:target | Should -BeFalse               # specs/012: the install directory itself is gone
        Test-UninstallKey | Should -BeFalse
        Join-Path $script:cfgDir 'settings.ini' | Should -Exist   # "保留所有配置" was checked
        Flag | Should -Exist                                         # kept with the configuration
    }

    It 'can install to the same path again without the overwrite prompt' {
        # Uninstall first. If the directory survived, the next install would show the "是(Y)" overwrite
        # dialog instead of the agreement; Complete-Agreement would fail on it.
        $p = Start-Uninstaller $script:target
        $w = Get-InstallerWindowElement -Process $p
        Walk-ToProgress $w | Out-Null
        Wait-Until { Test-UiaEnabled (Find-UiaElement $w '下一步(N)') } -TimeoutSec 40 -Message '下一步 enabled'
        Invoke-UiaElement (Find-UiaElement $w '下一步(N)')
        Invoke-UiaElement (Find-UiaElement $w '关闭(C)' -TimeoutSec 5)
        $p.WaitForExit(10000) | Should -BeTrue
        Test-Path $script:target | Should -BeFalse

        $p2 = Start-Installer $script:installer
        try {
            $w2 = Get-InstallerWindowElement -Process $p2
            Wait-WelcomeReady $w2
            $edit = Find-UiaElement $w2 '安装路径'
            Wait-Until { Set-UiaValue $edit $script:target; (Get-UiaValue $edit) -eq $script:target } -TimeoutSec 10 -Message 'path set'
            Invoke-UiaElement (Find-UiaElement $w2 '开始安装(I)')
            Complete-Agreement $w2
            $finish = Find-UiaElement $w2 '完成安装(F)' -TimeoutSec 60
            Invoke-UiaElement $finish
            $p2.WaitForExit(15000) | Should -BeTrue
            Join-Path $script:target 'abcd.exe' | Should -Exist
        } finally {
            if (-not $p2.HasExited) { $p2.Kill() }
        }
    }

    It 'does not ask to overwrite a directory left behind by an older uninstaller' {
        $target = New-TestTarget 'un-leftover'
        try {
            New-Item -ItemType Directory -Force $target | Out-Null
            Set-Content (Join-Path $target 'dui-install.log') '; old install log'
            $p = Start-Installer $script:installer
            try {
                $w = Get-InstallerWindowElement -Process $p
                Wait-WelcomeReady $w
                $edit = Find-UiaElement $w '安装路径'
                Wait-Until { Set-UiaValue $edit $target; (Get-UiaValue $edit) -eq $target } -TimeoutSec 10 -Message 'path set'
                Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
                # A leftover modern install log means the directory is ours: no overwrite dialog, just
                # the agreement. Complete-Agreement would time out on the "是(Y)" dialog.
                Complete-Agreement $w
                $finish = Find-UiaElement $w '完成安装(F)' -TimeoutSec 60
                Invoke-UiaElement $finish
                $p.WaitForExit(15000) | Should -BeTrue
                Join-Path $target 'abcd.exe' | Should -Exist
            } finally {
                if (-not $p.HasExited) { $p.Kill() }
            }
        } finally {
            Remove-TestInstall $target
        }
    }

    It 'does not ask to overwrite the default install path after a locked file survived uninstall' {
        $target = New-TestTarget 'un-default'
        try {
            New-Item -ItemType Directory -Force (Join-Path $target 'resources') | Out-Null
            Set-Content (Join-Path $target 'resources\app.asar') 'x'   # a file the uninstaller had to /REBOOTOK
            # GGR_DEFAULT_INSTALL_DIR points the plug-in's "default path" check at this temp target.
            $p = Start-Installer $script:installer -Environment @{ GGR_DEFAULT_INSTALL_DIR = $target }
            try {
                $w = Get-InstallerWindowElement -Process $p
                Wait-WelcomeReady $w
                $edit = Find-UiaElement $w '安装路径'
                Wait-Until { Set-UiaValue $edit $target; (Get-UiaValue $edit) -eq $target } -TimeoutSec 10 -Message 'path set'
                Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
                Complete-Agreement $w
                $finish = Find-UiaElement $w '完成安装(F)' -TimeoutSec 60
                Invoke-UiaElement $finish
                $p.WaitForExit(15000) | Should -BeTrue
                Join-Path $target 'abcd.exe' | Should -Exist
            } finally {
                if (-not $p.HasExited) { $p.Kill() }
            }
        } finally {
            Remove-TestInstall $target
        }
    }

    It 'leaves a locked file and logs the process holding it, with no reboot delete' {
        $lockPath = Join-Path $script:target 'abcd.exe'
        $log = Join-Path ([IO.Path]::GetTempPath()) ('lock-log-' + [guid]::NewGuid().ToString('N') + '.txt')
        $savedLog = $env:GGR_LOCK_LOG
        $env:GGR_LOCK_LOG = $log
        $lock = [IO.File]::Open($lockPath, 'Open', 'Read', 'Read')
        try {
            $p = Start-Uninstaller $script:target
            $w = Get-InstallerWindowElement -Process $p
            Walk-ToProgress $w | Out-Null
            Wait-Until { Test-UiaEnabled (Find-UiaElement $w '下一步(N)') } -TimeoutSec 40 -Message '下一步 enabled'
            Invoke-UiaElement (Find-UiaElement $w '下一步(N)')
            Invoke-UiaElement (Find-UiaElement $w '关闭(C)' -TimeoutSec 5)
            $p.WaitForExit(10000) | Should -BeTrue
            $lockPath | Should -Exist
            $log | Should -Exist
            $text = Get-Content -LiteralPath $log -Raw
            $text | Should -Match 'locked: .*abcd\.exe'
            $text | Should -Match 'holders: \d+\|'   # the test process itself holds the handle
            $pending = @()
            try {
                $pending = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' `
                    -Name PendingFileRenameOperations -ErrorAction Stop).PendingFileRenameOperations
            } catch { }
            @($pending | Where-Object { $_ -like "*$script:target*" }).Count | Should -Be 0
        } finally {
            $lock.Dispose()
            $env:GGR_LOCK_LOG = $savedLog
            Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
        }
    }

    It 'removes a read-only file via the tombstone path, leaving no pending delete under the install path' {
        # specs/018: a file that Delete cannot remove (simulated by GGR_TOMBSTONE_TEST in the test
        # build) is renamed into a unique sibling directory; the read-only attribute is cleared there
        # and the file removed. $INSTDIR never enters PendingFileRenameOperations.
        $roPath = Join-Path $script:target 'abcd.exe'
        Set-ItemProperty -LiteralPath $roPath -Name IsReadOnly -Value $true
        $parent = Split-Path $script:target -Parent
        $log = Join-Path ([IO.Path]::GetTempPath()) ('tomb-log-' + [guid]::NewGuid().ToString('N') + '.txt')
        $savedLog = $env:GGR_LOCK_LOG
        $savedHook = $env:GGR_TOMBSTONE_TEST
        $env:GGR_LOCK_LOG = $log
        $env:GGR_TOMBSTONE_TEST = 'abcd.exe'   # test build: skip Delete for this file
        try {
            $p = Start-Uninstaller $script:target
            $w = Get-InstallerWindowElement -Process $p
            Walk-ToProgress $w | Out-Null
            Wait-Until { Test-UiaEnabled (Find-UiaElement $w '下一步(N)') } -TimeoutSec 40 -Message '下一步 enabled'
            Invoke-UiaElement (Find-UiaElement $w '下一步(N)')
            Invoke-UiaElement (Find-UiaElement $w '关闭(C)' -TimeoutSec 5)
            $p.WaitForExit(10000) | Should -BeTrue
            $roPath | Should -Not -Exist
            $script:target | Should -Not -Exist
            $log | Should -Exist
            (Get-Content -LiteralPath $log -Raw) | Should -Match 'tombstoned: .*abcd\.exe'
            @(Get-ChildItem -LiteralPath $parent -Directory -Filter '.ggr-uninstall-*' -ErrorAction SilentlyContinue).Count | Should -Be 0
            $pending = @()
            try {
                $pending = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' `
                    -Name PendingFileRenameOperations -ErrorAction Stop).PendingFileRenameOperations
            } catch { }
            @($pending | Where-Object { $_ -like "*$script:target*" }).Count | Should -Be 0
        } finally {
            if (Test-Path -LiteralPath $roPath) {
                Set-ItemProperty -LiteralPath $roPath -Name IsReadOnly -Value $false -ErrorAction SilentlyContinue
            }
            $env:GGR_LOCK_LOG = $savedLog
            $env:GGR_TOMBSTONE_TEST = $savedHook
            Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
        }
    }

    It 'deletes the configuration when "保留所有配置" is unchecked' {
        $p = Start-Uninstaller $script:target
        $w = Get-InstallerWindowElement -Process $p
        Set-UiaToggle (Find-UiaElement $w '保留所有配置 (K)') $false
        Walk-ToProgress $w | Out-Null
        Wait-Until { Test-UiaEnabled (Find-UiaElement $w '下一步(N)') } -TimeoutSec 40 -Message '下一步 enabled'
        Invoke-UiaElement (Find-UiaElement $w '下一步(N)')
        Invoke-UiaElement (Find-UiaElement $w '关闭(C)' -TimeoutSec 5)
        $p.WaitForExit(10000) | Should -BeTrue
        $script:cfgDir | Should -Not -Exist
        Flag | Should -Not -Exist                                    # deleted with the configuration
    }

    It 'sends the survey on "下一步" and still finishes when nothing listens' {
        $out = Join-Path ([IO.Path]::GetTempPath()) ("survey-" + [guid]::NewGuid().ToString('N') + '.txt')
        $srv = Start-Process pwsh -WindowStyle Hidden -PassThru -ArgumentList '-NoProfile', '-File', $script:listener, '-Once', '-OutFile', $out, '-TimeoutSec', '90'
        Start-Sleep -Seconds 2
        try {
            $p = Start-Uninstaller $script:target
            $w = Get-InstallerWindowElement -Process $p
            Walk-ToProgress $w | Out-Null
            Set-UiaToggle (Find-UiaElement $w '不能满足我的需求') $true
            Set-UiaToggle (Find-UiaElement $w '广告太多了') $true
            Set-UiaValue (Find-UiaElement $w '联系方式') '微信号 abc&x=1'
            [void][DuiTest.Win32]::SetForegroundWindow([DuiTest.Win32]::FindWindowOf([uint32]$p.Id, 'DuiInstallerWindow'))
            Hover (Find-UiaElement $w '联系方式类型')
            [UnTestMouse]::Click()
            Invoke-UiaElement (Find-UiaElement $w 'E-mail' -TimeoutSec 5)   # item of the in-window list
            Wait-Until { -not (Find-UiaElement $w 'E-mail' -TimeoutSec 1 -Optional) } -TimeoutSec 5 -Message 'list closed'
            Wait-Until { Test-UiaEnabled (Find-UiaElement $w '下一步(N)') } -TimeoutSec 40 -Message '下一步 enabled'
            Invoke-UiaElement (Find-UiaElement $w '下一步(N)')
            Find-UiaElement $w '关闭(C)' -TimeoutSec 5 | Should -Not -BeNullOrEmpty
            Wait-Until { Test-Path $out } -TimeoutSec 10 -Message 'survey received'
            $raw = Get-Content $out -Raw
            $raw | Should -Match 'POST /uninstall_survey HTTP/1\.1'
            $raw | Should -Match 'application/x-www-form-urlencoded'
            $raw | Should -Match 'reasons=unmet_needs%2Cads'
            $raw | Should -Match 'contact_type=email'
            $raw | Should -Match 'contact=%E5%BE%AE%E4%BF%A1%E5%8F%B7%20abc%26x%3D1'
            Invoke-UiaElement (Find-UiaElement $w '关闭(C)')
            $p.WaitForExit(10000) | Should -BeTrue
        } finally {
            if (-not $srv.HasExited) { $srv.Kill() }
            Remove-Item $out -ErrorAction SilentlyContinue
        }
    }

    It 'reaches the done page within 2 s of "下一步" even with no server on 127.0.0.1:80' {
        $p = Start-Uninstaller $script:target
        $w = Get-InstallerWindowElement -Process $p
        Walk-ToProgress $w | Out-Null
        Wait-Until { Test-UiaEnabled (Find-UiaElement $w '下一步(N)') } -TimeoutSec 40 -Message '下一步 enabled'
        $sw = [Diagnostics.Stopwatch]::StartNew()
        Invoke-UiaElement (Find-UiaElement $w '下一步(N)')
        Find-UiaElement $w '关闭(C)' -TimeoutSec 5 | Should -Not -BeNullOrEmpty
        $sw.Elapsed.TotalSeconds | Should -BeLessThan 2
        Invoke-UiaElement (Find-UiaElement $w '关闭(C)')
        $p.WaitForExit(10000) | Should -BeTrue
    }
}

Describe 'Silent uninstall' {
    It 'removes the product, keeps the configuration and shows no UI' {
        $target = Install-Target
        try {
            Start-ProcessDirect -FilePath (Join-Path $target 'uninstall.exe') -Arguments @('/S') | Out-Null
            Start-Sleep -Seconds 14
            Join-Path $target 'abcd.exe' | Should -Not -Exist
            Test-UninstallKey | Should -BeFalse
            Join-Path $script:cfgDir 'settings.ini' | Should -Exist
            Flag | Should -Exist                                     # silent = keep the configuration
            Get-OurUn | Should -BeNullOrEmpty
        } finally { Remove-TestInstall $target }
    }
}

Describe 'Machine-level uninstall (specs/006 FR-005)' {
    # The range comes from the record written at install time, never from the command line, so this
    # uninstall has to find HKLM on its own - the silent path gives it nothing but /S.
    It 'removes the machine entry and the files, leaving the per-user side alone' -Tag Elevation -Skip:(-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        $target = New-TestTarget 'un-all'
        $hklm = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\ABCD'
        try {
            $p = Start-ProcessDirect -FilePath $script:installer -Arguments @('/S', '/allusers', "/D=$target") -TimeoutMs 120000
            $p.ExitCode | Should -Be 0
            Test-Path $hklm | Should -BeTrue -Because 'a per-machine install records itself in HKLM'
            (Get-ItemProperty $hklm).InstallScope | Should -Be 'all'
            Test-UninstallKey | Should -BeFalse -Because 'the per-user side must not have an entry'

            Start-ProcessDirect -FilePath (Join-Path $target 'uninstall.exe') -Arguments @('/S') | Out-Null
            Start-Sleep -Seconds 14
            Join-Path $target 'abcd.exe' | Should -Not -Exist
            Test-Path $hklm | Should -BeFalse
            Test-UninstallKey | Should -BeFalse
        } finally {
            Remove-Item $hklm -Recurse -Force -ErrorAction SilentlyContinue
            Remove-TestInstall $target
        }
    }
}
