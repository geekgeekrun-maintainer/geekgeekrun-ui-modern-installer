<#
  Runs inside Windows Sandbox (tests/smoke/sandbox.wsb): a clean machine with only Windows PowerShell 5.1.
  Pester 5 is taken from the repository's tests\tools\Pester if present (copy it there from the host with
  `Save-Module Pester -Path tests\tools -MinimumVersion 5.5.0`), otherwise installed from PSGallery.
  Results: C:\repo\dist\sandbox-results\ (mapped back to the host).
#>
$ErrorActionPreference = 'Stop'
$repo = 'C:\repo'
$out = Join-Path $repo 'dist\sandbox-results'
New-Item -ItemType Directory -Force $out | Out-Null
Start-Transcript -Path (Join-Path $out 'transcript.txt') -Force

$local = Join-Path $repo 'tests\tools\Pester'
if (Test-Path $local) {
    Import-Module (Get-ChildItem $local -Recurse -Filter Pester.psd1 | Select-Object -First 1).FullName -Force
} else {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Install-PackageProvider NuGet -Force -Scope CurrentUser | Out-Null
    Install-Module Pester -MinimumVersion 5.5.0 -Force -SkipPublisherCheck -Scope CurrentUser
    Import-Module Pester -MinimumVersion 5.5.0 -Force
}

$cfg = New-PesterConfiguration
# Legacy upgrade needs the fixtures in dist\fixtures (tests\fixtures\legacy\build.ps1 builds them).
# slow: the 60 s timeout case stays out of the sandbox run unless ABCD_SLOW_TESTS is set.
$cfg.Run.Path = @('Silent.Tests.ps1', 'UiFlow.Tests.ps1', 'Rollback.Tests.ps1', 'Language.Tests.ps1',
                  'InstallScope.Tests.ps1', 'LegacyUpgrade.Tests.ps1') |
    ForEach-Object { Join-Path $repo "tests\smoke\$_" }
$cfg.Output.Verbosity = 'Detailed'
$cfg.TestResult.Enabled = $true
$cfg.TestResult.OutputPath = Join-Path $out 'results.xml'
$cfg.Run.PassThru = $true
$r = Invoke-Pester -Configuration $cfg
"passed=$($r.PassedCount) failed=$($r.FailedCount)" | Set-Content (Join-Path $out 'summary.txt')
Stop-Transcript
