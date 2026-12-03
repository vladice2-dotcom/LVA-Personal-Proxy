using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Security.Cryptography;
using System.Windows.Forms;

internal sealed class Setup : Form
{
    readonly TextBox server = new TextBox(), port = new TextBox(), login = new TextBox();
    readonly TextBox hostKey = new TextBox(), identity = new TextBox();
    readonly CheckBox autostart = new CheckBox();
    readonly CheckBox[] profiles = { new CheckBox(), new CheckBox(), new CheckBox(), new CheckBox() };
    readonly string[] profileNames = { "openai", "youtube", "claude", "antigravity" };
    readonly ComboBox language = new ComboBox();
    readonly Label[] labels = new Label[5];
    readonly Label subtitle = new Label();
    readonly Button install = new Button(), browse = new Button(), help = new Button();
    readonly Button open = new Button();
    readonly bool portable;
    readonly bool updating;
    readonly string runtimeDirectory;
    bool Russian { get { return language.SelectedIndex == 1; } }
    string T(string english, string russian) { return Russian ? russian : english; }

    [STAThread]
    static int Main(string[] args)
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        using (var form = new Setup())
        {
            if (args.Length == 1 && args[0] == "--smoke") return form.Controls.Count > 10 ? 0 : 1;
            if (args.Length == 2 && args[0] == "--screenshot")
            {
                form.StartPosition = FormStartPosition.Manual;
                form.Location = new Point(-16000, -16000);
                form.ShowInTaskbar = false;
                form.Show();
                Application.DoEvents();
                using (var image = new Bitmap(form.ClientSize.Width, form.ClientSize.Height))
                {
                    using (var surface = Graphics.FromImage(image)) surface.Clear(form.BackColor);
                    foreach (Control control in form.Controls)
                        control.DrawToBitmap(image, control.Bounds);
                    image.Save(args[1], System.Drawing.Imaging.ImageFormat.Png);
                }
                return 0;
            }
            Application.Run(form);
        }
        return 0;
    }

    Setup()
    {
        portable = Path.GetFileNameWithoutExtension(Application.ExecutablePath).EndsWith("-Portable-x64", StringComparison.OrdinalIgnoreCase);
        runtimeDirectory = portable
            ? Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "LVA-Data")
            : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "LVA-Personal-Proxy");
        updating = File.Exists(Path.Combine(runtimeDirectory, "install.json"));
        Text = portable ? "LVA Personal Proxy Portable" : "LVA Personal Proxy";
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        Font = new Font("Segoe UI", 10);
        AutoScaleMode = AutoScaleMode.Dpi;
        StartPosition = FormStartPosition.CenterScreen;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        ClientSize = new Size(610, 465);
        BackColor = Color.FromArgb(245, 248, 252);
        var title = new Label { Text = Text, Font = new Font("Segoe UI Semibold", 22), ForeColor = Color.FromArgb(18, 56, 83), AutoSize = true };
        Place(title, 24, 19, 400, 40);
        Place(subtitle, 25, 68, 555, 42);
        language.DropDownStyle = ComboBoxStyle.DropDownList;
        language.Items.AddRange(new[] { "English", "Русский" });
        Place(language, 457, 28, 122, 29);
        var fields = new[] { server, port, login, hostKey, identity };
        for (int i = 0; i < fields.Length; i++)
        {
            labels[i] = new Label();
            Place(labels[i], 25, 118 + i * 43, 216, 32);
            Place(fields[i], 246, 115 + i * 43, i == 4 ? 230 : 333, 30);
            fields[i].Enabled = !updating;
        }
        port.Text = "22";
        Place(browse, 484, 286, 95, 29);
        var names = new[] { "ChatGPT / Codex", "YouTube", "Claude", "Antigravity" };
        for (int i = 0; i < profiles.Length; i++)
        {
            profiles[i].Text = names[i];
            profiles[i].Checked = i < 2;
            profiles[i].Enabled = !updating;
            Place(profiles[i], 25 + i * 143, 326, 140, 27);
        }
        Place(autostart, 25, 371, 550, 27);
        autostart.Checked = true;
        autostart.Enabled = !portable && !updating;
        browse.Enabled = !updating;
        Place(help, 25, 417, 195, 32);
        Place(install, 391, 413, 188, 36);
        if (updating)
        {
            Place(open, 229, 417, 155, 32);
            open.Click += delegate {
                try
                {
                    StartShell(Path.Combine(runtimeDirectory, "scripts", "Personal-Proxy.ps1"), "-STA", "");
                    Close();
                }
                catch (Exception ex) { MessageBox.Show(this, ex.Message, Text); }
            };
        }
        install.FlatStyle = FlatStyle.Flat;
        install.BackColor = Color.FromArgb(18, 74, 105);
        install.ForeColor = Color.White;
        language.SelectedIndexChanged += delegate { Localize(); };
        browse.Click += delegate {
            using (var dialog = new OpenFileDialog())
                if (dialog.ShowDialog(this) == DialogResult.OK) identity.Text = dialog.FileName;
        };
        help.Click += delegate {
            MessageBox.Show(this, T(
                "Use your own SSH server with TCP forwarding enabled. Ask its owner for the Ed25519 host public key from a trusted console. Create an individual client key with Windows OpenSSH and enroll only its public half. See docs/VPS.md.",
                "Нужен собственный SSH-сервер с разрешённым TCP forwarding. Получите публичный ключ хоста Ed25519 из доверенной консоли. Создайте индивидуальный ключ клиента и зарегистрируйте только его публичную часть. См. docs/VPS.md."), Text);
        };
        install.Click += Install;
        FormClosing += delegate(object sender, FormClosingEventArgs args) { if (!install.Enabled) args.Cancel = true; };
        language.SelectedIndex = System.Globalization.CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "ru" ? 1 : 0;
    }

    void Place(Control control, int x, int y, int width, int height)
    {
        control.SetBounds(x, y, width, height);
        Controls.Add(control);
    }

    void Localize()
    {
        subtitle.Text = updating
            ? T("Update the bundled runtime and keep the existing setup.", "Обновление компонентов с сохранением существующих настроек.")
            : T("Connect your SSH server and install the per-user tray.", "Подключите свой SSH-сервер и установите приложение для текущего пользователя.");
        labels[0].Text = T("Server IPv4 or hostname", "IP или домен сервера");
        labels[1].Text = T("SSH port", "Порт SSH");
        labels[2].Text = T("SSH username", "Имя пользователя SSH");
        labels[3].Text = T("Verified Ed25519 host key", "Публичный ключ хоста Ed25519");
        labels[4].Text = T("Client private key file", "Файл закрытого ключа клиента");
        autostart.Text = T("Start after Windows sign-in", "Запускать при входе в Windows");
        browse.Text = T("Browse", "Выбрать");
        help.Text = T("I need a server", "У меня ещё нет сервера");
        install.Text = updating ? T("Update", "Обновить") : T("Verify and install", "Проверить и установить");
        open.Text = T("Open tray", "Открыть трей");
    }

    static string Quote(string value)
    {
        if (value.IndexOfAny(new[] { '"', '\r', '\n' }) >= 0 || value.EndsWith("\\"))
            throw new ArgumentException("Invalid argument");
        return "\"" + value + "\"";
    }

    Process StartShell(string script, string options, string arguments, bool capture = false)
    {
        var start = new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
            "-NoProfile -ExecutionPolicy RemoteSigned " + options + " -File " + Quote(script) + " " + arguments);
        start.UseShellExecute = false;
        start.CreateNoWindow = true;
        start.RedirectStandardOutput = capture;
        start.RedirectStandardError = capture;
        start.EnvironmentVariables.Remove("LVA_PORTABLE_HOME");
        if (portable) start.EnvironmentVariables["LVA_PORTABLE_HOME"] = runtimeDirectory;
        return Process.Start(start);
    }

    async void Install(object sender, EventArgs args)
    {
        int sshPort = 22;
        var pin = hostKey.Text.Trim().Split(new[] {' ', '\t'}, StringSplitOptions.RemoveEmptyEntries);
        if (!updating && (!int.TryParse(port.Text, out sshPort) || sshPort < 1 || sshPort > 65535 ||
            pin.Length < 2 || pin[0] != "ssh-ed25519" || !File.Exists(identity.Text)))
        {
            MessageBox.Show(this, T("Check the port and both SSH keys.", "Проверьте порт и оба ключа SSH."), Text);
            return;
        }
        string directory = Path.Combine(Path.GetTempPath(), "lva-setup-" + Guid.NewGuid().ToString("N"));
        install.Enabled = false;
        try
        {
            if (!updating)
            {
                var raw = Convert.FromBase64String(pin[1]);
                string fingerprint;
                using (var hash = SHA256.Create()) fingerprint = Convert.ToBase64String(hash.ComputeHash(raw)).TrimEnd('=');
                if (MessageBox.Show(this, T("Compare this fingerprint with the trusted server console.", "Сверьте отпечаток с доверенной консолью сервера.") +
                    "\n\nSHA256:" + fingerprint, Text, MessageBoxButtons.OKCancel) != DialogResult.OK) return;
            }
            if (MessageBox.Show(this, T(
                "The bundled Windows Python includes Microsoft Distributable Code. Keep its notices, use it only on Microsoft platforms, and do not imply Microsoft endorsement or distribute it in unlawful, deceptive or malicious programs. Pass these protections on if you redistribute the Microsoft code. Full terms are in runtime/LICENSE.txt and apply only to that code. Do you agree?",
                "Комплект Python для Windows включает распространяемый код Microsoft. Сохраняйте его уведомления, используйте его только на платформах Microsoft и не заявляйте об одобрении Microsoft. Не распространяйте его в незаконных, вводящих в заблуждение или вредоносных программах. При передаче этого кода сохраните те же условия. Полный текст в runtime/LICENSE.txt. Он относится только к коду Microsoft. Вы согласны?"),
                Text, MessageBoxButtons.YesNo, MessageBoxIcon.Information, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
            var selected = new System.Collections.Generic.List<string>();
            for (int i = 0; i < profiles.Length; i++) if (profiles[i].Checked) selected.Add(profileNames[i]);
            var command = updating ? "-Update" :
                "-Server " + Quote(server.Text.Trim()) + " -Port " + sshPort + " -SshUser " + Quote(login.Text.Trim()) +
                " -HostKey " + Quote(pin[0] + " " + pin[1]) + " -IdentityFile " + Quote(Path.GetFullPath(identity.Text)) +
                " -Profiles " + Quote(string.Join(",", selected)) +
                (autostart.Checked ? "" : " -NoAutostart");
            await System.Threading.Tasks.Task.Run(() => {
                Directory.CreateDirectory(directory);
                using (var payload = Assembly.GetExecutingAssembly().GetManifestResourceStream("Payload"))
                using (var zip = new ZipArchive(payload, ZipArchiveMode.Read))
                    zip.ExtractToDirectory(directory);
                using (var process = StartShell(Path.Combine(directory, "INSTALL.ps1"), "", command, true))
                {
                    var error = process.StandardError.ReadToEndAsync();
                    process.StandardOutput.ReadToEnd();
                    process.WaitForExit();
                    if (process.ExitCode != 0) throw new InvalidOperationException(error.Result);
                }
            });
            MessageBox.Show(this, T("Installed. Enable the route in the tray to run the connection check.", "Установка завершена. Включите прокси в трее для проверки подключения."), Text);
        }
        catch (Exception ex) { MessageBox.Show(this, T("Installation stopped.", "Установка остановлена.") + "\n" + ex.Message, Text); }
        finally
        {
            install.Enabled = true;
            if (Directory.Exists(directory)) Directory.Delete(directory, true);
        }
    }
}
