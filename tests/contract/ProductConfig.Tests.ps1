# specs/008-uninstaller-retention-feedback: the product config JSON generates the data-dir macro, the feedback
# URL wiring and the pre-uninstall/build-info defines.
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    $script:root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
    $script:fixture = Join-Path $PSScriptRoot '..\fixtures\product\geekgeekrun.json'
    $script:build = Join-Path $script:root 'scripts\build.ps1'
    $script:definesFile = Join-Path $script:root 'build\win32-release\product-defines.nsh'
    $script:dataFile = Join-Path $script:root 'build\win32-release\product-data.nsh'
    & powershell -NoProfile -ExecutionPolicy Bypass -File $script:build -ProductConfig $script:fixture `
        -InstallerOnly -NoBaseline -OutName setup-product-test.exe | Out-Host
    if ($LASTEXITCODE) { throw "product-config build failed ($LASTEXITCODE)" }
    $script:defines = Get-Content -LiteralPath $script:definesFile -Raw -Encoding utf8
    $script:data = Get-Content -LiteralPath $script:dataFile -Raw -Encoding utf8
}

Describe 'Product config -> NSIS defines' {
    It 'writes the data directory macro for ~/.geekgeekrun' {
        $script:data | Should -Match ([regex]::Escape('RMDir /r "$PROFILE\.geekgeekrun"'))
    }

    It 'wires the feedback URL, the separator and the enabled switch' {
        $script:defines | Should -Match ([regex]::Escape('!define UNINSTALL_DONE_URL "https://github.com/geekgeekrun/geekgeekrun/discussions/new?category=uninstall-survey"'))
        $script:defines | Should -Match ([regex]::Escape('!define UNINSTALL_DONE_SEP "&"'))
        $script:defines | Should -Match ([regex]::Escape('!define UNINSTALL_FEEDBACK "1"'))
    }

    It 'passes build-info fields to the footer defines' {
        $script:defines | Should -Match ([regex]::Escape('!define PRODUCT_BUILD "41"'))
        $script:defines | Should -Match ([regex]::Escape('!define PRODUCT_COMMIT "9d3408d1f3fd5bba0e44736233408e2be2e48536"'))
    }

    It 'passes the product brand name for the finish page' {
        $script:defines | Should -Match ([regex]::Escape('!define PRODUCT_BRAND_NAME "牛人快跑"'))
    }

    It 'uses ~/.geekgeekrun as the clean-install directory' {
        $script:defines | Should -Match ([regex]::Escape('!define PRODUCT_CLEAN_DIR "$PROFILE\.geekgeekrun"'))
    }

    It 'passes the pre-uninstall command and timeout' {
        $script:defines | Should -Match ([regex]::Escape('!define PRODUCT_PRE_UNINSTALL_ARGS "--ignore-installer-request-quit"'))
        $script:defines | Should -Match '!define PRODUCT_PRE_UNINSTALL_TIMEOUT_MS 1500'
    }
}
