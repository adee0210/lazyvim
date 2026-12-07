# Prints the input language of the foreground window (what the Windows taskbar shows: ENG/VIE)
# as a hex LANGID, once at start and again whenever it changes. Used by lua/plugins/lualine-clock.lua.
# Arg: the Neovim PID; the loop exits when that process is gone (Windows does not kill job children).
param([int]$ParentPid = 0)
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class InputLang {
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr pid);
  [DllImport("user32.dll")] static extern IntPtr GetKeyboardLayout(uint thread);
  public static int Current() {
    return (int)((long)GetKeyboardLayout(GetWindowThreadProcessId(GetForegroundWindow(), IntPtr.Zero)) & 0xFFFF);
  }
}
"@
$last = -1
while (-not $ParentPid -or (Get-Process -Id $ParentPid -ErrorAction SilentlyContinue)) {
  $id = [InputLang]::Current()
  if ($id -ne $last -and $id -ne 0) { [Console]::Out.WriteLine(('{0:X4}' -f $id)); [Console]::Out.Flush(); $last = $id }
  Start-Sleep -Milliseconds 500
}
