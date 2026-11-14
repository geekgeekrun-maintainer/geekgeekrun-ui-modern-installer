# Authenticode signing helpers - for automated tests only.
#
# The installers are unsigned by design in a plain build, and a production package stays unsigned:
# release packaging does not pass -Sign / -SignThumbprint. Signing exists here for one reason: an
# unsigned exe can be stopped by a Windows "unknown publisher" prompt, and a prompt has nobody to
# answer it in a headless run, so `Start-Process -Wait` in a test waits forever.
#
# For local testing we sign with a self-signed code-signing certificate kept in the current user's
# store. It is trusted only on this machine - which is exactly the scope that matters for the tests.

Set-StrictMode -Version Latest

$script:DefaultSubject = 'CN=ABCD Demo Dev'
$script:CertStore = 'Cert:\CurrentUser\My'

function Get-SignToolExe {
    <# signtool.exe from the pinned Windows SDK, falling back to the newest installed one. #>
    param([string] $SdkVersion = '10.0.22621.0')

    $root = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
    $candidates = @(
        (Join-Path $root "$SdkVersion\x86\signtool.exe"),
        (Join-Path $root "$SdkVersion\x64\signtool.exe")
    )
    foreach ($c in $candidates) { if (Test-Path $c) { return $c } }

    $newest = Get-ChildItem $root -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^10\.' } |
        Sort-Object Name -Descending |
        ForEach-Object { Join-Path $_.FullName 'x86\signtool.exe' } |
        Where-Object { Test-Path $_ } |
        Select-Object -First 1
    if ($newest) { return $newest }
    throw "signtool.exe not found under $root. Install the Windows SDK."
}

function Get-DevSigningCert {
    <#
      Returns a code-signing certificate from the current user's store, creating and trusting a
      self-signed one when none exists. Trusting it means adding it to the current user's Root and
      TrustedPublisher stores - no administrator rights and no machine-wide effect.
    #>
    param(
        [string] $Subject = $script:DefaultSubject,
        [string] $Thumbprint,
        [switch] $Create
    )

    if ($Thumbprint) {
        $found = Get-ChildItem Cert:\CurrentUser\My -CodeSigningCert | Where-Object Thumbprint -eq $Thumbprint
        if (-not $found) { throw "No code-signing certificate with thumbprint $Thumbprint in CurrentUser\My." }
        return $found
    }

    $existing = Get-ChildItem Cert:\CurrentUser\My -CodeSigningCert |
        Where-Object { $_.Subject -eq $Subject -and $_.NotAfter -gt (Get-Date).AddDays(7) } |
        Select-Object -First 1
    if ($existing) { return $existing }
    if (-not $Create) {
        throw "No usable code-signing certificate for '$Subject'. Re-run with -Sign to create one."
    }

    Write-Host "Creating self-signed code-signing certificate '$Subject'" -ForegroundColor Cyan
    $cert = New-SelfSignedCertificate `
        -Type CodeSigningCert `
        -Subject $Subject `
        -CertStoreLocation $script:CertStore `
        -KeyUsage DigitalSignature `
        -KeyExportPolicy Exportable `
        -NotAfter (Get-Date).AddYears(3) `
        -TextExtension @('2.5.29.37={text}1.3.6.1.5.5.7.3.3')

    # Trust it for this user only. Without these two the signature is "present but untrusted",
    # which is not enough to silence the prompts.
    foreach ($storeName in 'Root', 'TrustedPublisher') {
        $store = New-Object System.Security.Cryptography.X509Certificates.X509Store($storeName, 'CurrentUser')
        $store.Open('ReadWrite')
        try { $store.Add($cert) } finally { $store.Close() }
    }
    Write-Host "Certificate $($cert.Thumbprint) created and trusted for the current user" -ForegroundColor Green
    return $cert
}

function Invoke-SignFile {
    <# Signs one file. No timestamping: a dev certificate is only valid on this machine anyway. #>
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [string] $Thumbprint,
        [string] $SignTool
    )
    if (-not $SignTool) { $SignTool = Get-SignToolExe }
    if (-not (Test-Path $Path)) { throw "Cannot sign missing file: $Path" }

    $out = & $SignTool sign /fd sha256 /sha1 $Thumbprint /v $Path 2>&1
    if ($LASTEXITCODE) { throw "signtool failed for $Path`n$($out -join "`n")" }
    Write-Host "signed: $(Split-Path $Path -Leaf)" -ForegroundColor DarkGray
}

function Test-Signature {
    param([Parameter(Mandatory)] [string] $Path, [string] $SignTool)
    if (-not $SignTool) { $SignTool = Get-SignToolExe }
    & $SignTool verify /pa /v $Path | Out-Null
    return ($LASTEXITCODE -eq 0)
}

Export-ModuleMember -Function Get-SignToolExe, Get-DevSigningCert, Invoke-SignFile, Test-Signature
