# UI Automation helpers for the installer UI. The windowless DuiLib controls are exposed through the
# plug-in's MSAA server (research R11); UIA reads them via its MSAA proxy (Invoke / Toggle / Value).
Set-StrictMode -Version Latest
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes

$script:AE = [System.Windows.Automation.AutomationElement]

function Get-InstallerWindowElement {
    param([Parameter(Mandatory)] [System.Diagnostics.Process] $Process, [int] $TimeoutSec = 20)
    $cond = New-Object System.Windows.Automation.AndCondition (
        (New-Object System.Windows.Automation.PropertyCondition ($script:AE::ProcessIdProperty, $Process.Id)),
        (New-Object System.Windows.Automation.PropertyCondition ($script:AE::ClassNameProperty, 'DuiInstallerWindow')))
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while ((Get-Date) -lt $deadline) {
        if ($Process.HasExited) { throw "Installer exited (code $($Process.ExitCode)) before its window appeared" }
        $w = $script:AE::RootElement.FindFirst([System.Windows.Automation.TreeScope]::Children, $cond)
        if ($w) { return $w }
        Start-Sleep -Milliseconds 150
    }
    throw "Installer window did not appear within $TimeoutSec s"
}

function Get-UiaElements {
    param([Parameter(Mandatory)] $Window)
    $Window.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
}

function Find-UiaElement {
    <# Finds a descendant whose Name equals (or matches, with -Like) the given text. Waits up to -TimeoutSec. #>
    param([Parameter(Mandatory)] $Window, [Parameter(Mandatory)] [string] $Name, [switch] $Like,
          [int] $TimeoutSec = 10, [switch] $Optional)
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    do {
        foreach ($e in Get-UiaElements $Window) {
            $n = $e.Current.Name
            if (($Like -and $n -like $Name) -or (-not $Like -and $n -eq $Name)) { return $e }
        }
        Start-Sleep -Milliseconds 150
    } while ((Get-Date) -lt $deadline)
    if ($Optional) { return $null }
    $names = (Get-UiaElements $Window | ForEach-Object { $_.Current.Name }) -join ' | '
    throw "UIA element '$Name' not found. Present: $names"
}

function Invoke-UiaElement {
    param([Parameter(Mandatory)] $Element)
    $p = $null
    if ($Element.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$p)) { $p.Invoke(); return }
    if ($Element.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$p)) { $p.Toggle(); return }
    throw "Element '$($Element.Current.Name)' supports neither Invoke nor Toggle"
}

function Get-UiaToggle {
    param([Parameter(Mandatory)] $Element)
    $p = $Element.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern)
    return $p.Current.ToggleState -eq [System.Windows.Automation.ToggleState]::On
}

function Set-UiaToggle {
    param([Parameter(Mandatory)] $Element, [Parameter(Mandatory)] [bool] $On)
    $p = $Element.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern)
    $deadline = (Get-Date).AddSeconds(5)
    while ((Get-UiaToggle $Element) -ne $On) {
        if ((Get-Date) -gt $deadline) { throw "Could not set '$($Element.Current.Name)' to $On" }
        $p.Toggle()
        Start-Sleep -Milliseconds 300
    }
}

function Set-UiaValue {
    param([Parameter(Mandatory)] $Element, [Parameter(Mandatory)] [AllowEmptyString()] [string] $Value)
    $Element.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($Value)
}

function Get-UiaValue {
    param([Parameter(Mandatory)] $Element)
    $p = $null
    if ($Element.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$p)) { return $p.Current.Value }
    if ($Element.TryGetCurrentPattern([System.Windows.Automation.LegacyIAccessiblePattern]::Pattern, [ref]$p)) { return $p.Current.Value }
    return $null
}

function Test-UiaEnabled {
    param([Parameter(Mandatory)] $Element)
    return $Element.Current.IsEnabled
}

function Wait-Until {
    param([Parameter(Mandatory)] [scriptblock] $Condition, [int] $TimeoutSec = 30, [string] $Message = 'condition')
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while ((Get-Date) -lt $deadline) {
        try { if (& $Condition) { return } } catch { }
        Start-Sleep -Milliseconds 200
    }
    throw "Timed out after $TimeoutSec s waiting for $Message"
}

Export-ModuleMember -Function Get-InstallerWindowElement, Get-UiaElements, Find-UiaElement, Invoke-UiaElement,
    Get-UiaToggle, Set-UiaToggle, Set-UiaValue, Get-UiaValue, Test-UiaEnabled, Wait-Until
