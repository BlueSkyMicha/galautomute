@echo off
chcp 65001 >nul
title Galgame 后台护航启动器
set "SELF_BAT=%~f0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$c=[IO.File]::ReadAllText($env:SELF_BAT,[Text.Encoding]::UTF8); & ([scriptblock]::Create($c.Substring($c.IndexOf('#===PS_'+'START==='))))"
if errorlevel 1 pause
exit /b
#===PS_START===
param(
    [string]$ProcessName = ""
)

# ================= 快捷键设置 =================
# 默认老板键: Alt + H (0x0001 = Alt, 0x48 = H)
$HotKeyModifiers = 0x0001
$HotKeyVk        = 0x48
$HotKeyLabel     = "Alt + H"
# ==============================================

$isBgMode = ($env:GAL_BG_MODE -eq "1")
if ($isBgMode -and -not [string]::IsNullOrWhiteSpace($env:GAL_TARGET_PROC)) {
    $ProcessName = $env:GAL_TARGET_PROC
}

# 如果是前台启动阶段，先用极简代码锁定窗口，再启动无窗口后台进程并关闭黑框
if (-not $isBgMode) {
    $lockCode = @"
using System;
using System.Runtime.InteropServices;
public static class GalWindowPicker {
    [DllImport("user32.dll")]
    private static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);
    public static uint GetForegroundPid() {
        IntPtr hwnd = GetForegroundWindow();
        if (hwnd == IntPtr.Zero) return 0;
        uint pid;
        GetWindowThreadProcessId(hwnd, out pid);
        return pid;
    }
}
"@
    if (-not ([System.Management.Automation.PSTypeName]'GalWindowPicker').Type) {
        Add-Type -TypeDefinition $lockCode -Language CSharp -ErrorAction Stop
    }

    Write-Host "==========================================" -ForegroundColor Cyan
    Write-Host "        Galgame 后台自动静音 & 隐身护航" -ForegroundColor Cyan
    Write-Host "==========================================" -ForegroundColor Cyan

    if ([string]::IsNullOrWhiteSpace($ProcessName)) {
        $inputName = Read-Host "`n请输入游戏进程名(不带.exe)，或直接按【回车】后在3秒内点击游戏窗口"
        if ([string]::IsNullOrWhiteSpace($inputName)) {
            for ($i = 3; $i -ge 1; $i--) {
                Write-Host "请在 $i 秒内点一下游戏窗口..." -ForegroundColor Yellow
                Start-Sleep -Seconds 1
            }
            $fgPid = [GalWindowPicker]::GetForegroundPid()
            $proc = Get-Process -Id $fgPid -ErrorAction SilentlyContinue
            if (-not $proc) {
                Write-Host "未获取到有效窗口，请重试。" -ForegroundColor Red
                exit 1
            }
            $ProcessName = $proc.ProcessName
        } else {
            $ProcessName = $inputName -replace '\.exe$', ''
        }
    }

    # 如果是从批处理启动且非测试环境，直接拉起完全无黑框的后台守护进程
    $evName = "GalMuteReady_" + [Guid]::NewGuid().ToString("N")
    $readyEvent = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::ManualReset, $evName)

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = (Get-Process -Id $PID).Path
    $psi.Arguments = '-NoProfile -ExecutionPolicy Bypass -Command "$c=[IO.File]::ReadAllText($env:SELF_BAT,[Text.Encoding]::UTF8); & ([scriptblock]::Create($c.Substring($c.IndexOf(''#===PS_''+''START===''))))"'
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.EnvironmentVariables["SELF_BAT"] = $env:SELF_BAT
    $psi.EnvironmentVariables["GAL_BG_MODE"] = "1"
    $psi.EnvironmentVariables["GAL_TARGET_PROC"] = $ProcessName
    $psi.EnvironmentVariables["GAL_READY_EVENT"] = $evName

    try {
        $bgProc = [System.Diagnostics.Process]::Start($psi)
        $ok = $readyEvent.WaitOne(8000)
    } finally {
        $readyEvent.Dispose()
    }

    if (-not $ok) {
        Write-Host "`n后台护航启动超时，请检查杀毒软件是否拦截。" -ForegroundColor Red
        exit 1
    }

    Write-Host "`n[锁定成功] 目标进程: [$ProcessName]" -ForegroundColor Green
    Write-Host "后台护航已静默上线！" -ForegroundColor Green
    Write-Host "------------------------------------------" -ForegroundColor DarkGray
    Write-Host "  普通切走窗口 : 自动静音 (保留任务栏)" -ForegroundColor Cyan
    Write-Host "  按 [$HotKeyLabel] 或最小化 : 秒静音 + 彻底隐身" -ForegroundColor Cyan
    Write-Host "  恢复游戏/退出 : 点桌面右下角 ^ 里的蓝色 (i) 图标" -ForegroundColor Cyan
    Write-Host "------------------------------------------" -ForegroundColor DarkGray
    Write-Host "本窗口将在 2 秒后自动关闭..." -ForegroundColor Yellow
    Start-Sleep -Seconds 2
    exit 0
}

# ================= 以下为无窗口后台护航本体 =================
$code = @"
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;

public static class GalMuteHelperV7 {
    [DllImport("user32.dll")]
    private static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

    [DllImport("user32.dll")]
    private static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [DllImport("user32.dll")]
    private static extern bool IsWindowVisible(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern bool IsIconic(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern bool IsWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern bool BringWindowToTop(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);

    [DllImport("kernel32.dll")]
    private static extern uint GetCurrentThreadId();

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    private static extern IntPtr GetModuleHandle(string lpModuleName);

    private delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")]
    private static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);

    [DllImport("user32.dll")]
    private static extern IntPtr GetWindow(IntPtr hWnd, uint uCmd);

    [DllImport("user32.dll", EntryPoint = "GetWindowLong")]
    private static extern int GetWindowLong32(IntPtr hWnd, int nIndex);

    [DllImport("user32.dll", EntryPoint = "GetWindowLongPtr")]
    private static extern IntPtr GetWindowLongPtr64(IntPtr hWnd, int nIndex);

    private static long GetWindowExStyle(IntPtr hWnd) {
        if (IntPtr.Size == 8) return GetWindowLongPtr64(hWnd, -20).ToInt64();
        return GetWindowLong32(hWnd, -20);
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct RECT {
        public int Left, Top, Right, Bottom;
    }

    [DllImport("user32.dll")]
    private static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);

    // 紧急退出钩子
    private delegate bool ConsoleCtrlDelegate(int ctrlType);
    [DllImport("kernel32.dll")]
    private static extern bool SetConsoleCtrlHandler(ConsoleCtrlDelegate handler, bool add);

    // 原生 Win32 托盘 + 热键
    private delegate IntPtr WndProcDelegate(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam);

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct WNDCLASSEX {
        public uint cbSize;
        public uint style;
        public WndProcDelegate lpfnWndProc;
        public int cbClsExtra;
        public int cbWndExtra;
        public IntPtr hInstance;
        public IntPtr hIcon;
        public IntPtr hCursor;
        public IntPtr hbrBackground;
        public string lpszMenuName;
        public string lpszClassName;
        public IntPtr hIconSm;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct NOTIFYICONDATA {
        public int cbSize;
        public IntPtr hWnd;
        public int uID;
        public int uFlags;
        public int uCallbackMessage;
        public IntPtr hIcon;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)]
        public string szTip;
        public int dwState;
        public int dwStateMask;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)]
        public string szInfo;
        public int uTimeoutOrVersion;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)]
        public string szInfoTitle;
        public int dwInfoFlags;
        public Guid guidItem;
        public IntPtr hBalloonIcon;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct POINT {
        public int X, Y;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct MSG {
        public IntPtr hwnd;
        public uint message;
        public IntPtr wParam;
        public IntPtr lParam;
        public uint time;
        public POINT pt;
    }

    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "RegisterClassExW")]
    private static extern ushort RegisterClassEx(ref WNDCLASSEX lpwcx);

    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "UnregisterClassW")]
    private static extern bool UnregisterClass(string lpClassName, IntPtr hInstance);

    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "CreateWindowExW")]
    private static extern IntPtr CreateWindowEx(uint dwExStyle, string lpClassName, string lpWindowName, uint dwStyle,
        int x, int y, int nWidth, int nHeight, IntPtr hWndParent, IntPtr hMenu, IntPtr hInstance, IntPtr lpParam);

    [DllImport("user32.dll")]
    private static extern bool DestroyWindow(IntPtr hWnd);

    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "DefWindowProcW")]
    private static extern IntPtr DefWindowProc(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam);

    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "GetMessageW")]
    private static extern int GetMessage(out MSG lpMsg, IntPtr hWnd, uint wMsgFilterMin, uint wMsgFilterMax);

    [DllImport("user32.dll")]
    private static extern bool TranslateMessage(ref MSG lpMsg);

    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "DispatchMessageW")]
    private static extern IntPtr DispatchMessage(ref MSG lpMsg);

    [DllImport("user32.dll")]
    private static extern void PostQuitMessage(int nExitCode);

    [DllImport("user32.dll")]
    private static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "LoadIconW")]
    private static extern IntPtr LoadIcon(IntPtr hInstance, IntPtr lpIconName);

    [DllImport("user32.dll")]
    private static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);

    [DllImport("user32.dll")]
    private static extern bool UnregisterHotKey(IntPtr hWnd, int id);

    [DllImport("shell32.dll", CharSet = CharSet.Unicode, EntryPoint = "Shell_NotifyIconW")]
    private static extern bool Shell_NotifyIcon(int dwMessage, ref NOTIFYICONDATA lpData);

    [DllImport("user32.dll")]
    private static extern IntPtr CreatePopupMenu();

    [DllImport("user32.dll")]
    private static extern bool DestroyMenu(IntPtr hMenu);

    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "AppendMenuW")]
    private static extern bool AppendMenu(IntPtr hMenu, uint uFlags, UIntPtr uIDNewItem, string lpNewItem);

    [DllImport("user32.dll")]
    private static extern bool GetCursorPos(out POINT lpPoint);

    [DllImport("user32.dll")]
    private static extern int TrackPopupMenu(IntPtr hMenu, uint uFlags, int x, int y, int nReserved, IntPtr hWnd, IntPtr prcRect);

    private static Thread _uiThread;
    private static IntPtr _msgHwnd = IntPtr.Zero;
    private static int _pendingAction = 0; // 1=热键切换, 2=恢复, 3=隐藏, 5=退出
    private static long _lastHotKeyTicks = 0;
    private static WndProcDelegate _wndProcKeepAlive;
    private static ConsoleCtrlDelegate _ctrlHandlerKeepAlive;
    private static NOTIFYICONDATA _nid;
    private static string _hotKeyLabel = "Alt + H";
    private static string _targetProcName = "";
    private static IntPtr[] _trackedHiddenHwnds = new IntPtr[0];
    private static int _cleanedUp = 0;

    private const uint WM_USER_QUIT = 0x0401;
    private const int WM_TRAY = 0x0402;
    private const uint WM_HOTKEY = 0x0312;
    private const uint WM_QUERYENDSESSION = 0x0011;
    private const uint WM_ENDSESSION = 0x0016;

    public static void SyncState(string procName, IntPtr[] hiddenHwnds) {
        _targetProcName = procName ?? "";
        _trackedHiddenHwnds = hiddenHwnds ?? new IntPtr[0];
    }

    public static void EmergencyCleanup() {
        if (Interlocked.Exchange(ref _cleanedUp, 1) == 1) return;
        try {
            IntPtr[] hwnds = _trackedHiddenHwnds;
            if (hwnds != null) {
                foreach (IntPtr h in hwnds) {
                    RestoreWindow(h);
                }
            }
            if (!string.IsNullOrEmpty(_targetProcName)) {
                Process[] procs = Process.GetProcessesByName(_targetProcName);
                foreach (Process p in procs) {
                    try { SetProcessMute((uint)p.Id, false); } catch {}
                }
            }
        } catch {}
    }

    public static void InstallExitGuards() {
        _ctrlHandlerKeepAlive = (ctrlType) => {
            EmergencyCleanup();
            StopTrayAndHotKey();
            return false;
        };
        SetConsoleCtrlHandler(_ctrlHandlerKeepAlive, true);
        AppDomain.CurrentDomain.ProcessExit += (s, e) => {
            EmergencyCleanup();
        };
    }

    private static IntPtr CustomWndProc(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam) {
        if (msg == WM_HOTKEY) {
            long now = DateTime.UtcNow.Ticks;
            if (now - _lastHotKeyTicks > 3000000) {
                _lastHotKeyTicks = now;
                Interlocked.Exchange(ref _pendingAction, 1);
            }
            return IntPtr.Zero;
        }
        if (msg == WM_TRAY) {
            int mouseMsg = lParam.ToInt32() & 0xFFFF;
            if (mouseMsg == 0x0202) { // 左键单击恢复
                Interlocked.Exchange(ref _pendingAction, 2);
            } else if (mouseMsg == 0x0205) { // 右键菜单
                ShowContextMenu(hWnd);
            }
            return IntPtr.Zero;
        }
        if (msg == WM_QUERYENDSESSION) {
            return (IntPtr)1;
        }
        if (msg == WM_ENDSESSION && wParam != IntPtr.Zero) {
            EmergencyCleanup();
            return IntPtr.Zero;
        }
        if (msg == WM_USER_QUIT) {
            UnregisterHotKey(hWnd, 1);
            Shell_NotifyIcon(2, ref _nid);
            DestroyWindow(hWnd);
            PostQuitMessage(0);
            return IntPtr.Zero;
        }
        return DefWindowProc(hWnd, msg, wParam, lParam);
    }

    private static void ShowContextMenu(IntPtr hWnd) {
        IntPtr hMenu = CreatePopupMenu();
        if (hMenu == IntPtr.Zero) return;

        try {
            AppendMenu(hMenu, 0x0800 | 0x0003, UIntPtr.Zero, null); // 占位防空
            DeleteMenuHack(hMenu);
            AppendMenu(hMenu, 0x0001, UIntPtr.Zero, "护航目标: " + _targetProcName);
            AppendMenu(hMenu, 0x0800, UIntPtr.Zero, null);
            AppendMenu(hMenu, 0x0000, (UIntPtr)101, "恢复并切回游戏");
            AppendMenu(hMenu, 0x0000, (UIntPtr)102, "立即静音并隐身 (" + _hotKeyLabel + ")");
            AppendMenu(hMenu, 0x0800, UIntPtr.Zero, null);
            AppendMenu(hMenu, 0x0000, (UIntPtr)104, "退出护航 (恢复窗口和声音)");

            POINT pt;
            GetCursorPos(out pt);
            SetForegroundWindow(hWnd);
            int cmd = TrackPopupMenu(hMenu, 0x0100 | 0x0002, pt.X, pt.Y, 0, hWnd, IntPtr.Zero);
            PostMessage(hWnd, 0, IntPtr.Zero, IntPtr.Zero);

            if (cmd == 101) Interlocked.Exchange(ref _pendingAction, 2);
            else if (cmd == 102) Interlocked.Exchange(ref _pendingAction, 3);
            else if (cmd == 104) Interlocked.Exchange(ref _pendingAction, 5);
        } finally {
            DestroyMenu(hMenu);
        }
    }

    [DllImport("user32.dll")]
    private static extern bool RemoveMenu(IntPtr hMenu, uint uPosition, uint uFlags);
    private static void DeleteMenuHack(IntPtr hMenu) {
        RemoveMenu(hMenu, 0, 0x0400);
    }

    public static bool[] StartTrayAndHotKey(uint modifiers, uint vk, string label, string procName) {
        StopTrayAndHotKey();
        _hotKeyLabel = label;
        _targetProcName = procName;

        bool hkOk = false;
        bool trayOk = false;
        ManualResetEventSlim ready = new ManualResetEventSlim(false);

        _uiThread = new Thread(() => {
            IntPtr hInst = GetModuleHandle(null);
            string clsName = "GalMuteTray_" + Guid.NewGuid().ToString("N");
            _wndProcKeepAlive = new WndProcDelegate(CustomWndProc);

            WNDCLASSEX wc = new WNDCLASSEX();
            wc.cbSize = (uint)Marshal.SizeOf(typeof(WNDCLASSEX));
            wc.lpfnWndProc = _wndProcKeepAlive;
            wc.hInstance = hInst;
            wc.lpszClassName = clsName;
            RegisterClassEx(ref wc);

            _msgHwnd = CreateWindowEx(0, clsName, "Audio Session Helper", 0, 0, 0, 0, 0, IntPtr.Zero, IntPtr.Zero, hInst, IntPtr.Zero);
            hkOk = RegisterHotKey(_msgHwnd, 1, modifiers | 0x4000, vk);

            _nid = new NOTIFYICONDATA();
            _nid.cbSize = Marshal.SizeOf(typeof(NOTIFYICONDATA));
            _nid.hWnd = _msgHwnd;
            _nid.uID = 1;
            _nid.uFlags = 0x01 | 0x02 | 0x04;
            _nid.uCallbackMessage = WM_TRAY;
            _nid.hIcon = LoadIcon(IntPtr.Zero, (IntPtr)32516);
            _nid.szTip = "Audio Session Helper (" + label + ")";
            trayOk = Shell_NotifyIcon(0, ref _nid);

            ready.Set();

            MSG msg;
            while (GetMessage(out msg, IntPtr.Zero, 0, 0) > 0) {
                TranslateMessage(ref msg);
                DispatchMessage(ref msg);
            }

            UnregisterClass(clsName, hInst);
            _msgHwnd = IntPtr.Zero;
        });

        _uiThread.SetApartmentState(ApartmentState.STA);
        _uiThread.IsBackground = true;
        _uiThread.Start();
        ready.Wait();
        return new bool[] { hkOk, trayOk };
    }

    public static int ConsumeAction() {
        return Interlocked.Exchange(ref _pendingAction, 0);
    }

    public static void StopTrayAndHotKey() {
        if (_msgHwnd != IntPtr.Zero) {
            PostMessage(_msgHwnd, WM_USER_QUIT, IntPtr.Zero, IntPtr.Zero);
        }
        if (_uiThread != null && _uiThread.IsAlive) {
            _uiThread.Join(1000);
        }
        _uiThread = null;
        _msgHwnd = IntPtr.Zero;
        Interlocked.Exchange(ref _pendingAction, 0);
    }

    // 窗口操作
    public static uint GetForegroundPid() {
        IntPtr hwnd = GetForegroundWindow();
        if (hwnd == IntPtr.Zero) return 0;
        uint pid;
        GetWindowThreadProcessId(hwnd, out pid);
        return pid;
    }

    public static IntPtr[] GetProcessWindows(int[] targetPids) {
        List<int> pidList = new List<int>(targetPids);
        List<IntPtr> result = new List<IntPtr>();

        EnumWindows((hWnd, lParam) => {
            if (!IsWindowVisible(hWnd)) return true;
            uint pid;
            GetWindowThreadProcessId(hWnd, out pid);
            if (!pidList.Contains((int)pid)) return true;

            if (GetWindow(hWnd, 4) != IntPtr.Zero) return true;
            long exStyle = GetWindowExStyle(hWnd);
            if ((exStyle & 0x80L) != 0) return true;

            RECT rect;
            if (GetWindowRect(hWnd, out rect)) {
                if ((rect.Right - rect.Left) > 0 && (rect.Bottom - rect.Top) > 0) {
                    result.Add(hWnd);
                }
            }
            return true;
        }, IntPtr.Zero);

        return result.ToArray();
    }

    public static bool IsWindowMinimized(IntPtr hWnd) {
        return hWnd != IntPtr.Zero && IsWindow(hWnd) && IsIconic(hWnd);
    }

    public static void HideWindow(IntPtr hWnd) {
        if (hWnd != IntPtr.Zero && IsWindow(hWnd)) {
            ShowWindow(hWnd, 0);
        }
    }

    public static void RestoreWindow(IntPtr hWnd) {
        if (hWnd == IntPtr.Zero || !IsWindow(hWnd)) return;
        ShowWindow(hWnd, 5);
        if (IsIconic(hWnd)) {
            ShowWindow(hWnd, 9);
        }
        ForceForeground(hWnd);
    }

    public static void ForceForeground(IntPtr hWnd) {
        if (hWnd == IntPtr.Zero || !IsWindow(hWnd)) return;
        uint fgPid;
        uint fgTid = GetWindowThreadProcessId(GetForegroundWindow(), out fgPid);
        uint curTid = GetCurrentThreadId();
        if (fgTid != 0 && fgTid != curTid) {
            AttachThreadInput(curTid, fgTid, true);
            SetForegroundWindow(hWnd);
            BringWindowToTop(hWnd);
            AttachThreadInput(curTid, fgTid, false);
        } else {
            SetForegroundWindow(hWnd);
            BringWindowToTop(hWnd);
        }
    }

    // 音频静音核心
    public static void SetProcessMute(uint targetPid, bool mute) {
        IMMDeviceEnumerator enumerator = null;
        IMMDevice device = null;
        IAudioSessionManager2 mgr = null;
        IAudioSessionEnumerator sessionEnum = null;

        try {
            enumerator = (IMMDeviceEnumerator)(new MMDeviceEnumerator());
            enumerator.GetDefaultAudioEndpoint(0, 0, out device);
            if (device == null) return;

            Guid iid = typeof(IAudioSessionManager2).GUID;
            object obj;
            device.Activate(ref iid, 23, IntPtr.Zero, out obj);
            mgr = obj as IAudioSessionManager2;
            if (mgr == null) return;

            mgr.GetSessionEnumerator(out sessionEnum);
            if (sessionEnum == null) return;

            int count;
            sessionEnum.GetCount(out count);

            for (int i = 0; i < count; i++) {
                IntPtr ctrlPtr = IntPtr.Zero;
                object ctrlObj = null;
                try {
                    sessionEnum.GetSession(i, out ctrlPtr);
                    if (ctrlPtr == IntPtr.Zero) continue;

                    ctrlObj = Marshal.GetObjectForIUnknown(ctrlPtr);
                    Marshal.Release(ctrlPtr);
                    ctrlPtr = IntPtr.Zero;

                    IAudioSessionControl2 ctrl2 = ctrlObj as IAudioSessionControl2;
                    if (ctrl2 != null) {
                        uint pid;
                        ctrl2.GetProcessId(out pid);
                        if (pid == targetPid) {
                            ISimpleAudioVolume vol = ctrlObj as ISimpleAudioVolume;
                            if (vol != null) {
                                Guid empty = Guid.Empty;
                                vol.SetMute(mute, ref empty);
                            }
                        }
                    }
                } finally {
                    if (ctrlPtr != IntPtr.Zero) Marshal.Release(ctrlPtr);
                    if (ctrlObj != null) Marshal.ReleaseComObject(ctrlObj);
                }
            }
        } finally {
            if (sessionEnum != null) Marshal.ReleaseComObject(sessionEnum);
            if (mgr != null) Marshal.ReleaseComObject(mgr);
            if (device != null) Marshal.ReleaseComObject(device);
            if (enumerator != null) Marshal.ReleaseComObject(enumerator);
        }
    }

    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
    private class MMDeviceEnumerator {}

    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IMMDeviceEnumerator {
        [PreserveSig] int EnumAudioEndpoints(int dataFlow, int dwStateMask, out IntPtr ppDevices);
        [PreserveSig] int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDevice ppEndpoint);
    }

    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IMMDevice {
        [PreserveSig] int Activate(ref Guid iid, int dwClsCtx, IntPtr pActivationParams, [MarshalAs(UnmanagedType.IUnknown)] out object ppInterface);
    }

    [ComImport, Guid("77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IAudioSessionManager2 {
        [PreserveSig] int GetAudioSessionControl(ref Guid AudioSessionGuid, int StreamFlags, out IntPtr SessionControl);
        [PreserveSig] int GetSimpleAudioVolume(ref Guid AudioSessionGuid, int StreamFlags, out IntPtr AudioVolume);
        [PreserveSig] int GetSessionEnumerator(out IAudioSessionEnumerator SessionEnum);
    }

    [ComImport, Guid("E2F5BB11-0570-40CA-ACDD-3AA01277DEE8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IAudioSessionEnumerator {
        [PreserveSig] int GetCount(out int SessionCount);
        [PreserveSig] int GetSession(int SessionCount, out IntPtr Session);
    }

    [ComImport, Guid("bfb7ff88-7239-4fc9-8fa2-07c950be9c6d"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IAudioSessionControl2 {
        [PreserveSig] int GetState(out int pRetVal);
        [PreserveSig] int GetDisplayName([MarshalAs(UnmanagedType.LPWStr)] out string pRetVal);
        [PreserveSig] int SetDisplayName([MarshalAs(UnmanagedType.LPWStr)] string Value, ref Guid EventContext);
        [PreserveSig] int GetIconPath([MarshalAs(UnmanagedType.LPWStr)] out string pRetVal);
        [PreserveSig] int SetIconPath([MarshalAs(UnmanagedType.LPWStr)] string Value, ref Guid EventContext);
        [PreserveSig] int GetGroupingParam(out Guid pRetVal);
        [PreserveSig] int SetGroupingParam(ref Guid Override, ref Guid EventContext);
        [PreserveSig] int RegisterAudioSessionNotification(IntPtr NewNotifications);
        [PreserveSig] int UnregisterAudioSessionNotification(IntPtr NewNotifications);
        [PreserveSig] int GetSessionIdentifier([MarshalAs(UnmanagedType.LPWStr)] out string pRetVal);
        [PreserveSig] int GetSessionInstanceIdentifier([MarshalAs(UnmanagedType.LPWStr)] out string pRetVal);
        [PreserveSig] int GetProcessId(out uint pRetVal);
    }

    [ComImport, Guid("87CE5498-68D6-44E5-9215-6DA47EF883D8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface ISimpleAudioVolume {
        [PreserveSig] int SetMasterVolume(float fLevel, ref Guid EventContext);
        [PreserveSig] int GetMasterVolume(out float pfLevel);
        [PreserveSig] int SetMute([MarshalAs(UnmanagedType.Bool)] bool bMute, ref Guid EventContext);
        [PreserveSig] int GetMute([MarshalAs(UnmanagedType.Bool)] out bool pbMute);
    }
}
"@

if (-not ([System.Management.Automation.PSTypeName]'GalMuteHelperV7').Type) {
    Add-Type -TypeDefinition $code -Language CSharp -ErrorAction Stop
}

[GalMuteHelperV7]::InstallExitGuards()
[GalMuteHelperV7]::SyncState($ProcessName, @())

$script:running = $true
$script:isMuted = $null
$script:isHidden = $false
$script:hiddenHwnds = @()

function Set-GameMuteState([bool]$mute) {
    $targets = Get-Process -Name $ProcessName -ErrorAction SilentlyContinue
    if ($targets) {
        foreach ($t in $targets) {
            [GalMuteHelperV7]::SetProcessMute([uint32]$t.Id, $mute)
        }
    }
    $script:isMuted = $mute
}

function Hide-GameToTray {
    if ($script:isHidden) { return }
    $targets = Get-Process -Name $ProcessName -ErrorAction SilentlyContinue
    if (-not $targets) { return }

    $hwnds = [GalMuteHelperV7]::GetProcessWindows([int[]]@($targets.Id))
    if ($hwnds.Count -gt 0) {
        $script:hiddenHwnds = $hwnds
        [GalMuteHelperV7]::SyncState($ProcessName, [IntPtr[]]$hwnds)
        foreach ($h in $hwnds) {
            [GalMuteHelperV7]::HideWindow($h)
        }
        Set-GameMuteState $true
        $script:isHidden = $true
    }
}

function Restore-GameFromTray {
    if ($script:isHidden) {
        foreach ($h in $script:hiddenHwnds) {
            [GalMuteHelperV7]::RestoreWindow($h)
        }
        $script:hiddenHwnds = @()
        [GalMuteHelperV7]::SyncState($ProcessName, @())
        $script:isHidden = $false
        Set-GameMuteState $false
    } else {
        $targets = Get-Process -Name $ProcessName -ErrorAction SilentlyContinue
        if ($targets) {
            $hwnds = [GalMuteHelperV7]::GetProcessWindows([int[]]@($targets.Id))
            if ($hwnds.Count -gt 0) {
                [GalMuteHelperV7]::RestoreWindow($hwnds[0])
                Set-GameMuteState $false
            }
        }
    }
}

$init = [GalMuteHelperV7]::StartTrayAndHotKey([uint32]$HotKeyModifiers, [uint32]$HotKeyVk, $HotKeyLabel, $ProcessName)

# 通知前台黑框“后台已经稳了，可以关掉了”
if (-not [string]::IsNullOrWhiteSpace($env:GAL_READY_EVENT)) {
    try {
        $ev = [System.Threading.EventWaitHandle]::OpenExisting($env:GAL_READY_EVENT)
        $ev.Set() | Out-Null
        $ev.Dispose()
    } catch {}
}
if (-not $init[0]) {
    $null = (New-Object -ComObject WScript.Shell).Popup("老板键 [$HotKeyLabel] 注册失败，可能被占用了。`n请在托盘退出护航后换一个键。`n最小化隐身和托盘菜单仍然可用。", 8, "Audio Session Helper", 48)
}

try {
    while ($script:running) {
        $action = [GalMuteHelperV7]::ConsumeAction()
        switch ($action) {
            1 {
                if ($script:isHidden) { Restore-GameFromTray } else { Hide-GameToTray }
            }
            2 { Restore-GameFromTray }
            3 { Hide-GameToTray }
            5 { $script:running = $false }
        }

        if (-not $script:running) { break }

        $targets = Get-Process -Name $ProcessName -ErrorAction SilentlyContinue
        if ($targets) {
            if ($script:isHidden) {
                if ($script:isMuted -ne $true) {
                    Set-GameMuteState $true
                }
            } else {
                $hwnds = [GalMuteHelperV7]::GetProcessWindows([int[]]@($targets.Id))
                $minimized = $false
                foreach ($h in $hwnds) {
                    if ([GalMuteHelperV7]::IsWindowMinimized($h)) {
                        $minimized = $true
                        break
                    }
                }

                if ($minimized) {
                    Hide-GameToTray
                } else {
                    $fgPid = [GalMuteHelperV7]::GetForegroundPid()
                    $isForeground = ($targets.Id -contains $fgPid)
                    $shouldMute = -not $isForeground

                    if ($shouldMute -ne $script:isMuted) {
                        Set-GameMuteState $shouldMute
                    }
                }
            }
        } else {
            if ($script:isHidden) {
                $script:isHidden = $false
                $script:hiddenHwnds = @()
                [GalMuteHelperV7]::SyncState($ProcessName, @())
            }
        }

        Start-Sleep -Milliseconds 35
    }
} finally {
    [GalMuteHelperV7]::EmergencyCleanup()
    [GalMuteHelperV7]::StopTrayAndHotKey()
}
