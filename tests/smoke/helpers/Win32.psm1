# Win32 helpers for smoke tests and screenshot scripts: window lookup by process + class, DPI-correct
# screen capture (the calling thread is switched to Per-Monitor-v2 so nothing is virtualised).
Set-StrictMode -Version Latest
Add-Type -AssemblyName System.Drawing

if (-not ('DuiTest.Win32' -as [type])) {
    Add-Type -Namespace DuiTest -Name Win32 -MemberDefinition @'
public delegate bool EnumProc(IntPtr h, IntPtr p);
[DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
[DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, System.Text.StringBuilder s, int n);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
[DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
[DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr ctx);
[DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr h);
[DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
[DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
public struct RECT { public int L, T, R, B; }

public static IntPtr FindWindowOf(uint pid, string cls) {
  IntPtr found = IntPtr.Zero;
  EnumWindows((h, p) => {
    uint wp; GetWindowThreadProcessId(h, out wp);
    if (wp != pid) return true;
    var sb = new System.Text.StringBuilder(128); GetClassName(h, sb, 128);
    if (sb.ToString() == cls && IsWindowVisible(h)) { found = h; return false; }
    return true; }, IntPtr.Zero);
  return found;
}

public static int[] PhysicalRect(IntPtr hwnd) {
  IntPtr old = SetThreadDpiAwarenessContext(new IntPtr(-4));
  try { RECT r; GetWindowRect(hwnd, out r); return new int[] { r.L, r.T, r.R, r.B }; }
  finally { SetThreadDpiAwarenessContext(old); }
}
'@
}

function Wait-InstallerWindow {
    param([Parameter(Mandatory)] [System.Diagnostics.Process] $Process, [int] $TimeoutSec = 15,
          [string] $Class = 'DuiInstallerWindow')
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while ((Get-Date) -lt $deadline) {
        if ($Process.HasExited) { throw "Installer exited early (code $($Process.ExitCode))" }
        $h = [DuiTest.Win32]::FindWindowOf([uint32]$Process.Id, $Class)
        if ($h -ne [IntPtr]::Zero) { return $h }
        Start-Sleep -Milliseconds 100
    }
    throw "Window '$Class' did not appear within $TimeoutSec s"
}

function Save-WindowShot {
    param([Parameter(Mandatory)] [IntPtr] $Hwnd, [Parameter(Mandatory)] [string] $Path, [int] $Margin = 24)
    $dir = Split-Path $Path -Parent
    if ($dir) { New-Item -ItemType Directory -Force $dir | Out-Null }
    [void][DuiTest.Win32]::SetForegroundWindow($Hwnd)
    Start-Sleep -Milliseconds 250
    $old = [DuiTest.Win32]::SetThreadDpiAwarenessContext([IntPtr]::new(-4))
    try {
        $r = New-Object DuiTest.Win32+RECT
        [void][DuiTest.Win32]::GetWindowRect($Hwnd, [ref]$r)
        $w = $r.R - $r.L + 2 * $Margin; $h = $r.B - $r.T + 2 * $Margin
        $bmp = New-Object System.Drawing.Bitmap $w, $h
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.CopyFromScreen($r.L - $Margin, $r.T - $Margin, 0, 0, $bmp.Size)
        $g.Dispose()
        $bmp.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
        $bmp.Dispose()
    } finally { [void][DuiTest.Win32]::SetThreadDpiAwarenessContext($old) }
}

function Get-WindowPhysicalRect { param([IntPtr] $Hwnd) [DuiTest.Win32]::PhysicalRect($Hwnd) }

Export-ModuleMember -Function Wait-InstallerWindow, Save-WindowShot, Get-WindowPhysicalRect
