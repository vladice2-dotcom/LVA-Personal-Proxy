using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Text;
using System.Web.Script.Serialization;

internal sealed class ConnectionProfile
{
    public ConnectionProfile() { }
    public int Version { get; set; }
    public string Server { get; set; }
    public int Port { get; set; }
    public string User { get; set; }
    public string HostKey { get; set; }

    public static ConnectionProfile Read(string path)
    {
        if (new FileInfo(path).Length > 16384) throw new InvalidDataException();
        var json = new JavaScriptSerializer { MaxJsonLength = 16384, RecursionLimit = 3 };
        var fields = json.DeserializeObject(File.ReadAllText(path, Encoding.UTF8)) as IDictionary<string, object>;
        if (fields == null || fields.Count != 5 || !fields.ContainsKey("Version") ||
            !fields.ContainsKey("Server") || !fields.ContainsKey("Port") || !fields.ContainsKey("User") ||
            !fields.ContainsKey("HostKey")) throw new InvalidDataException();
        var profile = json.ConvertToType<ConnectionProfile>(fields);
        if (profile == null || profile.Version != 1 || string.IsNullOrWhiteSpace(profile.Server) ||
            profile.Port < 1 || profile.Port > 65535 || string.IsNullOrWhiteSpace(profile.User) ||
            string.IsNullOrWhiteSpace(profile.HostKey)) throw new InvalidDataException();
        return profile;
    }
}

internal static class SshSetup
{
    internal sealed class Failure : Exception
    {
        internal Failure(string status) : base(status) { }
    }
    internal sealed class Reply
    {
        public Reply() { }
        public string status { get; set; }
        public string hostKey { get; set; }
    }

    internal static string ProtectedIdentity()
    {
        var home = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        var parent = Path.Combine(home, "LVA-Personal-Proxy", "identities");
        Directory.CreateDirectory(parent);
        var directory = Path.Combine(parent, Guid.NewGuid().ToString("N"));
        var identity = WindowsIdentity.GetCurrent();
        using (identity)
        {
            var permissions = new DirectorySecurity();
            permissions.SetAccessRuleProtection(true, false);
            permissions.AddAccessRule(new FileSystemAccessRule(identity.User, FileSystemRights.FullControl,
                InheritanceFlags.ContainerInherit | InheritanceFlags.ObjectInherit, PropagationFlags.None, AccessControlType.Allow));
            Directory.CreateDirectory(directory, permissions);
        }
        return Path.Combine(directory, "lva-device");
    }

    internal static void ExtractHelper(ZipArchive zip, string directory)
    {
        foreach (var entry in zip.Entries)
        {
            if (entry.FullName.Replace('\\', '/') == "setup-tools/lva-ssh-setup.exe")
            {
                entry.ExtractToFile(Path.Combine(directory, "lva-ssh-setup.exe"));
                return;
            }
        }
        throw new InvalidDataException("SSH setup component is missing.");
    }

    internal static Reply Run(string executable, Dictionary<string, object> request)
    {
        var codec = new JavaScriptSerializer();
        byte[] input = Encoding.UTF8.GetBytes(codec.Serialize(request));
        var start = new ProcessStartInfo(executable);
        start.UseShellExecute = false;
        start.CreateNoWindow = true;
        start.RedirectStandardInput = true;
        start.RedirectStandardOutput = true;
        start.RedirectStandardError = true;
        try
        {
            using (var process = Process.Start(start))
            {
                var output = process.StandardOutput.ReadToEndAsync();
                process.StandardError.ReadToEndAsync();
                process.StandardInput.BaseStream.Write(input, 0, input.Length);
                process.StandardInput.Close();
                if (!process.WaitForExit(55000))
                {
                    process.Kill();
                    return new Reply { status = "network" };
                }
                if (process.ExitCode != 0) return new Reply { status = "internal" };
                return codec.Deserialize<Reply>(output.Result) ?? new Reply { status = "internal" };
            }
        }
        finally
        {
            Array.Clear(input, 0, input.Length);
            request.Remove("Password");
        }
    }
}
