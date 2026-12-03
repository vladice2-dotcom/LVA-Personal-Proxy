# LVA Personal Proxy

[Русская версия](README.ru.md)

Selective routing on Windows through your own SSH server. A single sing-box process exposes HTTP CONNECT and SOCKS5 on loopback. Windows PAC selects destinations for apps that honor it. Claude Code uses its documented environment settings.

Telegram Web has a dedicated PAC switch. Telegram Desktop, Microsoft Store and Portable can use native SOCKS5. The tray opens Telegram’s confirmation link if Windows has a Telegram handler. For manual setup or rollback, see the [Telegram guide](docs/TELEGRAM.md). UDP and calls through SSH are outside the verified feature set.

![LVA Personal Proxy setup with empty connection fields](docs/setup.png)

## Install

1. Prepare an SSH server and get its Ed25519 key or fingerprint from a trusted console. The wizard can enroll a device key with password sign-in, use an existing key or load an administrator's server profile. See [server setup](docs/VPS.md).
2. On Windows 10 or 11 x64, download the setup and verify its SHA-256 against the [release manifest](https://github.com/vladice2-dotcom/LVA-Personal-Proxy/releases). The setup includes the Python runtime, psutil and sing-box. It installs offline and needs no Python, pip, Git, Codex or PATH changes.
3. Keep Windows security protections enabled. Run the setup, enter the connection details, and independently compare the displayed fingerprint.
4. Save your work and resolve any active Windows proxy before enabling routing in the tray. Check the tray HTTPS indicator and the actual application's connection.

The setup is unsigned. To run the portable edition, extract the ZIP and open **LVA-Personal-Proxy-Portable-x64.exe**. It stores its data in `LVA-Data` next to the executable and has no logon task. For a v0.1.0-beta update, turn off LVA routing, exit its tray and use **Update** in the new setup. See [operations and recovery](docs/OPERATIONS.md) and [compatibility](docs/TESTING.md).

## Install with Codex

> Install LVA Personal Proxy from https://github.com/vladice2-dotcom/LVA-Personal-Proxy. Read AGENTS.md first. Verify the release and the local prerequisites, then open the setup. Let me enter connection details locally and compare the host fingerprint. Preserve the active proxy and current sessions. Report the tests you actually perform.
