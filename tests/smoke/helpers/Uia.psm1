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

# --- License agreement window (specs/004-agreement-dialog) -------------------------------------------------
# An owned window of the installer window, so UIA lists it as a child of the installer window element.
# The IE control does not expose its page to UIA here; its DOM is reached cross-process instead
# (WM_HTML_GETOBJECT + ObjectFromLresult), which also lets the tests read the highlight state.
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
namespace DuiTest {
public static class IeDom {
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern uint RegisterWindowMessage(string s);
    [DllImport("user32.dll")] static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
    [DllImport("oleacc.dll")] static extern int ObjectFromLresult(IntPtr l, ref Guid iid, IntPtr w, [MarshalAs(UnmanagedType.IDispatch)] out object o);
    public static object Document(IntPtr ieServer) {
        IntPtr r;
        SendMessageTimeout(ieServer, RegisterWindowMessage("WM_HTML_GETOBJECT"), IntPtr.Zero, IntPtr.Zero, 2, 5000, out r);
        if (r == IntPtr.Zero) return null;
        Guid iid = new Guid("626FC520-A41E-11CF-A731-00A0C9082637");  // IHTMLDocument2
        object doc;
        return ObjectFromLresult(r, ref iid, IntPtr.Zero, out doc) == 0 ? doc : null;
    }
}
}
'@ -ErrorAction SilentlyContinue

function Get-AgreementWindow {
    param([Parameter(Mandatory)] $Window, [int] $TimeoutSec = 15, [switch] $Optional)
    $cond = New-Object System.Windows.Automation.PropertyCondition ($script:AE::ClassNameProperty, 'DuiAgreementWindow')
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    do {
        $a = $Window.FindFirst([System.Windows.Automation.TreeScope]::Children, $cond)
        if ($a) { return $a }
        Start-Sleep -Milliseconds 150
    } while ((Get-Date) -lt $deadline)
    if ($Optional) { return $null }
    throw "Agreement window did not appear within $TimeoutSec s"
}

function Find-AgreementChild([Parameter(Mandatory)] $Agreement, [Parameter(Mandatory)] [string] $ClassName) {
    $Agreement.FindFirst([System.Windows.Automation.TreeScope]::Descendants,
        (New-Object System.Windows.Automation.PropertyCondition ($script:AE::ClassNameProperty, $ClassName)))
}

# 'webview2' | 'ie' | '' (page window not created yet).
function Get-AgreementEngine {
    param([Parameter(Mandatory)] $Agreement)
    if (Find-AgreementChild $Agreement 'Internet Explorer_Server') { return 'ie' }
    if (Find-AgreementChild $Agreement 'Chrome_WidgetWin_1') { return 'webview2' }
    return ''
}

# The page's check boxes ("条款 1".."条款 N"), WebView2 only (UIA).
function Get-AgreementCheckBoxes {
    param([Parameter(Mandatory)] $Agreement, [int] $Expected = 7, [int] $TimeoutSec = 15)
    $cond = New-Object System.Windows.Automation.PropertyCondition ($script:AE::ControlTypeProperty, [System.Windows.Automation.ControlType]::CheckBox)
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    do {
        $boxes = @($Agreement.FindAll([System.Windows.Automation.TreeScope]::Descendants, $cond))
        if ($boxes.Count -ge $Expected) { return $boxes }
        Start-Sleep -Milliseconds 200
    } while ((Get-Date) -lt $deadline)
    throw "Expected $Expected agreement check boxes, found $($boxes.Count)"
}

# IE only: the page's <input type=checkbox> elements (DOM objects: .checked, .click(), .parentElement.className).
function Get-AgreementIeInputs {
    param([Parameter(Mandatory)] $Agreement, [int] $TimeoutSec = 15)
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    do {
        $ie = Find-AgreementChild $Agreement 'Internet Explorer_Server'
        if ($ie) {
            try {
                $doc = [DuiTest.IeDom]::Document([IntPtr]$ie.Current.NativeWindowHandle)
                if ($doc) {
                    $list = $doc.getElementsByTagName('input')
                    if ($list.length -ge 7) { return @(for ($i = 0; $i -lt $list.length; $i++) { $list.item($i) }) }
                }
            } catch { }   # the document is still loading
        }
        Start-Sleep -Milliseconds 200
    } while ((Get-Date) -lt $deadline)
    throw 'IE agreement page not reachable'
}

# Checks the first -Count clauses (all by default). Waits for the page to be ready.
function Set-AgreementClauses {
    param([Parameter(Mandatory)] $Agreement, [int] $Count = 7)
    Wait-Until { Get-AgreementEngine $Agreement } -TimeoutSec 20 -Message 'agreement page window'
    if ((Get-AgreementEngine $Agreement) -eq 'ie') {
        $inputs = Get-AgreementIeInputs $Agreement
        for ($i = 0; $i -lt $Count; $i++) { if (-not $inputs[$i].checked) { $inputs[$i].click() } }
    } else {
        $boxes = Get-AgreementCheckBoxes $Agreement
        for ($i = 0; $i -lt $Count; $i++) { Set-UiaToggle $boxes[$i] $true }
    }
}

# The welcome page is shown (faded in) just before it starts handling input; until then clicks are dropped and
# the path box is still empty. Waits until the page has filled in its default path.
function Wait-WelcomeReady {
    param([Parameter(Mandatory)] $Window, [int] $TimeoutSec = 15)
    $edit = Find-UiaElement $Window '安装路径' -TimeoutSec $TimeoutSec
    Wait-Until { (Get-UiaValue $edit) } -TimeoutSec $TimeoutSec -Message 'welcome page ready'
    Start-Sleep -Milliseconds 300
}

# The usual path after "开始安装": check all clauses, agree, wait until the agreement window is gone.
function Complete-Agreement {
    param([Parameter(Mandatory)] $Window, [int] $TimeoutSec = 20)
    $a = Get-AgreementWindow $Window -TimeoutSec $TimeoutSec
    Set-AgreementClauses $a
    Invoke-UiaElement (Find-UiaElement $a '我已经阅读，并接受上方所提及的相关风险，并决定继续使用本程序(A)')
    Wait-Until { -not (Get-AgreementWindow $Window -TimeoutSec 0 -Optional) } -TimeoutSec 10 -Message 'agreement closed'
}

Export-ModuleMember -Function Get-InstallerWindowElement, Get-UiaElements, Find-UiaElement, Invoke-UiaElement,
    Get-UiaToggle, Set-UiaToggle, Set-UiaValue, Get-UiaValue, Test-UiaEnabled, Wait-Until,
    Wait-WelcomeReady, Get-AgreementWindow, Get-AgreementEngine, Get-AgreementCheckBoxes, Get-AgreementIeInputs, Set-AgreementClauses,
    Complete-Agreement
