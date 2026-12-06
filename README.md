# LVA Personal Proxy

[Русская версия](README.ru.md)

Selective routing on Windows through your own SSH server. A single sing-box process exposes HTTP CONNECT and SOCKS5 on loopback. Windows PAC selects destinations for apps that honor it. Claude Code uses its documented environment settings.

Telegram Web has a dedicated PAC switch. Telegram Desktop, Microsoft Store and Portable can use native SOCKS5. The tray opens Telegram’s confirmation link if Windows has a Telegram handler. For manual setup or rollback, see the [Telegram guide](docs/TELEGRAM.md). UDP and calls through SSH are outside the verified feature set.

![LVA Personal Proxy setup with empty connection fields](docs/setup.png)

## Install

1. Prepare an SSH server and get its Ed25519 key or fingerprint from a trusted console. The wizard can enroll a device key with password sign-in, use an existing key or load an administrator's server profile. See [server setup](docs/VPS.md).
2. On Windows 10 or 11 x64, download the setup and verify its SHA-256 against the [release manifest](https://github.com/vladice2-dotcom/LVA-Personal-Proxy/releases). The setup includes the Python runtime, psutil and sing-box. It installs offline and needs no Python, pip, Git, Codex or PATH changes.
3. Keep Windows security protections enabled. Run the setup, enter the connection details, and independently compare the displayed fingerprint.
4. Open **Diagnostics → Windows proxy and Codex** in the tray before enabling routing. With Karing, release its **System proxy** manually while keeping the main connection running. Prepare Codex separately if it has stale proxy variables, then relaunch Codex yourself. Check the HTTPS indicator and verify sockets during a real request. [Switching and rollback](docs/OPERATIONS.md)

The setup is unsigned. To run the portable edition, extract the ZIP and open **LVA-Personal-Proxy-Portable-x64.exe**. It stores its data in `LVA-Data` next to the executable and has no logon task. To update to v0.4.1-beta, turn off LVA routing, exit its tray and choose **Update**. The update retains the existing SSH key path, routes and user settings. [Compatibility and tests](docs/TESTING.md)

## Install with Codex

> Install LVA Personal Proxy from https://github.com/vladice2-dotcom/LVA-Personal-Proxy. Read AGENTS.md first. Verify the release and the local prerequisites, then open the setup. Let me enter connection details locally and compare the host fingerprint. Preserve the active proxy and current sessions. Report the tests you actually perform.

## Sign-in and recovery in v0.4.2-beta

The Start menu and logon task use the windowless LVA-Tray.exe host. It records startup in tray-startup.log and retries the tray up to three times, five seconds apart, after an abnormal exit. A normal exit ends supervision. The tray displays an external Windows proxy and leaves switching to the user. An eligible customized user task requires confirmation before migration and is backed up along with its shortcut. Interactive Windows 11 reboot acceptance remains pending.
