<#
  Called by makensis through !packhdr with the uncompressed exehead (research R2).
  Merges installer/manifest/dpi.manifest into the exehead's RT_MANIFEST #1 resource.
  Exit code 0 = success; anything else makes makensis report a packer error.
#>
param(
    [Parameter(Mandatory)] [string] $ExeHead,
    [Parameter(Mandatory)] [string] $Mt,
    [Parameter(Mandatory)] [string] $Manifest,
    [string] $Log
)
$ErrorActionPreference = 'Stop'
function Write-Log($msg) { if ($Log) { Add-Content -Path $Log -Value $msg -Encoding utf8 } }

try {
    $work = Join-Path ([IO.Path]::GetTempPath()) ("dui-manifest-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $work | Out-Null
    # mt.exe resolves resources through the PE loader, which wants an .exe extension.
    $exe = Join-Path $work 'exehead.exe'
    Copy-Item -LiteralPath $ExeHead -Destination $exe
    $current = Join-Path $work 'current.manifest'
    $merged = Join-Path $work 'merged.manifest'

    $out = & $Mt -nologo "-inputresource:$exe;#1" "-out:$current" 2>&1
    Write-Log "extract: $LASTEXITCODE $out"
    if ($LASTEXITCODE) { throw "mt extract failed ($LASTEXITCODE): $out" }

    # NSIS writes <dpiAware>true</dpiAware> when ManifestDPIAware is set; drop the existing
    # windowsSettings so the merged manifest carries exactly the values from dpi.manifest.
    [xml]$doc = Get-Content -LiteralPath $current -Raw
    $ns = New-Object Xml.XmlNamespaceManager $doc.NameTable
    $ns.AddNamespace('v3', 'urn:schemas-microsoft-com:asm.v3')
    foreach ($node in @($doc.SelectNodes('//v3:application[v3:windowsSettings]', $ns))) {
        [void]$node.ParentNode.RemoveChild($node)
    }
    $doc.Save($current)

    $out = & $Mt -nologo -manifest $current $Manifest "-out:$merged" 2>&1
    Write-Log "merge: $LASTEXITCODE $out"
    if ($LASTEXITCODE) { throw "mt merge failed ($LASTEXITCODE): $out" }

    $out = & $Mt -nologo -manifest $merged "-outputresource:$exe;#1" 2>&1
    Write-Log "write: $LASTEXITCODE $out"
    if ($LASTEXITCODE) { throw "mt outputresource failed ($LASTEXITCODE): $out" }

    Copy-Item -LiteralPath $exe -Destination $ExeHead -Force
    Remove-Item -LiteralPath $work -Recurse -Force
    exit 0
}
catch {
    Write-Log "ERROR: $_"
    [Console]::Error.WriteLine("merge-manifest: $_")
    exit 1
}
