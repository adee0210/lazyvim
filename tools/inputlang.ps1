# Prints the typing mode for lualine (lua/plugins/lualine-clock.lua), once at start and on every change:
#   "UK:1" / "UK:0"  UniKey Vietnamese / English (read from UniKeyNT.exe memory; it exposes no API)
#   "WL:042A" ...    otherwise the Windows input language of the foreground window (taskbar ENG/VIE)
# Arg: the Neovim PID; the loop exits when that process is gone (Windows does not kill job children).
param([int]$ParentPid = 0)
Add-Type @"
using System; using System.Diagnostics; using System.Runtime.InteropServices;
public static class InputLang {
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr pid);
  [DllImport("user32.dll")] static extern IntPtr GetKeyboardLayout(uint thread);
  [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(int access, bool inherit, int pid);
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
  [DllImport("kernel32.dll")] static extern bool ReadProcessMemory(IntPtr h, IntPtr addr, byte[] buf, IntPtr size, out IntPtr read);
  // shortcut: offset of UniKey's Vietnamese flag in UniKeyNT.exe 4.6.2.0 (64-bit), found by toggling and diffing
  // memory; another UniKey version needs a new scan, and the code falls back to the Windows language.
  const long UK_FLAG = 0x1DC950;
  const string UK_VERSION = "4.6.2.0";
  public static string Current() {
    foreach (var p in Process.GetProcessesByName("UniKeyNT")) {
      try {
        if (p.MainModule.FileVersionInfo.FileVersion != UK_VERSION) continue;
        var h = OpenProcess(0x0410, false, p.Id); var b = new byte[1]; IntPtr r;
        bool ok = ReadProcessMemory(h, new IntPtr(p.MainModule.BaseAddress.ToInt64() + UK_FLAG), b, new IntPtr(1), out r);
        CloseHandle(h);
        if (ok && b[0] <= 1) return "UK:" + b[0];
      } catch { }
    }
    int id = (int)((long)GetKeyboardLayout(GetWindowThreadProcessId(GetForegroundWindow(), IntPtr.Zero)) & 0xFFFF);
    return id == 0 ? null : "WL:" + id.ToString("X4");
  }
}
"@
$last = ""
while (-not $ParentPid -or (Get-Process -Id $ParentPid -ErrorAction SilentlyContinue)) {
  $cur = [InputLang]::Current()
  if ($cur -and $cur -ne $last) { [Console]::Out.WriteLine($cur); [Console]::Out.Flush(); $last = $cur }
  Start-Sleep -Milliseconds 500
}
