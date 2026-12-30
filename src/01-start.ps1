<#
    EverhourWidget.ps1
    =========================
    A customisable desktop widget showing your live Everhour timer.

    RUNS INVISIBLY
      No console window, no taskbar button. Starts itself when Windows
      starts. To quit: right-click the widget -> Exit.

    CONTROLS
      Round button      start / stop (resumes your last task)
      Click             expand / collapse (collapses itself when you move away)
      Drag              move it (position is remembered, any monitor)
      Right-click       menu: start, resume, stop, refresh, settings, exit
      Ctrl+Alt+E        start / stop from anywhere (change in Settings)

    FILES
      Config:  %APPDATA%\EverhourWidget\config.json   (API key encrypted)
      Log:     %APPDATA%\EverhourWidget\error.log
#>

param(
    [switch]$Install,
    [switch]$Uninstall,        # remove the widget from this PC (asks first)
    [switch]$Quiet,            # with -Uninstall: no questions (settings removed unless -KeepSettings)
    [switch]$KeepSettings,
    [switch]$NoAutoInstall,
    [switch]$ShowConsole,
    [switch]$Diagnose,
    [switch]$TestAutostart,
    [switch]$StopOthers,
    [switch]$Setup,            # copy this folder to %LOCALAPPDATA% and start it from there
    [switch]$AtLogon,          # started at sign-in: if already running, stay quiet
    [switch]$BuildShare,       # make the "Share" folder + zip for other laptops
    [switch]$BuildTeam,        # the same, after asking for the team's own settings
    [switch]$Updated,          # started by the version before, right after an update (keep: older versions pass it)
    [string]$WatchUpdate,      # run from the kept previous copy: undo an update that won't start
    [string]$RenderPreview,    # folder: draws sample widget images there and exits
    [string]$PreviewSet = "all" # which: all, widget, pages, team, bench
)

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Security

$Script:Version = "9.10"

$ConfigDir    = Join-Path $env:APPDATA "EverhourWidget"
$ConfigPath   = Join-Path $ConfigDir "config.json"
$LogPath      = Join-Path $ConfigDir "error.log"
$ScriptPath   = $MyInvocation.MyCommand.Path
$ScriptDir    = Split-Path $ScriptPath
$StartupDir   = [Environment]::GetFolderPath("Startup")
$ShortcutPath = Join-Path $StartupDir "EverhourWidget.lnk"
$InstallDir   = Join-Path $env:LOCALAPPDATA "Programs\EverhourWidget"
$PreviousDir  = "$InstallDir.previous"                       # the version before the last update
$StartedPath  = Join-Path $ConfigDir "started.json"          # written once a version runs well
$SkipPath     = Join-Path $ConfigDir "skip-version.txt"      # an update that had to be undone
$ApiBase      = "https://api.everhour.com"
$TokenPage    = "https://app.everhour.com/#/account/profile"     # where Everhour shows the API token

function Write-Log([string]$msg) {
    try {
        if (-not (Test-Path $ConfigDir)) { New-Item -ItemType Directory -Path $ConfigDir -Force | Out-Null }
        if ((Test-Path $LogPath) -and (Get-Item $LogPath).Length -gt 512KB) {
            Move-Item $LogPath "$LogPath.old" -Force -ErrorAction SilentlyContinue
        }
        "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $msg" | Add-Content -Path $LogPath -Encoding UTF8
    } catch { }
}

# ---------------------------------------------------------------------------
# Win32 helpers: hide our console, per-pixel-alpha (layered) window, DPI,
# Windows 11 rounded corners, private fonts, a global hotkey, a dark menu.
# ---------------------------------------------------------------------------
$Script:NativeSrc = @"
using System;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public static class EhWin {
    [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
    [DllImport("user32.dll")]   public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("user32.dll", SetLastError=true)] public static extern int GetWindowLong(IntPtr hWnd, int nIndex);
    [DllImport("user32.dll", SetLastError=true)] public static extern int SetWindowLong(IntPtr hWnd, int nIndex, int dwNewLong);
    [DllImport("user32.dll")]   public static extern bool SetProcessDPIAware();
    [DllImport("dwmapi.dll")]   public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int val, int size);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, string l);
    [DllImport("gdi32.dll", CharSet=CharSet.Unicode)] public static extern int AddFontResourceEx(string file, uint fl, IntPtr res);
    [DllImport("user32.dll")]   public static extern bool SetWindowDisplayAffinity(IntPtr hWnd, uint affinity);
    [DllImport("user32.dll")]   static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")]   public static extern uint GetClipboardSequenceNumber();
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h, System.Text.StringBuilder s, int n);
    [DllImport("user32.dll")]   static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);

    // Win+D / Show desktop puts the desktop itself in front of every
    // ordinary window; its window classes are WorkerW / Progman.
    public static bool DesktopInFront() {
        IntPtr f = GetForegroundWindow();
        if (f == IntPtr.Zero) { return false; }
        System.Text.StringBuilder sb = new System.Text.StringBuilder(64);
        GetClassName(f, sb, 64);
        string c = sb.ToString();
        return c == "WorkerW" || c == "Progman";
    }
    [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(PT p);
    [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr h, uint f);
    // Is any part of the window on show, or is it buried under other windows?
    public static bool OnShow(IntPtr hwnd, int x, int y, int w, int h) {
        for (int i = 0; i < 5; i++) for (int j = 0; j < 5; j++) {
            PT p; p.x = x + w * (2 * i + 1) / 10; p.y = y + h * (2 * j + 1) / 10;
            IntPtr t = WindowFromPoint(p);
            if (t != IntPtr.Zero && (t == hwnd || GetAncestor(t, 2) == hwnd)) { return true; }
        }
        return false;
    }
    [StructLayout(LayoutKind.Sequential)] struct LII { public uint cb, time; }
    [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LII l);
    // Seconds since the keyboard or mouse was last used.
    public static double IdleSeconds() {
        LII l = new LII(); l.cb = 8;
        if (!GetLastInputInfo(ref l)) { return 0; }
        return unchecked((uint)Environment.TickCount - l.time) / 1000.0;
    }
    // Lift above (or drop back from) the topmost band without taking focus.
    public static void SetTopmost(IntPtr h, bool on) {
        // SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE | SWP_SHOWWINDOW
        SetWindowPos(h, new IntPtr(on ? -1 : -2), 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010 | 0x0040);
    }

    [StructLayout(LayoutKind.Sequential)] struct PT { public int x, y; }
    [StructLayout(LayoutKind.Sequential)] struct SZ { public int cx, cy; }
    [StructLayout(LayoutKind.Sequential, Pack=1)] struct BLEND { public byte Op, Flags, Alpha, Format; }
    [DllImport("user32.dll", SetLastError=true)]
    static extern bool UpdateLayeredWindow(IntPtr hwnd, IntPtr hdcDst, ref PT pptDst, ref SZ psize,
        IntPtr hdcSrc, ref PT pptSrc, int crKey, ref BLEND pblend, int dwFlags);
    [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
    [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);
    [DllImport("gdi32.dll")]  static extern IntPtr CreateCompatibleDC(IntPtr dc);
    [DllImport("gdi32.dll")]  static extern bool DeleteDC(IntPtr dc);
    [DllImport("gdi32.dll")]  static extern IntPtr SelectObject(IntPtr dc, IntPtr o);
    [DllImport("gdi32.dll")]  static extern bool DeleteObject(IntPtr o);

    // Puts a 32-bit ARGB bitmap on screen as the whole window: real
    // anti-aliased corners, soft shadow, see-through background, crisp text.
    // A soft chime: a few sine notes with a quick fade, as a WAV in memory.
    public static byte[] Tone(double[] freqs, double noteSec, double vol) {
        int rate = 22050, per = (int)(rate * noteSec);
        int n = per * freqs.Length + rate / 3;
        short[] pcm = new short[n];
        for (int k = 0; k < freqs.Length; k++) {
            int off = k * per;
            for (int i = 0; off + i < n; i++) {
                double t = (double)i / rate;
                double env = Math.Min(1.0, t / 0.006) * Math.Exp(-t * 7.0);
                if (env < 0.001 && t > 0.05) { break; }
                double s = Math.Sin(2 * Math.PI * freqs[k] * t) * 0.85 + Math.Sin(4 * Math.PI * freqs[k] * t) * 0.15;
                int v = pcm[off + i] + (int)(s * env * vol * 32767);
                pcm[off + i] = (short)Math.Max(-32767, Math.Min(32767, v));
            }
        }
        System.IO.MemoryStream ms = new System.IO.MemoryStream();
        System.IO.BinaryWriter w = new System.IO.BinaryWriter(ms);
        w.Write(System.Text.Encoding.ASCII.GetBytes("RIFF")); w.Write(36 + n * 2);
        w.Write(System.Text.Encoding.ASCII.GetBytes("WAVEfmt ")); w.Write(16); w.Write((short)1); w.Write((short)1);
        w.Write(rate); w.Write(rate * 2); w.Write((short)2); w.Write((short)16);
        w.Write(System.Text.Encoding.ASCII.GetBytes("data")); w.Write(n * 2);
        foreach (short s in pcm) { w.Write(s); }
        w.Flush();
        return ms.ToArray();
    }

    public static bool PushLayered(IntPtr hwnd, Bitmap bmp, int x, int y) {
        IntPtr screen = GetDC(IntPtr.Zero);
        IntPtr mem = CreateCompatibleDC(screen);
        IntPtr hb = IntPtr.Zero, old = IntPtr.Zero;
        try {
            hb = bmp.GetHbitmap(Color.FromArgb(0));
            old = SelectObject(mem, hb);
            SZ size; size.cx = bmp.Width; size.cy = bmp.Height;
            PT src; src.x = 0; src.y = 0;
            PT dst; dst.x = x; dst.y = y;
            BLEND b; b.Op = 0; b.Flags = 0; b.Alpha = 255; b.Format = 1;
            return UpdateLayeredWindow(hwnd, screen, ref dst, ref size, mem, ref src, 0, ref b, 2);
        } finally {
            ReleaseDC(IntPtr.Zero, screen);
            if (hb != IntPtr.Zero) { SelectObject(mem, old); DeleteObject(hb); }
            DeleteDC(mem);
        }
    }
}

// Screen lock / unlock (Win+L, idle lock, sleep). Windows tells us through
// SystemEvents; the widget's clock reads this once a second. Seq goes up with
// every change, so a lock and unlock between two looks isn't missed.
public static class EhLock {
    [DllImport("wtsapi32.dll", CharSet = CharSet.Unicode)] static extern bool WTSQuerySessionInformationW(IntPtr server, int session, int what, out IntPtr buf, out int bytes);
    [DllImport("wtsapi32.dll")] static extern void WTSFreeMemory(IntPtr p);
    static readonly object gate = new object();
    static int seq;
    static bool started, locked;
    static DateTime lockedAt = DateTime.Now, unlockedAt = DateTime.Now;
    public static int Seq { get { lock (gate) { return seq; } } }
    public static bool Locked { get { lock (gate) { return locked; } } }
    public static DateTime LockedAt { get { lock (gate) { return lockedAt; } } }
    public static DateTime UnlockedAt { get { lock (gate) { return unlockedAt; } } }
    public static void Start() {
        if (started) { return; }
        started = true;
        Microsoft.Win32.SystemEvents.SessionSwitch += OnSwitch;
        bool now = LockedNow();
        lock (gate) { if (seq == 0) { locked = now; } }
    }
    // WTSSessionInfoEx (25): flags 0 = locked, 1 = unlocked
    static bool LockedNow() {
        IntPtr p = IntPtr.Zero; int n;
        try {
            if (!WTSQuerySessionInformationW(IntPtr.Zero, -1, 25, out p, out n) || n < 20) { return false; }
            return Marshal.ReadInt32(p, 0) == 1 && Marshal.ReadInt32(p, 16) == 0;
        } catch { return false; } finally { if (p != IntPtr.Zero) { WTSFreeMemory(p); } }
    }
    static void OnSwitch(object s, Microsoft.Win32.SessionSwitchEventArgs e) {
        lock (gate) {
            if (e.Reason == Microsoft.Win32.SessionSwitchReason.SessionLock) { if (!locked) { lockedAt = DateTime.Now; } locked = true; seq++; }
            else if (e.Reason == Microsoft.Win32.SessionSwitchReason.SessionUnlock) { locked = false; unlockedAt = DateTime.Now; seq++; }
        }
    }
}

// Sounds play on a thread of their own: Windows audio can stall for a while
// when a headset comes or goes, and the widget must not wait for it.
public static class EhSound {
    static readonly object gate = new object();
    static byte[] next;
    static bool busy;
    public static void Play(byte[] wav) {
        lock (gate) { next = wav; if (busy) { return; } busy = true; }
        System.Threading.ThreadPool.QueueUserWorkItem(delegate {
            while (true) {
                byte[] w;
                lock (gate) { w = next; next = null; if (w == null) { busy = false; return; } }
                try { using (System.IO.MemoryStream m = new System.IO.MemoryStream(w)) using (System.Media.SoundPlayer p = new System.Media.SoundPlayer(m)) { p.PlaySync(); } } catch { }
            }
        });
    }
}

// Looks after the widget's window. When it stops answering for half a minute,
// this notes in the log where it was stuck and starts a fresh widget. Only looks
// that came on time count: after sleep, or on a PC too busy to run even this,
// a late answer says nothing. At most three fresh starts an hour.
public static class EhPulse {
    static int beat;
    static volatile bool on;
    static System.Threading.Thread ui, dog;
    public static string Doing = "";
    public static void Beat() { beat++; }
    public static void Stop() { on = false; }
    public static void Start(string exe, string args, string dir, string log, string notes) {
        if (dog != null) { return; }
        ui = System.Threading.Thread.CurrentThread; on = true;
        dog = new System.Threading.Thread(delegate() { try { Watch(exe, args, dir, log, notes); } catch { } });
        dog.IsBackground = true; dog.Name = "watchdog"; dog.Start();
    }
    static void Watch(string exe, string args, string dir, string log, string notes) {
        int last = beat, missed = 0; bool told = false;
        System.Diagnostics.Stopwatch w = System.Diagnostics.Stopwatch.StartNew();
        while (on) {
            long t0 = w.ElapsedMilliseconds;
            System.Threading.Thread.Sleep(3000);
            int b = System.Threading.Thread.VolatileRead(ref beat);
            if (b != last) {
                if (told) { Log(log, "The widget is answering again after about " + (missed * 3) + " seconds"); told = false; }
                last = b; missed = 0; continue;
            }
            if (!on) { return; }
            if (w.ElapsedMilliseconds - t0 > 4500) { continue; }
            missed++;
            if (missed == 4) { told = true; Log(log, "The widget stopped answering (" + Doing + "): " + Where()); }
            if (missed >= 10) {
                if (!MayRestart(notes)) { Log(log, "Still not answering; it was already restarted three times this hour, so it is left as it is"); return; }
                Log(log, "Still not answering after half a minute: starting the widget again");
                System.Diagnostics.ProcessStartInfo i = new System.Diagnostics.ProcessStartInfo(exe, args);
                i.UseShellExecute = false; i.CreateNoWindow = true; i.WorkingDirectory = dir;
                System.Diagnostics.Process.Start(i);
                System.Diagnostics.Process.GetCurrentProcess().Kill();
                return;
            }
        }
    }
    static bool MayRestart(string notes) {
        System.Collections.Generic.List<string> keep = new System.Collections.Generic.List<string>();
        long hourAgo = DateTime.UtcNow.AddHours(-1).Ticks;
        try { foreach (string s in System.IO.File.ReadAllLines(notes)) { long t; if (long.TryParse(s, out t) && t > hourAgo && t <= DateTime.UtcNow.Ticks) { keep.Add(s); } } } catch { }
        if (keep.Count >= 3) { return false; }
        keep.Add(DateTime.UtcNow.Ticks.ToString());
        try { System.IO.File.WriteAllLines(notes, keep.ToArray()); } catch { return false; }
        return true;
    }
    static void Log(string log, string text) {
        for (int i = 0; i < 5; i++) {
            try { System.IO.File.AppendAllText(log, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "  " + text + "\r\n"); return; }
            catch { System.Threading.Thread.Sleep(100); }
        }
    }
    // The method names on the stuck thread, innermost first - no data. Read on
    // a helper thread, so a lock held by the stuck one can't stop the watch.
    static string Where() {
        string s = "place unknown";
        System.Threading.Thread t = new System.Threading.Thread(delegate() {
            try {
#pragma warning disable 618
                System.Diagnostics.StackTrace st;
                ui.Suspend();
                try { st = new System.Diagnostics.StackTrace(ui, false); } finally { ui.Resume(); }
                System.Text.StringBuilder sb = new System.Text.StringBuilder(); int n = 0;
                foreach (System.Diagnostics.StackFrame f in st.GetFrames()) {
                    System.Reflection.MethodBase m = f.GetMethod();
                    string c = m == null || m.DeclaringType == null ? "" : m.DeclaringType.FullName;
                    if (m == null || c.StartsWith("System.Management.Automation.Interpreter")) { continue; }
                    if (n++ > 0) { sb.Append(" < "); }
                    sb.Append(c).Append(".").Append(m.Name);
                    if (n == 12) { break; }
                }
                if (n > 0) { s = sb.ToString(); }
            } catch (Exception e) { s = "place unknown, " + e.GetType().Name; }
        });
        t.IsBackground = true; t.Start();
        if (!t.Join(3000)) { try { ui.Resume(); } catch { } }
#pragma warning restore 618
        return s;
    }
}

public class EhHotkey : NativeWindow, IDisposable {
    [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr h, int id, uint mod, uint vk);
    [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr h, int id);
    bool registered;
    public event EventHandler Pressed;
    public EhHotkey() { CreateHandle(new CreateParams()); }
    public bool Register(uint mod, uint vk) {
        Unregister();
        registered = RegisterHotKey(Handle, 1, mod | 0x4000, vk);
        return registered;
    }
    public void Unregister() { if (registered) { UnregisterHotKey(Handle, 1); registered = false; } }
    protected override void WndProc(ref Message m) {
        if (m.Msg == 0x0312 && Pressed != null) { Pressed(this, EventArgs.Empty); }
        base.WndProc(ref m);
    }
    public void Dispose() { Unregister(); DestroyHandle(); }
}

public class EhMenuColors : ProfessionalColorTable {
    public static Color Bg = Color.FromArgb(34, 34, 40), Hover = Color.FromArgb(50, 50, 60), Line = Color.FromArgb(54, 54, 62);
    public static Color Text = Color.FromArgb(232, 232, 237), Muted = Color.FromArgb(110, 110, 120);
    public override Color MenuItemSelected { get { return Hover; } }
    public override Color MenuItemSelectedGradientBegin { get { return Hover; } }
    public override Color MenuItemSelectedGradientEnd { get { return Hover; } }
    public override Color MenuItemBorder { get { return Hover; } }
    public override Color MenuBorder { get { return Line; } }
    public override Color ToolStripDropDownBackground { get { return Bg; } }
    public override Color ImageMarginGradientBegin { get { return Bg; } }
    public override Color ImageMarginGradientMiddle { get { return Bg; } }
    public override Color ImageMarginGradientEnd { get { return Bg; } }
    public override Color SeparatorDark { get { return Line; } }
    public override Color SeparatorLight { get { return Bg; } }
}
public class EhMenuRenderer : ToolStripProfessionalRenderer {
    public EhMenuRenderer() : base(new EhMenuColors()) { RoundedEdges = false; }
    protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e) {
        e.TextColor = e.Item.Enabled ? EhMenuColors.Text : EhMenuColors.Muted;
        base.OnRenderItemText(e);
    }
    protected override void OnRenderArrow(ToolStripArrowRenderEventArgs e) {
        e.ArrowColor = EhMenuColors.Text;
        base.OnRenderArrow(e);
    }
}
"@

# Compiling C# starts csc.exe, which can flash console windows at login.
# Compile once into %APPDATA% and load the DLL on every later start.
function Import-Native {
    try {
        if (-not (Test-Path $ConfigDir)) { New-Item -ItemType Directory -Path $ConfigDir -Force | Out-Null }
        $sha = [Security.Cryptography.SHA1]::Create()
        $bytes = [Text.Encoding]::UTF8.GetBytes($Script:NativeSrc + $PSVersionTable.CLRVersion)
        $hash = ([BitConverter]::ToString($sha.ComputeHash($bytes)) -replace "-", "").Substring(0, 12)
        $dll = Join-Path $ConfigDir "EhNative-$hash.dll"
        if (-not (Test-Path $dll)) {
            Add-Type -TypeDefinition $Script:NativeSrc -ReferencedAssemblies System.Windows.Forms, System.Drawing `
                -OutputAssembly $dll -OutputType Library -ErrorAction Stop
            Get-ChildItem $ConfigDir -Filter "EhNative-*.dll" | Where-Object { $_.FullName -ne $dll } |
                Remove-Item -Force -ErrorAction SilentlyContinue
        }
        if (-not ("EhWin" -as [type])) { Add-Type -Path $dll -ErrorAction Stop }
        # helpers of the voice feature that v9.3 - v9.7 had
        Get-ChildItem $ConfigDir -Filter "EhVoice*.dll" | Remove-Item -Force -ErrorAction SilentlyContinue
        return $true
    } catch {
        Write-Log "Cached helpers unavailable ($($_.Exception.Message)); compiling in memory"
        try {
            if (-not ("EhWin" -as [type])) {
                Add-Type -TypeDefinition $Script:NativeSrc -ReferencedAssemblies System.Windows.Forms, System.Drawing -ErrorAction Stop
            }
            return $true
        } catch { return $false }
    }
}
$Script:HasWinApi = Import-Native

$Script:ConsoleMode = ($ShowConsole -or $Diagnose -or $TestAutostart -or $StopOthers -or $BuildShare -or $RenderPreview)
$Script:SideJob = ($Diagnose -or $TestAutostart -or $StopOthers -or $BuildShare -or $BuildTeam -or $RenderPreview)   # not the widget itself: leaves settings alone
if ($Script:HasWinApi) {
    try { [EhWin]::SetProcessDPIAware() | Out-Null } catch { }
    if (-not $Script:ConsoleMode) {
        try {
            $con = [EhWin]::GetConsoleWindow()
            if ($con -ne [IntPtr]::Zero) { [EhWin]::ShowWindow($con, 0) | Out-Null }  # 0 = SW_HIDE
        } catch { }
    }
}
[System.Windows.Forms.Application]::EnableVisualStyles()

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch { }

# Everything is laid out at 96 DPI and scaled, so it stays sharp and
# un-clipped on 125% / 150% displays.
$Script:Scale = 1.0
try {
    $g0 = [System.Drawing.Graphics]::FromHwnd([IntPtr]::Zero)
    $Script:Scale = [double]$g0.DpiX / 96.0
    $g0.Dispose()
} catch { }
function Px([double]$n) { return [int][Math]::Round($n * $Script:Scale) }

