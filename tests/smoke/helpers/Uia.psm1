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
    // Why Document() came back empty, for failure messages: "the control is not there yet" (a message
    // timeout), "the document has no window yet", "oleacc refused it" (a RESTRICTED-style refusal) and
    // "not the document" have very different fixes, and a bare "not reachable" hides which one it was.
    public static string Status(IntPtr ieServer) {
        IntPtr r;
        IntPtr ok = SendMessageTimeout(ieServer, RegisterWindowMessage("WM_HTML_GETOBJECT"), IntPtr.Zero, IntPtr.Zero, 2, 5000, out r);
        if (ok == IntPtr.Zero) return "WM_HTML_GETOBJECT timed out (error " + Marshal.GetLastWin32Error() + ")";
        if (r == IntPtr.Zero) return "WM_HTML_GETOBJECT returned 0";
        Guid iid = new Guid("626FC520-A41E-11CF-A731-00A0C9082637");
        object doc;
        int hr = ObjectFromLresult(r, ref iid, IntPtr.Zero, out doc);
        if (hr != 0) return "ObjectFromLresult 0x" + hr.ToString("X8");
        if (doc == null) return "ObjectFromLresult returned no document";
        return "ok";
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

# IE only: the page's document and its <input> elements (DOM objects: .checked, .click(),
# .parentElement.className), retried while the control is still being created or the page is loading.
# The message on failure says which way the cross-process lookup failed (IeDom.Status), so a log is enough
# to tell "the harness looked too early" from "the control refused the document".
function Get-AgreementIePage {
    param([Parameter(Mandatory)] $Agreement, [int] $TimeoutSec = 15)
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    $attempts = 0
    $reason = 'no Internet Explorer_Server child'
    do {
        $attempts++
        $ie = Find-AgreementChild $Agreement 'Internet Explorer_Server'
        if ($ie) {
            try {
                $hwnd = [IntPtr]$ie.Current.NativeWindowHandle
                $doc = [DuiTest.IeDom]::Document($hwnd)
                if ($doc) {
                    $list = $doc.getElementsByTagName('input')
                    if ($list.length -ge 7) {
                        return @{ Document = $doc; Inputs = @(for ($i = 0; $i -lt $list.length; $i++) { $list.item($i) }) }
                    }
                    $reason = "the document has $($list.length) input elements"
                } else {
                    $reason = [DuiTest.IeDom]::Status($hwnd)
                }
            } catch {
                $reason = 'document access threw: ' + $_.Exception.Message
            }
        }
        Start-Sleep -Milliseconds 200
    } while ((Get-Date) -lt $deadline)
    throw "IE agreement page not reachable after $TimeoutSec s ($attempts attempts): $reason"
}

# IE only: the page's <input type=checkbox> elements.
function Get-AgreementIeInputs {
    param([Parameter(Mandatory)] $Agreement, [int] $TimeoutSec = 15)
    @((Get-AgreementIePage $Agreement -TimeoutSec $TimeoutSec).Inputs)
}

# Diagnostic only: what a cross-process element wrapper exposes, two parents deep. Some DOM members do not
# survive the marshalling (a property get can fail outright, e.g. document.url), so every probe is guarded.
function Get-IeElementInfo {
    param($Element, [int] $Depth = 0)
    if (-not $Element) { return '<null>' }
    $parts = @()
    foreach ($name in 'tagName', 'className') {
        try { $parts += ("{0}='{1}'" -f $name, $Element.$name) } catch { $parts += ("{0}=<{1}>" -f $name, $_.Exception.Message) }
    }
    if ($Depth -lt 2) {
        try { $parts += ('parent<' + (Get-IeElementInfo $Element.parentElement ($Depth + 1)) + '>') } catch { $parts += ('parent=<' + $_.Exception.Message + '>') }
    }
    $parts -join ' '
}

# The demo page puts each check box in <label class="clause">, which is what its own checkAgreement() reads
# (#content .clause -> input). A box anywhere else belongs to another page - the product agreement page that
# scripts/build.ps1 -AgreementPage packs instead (someone's CMake cache keeps that choice), or a page that is
# still being built by its script. Nothing the harness clicks there can satisfy the page, so say so at once.
function Test-IeClauseBox {
    param($Element)
    $p = $null
    try { $p = $Element.parentElement } catch { return $false }
    for ($up = 0; $up -lt 3 -and $p; $up++) {
        $name = ''
        try { $name = "$($p.className)" } catch { }
        if ($name -match '(^| )clause($| )') { return $true }
        try { $p = $p.parentElement } catch { return $false }
    }
    $false
}

# Checks the first -Count clauses (all by default). Waits for the page to be ready.
# IE: every click is read back from a freshly fetched document and repeated until the box stays checked, so
# a click that did not take cannot reach the agree button as "agreement: check -> 0" (which then surfaced
# 10 s later as "Timed out ... waiting for agreement closed", with nothing pointing at the cause). The
# elements come from getElementsByTagName: the document is reached cross-process through a proxy, and a
# querySelectorAll() result does not survive that marshalling (it comes back as an empty collection).
function Set-AgreementClauses {
    param([Parameter(Mandatory)] $Agreement, [int] $Count = 7, [int] $TimeoutSec = 10)
    Wait-Until { Get-AgreementEngine $Agreement } -TimeoutSec 20 -Message 'agreement page window'
    if ((Get-AgreementEngine $Agreement) -eq 'ie') {
        $deadline = (Get-Date).AddSeconds($TimeoutSec)
        $clicks = 0
        $passes = 0
        while ($true) {
            $passes++
            $page = Get-AgreementIePage $Agreement
            if ($page.Inputs.Count -lt $Count) { throw "The agreement page has $($page.Inputs.Count) check boxes, expected $Count" }
            $boxes = @($page.Inputs[0..($Count - 1)])
            # A page whose boxes are not in clauses is not the demo page at all: no amount of clicking makes
            # its checkAgreement() say yes, so fail here with what the page does have instead of timing out
            # 20 s later on the agree button.
            for ($i = 0; $i -lt $boxes.Count; $i++) {
                if (-not (Test-IeClauseBox $boxes[$i])) {
                    $what = 'check box {0} of {1} is {2}' -f ($i + 1), $Count, (Get-IeElementInfo $boxes[$i])
                    throw ("The agreement page is not the demo page: $what. Build the test installer without " +
                        '-AgreementPage (docs/engineering-rules.md, rule 6).')
                }
            }
            $unchecked = @(for ($i = 0; $i -lt $Count; $i++) { if (-not $boxes[$i].checked) { $i } })
            if ($unchecked.Count -eq 0) { return }
            if ((Get-Date) -ge $deadline) {
                throw ("Agreement clause(s) {0} of 1-{1} would not stay checked after {2} click(s)" -f `
                    (($unchecked | ForEach-Object { $_ + 1 }) -join ','), $Count, $clicks)
            }
            if ($passes -gt 1) { Write-Host ("dui-test: agreement clause(s) {0} still unchecked on pass {1}; clicking again" -f (($unchecked | ForEach-Object { $_ + 1 }) -join ','), $passes) }
            foreach ($i in $unchecked) {
                $boxes[$i].click()
                $clicks++
            }
            Start-Sleep -Milliseconds 200
        }
    } else {
        $boxes = Get-AgreementCheckBoxes $Agreement
        for ($i = 0; $i -lt $Count; $i++) { Set-UiaToggle $boxes[$i] $true }
    }
}

# Waits until the welcome page has filled in its default path: the page is ready and its text is the value
# the test is about to replace. (Input cannot be dropped before that any more: App::ShowWelcome prepares the
# page before it reveals the window - docs/engineering-rules.md, rule 5.)
function Wait-WelcomeReady {
    param([Parameter(Mandatory)] $Window, [int] $TimeoutSec = 15)
    $edit = Find-UiaElement $Window '安装路径' -TimeoutSec $TimeoutSec
    Wait-Until { (Get-UiaValue $edit) } -TimeoutSec $TimeoutSec -Message 'welcome page ready'
    Start-Sleep -Milliseconds 300
}

# The usual path after "开始安装": check all clauses, agree, wait until the agreement window is gone.
# If the window is still there 3 s after "agree", the clauses are re-checked and "agree" is pressed once
# more (the product keeps the window open and logs "agreement: check -> 0" for an unchecked clause, and a
# test that set the clauses up itself should not fail on its own dropped click - docs/engineering-rules.md,
# rule 5). A second failure is reported as before.
function Complete-Agreement {
    param([Parameter(Mandatory)] $Window, [int] $TimeoutSec = 20)
    $a = Get-AgreementWindow $Window -TimeoutSec $TimeoutSec
    $agree = Find-UiaElement $a '我已经阅读，并接受上方所提及的相关风险，并决定继续使用本程序(A)'
    $closed = { -not (Get-AgreementWindow $Window -TimeoutSec 0 -Optional) }
    for ($press = 1; $press -le 2; $press++) {
        Set-AgreementClauses $a
        Invoke-UiaElement $agree
        try { Wait-Until $closed -TimeoutSec 3 -Message 'agreement closed'; return } catch { }
        if (& $closed) { return }
        if ($press -eq 1) { Write-Host 'dui-test: agreement stayed open after "agree"; re-checking the clauses and pressing it again' }
    }
    Wait-Until $closed -TimeoutSec 10 -Message 'agreement closed'
}

Export-ModuleMember -Function Get-InstallerWindowElement, Get-UiaElements, Find-UiaElement, Invoke-UiaElement,
    Get-UiaToggle, Set-UiaToggle, Set-UiaValue, Get-UiaValue, Test-UiaEnabled, Wait-Until,
    Wait-WelcomeReady, Get-AgreementWindow, Get-AgreementEngine, Get-AgreementCheckBoxes, Get-AgreementIeInputs, Set-AgreementClauses,
    Complete-Agreement
