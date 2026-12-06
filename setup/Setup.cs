using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Net.NetworkInformation;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Windows.Forms;

internal sealed class Setup : Form
{
    readonly TextBox server = new TextBox(), port = new TextBox(), login = new TextBox();
    readonly TextBox hostKey = new TextBox(), identity = new TextBox();
    readonly CheckBox autostart = new CheckBox();
    readonly CheckBox[] profiles = { new CheckBox(), new CheckBox(), new CheckBox(), new CheckBox(), new CheckBox() };
    readonly string[] profileNames = { "openai", "youtube", "claude", "antigravity", "telegram" };
    readonly ComboBox language = new ComboBox();
    readonly Label[] labels = new Label[5];
    readonly Label subtitle = new Label();
    readonly Button install = new Button(), browse = new Button(), help = new Button();
    readonly Button open = new Button();
    readonly Button import = new Button(), generate = new Button();
    readonly ComboBox mode = new ComboBox();
    readonly Label modeLabel = new Label(), hint = new Label();
    readonly TextBox password = new TextBox { UseSystemPasswordChar = true };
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
            if (args.Length == 1 && args[0] == "--smoke")
            {
                if (form.updating) return form.open.Enabled && form.install.Enabled ? 0 : 1;
                form.StartPosition = FormStartPosition.Manual;
                form.Location = new Point(-16000, -16000);
                form.ShowInTaskbar = false;
                form.Show();
                if (!form.profiles[4].Visible || form.profiles[4].Text != "Telegram" || form.profiles[4].Checked) return 1;
                form.mode.SelectedIndex = 0;
                if (!form.password.Visible || !form.password.UseSystemPasswordChar || form.identity.Visible) return 1;
                form.mode.SelectedIndex = 1;
                if (form.password.Visible || !form.identity.Visible || form.import.Visible) return 1;
                form.mode.SelectedIndex = 2;
                return form.import.Visible && form.generate.Visible && form.identity.Visible ? 0 : 1;
            }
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
                        if (control.Visible) control.DrawToBitmap(image, control.Bounds);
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
        ClientSize = new Size(640, 563);
        BackColor = Color.FromArgb(245, 248, 252);
        var title = new Label { Text = Text, Font = new Font("Segoe UI Semibold", 22), ForeColor = Color.FromArgb(18, 56, 83), AutoSize = true };
        Place(title, 24, 19, 400, 40);
        Place(subtitle, 25, 68, 555, 42);
        language.DropDownStyle = ComboBoxStyle.DropDownList;
        language.Items.AddRange(new[] { "English", "Русский" });
        Place(language, 487, 28, 122, 29);
        Place(modeLabel, 25, 117, 210, 26);
        mode.DropDownStyle = ComboBoxStyle.DropDownList;
        Place(mode, 246, 113, 246, 30);
        Place(import, 502, 112, 107, 30);
        var fields = new[] { server, port, login, hostKey, identity };
        for (int i = 0; i < fields.Length; i++)
        {
            labels[i] = new Label();
            Place(labels[i], 25, 155 + i * 40, 216, 32);
            Place(fields[i], 246, 152 + i * 40, i == 4 ? 253 : 363, 30);
            fields[i].Enabled = !updating;
        }
        port.Text = "22";
        Place(browse, 507, 311, 102, 29);
        Place(password, 246, 312, 363, 30);
        Place(hint, 25, 361, 480, 69);
        Place(generate, 507, 357, 102, 39);
        var names = new[] { "ChatGPT / Codex", "YouTube", "Claude", "Antigravity", "Telegram" };
        var profileHints = new ToolTip();
        for (int i = 0; i < profiles.Length; i++)
        {
            profiles[i].Text = names[i];
            profiles[i].Checked = i < 2;
            profiles[i].Enabled = !updating;
            Place(profiles[i], i == 0 ? 25 : 170 + (i - 1) * 107, 428, i == 0 ? 145 : 107, 27);
        }
        Place(autostart, 25, 469, 550, 27);
        autostart.Checked = true;
        autostart.Enabled = !portable && !updating;
        browse.Enabled = !updating;
        Place(help, 25, 516, 195, 32);
        Place(install, 421, 512, 188, 36);
        if (updating)
        {
            Place(open, 243, 516, 155, 32);
            open.Click += delegate {
                try
                {
                    var host = Path.Combine(runtimeDirectory, "scripts", "LVA-Tray.exe");
                    if (File.Exists(host)) Process.Start(new ProcessStartInfo(host) { UseShellExecute = false, CreateNoWindow = true });
                    else StartShell(Path.Combine(runtimeDirectory, "scripts", "Personal-Proxy.ps1"), "-STA", "");
                    Close();
                }
                catch (Exception ex) { MessageBox.Show(this, ex.Message, Text); }
            };
        }
        install.FlatStyle = FlatStyle.Flat;
        install.BackColor = Color.FromArgb(18, 74, 105);
        install.ForeColor = Color.White;
        language.SelectedIndexChanged += delegate { Localize(); };
        language.SelectedIndexChanged += delegate {
            profileHints.SetToolTip(profiles[4], T("Routes Telegram Web. Connect the desktop app from the tray after installation.",
                "Маршрут Telegram Web. Настольное приложение подключается отдельно из трея."));
        };
        FormClosed += delegate { profileHints.Dispose(); };
        mode.SelectedIndexChanged += delegate { UpdateMode(); };
        import.Click += delegate {
            using (var dialog = new OpenFileDialog { Filter = "LVA profile (*.json)|*.json" })
            {
                if (dialog.ShowDialog(this) != DialogResult.OK) return;
                try
                {
                    var profile = ConnectionProfile.Read(dialog.FileName);
                    server.Text = profile.Server;
                    port.Text = profile.Port.ToString();
                    login.Text = profile.User;
                    hostKey.Text = profile.HostKey;
                }
                catch { MessageBox.Show(this, T("The profile is invalid. Ask the server administrator for an LVA v1 profile.", "Файл профиля повреждён. Попросите администратора передать профиль LVA формата v1."), Text); }
            }
        };
        generate.Click += GeneratePreparedKey;
        browse.Click += delegate {
            using (var dialog = new OpenFileDialog())
                if (dialog.ShowDialog(this) == DialogResult.OK) identity.Text = dialog.FileName;
        };
        help.Click += delegate {
            MessageBox.Show(this, T(
                "Open your VPS provider's console or ask the administrator for the server address, SSH username and Ed25519 fingerprint. Choose password login if the administrator permits it. The wizard can create the device key for you.",
                "Откройте консоль хостинга или попросите администратора сообщить адрес VPS, логин SSH и отпечаток Ed25519. Если администратор разрешил вход по паролю, мастер сам создаст ключ для этого ПК."), Text);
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
            : T("Step 1. Install the tray. Enable routing separately after setup.", "Шаг 1. Установите приложение. Маршрутизация включается отдельно после установки.");
        labels[0].Text = T("Server IPv4 or hostname", "IP или домен сервера");
        labels[1].Text = T("SSH port", "Порт SSH");
        labels[2].Text = T("SSH username", "Имя пользователя SSH");
        labels[3].Text = T("Ed25519 key or fingerprint", "Ключ / отпечаток Ed25519");
        modeLabel.Text = T("Connection method", "Способ подключения");
        int selected = Math.Max(0, mode.SelectedIndex);
        mode.Items.Clear();
        mode.Items.AddRange(new[] { T("Password and device key", "Пароль и ключ этого ПК"),
            T("Existing SSH key", "Существующий SSH-ключ"), T("Prepared server profile", "Подготовленный сервер") });
        mode.SelectedIndex = selected;
        mode.Enabled = !updating;
        autostart.Text = T("Start after Windows sign-in", "Запускать при входе в Windows");
        browse.Text = T("Browse", "Выбрать");
        help.Text = T("I need a server", "У меня ещё нет сервера");
        install.Text = updating ? T("Update", "Обновить") : T("Verify and install", "Проверить и установить");
        open.Text = T("Open tray", "Открыть трей");
        import.Text = T("Load profile", "Загрузить");
        generate.Text = T("Create key", "Создать ключ");
        UpdateMode();
    }

    void UpdateMode()
    {
        if (mode.SelectedIndex < 0) return;
        bool enroll = !updating && mode.SelectedIndex == 0;
        bool prepared = !updating && mode.SelectedIndex == 2;
        password.Visible = enroll;
        if (!enroll) password.Clear();
        identity.Visible = browse.Visible = !enroll;
        import.Visible = generate.Visible = prepared;
        labels[4].Text = enroll ? T("SSH password", "Пароль SSH") : T("Client private key file", "Файл закрытого ключа клиента");
        hint.Text = updating ? "" : enroll
            ? T("Get the host fingerprint from the VPS console. With your consent, the wizard adds a public key to your SSH account.",
                "Возьмите отпечаток хоста из консоли VPS. С вашего согласия мастер добавит публичный ключ в вашу учётную запись SSH.")
            : prepared
                ? T("Load the administrator's file. Use your enrolled key, or create one and give the administrator only the public key.",
                    "Загрузите файл администратора. Выберите зарегистрированный ключ или создайте новый и передайте только его публичную часть.")
                : T("Choose an existing private key without a passphrase. The wizard will check the host, key login and TCP forwarding.",
                    "Выберите закрытый ключ без парольной фразы. Мастер проверит сервер, вход по ключу и перенаправление TCP.");
    }

    static string Quote(string value)
    {
        if (value.IndexOfAny(new[] { '"', '\r', '\n' }) >= 0 || value.EndsWith("\\"))
            throw new ArgumentException("Invalid argument");
        return "\"" + value + "\"";
    }

    Process StartShell(string script, string options, string arguments, bool capture = false)
    {
        var shellHome = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0");
        var start = new ProcessStartInfo(Path.Combine(shellHome, "powershell.exe"),
            "-NoProfile -ExecutionPolicy RemoteSigned " + options + " -File " + Quote(script) + " " + arguments);
        start.UseShellExecute = false;
        start.CreateNoWindow = true;
        start.RedirectStandardOutput = capture;
        start.RedirectStandardError = capture;
        if (capture)
        {
            start.StandardOutputEncoding = Encoding.UTF8;
            start.StandardErrorEncoding = Encoding.UTF8;
        }
        start.EnvironmentVariables["PSModulePath"] = Path.Combine(shellHome, "Modules");
        start.EnvironmentVariables.Remove("LVA_PORTABLE_HOME");
        if (portable) start.EnvironmentVariables["LVA_PORTABLE_HOME"] = runtimeDirectory;
        return Process.Start(start);
    }

    async void GeneratePreparedKey(object sender, EventArgs args)
    {
        string directory = Path.Combine(Path.GetTempPath(), "lva-key-" + Guid.NewGuid().ToString("N"));
        generate.Enabled = install.Enabled = false;
        try
        {
            string path = SshSetup.ProtectedIdentity();
            await System.Threading.Tasks.Task.Run(() => {
                Directory.CreateDirectory(directory);
                using (var payload = Assembly.GetExecutingAssembly().GetManifestResourceStream("Payload"))
                using (var zip = new ZipArchive(payload, ZipArchiveMode.Read)) SshSetup.ExtractHelper(zip, directory);
                var reply = SshSetup.Run(Path.Combine(directory, "lva-ssh-setup.exe"),
                    new Dictionary<string, object> { { "Mode", "generate" }, { "Identity", path } });
                if (reply.status != "ok") throw new SshSetup.Failure(reply.status);
            });
            identity.Text = path;
            Clipboard.SetText(File.ReadAllText(path + ".pub").Trim());
            MessageBox.Show(this, T("The public key was copied. Send it to the administrator and retry after enrollment. The private key stayed on this PC.",
                "Публичный ключ скопирован. Передайте его администратору и продолжите после регистрации. Закрытый ключ остался на этом ПК."), Text);
        }
        catch (Exception ex) { MessageBox.Show(this, ex is SshSetup.Failure ? SshMessage(ex.Message) : ex.Message, Text); }
        finally
        {
            generate.Enabled = install.Enabled = true;
            if (Directory.Exists(directory)) Directory.Delete(directory, true);
        }
    }

    string SshMessage(string status)
    {
        switch (status)
        {
            case "host_key": return T("The Ed25519 host key did not match. Confirm the fingerprint with the administrator.",
                "Ключ Ed25519 сервера не совпал. Сверьте отпечаток с администратором.");
            case "auth": return T("SSH rejected the supplied credentials. Check the user and chosen sign-in method.",
                "Сервер отклонил учётные данные SSH. Проверьте логин и способ входа.");
            case "forwarding": return T("SSH login worked, but the server could not forward TCP to example.com:443.",
                "Вход SSH прошёл, но сервер не открыл TCP-перенаправление к example.com:443.");
            case "registration": return T("Could not confirm enrollment in ~/.ssh/authorized_keys. Ask the administrator to check the file before retrying.",
                "Не удалось подтвердить добавление ключа в ~/.ssh/authorized_keys. Попросите администратора проверить файл перед повтором.");
            case "identity": return T("The local key is unreadable, invalid or encrypted with a passphrase.",
                "Локальный ключ недоступен, повреждён или защищён парольной фразой.");
            case "network": return T("SSH did not complete. Check the server address, port and network.",
                "Подключение SSH не завершилось. Проверьте адрес, порт и сетевой доступ к серверу.");
            default: return T("Check the SSH setup details and try again.", "Проверьте параметры мастера SSH и повторите.");
        }
    }

    async void Install(object sender, EventArgs args)
    {
        int sshPort = 22;
        bool enroll = !updating && mode.SelectedIndex == 0;
        var trust = hostKey.Text.Trim();
        if (!updating && (!int.TryParse(port.Text, out sshPort) || sshPort < 1 || sshPort > 65535 ||
            !(trust.StartsWith("ssh-ed25519 ", StringComparison.Ordinal) || trust.StartsWith("SHA256:", StringComparison.Ordinal)) ||
            (enroll ? password.TextLength == 0 : !File.Exists(identity.Text))))
        {
            MessageBox.Show(this, T("Check the port and both SSH keys.", "Проверьте порт и оба ключа SSH."), Text);
            return;
        }
        string directory = Path.Combine(Path.GetTempPath(), "lva-setup-" + Guid.NewGuid().ToString("N"));
        string keyPath = null;
        Dictionary<string, object> request = null;
        install.Enabled = false;
        try
        {
            if (!updating)
            {
                foreach (var listener in IPGlobalProperties.GetIPGlobalProperties().GetActiveTcpListeners())
                    if (listener.Port == 29881 || listener.Port == 29885)
                        throw new InvalidOperationException(T("A local LVA port is already in use.", "Один из локальных портов LVA уже занят."));
                string fingerprint = trust;
                if (trust.StartsWith("ssh-ed25519 ", StringComparison.Ordinal))
                {
                    var parts = trust.Split(new[] { ' ', '\t' }, StringSplitOptions.RemoveEmptyEntries);
                    var raw = Convert.FromBase64String(parts[1]);
                    using (var hash = SHA256.Create()) fingerprint = "SHA256:" + Convert.ToBase64String(hash.ComputeHash(raw)).TrimEnd('=');
                }
                if (MessageBox.Show(this, T("Compare this fingerprint with the trusted server console.", "Сверьте отпечаток с доверенной консолью сервера.") +
                    "\n\n" + fingerprint, Text, MessageBoxButtons.OKCancel, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) != DialogResult.OK) return;
                if (enroll && MessageBox.Show(this, T(
                    "Allow LVA to authenticate once and append one device public key to ~/.ssh/authorized_keys for this server account? The key can use TCP forwarding. The server SSH policy remains in effect.",
                    "Разрешаете LVA один раз войти по паролю и добавить публичный ключ этого устройства в ~/.ssh/authorized_keys указанной учётной записи? Ключ разрешает TCP-перенаправление в пределах политики сервера."),
                    Text, MessageBoxButtons.YesNo, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
            }
            if (MessageBox.Show(this, T(
                "The bundled Windows Python includes Microsoft Distributable Code. Keep its notices, use it only on Microsoft platforms, and do not imply Microsoft endorsement or distribute it in unlawful, deceptive or malicious programs. Pass these protections on if you redistribute the Microsoft code. Full terms are in runtime/LICENSE.txt and apply only to that code. Do you agree?",
                "Комплект Python для Windows включает распространяемый код Microsoft. Сохраняйте его уведомления, используйте его только на платформах Microsoft и не заявляйте об одобрении Microsoft. Не распространяйте его в незаконных, вводящих в заблуждение или вредоносных программах. При передаче этого кода сохраните те же условия. Полный текст в runtime/LICENSE.txt. Он относится только к коду Microsoft. Вы согласны?"),
                Text, MessageBoxButtons.YesNo, MessageBoxIcon.Information, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
            var selected = new System.Collections.Generic.List<string>();
            for (int i = 0; i < profiles.Length; i++) if (profiles[i].Checked) selected.Add(profileNames[i]);
            string endpoint = server.Text.Trim(), user = login.Text.Trim();
            string routing = (selected.Count == 0 ? "" : " -Profiles " + Quote(string.Join(",", selected))) +
                (selected.Count == 0 ? " -EmptyProfiles" : "") + (autostart.Checked ? "" : " -NoAutostart");
            if (!updating)
            {
                keyPath = enroll ? SshSetup.ProtectedIdentity() : Path.GetFullPath(identity.Text);
                request = new Dictionary<string, object> {
                    { "Mode", enroll ? "enroll" : "verify" }, { "Server", endpoint }, { "Port", sshPort },
                    { "User", user }, { "Trust", trust }, { "Identity", keyPath }, { "Approved", enroll }
                };
                if (enroll) request["Password"] = password.Text;
                password.Clear();
            }
            await System.Threading.Tasks.Task.Run(() => {
                Directory.CreateDirectory(directory);
                using (var payload = Assembly.GetExecutingAssembly().GetManifestResourceStream("Payload"))
                using (var zip = new ZipArchive(payload, ZipArchiveMode.Read))
                    zip.ExtractToDirectory(directory);
                string command = "-Update";
                if (request != null)
                {
                    var reply = SshSetup.Run(Path.Combine(directory, "setup-tools", "lva-ssh-setup.exe"), request);
                    if (reply.status != "ok") throw new SshSetup.Failure(reply.status);
                    command = "-Server " + Quote(endpoint) + " -Port " + sshPort +
                        " -SshUser " + Quote(user) + " -HostKey " + Quote(reply.hostKey) +
                        " -IdentityFile " + Quote(keyPath) + routing;
                }
                using (var process = StartShell(Path.Combine(directory, "INSTALL.ps1"), "", command, true))
                {
                    var error = process.StandardError.ReadToEndAsync();
                    var output = process.StandardOutput.ReadToEndAsync();
                    process.WaitForExit();
                    output.GetAwaiter().GetResult();
                    if (process.ExitCode != 0) throw new InvalidOperationException(error.Result);
                }
            });
            MessageBox.Show(this, T(
                "Step 2. Open Diagnostics → Windows proxy and Codex in the tray to check which proxy is active. When ready, choose Enable proxy. Setup has left your Windows route as it was.",
                "Шаг 2. Проверьте текущий маршрут в меню «Диагностика → Прокси Windows и Codex». Когда будете готовы, выберите «Включить прокси». Установка сохранила прежний маршрут Windows."), Text);
        }
        catch (Exception ex)
        {
            string detail = "";
            if (enroll && keyPath != null && File.Exists(keyPath))
            {
                mode.SelectedIndex = 1;
                identity.Text = keyPath;
                detail = "\n\n" + T("The generated key was kept. When enrollment is confirmed, retry using Existing SSH key.",
                    "Созданный ключ сохранён. Если его регистрация подтверждена, повторите вход через «Существующий SSH-ключ».");
            }
            var message = ex is SshSetup.Failure ? SshMessage(ex.Message) : ex.Message;
            MessageBox.Show(this, T("Installation stopped.", "Установка остановлена.") + "\n" + message + detail, Text);
        }
        finally
        {
            if (request != null) request.Remove("Password");
            password.Clear();
            install.Enabled = true;
            if (Directory.Exists(directory)) Directory.Delete(directory, true);
        }
    }
}
