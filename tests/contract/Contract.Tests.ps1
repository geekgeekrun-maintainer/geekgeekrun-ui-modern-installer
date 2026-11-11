# DuiInstaller plug-in contract tests (contracts/plugin-contract.md v1.1.0). Requires a built plug-in
# (scripts/build.ps1). UI cases drive the real window through UI Automation.
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Invoke-Nsi.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot '..\smoke\helpers\Uia.psm1') -Force
}

Describe 'GetVersion' {
    It 'returns the contract version 1.1.0' {
        $r = Invoke-ContractNsi (Build-ContractNsi getversion)
        $r.version | Should -Be '1.1.0'
    }
}

Describe 'Silent mode defaults' {
    It 'returns ok / next / abort / finish,1 without any UI' {
        $r = Invoke-ContractNsi (Build-ContractNsi silent) -Arguments '/S'
        $r.init | Should -Be 'ok'
        $r.welcome | Should -Be 'next'
        $r.retry | Should -Be 'abort'
        $r.action | Should -Be 'finish'
        $r.shortcut | Should -Be '1'
        $r.done | Should -Be '1'
    }
}

Describe 'ShowFinish' {
    BeforeAll { $script:built = Build-ContractNsi finish }

    It 'pops the action first, then the shortcut flag (finish, unchecked)' {
        $r = Invoke-ContractNsi $script:built -Environment @{ DUI_AUTOMATION = '1' } -Driver {
            param($p)
            $w = Get-InstallerWindowElement -Process $p
            Set-UiaToggle (Find-UiaElement $w '创建桌面快捷方式(D)') $false
            Invoke-UiaElement (Find-UiaElement $w '完成安装(F)')
        }
        $r.init | Should -Be 'ok'
        $r.action | Should -Be 'finish'
        $r.shortcut | Should -Be '0'
    }

    It 'returns launch with the default (checked) shortcut' {
        $r = Invoke-ContractNsi $script:built -Environment @{ DUI_AUTOMATION = '1' } -Driver {
            param($p)
            $w = Get-InstallerWindowElement -Process $p
            Invoke-UiaElement (Find-UiaElement $w '立刻启动(L)')
        }
        $r.action | Should -Be 'launch'
        $r.shortcut | Should -Be '1'
    }

    It 'treats the caption close button like "finish"' {
        $r = Invoke-ContractNsi $script:built -Environment @{ DUI_AUTOMATION = '1' } -Driver {
            param($p)
            $w = Get-InstallerWindowElement -Process $p
            Invoke-UiaElement (Find-UiaElement $w '关闭')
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
            Set-UiaValue (Find-UiaElement $w '安装路径') $target
            Set-UiaToggle (Find-UiaElement $w '我已阅读并接受用户协议') $true
            Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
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
            Set-UiaToggle (Find-UiaElement $w '我已阅读并接受用户协议') $true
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
            Set-UiaToggle (Find-UiaElement $w '我已阅读并接受用户协议') $true
            Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
            Find-UiaElement $w '目录不为空' | Out-Null
            Invoke-UiaElement (Find-UiaElement $w '是(Y)')
        }
        $r.welcome | Should -Be 'next'
    }

    It 'rejects an invalid path in the plug-in without calling NSIS' {
        $r = Invoke-ContractNsi (Build-ContractNsi validate -Defines '/DCODE=ok' -Tag pathrule) -Environment @{ DUI_AUTOMATION = '1' } -Driver {
            param($p)
            $w = Get-InstallerWindowElement -Process $p
            Set-UiaValue (Find-UiaElement $w '安装路径') 'relative\path'
            Set-UiaToggle (Find-UiaElement $w '我已阅读并接受用户协议') $true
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
