using System;
using System.Diagnostics;
using System.IO;
using System.Threading;
using System.Runtime.InteropServices;
using System.Text;
using System.ComponentModel;

public static class LvaTransport
{
    [StructLayout(LayoutKind.Sequential)]
    struct StartupInfo
    {
        public int Size;
        public IntPtr Reserved, Desktop, Title;
        public int X, Y, Width, Height, Columns, Rows, Attributes, Flags;
        public short Show, ReservedSize;
        public IntPtr ReservedData, Input, Output, Error;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct ProcessInfo
    {
        public IntPtr Process, Thread;
        public int Id, ThreadId;
    }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool CreateProcessW(string application, StringBuilder command, IntPtr processSecurity,
        IntPtr threadSecurity, bool inheritHandles, uint flags, IntPtr environment, string directory,
        ref StartupInfo startup, out ProcessInfo process);

    [DllImport("kernel32.dll")]
    static extern bool CloseHandle(IntPtr handle);

    public static Process Start(string executable, string config)
    {
        var startup = new StartupInfo { Size = Marshal.SizeOf(typeof(StartupInfo)) };
        var command = new StringBuilder("\"" + executable + "\" run -c \"" + config + "\"");
        ProcessInfo info;
        // A recovered tunnel must outlive the tray without holding its console or pipes.
        if (!CreateProcessW(executable, command, IntPtr.Zero, IntPtr.Zero, false,
            0x08000000, IntPtr.Zero, Path.GetDirectoryName(config), ref startup, out info))
            throw new Win32Exception(Marshal.GetLastWin32Error());
        try { return Process.GetProcessById(info.Id); }
        finally { CloseHandle(info.Thread); CloseHandle(info.Process); }
    }
}

internal static class TrayHost
{
    static readonly string Scripts = AppDomain.CurrentDomain.BaseDirectory;
    static readonly string Home = Path.GetFullPath(Path.Combine(Scripts, ".."));
    static void Log(string message)
    {
        File.AppendAllText(Path.Combine(Home, "tray-startup.log"),
            DateTime.UtcNow.ToString("o") + " " + message + Environment.NewLine);
    }

    [STAThread]
    static int Main()
    {
        using (var mutex = new Mutex(false, @"Local\LVAPersonalProxyHost"))
        {
            try { if (!mutex.WaitOne(0)) return 0; }
            catch (AbandonedMutexException) { }
            try
            {
                var previous = Path.Combine(Home, "tray-running.flag");
                if (File.Exists(previous)) Log("previous-host-interrupted");
                File.WriteAllText(previous, DateTime.UtcNow.ToString("o"));
                string shellHome = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0");
                var start = new ProcessStartInfo(Path.Combine(shellHome, "powershell.exe"),
                    "-NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -STA -File \"" + Path.Combine(Scripts, "Personal-Proxy.ps1") + "\" -Action Tray");
                start.UseShellExecute = false;
                start.CreateNoWindow = true;
                start.EnvironmentVariables["PSModulePath"] = Path.Combine(shellHome, "Modules");
                var installed = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "LVA-Personal-Proxy");
                if (String.Equals(installed, Home, StringComparison.OrdinalIgnoreCase))
                    start.EnvironmentVariables.Remove("LVA_PORTABLE_HOME");
                else start.EnvironmentVariables["LVA_PORTABLE_HOME"] = Home;
                for (int attempt = 0; ; attempt++)
                {
                    Log("starting attempt=" + (attempt + 1));
                    using (var child = Process.Start(start))
                    {
                        Log("powershell pid=" + child.Id);
                        child.WaitForExit();
                        Log("exit=0x" + child.ExitCode.ToString("X8"));
                        if (child.ExitCode == 0) { File.Delete(previous); return 0; }
                        if (attempt == 3) return child.ExitCode;
                    }
                    Thread.Sleep(5000);
                }
            }
            catch (Exception ex) { try { Log("startup-error " + ex.GetType().Name); } catch (SystemException) { } return 1; }
            finally { mutex.ReleaseMutex(); }
        }
    }
}
