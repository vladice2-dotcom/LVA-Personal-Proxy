# Compatibility and acceptance

| Surface | Evidence |
|---|---|
| Win10 x64 | Verified unpacked EXE payload, offline staged install and update, both WinForms launchers, tray smoke, WinHTTP PAC and bundled process diagnostics on build 19044 with Python, pip and Git absent from process PATH. Host Windows already had development tools installed |
| Win11 x64 | Targeted, clean VM acceptance pending |
| Codex Desktop | Earlier build served real replies. Product app-server and feature flag setup require a new check |
| Claude Code | Earlier standalone and bundled VS Code CLI reached the loopback proxy with an isolated request. Desktop authorization and agents are pending |
| YouTube | Earlier short 1080p worked. Seeking, 4K and stability remain open |
| Antigravity | Prior network reached sign-in. Account availability prevented a full check |
| Karing and zapret | No driver added. Simultaneous operation with the new product is unverified |
| SSH setup wizard | Windows smoke exercises all three mode layouts, bundled key generation and prepared profile import. The OpenSSH integration job validates password enrollment, existing and prepared keys, consent, pin rejection, wrong password and preservation of the prior server configuration. |

The migration test uses the published v0.1.0-beta ZIP and confirms the server/key config, route selection, installation marker and local log retain their original SHA-256. It stages both versions in a temporary directory, with no scheduled task or proxy registry changes.

Pending on clean Windows 10/11 and a disposable owner-approved VPS: interactive installation from a downloaded EXE, logon autostart, live update, recovery, connected uninstall and authenticated app flows. SSH integration runs on an isolated CI server. No production proxy should be used for destructive or region-sensitive acceptance.
