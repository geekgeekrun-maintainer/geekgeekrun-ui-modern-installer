# DuiInstaller plug-in contract tests (docs/plugin-contract.md v3.5.0). Requires a built plug-in
# (scripts/build.ps1). UI cases drive the real window through UI Automation.
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Invoke-Nsi.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot '..\smoke\helpers\Uia.psm1') -Force
}

Describe 'GetVersion' {
    It 'returns the contract version 3.5.0' {
        $r = Invoke-ContractNsi (Build-ContractNsi getversion)
        $r.version | Should -Be '3.5.0'
    }
}

Describe 'Uninstaller feedback (contract 3.0.0+)' {
    It 'keeps silent defaults and exposes the feedback switch, GetUninstallFeedback and WaitMs' {
        $r = Invoke-ContractNsi (Build-ContractNsi uninstall-feedback) -Arguments '/S'
        $r.init | Should -Be 'ok'
        $r.feedback | Should -Be '1'
        $r.version | Should -Be '3.5.0'
    }
}

Describe 'Install scope and path lock (contract 2.2.0)' {
    It 'defaults to the current user and keeps it when the setters are no-ops in silent mode' {
        $r = Invoke-ContractNsi (Build-ContractNsi scope) -Arguments '/S'
        $r.default_scope | Should -Be 'current'
        $r.after_select | Should -Be 'current'
        $r.clean_install | Should -Be '0'
        $r.version | Should -Be '3.5.0'
    }
}

Describe 'Running-product check (contract 2.3.0)' {
    BeforeAll {
        # A process that certainly runs in this session: the PowerShell host of this test run.
        $script:runningExe = [IO.Path]::GetFileName((Get-Process -Id $PID).Path)
        $script:defines = @("/DEXE_NAME=$script:runningExe", '/DABSENT_EXE=definitely-not-running.exe')
        $script:silentBuilt = Build-ContractNsi running -Defines $script:defines -Tag silent
        $script:uiBuilt = Build-ContractNsi running -Defines $script:defines -Tag ui
    }

    It 'tells a running process from an absent one; silent calls return at once' {
        $r = Invoke-ContractNsi $script:silentBuilt -Arguments '/S'
        $r.present | Should -Be 'running'
        $r.absent | Should -Be 'gone'
        $r.result | Should -Be 'cancel'
    }

    It 'shows the dialog in the installer window and returns cancel from 取消' {
        $r = Invoke-ContractNsi $script:uiBuilt -Environment @{ DUI_AUTOMATION = '1' } -Driver {
            param($p)
            $w = Get-InstallerWindowElement -Process $p
            # Button order left to right: 取消、终止进程、关闭程序、重试 (重试 is the default).
            foreach ($name in '取消*', '终止进程*', '关闭程序*', '重试*') { Find-UiaElement $w $name -Like | Out-Null }
            Invoke-UiaElement (Find-UiaElement $w '取消*' -Like)
        }
        $r.result | Should -Be 'cancel'
    }
}

Describe 'Silent mode defaults' {
    It 'returns ok / next,1 / abort / finish,0,0 without any UI' {
        $r = Invoke-ContractNsi (Build-ContractNsi silent) -Arguments '/S'
        $r.init | Should -Be 'ok'
        $r.welcome | Should -Be 'next'
        $r.welcome_shortcut | Should -Be '1'      # desktop shortcut: checked by default
        $r.retry | Should -Be 'abort'
        $r.action | Should -Be 'finish'
        $r.readme | Should -Be '0'                # silent: nothing is opened
        $r.website | Should -Be '0'
        $r.done | Should -Be '1'
    }
}

Describe 'ShowFinish' {
    BeforeAll { $script:built = Build-ContractNsi finish }

    It 'pops the action, then the readme slot (always 0), then the website flag' {
        $r = Invoke-ContractNsi $script:built -Environment @{ DUI_AUTOMATION = '1' } -Driver {
            param($p)
            $w = Get-InstallerWindowElement -Process $p
            Set-UiaToggle (Find-UiaElement $w '访问项目主页 (W)') $false
            Invoke-UiaElement (Find-UiaElement $w '完成安装(F)')
        }
        $r.init | Should -Be 'ok'
        $r.action | Should -Be 'finish'
        $r.readme | Should -Be '0'
        $r.website | Should -Be '0'
    }

    It 'returns launch with the website option checked by default' {
        $r = Invoke-ContractNsi $script:built -Environment @{ DUI_AUTOMATION = '1' } -Driver {
            param($p)
            $w = Get-InstallerWindowElement -Process $p
            Invoke-UiaElement (Find-UiaElement $w '立刻启动(L)')
        }
        $r.action | Should -Be 'launch'
        $r.readme | Should -Be '0'
        $r.website | Should -Be '1'
    }

    It 'keeps the caption close button disabled on the finish page' {
        $r = Invoke-ContractNsi $script:built -Environment @{ DUI_AUTOMATION = '1' } -Driver {
            param($p)
            $w = Get-InstallerWindowElement -Process $p
            Test-UiaEnabled (Find-UiaElement $w '关闭') | Should -BeFalse
            Invoke-UiaElement (Find-UiaElement $w '完成安装(F)')
        }
        $r.action | Should -Be 'finish'
    }
}

Describe 'validate callback' {
    It 'ok -> ShowWelcome returns next and $INSTDIR is the entered path' {
        $target = Join-Path ([IO.Path]::GetTempPath()) 'dui-contract\target\abcd'
        $r = Invoke-ContractNsi (Build-ContractNsi validate -Defines '/DCODE=ok' -Tag ok) -Environment @{ DUI_AUTOMATION = '1' } -Driver {
            param($p)
            $w = Get-InstallerWindowElement -Process $p
            Wait-WelcomeReady $w
            Set-UiaValue (Find-UiaElement $w '安装路径') $target
            Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
            Complete-Agreement $w
        }
        $r.welcome | Should -Be 'next'
        $r.instdir | Should -Be $target.TrimEnd('\')
        $r.validated | Should -Be $target.TrimEnd('\')
    }

    It 'space -> shows the needed / free MB and stays on the page; close + confirm -> cancel' {
        $script:errorText = $null
        $r = Invoke-ContractNsi (Build-ContractNsi validate -Defines '/DCODE=space', '/DDATA=1048576:10240' -Tag space) -Environment @{ DUI_AUTOMATION = '1' } -Driver {
            param($p)
            $w = Get-InstallerWindowElement -Process $p
            Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
            $script:errorText = (Find-UiaElement $w '磁盘空间不足*' -Like).Current.Name
            Invoke-UiaElement (Find-UiaElement $w '关闭')
            Invoke-UiaElement (Find-UiaElement $w '是(Y)')
        }
        $script:errorText | Should -Be '磁盘空间不足：需要 1024 MB，可用 10 MB'
        $r.welcome | Should -Be 'cancel'
    }

    It 'nonempty -> asks to overwrite; "是" continues' {
        $r = Invoke-ContractNsi (Build-ContractNsi validate -Defines '/DCODE=nonempty' -Tag nonempty) -Environment @{ DUI_AUTOMATION = '1' } -Driver {
            param($p)
            $w = Get-InstallerWindowElement -Process $p
            Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
            Find-UiaElement $w '目录不为空' | Out-Null
            Invoke-UiaElement (Find-UiaElement $w '是(Y)')
            Complete-Agreement $w   # the agreement comes after the path checks (004 FR-002)
        }
        $r.welcome | Should -Be 'next'
    }

    It 'rejects an invalid path in the plug-in without calling NSIS' {
        $r = Invoke-ContractNsi (Build-ContractNsi validate -Defines '/DCODE=ok' -Tag pathrule) -Environment @{ DUI_AUTOMATION = '1' } -Driver {
            param($p)
            $w = Get-InstallerWindowElement -Process $p
            Wait-WelcomeReady $w
            Set-UiaValue (Find-UiaElement $w '安装路径') 'relative\path'
            Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
            Find-UiaElement $w '请输入完整路径*' -Like | Out-Null
            Invoke-UiaElement (Find-UiaElement $w '关闭')
            Invoke-UiaElement (Find-UiaElement $w '是(Y)')
        }
        $r.Contains('validated') | Should -BeFalse
        $r.welcome | Should -Be 'cancel'
    }
}

Describe 'Worker thread calls' {
    It 'SetStage x200 and AskRetry from the install thread complete without deadlock' {
        $r = Invoke-ContractNsi (Build-ContractNsi worker-thread) -TimeoutSec 20 -Environment @{ DUI_AUTOMATION = '1' } -Driver {
            param($p)
            $w = Get-InstallerWindowElement -Process $p
            Invoke-UiaElement (Find-UiaElement $w '重试(R)' -TimeoutSec 15)
        }
        $r.stages | Should -Be '200'
        $r.retry | Should -Be 'retry'
        $r._elapsedMs | Should -BeLessThan 15000
    }
}

Describe 'OpenUrl (contract 3.5.0)' {
    It 'accepts long http(s) URLs, records them via the test hook, and rejects other schemes' {
        $out = Join-Path ([IO.Path]::GetTempPath()) ('dui-openurl-' + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.txt')
        $url = 'https://github.com/geekgeekrun/geekgeekrun/discussions/new?category=uninstall-survey&body=%0A%0A%0A-----%0A%E7%89%88%E6%9C%AC%E5%8F%B7%EF%BC%9A0.17.5%2842%29%0A%E6%8F%90%E4%BA%A4%3A50c291%0A%E6%93%8D%E4%BD%9C%E7%B3%BB%E7%BB%9F%E4%BF%A1%E6%81%AF%3A+%60Windows_NT%60+%2F+%6010.0.28000%60+%2F+%60x64%60'
        try {
            $r = Invoke-ContractNsi (Build-ContractNsi openurl) -Environment @{ DUI_OPEN_URL_FILE = $out }
            $r.result | Should -Be 'ok'
            $r.invalid | Should -Be 'error'
            (Get-Content -LiteralPath $out -Raw).Trim() | Should -Be $url
        } finally {
            Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue
        }
    }
}
