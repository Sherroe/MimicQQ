using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyProduct("MimicQQ")]
[assembly: AssemblyCompany("Sherroe")]
internal static class Launcher {
#if CHAT
    const string Title = "MimicQQ";
    const string Script = "chat.py";
    const string Interpreter = "pythonw.exe";
    const string Arguments = "-B chat.py";
#elif RESTORE
    const string Title = "MimicQQ · 恢复 QQ";
    const string Script = "window_guard.py";
    const string Interpreter = "pythonw.exe";
    const string Arguments = "-B window_guard.py --restore";
#elif VSCODE
    const string Title = "MimicQQ · VS Code";
    const string Script = "bridge.py";
    const string Interpreter = "python.exe";
    const string Arguments = "-B -u bridge.py";
#else
#error Select CHAT, RESTORE or VSCODE.
#endif
    delegate bool WindowCallback(IntPtr window, IntPtr data);
    [DllImport("user32.dll")] static extern bool EnumWindows(WindowCallback callback, IntPtr data);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)]
    static extern int GetWindowText(IntPtr h, StringBuilder text, int size);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)]
    static extern int GetClassName(IntPtr h, StringBuilder text, int size);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] static extern bool ShowWindowAsync(IntPtr h, int cmd);
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);

    static bool ActivateChat() {
        IntPtr found = IntPtr.Zero;
        EnumWindows(delegate(IntPtr h, IntPtr data) {
            var text = new StringBuilder(256);
            if (!IsWindowVisible(h) || GetClassName(h, text, text.Capacity)==0 ||
                text.ToString()!="Chrome_WidgetWin_1") return true;
            if (GetWindowText(h, text, text.Capacity)>0 &&
                Regex.IsMatch(text.ToString(), @"^MimicQQ [a-f0-9]{10}(\s|$)")) {
                found = h;
                return false;
            }
            return true;
        }, IntPtr.Zero);
        if (found==IntPtr.Zero) return false;
        if (IsIconic(found)) ShowWindowAsync(found, 9);
        SetForegroundWindow(found);
        return true;
    }

    static int Error(string message) {
        MessageBox.Show(message, Title, MessageBoxButtons.OK, MessageBoxIcon.Warning);
        return 1;
    }

    static int Run() {
        string app = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "resources");
        string exe = Path.Combine(app, "runtime", Interpreter);
        foreach (string file in new string[] {
            Script, "bridge.py", "window_guard.py", "worker.ps1", "runtime/python.exe",
            "runtime/python314.dll", "runtime/python314.zip", "runtime/python314._pth",
#if !VSCODE
            "runtime/pythonw.exe",
#else
            "runtime/websockets/sync/server.py",
#endif
#if CHAT
            "chat/index.html", "chat/app.js", "chat/style.css", "AttachmentPaste.cs", "PictureThumbnail.cs",
#endif
        }) {
            if (!File.Exists(Path.Combine(app, file)))
                return Error("程序文件不完整。请完整解压 ZIP，保留 resources 文件夹。");
        }
        if (!File.Exists(Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe")))
            return Error("未找到 Windows PowerShell。请检查系统组件。");
        var start = new ProcessStartInfo(exe, Arguments) {WorkingDirectory=app, UseShellExecute=false};
        start.EnvironmentVariables["MIMICQQ_PORTABLE"]="1";
#if VSCODE
        Console.Title = Title;
        // The bridge handles Ctrl+C and lets the guard restore QQ before exiting.
        Console.CancelKeyPress += delegate(object sender, ConsoleCancelEventArgs e) { e.Cancel=true; };
#else
        start.CreateNoWindow=true;
#endif
        using (var child=Process.Start(start)) {
            child.WaitForExit();
            switch (child.ExitCode) {
                case 0: return 0;
                case 21: return Error("请先登录官方 QQ，只保留一个 QQ 主窗口，选中一个会话后再启动。");
                case 22: return Error("无法读取 QQ 窗口。请检查 QQ 和 Windows PowerShell 是否正常运行。");
                case 23: return Error("未找到 Microsoft Edge 或 Google Chrome。请安装其中一个浏览器。");
                default:
#if RESTORE
                    return Error("未能恢复 QQ。请确认官方 QQ 正在运行，且只有一个主窗口。");
#elif VSCODE
                    return Error("桥接服务启动失败或意外退出。请检查端口 3101 和程序文件。");
#else
                    return Error("聊天服务启动失败或意外退出。如 QQ 仍被隐藏，请运行 RestoreQQ.exe。");
#endif
            }
        }
    }

    [STAThread]
    static int Main() {
        try {
#if RESTORE
            return Run();
#else
            bool first;
            using (var session=new Mutex(false, @"Local\MimicQQ.Portable", out first)) {
                if (first) return Run();
#if CHAT
                if (ActivateChat()) return 0;
#endif
                return Error("MimicQQ 正在启动或已运行。切换入口前，请先关闭当前服务。");
            }
#endif
        } catch (Exception) {
            return Error("无法启动。请将整个压缩包解压到本地文件夹，并检查运行权限。");
        }
    }
}
