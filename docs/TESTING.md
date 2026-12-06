# Compatibility and acceptance

| Surface | Evidence |
|---|---|
| Win10 x64 | Verified unpacked EXE payload, offline staged install and update, both WinForms launchers, tray smoke, WinHTTP PAC and bundled process diagnostics on build 19044 with Python, pip and Git absent from process PATH. Host Windows already had development tools installed |
| Win11 x64 | An operator reported a working v0.4.0-beta installation after correcting the PowerShell environment, stale Karing settings and tray adoption. Clean interactive acceptance of v0.4.1-beta is pending. |
| Codex Desktop | On v0.4.0-beta, the operator observed workspace configuration loading and app-server using the local proxy after preparation and a full restart. New authenticated and long-running streaming acceptance is pending. |
| Claude Code | Earlier standalone and bundled VS Code CLI reached the loopback proxy with an isolated request. Desktop authorization and agents are pending |
| YouTube | Earlier short 1080p worked. Seeking, 4K and stability remain open |
| Antigravity | Prior network reached sign-in. Account availability prevented a full check |
| Karing and zapret | No driver added. Simultaneous operation with the new product is unverified |
| SSH setup wizard | Windows smoke exercises all three mode layouts, bundled key generation and prepared profile import. The OpenSSH integration job validates password enrollment, existing and prepared keys, consent, pin rejection, wrong password and preservation of the prior server configuration. |
| Telegram Web | Split PAC and suffix boundaries verified. Anonymous HTTP/TLS checks and two HTTP 101 WebSocket handshakes observed through the existing transport. |
| Telegram Desktop / Store / Portable | Telegram Desktop is present with the `tg:` handler on the working PC. SOCKS5 TCP to a Telegram DC and repeat connection passed. Store/Portable builds and login-dependent flows remain to be tested on a device with those clients. |
| Telegram UDP and calls | No UDP response through SSH in a SOCKS5 control probe. The SSH outbound is TCP-only. Voice and video calls remain unverified. |

The packaged setup regression invokes the wizard's actual Windows PowerShell launcher against the embedded payload with an altered parent module path and a restricted executable search path. It checks UTF-8 Cyrillic error text and stages a complete installation. The v0.1.0-beta and v0.4.0-beta upgrade checks use SHA-256-verified published assets and compare preserved configuration, routes, key bytes, recovery state and logs. Staging uses temporary directories and leaves live Windows proxy settings and tasks alone.

The Codex regression checks exact matching of old local proxy values, redaction, TOML edits, rollback and conflicts using temporary files and a simulated registry. The tray regression uses a real loopback sing-box listener and two independent controllers. It keeps a SOCKS session open while ownership is rechecked and rejects an unrelated listener. The exit confirmation test simulates the Windows proxy restore.

The v0.4.1-beta checks still pending include interactive clean Windows 11 installation, actual logon and tray recovery, live update, manual Karing handoff, real Windows proxy rollback, streamed replies and Telegram and YouTube app acceptance. SSH integration runs on an isolated CI server.

## v0.4.2-beta

The packaged host test checks the absence of a console in its PowerShell child, module discovery with a broken parent module path, restart after 0xC000013A and termination after a successful exit. The optional DesktopEntries run exercises a temporary Windows shortcut and an interactive scheduled task. These use a fixture child. The separate sing-box test covers listener adoption and a live SOCKS connection. Windows 11 reboot, driver-level console events, real account sessions, the exact customized home task, and a live rollback still require an owner's device.
