# specs/008-product-agreement-page: the agreement page built by the product repo (not the demo skin) is
# injected with -AgreementPage. These cases need a TestHooks installer built that way:
#   ./scripts/build.ps1 -TestHooks -AgreementPage <product>/dist/page.html -OutName setup-product-test.exe
#   $env:ABCD_PRODUCT_INSTALLER = '<repo>/dist/setup-product-test.exe'
# Without that variable the whole file is skipped, so the default suite (demo page) is unaffected.
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

# Evaluated during discovery: -Skip cannot see variables set in BeforeAll.
$script:hasProductInstaller = [bool](
    $env:ABCD_PRODUCT_INSTALLER -and (Test-Path -LiteralPath $env:ABCD_PRODUCT_INSTALLER)
)

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Smoke.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Uia.psm1') -Force
    $script:agreeName = '我已经阅读，并接受上方所提及的相关风险，并决定继续使用本程序(A)'
    $script:bossUrl = 'https://about.zhipin.com/agreement/'
    $script:sourceInstaller = $env:ABCD_PRODUCT_INSTALLER
    $script:installer = $null
    if ($script:sourceInstaller -and (Test-Path -LiteralPath $script:sourceInstaller)) {
        # A process whose image lives inside the repository cannot write outside it (sandboxed agent
        # sessions); run a copy under %TEMP%, like the other smoke suites do.
        $copyDir = Join-Path $env:TEMP ('ggr-product-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Force $copyDir | Out-Null
        $script:installer = Join-Path $copyDir 'setup.exe'
        Copy-Item -LiteralPath $script:sourceInstaller -Destination $script:installer
    }

    function script:Open-ProductAgreement([string] $Target, [hashtable] $Environment) {
        $p = Start-Installer $script:installer -Environment $Environment
        try {
            $w = Get-InstallerWindowElement -Process $p
            Wait-WelcomeReady $w
            $edit = Find-UiaElement $w '安装路径'
            Wait-Until { Set-UiaValue $edit $Target; (Get-UiaValue $edit) -eq $Target } -TimeoutSec 10 -Message 'path set'
            Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
            [pscustomobject]@{ P = $p; W = $w; A = (Get-AgreementWindow $w -TimeoutSec 20) }
        } catch {
            if (-not $p.HasExited) { $p.Kill() }
            throw
        }
    }
    function script:Wait-Closed($s) {
        Wait-Until { -not (Get-AgreementWindow $s.W -TimeoutSec 0 -Optional) } -TimeoutSec 10 -Message 'agreement closed'
    }
    # Element UI puts the classes on .el-checkbox, two levels above the native input.
    # ($Input is PowerShell's automatic pipeline variable; the parameter must use another name.)
    function script:Is-Unread($Element) {
        $el = $Element
        for ($i = 0; $i -lt 4 -and $el; $i++) {
            if ($el.className -match 'unread') { return $true }
            $el = $el.parentElement
        }
        return $false
    }
    function script:New-ExternalFile {
        $dir = New-FlagDir
        New-Item -ItemType Directory -Force $dir | Out-Null
        Join-Path $dir 'external-url.txt'
    }
    function script:Read-ExternalUrl([string] $Path) {
        (Get-Content -LiteralPath $Path -Raw).Trim()
    }
}

Describe 'Product agreement page (WebView2)' -Skip:(-not $script:hasProductInstaller) -Tag NonElevated {
    BeforeAll {
        $script:target = New-TestTarget 'product-wv2'
        $script:ggr = New-FlagDir
        $script:flag = Join-Path $script:ggr 'storage\ui-first-launch-notice-flag'
        $script:externalFile = New-ExternalFile
        $script:env = @{
            DUI_AUTOMATION = '1'
            GGR_FLAG_DIR = $script:ggr
            DUI_EXTERNAL_URL_FILE = $script:externalFile
        }
    }
    AfterAll { Remove-TestInstall $script:target }

    It 'shows the injected product page with its ten clauses and writes the first-run flag' {
        $s = Open-ProductAgreement $script:target $script:env
        try {
            Wait-Until { Get-AgreementEngine $s.A } -TimeoutSec 20 -Message 'page window'
            Get-AgreementEngine $s.A | Should -Be 'webview2'
            $boxes = Get-AgreementCheckBoxes $s.A -Expected 10
            $boxes.Count | Should -Be 10
            ($boxes | ForEach-Object { $_.Current.Name }) -join ',' |
                Should -Be '条款 1,条款 2,条款 3,条款 4,条款 5,条款 6,条款 7,条款 8,条款 9,条款 10'
            Find-UiaElement $s.A '欢迎使用GeekGeekRun*' -Like | Should -Not -BeNullOrEmpty

            $agree = Find-UiaElement $s.A $script:agreeName
            Invoke-UiaElement $agree
            (Find-UiaElement $s.A '您还有10条*' -Like -TimeoutSec 5) | Should -Not -BeNullOrEmpty
            Get-AgreementWindow $s.W -TimeoutSec 0 -Optional | Should -Not -BeNullOrEmpty

            # Element UI updates its v-model asynchronously; a human clicks one at a time.
            foreach ($b in $boxes) { Set-UiaToggle $b $true; Start-Sleep -Milliseconds 40 }
            Invoke-UiaElement $agree
            Wait-Closed $s
            Wait-Until { Test-Path -LiteralPath $script:flag } -TimeoutSec 60 -Message 'first-run flag'
        } finally { if (-not $s.P.HasExited) { $s.P.Kill() } }
        Get-Content -LiteralPath $script:flag -Raw | Should -Not -BeNullOrEmpty
    }

    It 'opens the BOSS agreement link through the host without leaving the page' {
        $target = New-TestTarget 'product-link-wv2'
        Remove-Item -LiteralPath $script:externalFile -Force -ErrorAction SilentlyContinue
        # The first case wrote the app first-run flag; a fresh GGR dir keeps this scenario on the
        # "flag missing -> show the agreement" path (specs/013).
        $linkEnv = $script:env.Clone()
        $linkEnv.GGR_FLAG_DIR = New-FlagDir
        $s = Open-ProductAgreement $target $linkEnv
        try {
            Wait-Until { Get-AgreementEngine $s.A } -TimeoutSec 20 -Message 'page window'
            Invoke-UiaElement (Find-UiaElement $s.A '《BOSS直聘用户协议》' -TimeoutSec 10)
            Wait-Until { Test-Path -LiteralPath $script:externalFile } -TimeoutSec 10 -Message 'external URL recorded'
            Read-ExternalUrl $script:externalFile | Should -Be $script:bossUrl
            Get-AgreementWindow $s.W -TimeoutSec 0 -Optional | Should -Not -BeNullOrEmpty
        } finally {
            if (-not $s.P.HasExited) { $s.P.Kill() }
            Remove-TestInstall $target
        }
    }
}

Describe 'Product agreement page (IE fallback)' -Skip:(-not $script:hasProductInstaller) -Tag NonElevated {
    BeforeAll {
        $script:target = New-TestTarget 'product-ie'
        $script:ggr = New-FlagDir
        $script:flag = Join-Path $script:ggr 'storage\ui-first-launch-notice-flag'
        $script:externalFile = New-ExternalFile
        $script:env = @{
            DUI_AUTOMATION = '1'
            DUI_AGREEMENT_ENGINE = 'ie'
            GGR_FLAG_DIR = $script:ggr
            DUI_EXTERNAL_URL_FILE = $script:externalFile
        }
    }
    AfterAll { Remove-TestInstall $script:target }

    It 'renders the Vue page in IE and accepts after every clause is checked' {
        $s = Open-ProductAgreement $script:target $script:env
        try {
            Wait-Until { (Get-AgreementEngine $s.A) -eq 'ie' } -TimeoutSec 20 -Message 'IE page'
            $inputs = Get-AgreementIeInputs $s.A
            $inputs.Count | Should -Be 10
            @($inputs | Where-Object { script:Is-Unread $_ }).Count | Should -Be 0

            Invoke-UiaElement (Find-UiaElement $s.A $script:agreeName)
            Wait-Until { @($inputs | Where-Object { script:Is-Unread $_ }).Count -eq 10 } -TimeoutSec 5 -Message '10 clauses highlighted'
            Get-AgreementWindow $s.W -TimeoutSec 0 -Optional | Should -Not -BeNullOrEmpty

            foreach ($i in $inputs) {
                if (-not $i.checked) { $i.click(); Start-Sleep -Milliseconds 40 }
            }
            Invoke-UiaElement (Find-UiaElement $s.A $script:agreeName)
            Wait-Closed $s
            Wait-Until { Test-Path -LiteralPath $script:flag } -TimeoutSec 60 -Message 'first-run flag'
        } finally { if (-not $s.P.HasExited) { $s.P.Kill() } }
        Get-Content -LiteralPath $script:flag -Raw | Should -Not -BeNullOrEmpty
    }

    It 'opens the BOSS agreement link through the IE host without leaving the page' {
        $target = New-TestTarget 'product-link-ie'
        Remove-Item -LiteralPath $script:externalFile -Force -ErrorAction SilentlyContinue
        # The first case wrote the app first-run flag; a fresh GGR dir keeps this scenario on the
        # "flag missing -> show the agreement" path (specs/013).
        $linkEnv = $script:env.Clone()
        $linkEnv.GGR_FLAG_DIR = New-FlagDir
        $s = Open-ProductAgreement $target $linkEnv
        try {
            Wait-Until { (Get-AgreementEngine $s.A) -eq 'ie' } -TimeoutSec 20 -Message 'IE page'
            $inputs = Get-AgreementIeInputs $s.A
            $doc = $inputs[0].document
            $links = $doc.getElementsByTagName('a')
            $links.length | Should -BeGreaterThan 0
            $links.item(0).click()
            Wait-Until { Test-Path -LiteralPath $script:externalFile } -TimeoutSec 10 -Message 'external URL recorded'
            Read-ExternalUrl $script:externalFile | Should -Be $script:bossUrl
            Get-AgreementWindow $s.W -TimeoutSec 0 -Optional | Should -Not -BeNullOrEmpty
        } finally {
            if (-not $s.P.HasExited) { $s.P.Kill() }
            Remove-TestInstall $target
        }
    }
}

Describe 'Product agreement page (silent install)' -Skip:(-not $script:hasProductInstaller) {
    BeforeAll {
        $script:target = New-TestTarget 'product-silent'
        $script:ggr = New-FlagDir
        $script:abcd = New-FlagDir
        $script:flag = Join-Path $script:ggr 'storage\ui-first-launch-notice-flag'
    }
    AfterAll { Remove-TestInstall $script:target }

    It 'installs without showing the agreement and does not create the flag' {
        $p = Start-ProcessDirect -FilePath $script:installer -Arguments @('/S', "/D=$script:target") `
            -Environment @{ GGR_FLAG_DIR = $script:ggr; ABCD_FLAG_DIR = $script:abcd } -PassThru
        $p.WaitForExit(120000) | Should -BeTrue
        $p.ExitCode | Should -Be 0
        Join-Path $script:target 'abcd.exe' | Should -Exist
        $script:flag | Should -Not -Exist
    }
}
