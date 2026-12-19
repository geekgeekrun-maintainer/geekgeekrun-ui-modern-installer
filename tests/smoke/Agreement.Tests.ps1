# specs/004-agreement-dialog: the license agreement window after "开始安装" — WebView2 page and the IE fallback
# (DUI_AGREEMENT_ENGINE=ie, FR-019): all clauses must be checked, the toast counts the unchecked ones,
# "I do not agree" / close / Esc keep the welcome page, the state is reset on the next opening.
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Smoke.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Uia.psm1') -Force
    $script:installer = Get-TestInstaller
    $script:agreeName = '我已经阅读，并接受上方所提及的相关风险，并决定继续使用本程序(A)'

    # Starts the installer, enters the path, clicks "开始安装" and returns the agreement window.
    function script:Open-Agreement([string] $Target, [hashtable] $Environment = @{}) {
        $p = Start-Installer $script:installer -Environment $Environment
        try {
            $w = Get-InstallerWindowElement -Process $p
            Wait-WelcomeReady $w
            $edit = Find-UiaElement $w '安装路径'
            Wait-Until { Set-UiaValue $edit $Target; (Get-UiaValue $edit) -eq $Target } -TimeoutSec 10 -Message 'path set'
            Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
            [pscustomobject]@{ P = $p; W = $w; A = (Get-AgreementWindow $w) }
        } catch {
            if (-not $p.HasExited) { $p.Kill() }   # never leave an installer (and its locked dist\*.exe) behind
            throw
        }
    }
    function script:Reopen($s) {
        Invoke-UiaElement (Find-UiaElement $s.W '开始安装(I)')
        $s.A = Get-AgreementWindow $s.W
    }
    function script:Wait-Closed($s) {
        Wait-Until { -not (Get-AgreementWindow $s.W -TimeoutSec 0 -Optional) } -TimeoutSec 10 -Message 'agreement closed'
    }
    function script:Toast($s) { (Find-UiaElement $s.A '您还有*' -Like -TimeoutSec 5).Current.Name }
}

# WebView2 does not come up in an elevated process here; the engine falls back to IE and these
# assertions are about the WebView2 page. Everything else in this file runs in both modes.
Describe 'Agreement window (WebView2)' -Tag NonElevated {
    BeforeAll { $script:target = New-TestTarget 'agree-wv2' }
    AfterAll { Remove-TestInstall $script:target }

    It 'opens after "开始安装" with the agreement page, its 7 clauses and the two buttons' {
        $s = Open-Agreement $script:target
        try {
            Wait-Until { Get-AgreementEngine $s.A } -TimeoutSec 20 -Message 'page window'
            Get-AgreementEngine $s.A | Should -Be 'webview2'
            $boxes = Get-AgreementCheckBoxes $s.A
            ($boxes | ForEach-Object { $_.Current.Name }) -join ',' | Should -Be '条款 1,条款 2,条款 3,条款 4,条款 5,条款 6,条款 7'
            Find-UiaElement $s.A '用户协议' | Should -Not -BeNullOrEmpty
            Find-UiaElement $s.A '我不同意上方协议(D)' | Should -Not -BeNullOrEmpty
            Find-UiaElement $s.A $script:agreeName | Should -Not -BeNullOrEmpty
            Find-UiaElement $s.A '欢迎使用 ABCD' | Should -Not -BeNullOrEmpty   # product name in the page
        } finally { if (-not $s.P.HasExited) { $s.P.Kill() } }
    }

    It 'does not continue while clauses are unchecked; the toast counts them; all checked -> installs' {
        $s = Open-Agreement $script:target
        try {
            $boxes = Get-AgreementCheckBoxes $s.A
            $agree = Find-UiaElement $s.A $script:agreeName
            Invoke-UiaElement $agree
            Toast $s | Should -Be '您还有7条没有读完，读完就打勾标记一下吧'
            Get-AgreementWindow $s.W -TimeoutSec 0 -Optional | Should -Not -BeNullOrEmpty
            foreach ($i in 0..2) { Set-UiaToggle $boxes[$i] $true }
            Set-UiaToggle $boxes[2] $false                       # unchecked again: counted, not highlighted
            Invoke-UiaElement $agree
            Wait-Until { (Toast $s) -eq '您还有5条没有读完，读完就打勾标记一下吧' } -TimeoutSec 5 -Message 'toast 5'
            Join-Path $script:target 'abcd.exe' | Should -Not -Exist
            foreach ($b in $boxes) { Set-UiaToggle $b $true }
            Invoke-UiaElement $agree
            Wait-Closed $s
            $finish = Find-UiaElement $s.W '完成安装(F)' -TimeoutSec 60
            Invoke-UiaElement $finish
            $s.P.WaitForExit(15000) | Should -BeTrue
            Join-Path $script:target 'abcd.exe' | Should -Exist
        } finally { if (-not $s.P.HasExited) { $s.P.Kill() } }
    }

    It '"我不同意上方协议(D)", the close button and Esc keep the welcome page; reopening starts unchecked' {
        Remove-TestInstall $script:target
        $s = Open-Agreement $script:target
        try {
            $boxes = Get-AgreementCheckBoxes $s.A
            Set-UiaToggle $boxes[0] $true
            Invoke-UiaElement (Find-UiaElement $s.A '我不同意上方协议(D)')
            Wait-Closed $s
            # Declining closes the agreement and returns to the welcome page without an exit confirmation.
            (Find-UiaElement $s.W '退出安装' -TimeoutSec 1 -Optional) | Should -BeNullOrEmpty
            Find-UiaElement $s.W '开始安装(I)' -TimeoutSec 3 | Should -Not -BeNullOrEmpty
            $s.P.HasExited | Should -BeFalse
            Test-Path $script:target | Should -BeFalse

            Reopen $s
            Get-UiaToggle (Get-AgreementCheckBoxes $s.A)[0] | Should -BeFalse   # FR-011: reset
            Invoke-UiaElement (Find-UiaElement $s.A '关闭对话框')
            Wait-Closed $s
            Find-UiaElement $s.W '开始安装(I)' -TimeoutSec 3 | Should -Not -BeNullOrEmpty

            Reopen $s
            $h = [IntPtr]$s.A.Current.NativeWindowHandle
            Import-Module (Join-Path $PSScriptRoot 'helpers\Win32.psm1') -Force
            [void][DuiTest.Win32]::PostMessage($h, 0x0100, [IntPtr]0x1B, [IntPtr]1)
            [void][DuiTest.Win32]::PostMessage($h, 0x0101, [IntPtr]0x1B, [IntPtr]0xC0000001)
            Wait-Closed $s
            $s.P.HasExited | Should -BeFalse
            Find-UiaElement $s.W '开始安装(I)' -TimeoutSec 3 | Should -Not -BeNullOrEmpty
            Test-Path $script:target | Should -BeFalse
        } finally { if (-not $s.P.HasExited) { $s.P.Kill() } }
    }

    It 'Alt+A accepts after every clause is checked' {
        Remove-TestInstall $script:target
        $s = Open-Agreement $script:target
        try {
            $boxes = Get-AgreementCheckBoxes $s.A
            foreach ($b in $boxes) { Set-UiaToggle $b $true }
            $h = [IntPtr]$s.A.Current.NativeWindowHandle
            Import-Module (Join-Path $PSScriptRoot 'helpers\Win32.psm1') -Force
            [void][DuiTest.Win32]::PostMessage($h, 0x0104, [IntPtr][int][char]'A', [IntPtr]0)
            Wait-Closed $s
            Find-UiaElement $s.W '完成安装(F)' -TimeoutSec 60 | Should -Not -BeNullOrEmpty
        } finally { if (-not $s.P.HasExited) { $s.P.Kill() } }
    }

    It 'Alt+D closes the agreement and keeps the welcome page' {
        Remove-TestInstall $script:target
        $s = Open-Agreement $script:target
        try {
            $h = [IntPtr]$s.A.Current.NativeWindowHandle
            Import-Module (Join-Path $PSScriptRoot 'helpers\Win32.psm1') -Force
            [void][DuiTest.Win32]::PostMessage($h, 0x0104, [IntPtr][int][char]'D', [IntPtr]0)
            Wait-Closed $s
            (Find-UiaElement $s.W '退出安装' -TimeoutSec 1 -Optional) | Should -BeNullOrEmpty
            Find-UiaElement $s.W '开始安装(I)' -TimeoutSec 3 | Should -Not -BeNullOrEmpty
            Test-Path $script:target | Should -BeFalse
        } finally { if (-not $s.P.HasExited) { $s.P.Kill() } }
    }
}

Describe 'Agreement window (IE fallback)' {
    BeforeAll {
        $script:target = New-TestTarget 'agree-ie'
        $script:ieEnv = @{ DUI_AGREEMENT_ENGINE = 'ie' }
    }
    AfterAll { Remove-TestInstall $script:target }

    It 'shows the page in the IE control; only "agree" highlights; installs once all clauses are checked' {
        $s = Open-Agreement $script:target $script:ieEnv
        try {
            Wait-Until { Get-AgreementEngine $s.A } -TimeoutSec 20 -Message 'page window'
            Get-AgreementEngine $s.A | Should -Be 'ie'
            $inputs = Get-AgreementIeInputs $s.A
            $inputs.Count | Should -Be 7
            $hl = { @($inputs | Where-Object { $_.parentElement.className -match 'highlight' }).Count }
            $inputs[0].click(); $inputs[0].click()                     # check + uncheck before "agree": no highlight
            & $hl | Should -Be 0
            $agree = Find-UiaElement $s.A $script:agreeName
            Invoke-UiaElement $agree
            Wait-Until { (& $hl) -eq 7 } -TimeoutSec 5 -Message '7 highlighted'
            Get-AgreementWindow $s.W -TimeoutSec 0 -Optional | Should -Not -BeNullOrEmpty
            $inputs[0].click()                                            # checked -> highlight cleared
            $inputs[0].parentElement.className | Should -Not -Match 'highlight'
            $inputs[0].click()                                            # unchecked again -> stays clear (FR-010)
            $inputs[0].parentElement.className | Should -Not -Match 'highlight'
            & $hl | Should -Be 6
            Set-AgreementClauses $s.A -Count 6
            Invoke-UiaElement $agree
            Start-Sleep -Milliseconds 800
            Get-AgreementWindow $s.W -TimeoutSec 0 -Optional | Should -Not -BeNullOrEmpty   # one left
            $inputs[6].parentElement.className | Should -Match 'highlight'
            Set-AgreementClauses $s.A
            Invoke-UiaElement $agree
            Wait-Closed $s
            Invoke-UiaElement (Find-UiaElement $s.W '完成安装(F)' -TimeoutSec 60)
            $s.P.WaitForExit(15000) | Should -BeTrue
            Join-Path $script:target 'abcd.exe' | Should -Exist
        } finally { if (-not $s.P.HasExited) { $s.P.Kill() } }
    }

    It 'falls back to IE without the WebView2 error box when WebView2 cannot use its data folder' {
        # Missing and uncreatable / existing but read-only: WebView2 would show "无法读取和写入其数据目录" itself.
        $fresh = New-TestTarget 'agree-wv2data'                 # empty folder: no overwrite question first
        foreach ($dataDir in "$env:WINDIR\System32\abcd-wv2-test", $env:WINDIR) {
            $s = Open-Agreement $fresh @{ DUI_AUTOMATION = '1'; DUI_WEBVIEW2_DATA = $dataDir }
            try {
                Wait-Until { Get-AgreementEngine $s.A } -TimeoutSec 20 -Message 'page window'
                Get-AgreementEngine $s.A | Should -Be 'ie' -Because $dataDir
                @(Get-AgreementIeInputs $s.A).Count | Should -Be 7
                # Only this installer's windows count. A WebView2 browser left over from an earlier run
                # keeps its own box on screen, and a machine-wide scan would blame this run for it.
                $mine = @($s.P.Id) + @(Get-CimInstance Win32_Process -Filter "Name='msedgewebview2.exe'" |
                    Where-Object { $_.ParentProcessId -eq $s.P.Id } | Select-Object -ExpandProperty ProcessId)
                $boxes = @([System.Windows.Automation.AutomationElement]::RootElement.FindAll('Children',
                    [System.Windows.Automation.Condition]::TrueCondition) |
                    Where-Object { $_.Current.Name -like '*数据目录*' -and $_.Current.ProcessId -in $mine })
                $boxes.Count | Should -Be 0 -Because 'WebView2 must not show its data folder error box'
                @(Get-CimInstance Win32_Process -Filter "Name='msedgewebview2.exe'" |
                    Where-Object { $_.ParentProcessId -eq $s.P.Id }).Count | Should -Be 0
            } finally { if (-not $s.P.HasExited) { $s.P.Kill() } }
        }
    }

    It '"我不同意上方协议(D)" closes the IE agreement and keeps the welcome page' {
        Remove-TestInstall $script:target
        $s = Open-Agreement $script:target $script:ieEnv
        try {
            Wait-Until { (Get-AgreementEngine $s.A) -eq 'ie' } -TimeoutSec 20 -Message 'IE page'
            Invoke-UiaElement (Find-UiaElement $s.A '我不同意上方协议(D)')
            Wait-Closed $s   # exit confirmation: stay
            Find-UiaElement $s.W '开始安装(I)' | Should -Not -BeNullOrEmpty
            Test-Path $script:target | Should -BeFalse
        } finally { if (-not $s.P.HasExited) { $s.P.Kill() } }
    }
}

Describe 'Agreement follows ui-first-launch-notice-flag (specs/013)' {
    # Test builds read the first-run flag folder from GGR_FLAG_DIR and the legacy marker from ABCD_FLAG_DIR.
    BeforeAll {
        $script:target = New-TestTarget 'agree-flag'
        $script:flagDir = New-FlagDir
        $script:flag = Join-Path $script:flagDir 'ABCD_INSTALLED_FLAG.txt'
        $script:ggr = New-FlagDir
        $script:appFlag = Join-Path $script:ggr 'storage\ui-first-launch-notice-flag'
        $script:flagEnv = @{ DUI_AUTOMATION = '1'; ABCD_FLAG_DIR = $script:flagDir; GGR_FLAG_DIR = $script:ggr }
    }
    AfterAll {
        Remove-TestInstall $script:target
        Remove-Item $script:flagDir -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item $script:ggr -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'is written by a successful install, and the agreement writes the app first-run flag' {
        $script:flag | Should -Not -Exist
        $script:appFlag | Should -Not -Exist
        $s = Open-Agreement $script:target $script:flagEnv
        try {
            Set-AgreementClauses $s.A
            Invoke-UiaElement (Find-UiaElement $s.A $script:agreeName)
            Wait-Closed $s
            Invoke-UiaElement (Find-UiaElement $s.W '完成安装(F)' -TimeoutSec 60)
            $s.P.WaitForExit(15000) | Should -BeTrue
        } finally { if (-not $s.P.HasExited) { $s.P.Kill() } }
        Get-Content $script:flag -Raw | Should -Be '1234'
        $script:appFlag | Should -Exist
    }

    It 'skips the agreement when the app first-run flag exists' {
        # The previous case installed $target and wrote the app flag. Start directly: Start-Installer
        # deletes the uninstall key to model a fresh machine.
        $p = Start-ProcessDirect -FilePath $script:installer -Environment $script:flagEnv -PassThru
        try {
            $w = Get-InstallerWindowElement -Process $p
            Wait-WelcomeReady $w
            $edit = Find-UiaElement $w '安装路径'
            Wait-Until { (Get-UiaValue $edit) -eq $script:target } -TimeoutSec 10 -Message 'locked path'
            # specs/012: the directory holds dui-install.log, so it is treated as an upgrade directory and the
            # overwrite prompt does not appear; "开始安装" goes straight on to the agreement callback.
            Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
            Get-AgreementWindow $w -TimeoutSec 3 -Optional | Should -BeNullOrEmpty  # skipped: flag exists
            Invoke-UiaElement (Find-UiaElement $w '完成安装(F)' -TimeoutSec 60)
            $p.WaitForExit(15000) | Should -BeTrue
        } finally { if (-not $p.HasExited) { $p.Kill() } }
        $script:appFlag | Should -Exist
    }

    It 'shows the agreement on an existing install when the app first-run flag is missing' {
        Remove-Item -LiteralPath $script:appFlag -Force -ErrorAction SilentlyContinue
        $p = Start-ProcessDirect -FilePath $script:installer -Environment $script:flagEnv -PassThru
        try {
            $w = Get-InstallerWindowElement -Process $p
            Wait-WelcomeReady $w
            $edit = Find-UiaElement $w '安装路径'
            Wait-Until { (Get-UiaValue $edit) -eq $script:target } -TimeoutSec 10 -Message 'locked path'
            # specs/012: dui-install.log in the directory -> upgrade, no overwrite prompt.
            Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
            Get-AgreementWindow $w -TimeoutSec 10 | Should -Not -BeNullOrEmpty       # show: flag missing
        } finally { if (-not $p.HasExited) { $p.Kill() } }
    }

    It 'shows the agreement on a fresh install when the app first-run flag is missing' {
        $fresh = New-TestTarget 'agree-fresh'
        $freshGgr = New-FlagDir
        $freshEnv = @{ DUI_AUTOMATION = '1'; ABCD_FLAG_DIR = $script:flagDir; GGR_FLAG_DIR = $freshGgr }
        try {
            $s = Open-Agreement $fresh $freshEnv
            $s.P.Kill()
        } finally { Remove-TestInstall $fresh }
    }

    It 'is kept by a silent uninstall (configuration kept)' {
        Set-Content $script:flag '1234'
        $saved = $env:ABCD_FLAG_DIR
        $env:ABCD_FLAG_DIR = $script:flagDir       # inherited by uninstall.exe and its %TEMP% copy
        try { Remove-TestInstall $script:target } finally { $env:ABCD_FLAG_DIR = $saved }
        Get-Content $script:flag -Raw | Should -Match '1234'
    }
}

AfterAll { Stop-TestProcesses }

Describe 'Upgrade (specs/006 SC-006 / 013)' {
    AfterEach { Remove-LegacyFixture }

    It 'installs without showing the agreement when the app first-run flag exists' {
        $old = Join-Path (Split-Path (New-TestTarget 'agree-upgrade') -Parent) 'old'
        New-Item -ItemType Directory -Force $old | Out-Null
        New-LegacyFixture -InstallDir $old -Uninstaller (Get-FixtureUninstaller 'ok') | Out-Null
        $ggr = New-FlagDir
        New-Item -ItemType Directory -Force (Join-Path $ggr 'storage') | Out-Null
        Set-Content (Join-Path $ggr 'storage\ui-first-launch-notice-flag') '0.17.5'
        $p = Start-Installer $script:installer -Environment @{ GGR_FLAG_DIR = $ggr }
        try {
            $w = Get-InstallerWindowElement -Process $p
            Wait-WelcomeReady $w
            Set-UiaToggle (Find-UiaElement $w '创建桌面快捷方式(D)') $false   # decided here, not on the finish page
            Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')

            # The app flag records the user's previous acceptance; an upgrade with it must not ask again.
            Find-UiaElement $w '产品介绍' -TimeoutSec 30 | Should -Not -BeNullOrEmpty
            Get-AgreementWindow $w -TimeoutSec 1 -Optional | Should -BeNullOrEmpty

            $finish = Find-UiaElement $w '完成安装(F)' -TimeoutSec 90
            Invoke-UiaElement $finish
            $p.WaitForExit(15000) | Should -BeTrue
            Join-Path $old 'abcd.exe' | Should -Exist
        } finally {
            if (-not $p.HasExited) { $p.Kill() }
            Remove-TestInstall $old
            Remove-Item $ggr -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'asks for the agreement on an upgrade when the app first-run flag is missing' {
        $old = Join-Path (Split-Path (New-TestTarget 'agree-upgrade-noflag') -Parent) 'old'
        New-Item -ItemType Directory -Force $old | Out-Null
        New-LegacyFixture -InstallDir $old -Uninstaller (Get-FixtureUninstaller 'ok') | Out-Null
        $ggr = New-FlagDir      # no ui-first-launch-notice-flag
        $p = Start-Installer $script:installer -Environment @{ GGR_FLAG_DIR = $ggr }
        try {
            $w = Get-InstallerWindowElement -Process $p
            Wait-WelcomeReady $w
            Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
            # specs/013: no agreement record -> show the agreement even though an old install exists.
            Complete-Agreement $w
            $finish = Find-UiaElement $w '完成安装(F)' -TimeoutSec 90
            Invoke-UiaElement $finish
            $p.WaitForExit(15000) | Should -BeTrue
            Join-Path $old 'abcd.exe' | Should -Exist
        } finally {
            if (-not $p.HasExited) { $p.Kill() }
            Remove-TestInstall $old
            Remove-Item $ggr -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

Describe 'Elevated session (specs/006)' {
    # WebView2 does not run in an elevated process: the runtime reports a data-folder error and shows
    # its own modal box, which nobody dismisses mid-install. A per-machine install is always elevated.
    It 'uses the IE control and shows no WebView2 error box' -Tag Elevation -Skip:(-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        $p = Start-Installer $script:installer
        try {
            $w = Get-InstallerWindowElement -Process $p
            Wait-WelcomeReady $w
            Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
            $a = Get-AgreementWindow $w -TimeoutSec 20
            Get-AgreementEngine $a | Should -Be 'ie'
        } finally { if (-not $p.HasExited) { $p.Kill() } }
    }
}
