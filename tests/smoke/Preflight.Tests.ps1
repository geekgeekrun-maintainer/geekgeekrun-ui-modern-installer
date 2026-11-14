# specs/005-preflight-checks: checks before the installer UI. System requirements (Windows 10 1507+, x86_64, 1 GB RAM;
# test builds fake the detected values through ABCD_FAKE_WINVER / ABCD_FAKE_CPU / ABCD_FAKE_RAM_MB) and the package
# integrity check (CRCCheck force). Failures show a native message box only: DuiInstaller.dll is never loaded.
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'helpers\Smoke.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot 'helpers\Uia.psm1') -Force
    $script:installer = Get-TestInstaller
    $script:AE = [System.Windows.Automation.AutomationElement]
    if (-not ('PreflightTest.W' -as [type])) {
        Add-Type -Namespace PreflightTest -Name W -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
'@
    }

    # Waits for the first top-level window of $Process: a native box (#32770, visible) or the installer UI.
    function script:Wait-FirstWindow($Process, [int] $TimeoutSec = 15) {
        $deadline = (Get-Date).AddSeconds($TimeoutSec)
        do {
            $wins = @($script:AE::RootElement.FindAll('Children',
                (New-Object System.Windows.Automation.PropertyCondition ($script:AE::ProcessIdProperty, $Process.Id))))
            $ui = $wins | Where-Object { $_.Current.ClassName -eq 'DuiInstallerWindow' } | Select-Object -First 1
            $box = $wins | Where-Object { $_.Current.ClassName -eq '#32770' -and -not $_.Current.IsOffscreen } | Select-Object -First 1
            if ($ui) { return [pscustomobject]@{ Kind = 'ui'; Element = $ui; Text = '' } }
            if ($box) {
                $text = ($box.FindAll('Descendants', [System.Windows.Automation.Condition]::TrueCondition) |
                    ForEach-Object { $_.Current.Name } | Where-Object { $_ }) -join "`n"
                return [pscustomobject]@{ Kind = 'box'; Element = $box; Text = $text; Title = $box.Current.Name }
            }
            if ($Process.HasExited) { return $null }
            Start-Sleep -Milliseconds 150
        } while ((Get-Date) -lt $deadline)
        $null
    }
    # Closes a native message box (a single "OK" button has the IDCANCEL id) and returns the exit code.
    function script:Close-Box($Process, $Window) {
        [void][PreflightTest.W]::PostMessageW([IntPtr]$Window.Element.Current.NativeWindowHandle, 0x111, [IntPtr]2, [IntPtr]::Zero)
        $Process.WaitForExit(10000) | Should -BeTrue
        $Process.ExitCode
    }
    function script:Start-Faked([hashtable] $Fake, [string[]] $Arguments = @()) {
        $env_ = @{ DUI_AUTOMATION = '1' }
        foreach ($k in $Fake.Keys) { $env_[$k] = $Fake[$k] }
        Start-Installer $script:installer -Arguments $Arguments -Environment $env_
    }
}

Describe 'System requirements' {
    It 'lets this machine through to the installer UI (also at exactly Windows 10 1507 / 1024 MB, and ARM64 with x64 emulation)' {
        foreach ($fake in @{}, @{ ABCD_FAKE_WINVER = '10.0.10240'; ABCD_FAKE_RAM_MB = '1024'; ABCD_FAKE_CPU = 'x64' },
                          @{ ABCD_FAKE_CPU = 'arm64-x64emu' }) {
            $p = Start-Faked $fake
            try {
                $w = Wait-FirstWindow $p
                $w.Kind | Should -Be 'ui'
            } finally { if (-not $p.HasExited) { $p.Kill() } }
        }
    }

    It 'refuses <Name> with a native box and exit code 3, without loading the UI' -ForEach @(
        @{ Name = 'Windows 8.1'; Fake = @{ ABCD_FAKE_WINVER = '6.3.9600' }; Lines = @('*操作系统：需要 Windows 10（1507）或更高版本，当前为 Windows 6.3 (9600)*') }
        @{ Name = 'a pre-1507 build'; Fake = @{ ABCD_FAKE_WINVER = '10.0.10239' }; Lines = @('*当前为 Windows 10.0 (10239)*') }
        @{ Name = 'an x86 processor'; Fake = @{ ABCD_FAKE_CPU = 'x86' }; Lines = @('*处理器：需要 x86_64 处理器，或支持 x64 模拟的 ARM64 处理器，当前为 x86*') }
        @{ Name = 'ARM64 without x64 emulation'; Fake = @{ ABCD_FAKE_CPU = 'arm64' }; Lines = @('*当前为 ARM64（系统不支持 x64 模拟）*') }
        @{ Name = 'less than 1 GB of memory'; Fake = @{ ABCD_FAKE_RAM_MB = '1023' }; Lines = @('*内存：至少需要 1 GB，当前为 1023 MB*') }
        @{ Name = 'all three at once'; Fake = @{ ABCD_FAKE_WINVER = '6.1.7601'; ABCD_FAKE_CPU = 'x86'; ABCD_FAKE_RAM_MB = '512' }
           Lines = @('*Windows 6.1 (7601)*', '*当前为 x86*', '*当前为 512 MB*') }
    ) {
        $p = Start-Faked $Fake
        try {
            $w = Wait-FirstWindow $p
            $w.Kind | Should -Be 'box'
            $w.Text | Should -BeLike '*无法安装 ABCD：这台电脑不满足最低系统要求。*'
            foreach ($line in $Lines) { $w.Text | Should -BeLike $line }
            Close-Box $p $w | Should -Be 3
        } finally { if (-not $p.HasExited) { $p.Kill() } }
    }

    It 'shows the box in the installer language (/LANG=1033)' {
        $p = Start-Faked @{ ABCD_FAKE_CPU = 'x86' } @('/LANG=1033')
        try {
            $w = Wait-FirstWindow $p
            $w.Text | Should -BeLike '*ABCD cannot be installed: this PC does not meet the minimum system requirements.*'
            $w.Text | Should -BeLike '*Processor: an x86_64 processor, or an ARM64 one with x64 emulation, is required; this PC has x86*'
            Close-Box $p $w | Should -Be 3
        } finally { if (-not $p.HasExited) { $p.Kill() } }
    }

    It 'silent install: no box, exit code 3, nothing installed' {
        $target = New-TestTarget 'preflight'
        try {
            $p = Start-Faked @{ ABCD_FAKE_RAM_MB = '512' } @('/S', "/D=$target")
            $p.WaitForExit(15000) | Should -BeTrue
            $p.ExitCode | Should -Be 3
            Join-Path $target 'abcd.exe' | Should -Not -Exist
        } finally { Remove-TestInstall $target }
    }
}

Describe 'Package integrity' {
    BeforeAll {
        # A copy with one byte flipped in the compressed data.
        $script:crcDir = Join-Path ([IO.Path]::GetTempPath()) ('abcd-crc-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Force $script:crcDir | Out-Null
        $script:corrupt = Join-Path $script:crcDir 'setup-corrupt.exe'
        $bytes = [IO.File]::ReadAllBytes($script:installer)
        $i = [int]($bytes.Length * 0.6)
        $bytes[$i] = $bytes[$i] -bxor 0xFF
        [IO.File]::WriteAllBytes($script:corrupt, $bytes)
    }
    AfterAll { Remove-Item $script:crcDir -Recurse -Force -ErrorAction SilentlyContinue }

    It 'a damaged package shows NSIS''s native integrity error, even with /NCRC, and never loads the UI' {
        foreach ($arguments in @(), @('/NCRC')) {
            $env:DUI_AUTOMATION = '1'
            try { $p = Start-ProcessDirect -FilePath $script:corrupt -Arguments $arguments -PassThru } finally { $env:DUI_AUTOMATION = $null }
            try {
                $w = Wait-FirstWindow $p
                $w.Kind | Should -Be 'box'
                $w.Title | Should -Be 'NSIS Error'
                $w.Text | Should -BeLike '*Installer integrity check has failed*'
                Close-Box $p $w | Out-Null
            } finally { if (-not $p.HasExited) { $p.Kill() } }
        }
    }

    It 'a damaged package installs nothing silently (non-zero exit code)' {
        $target = Join-Path $script:crcDir 'target'
        $p = Start-ProcessDirect -FilePath $script:corrupt -Arguments @('/S', "/D=$target") -PassThru
        $p.WaitForExit(15000) | Should -BeTrue
        $p.ExitCode | Should -Not -Be 0
        Join-Path $target 'abcd.exe' | Should -Not -Exist
    }
}
