# LVA Personal Proxy v0.4.1-beta

This beta fixes Windows PowerShell module discovery in the standalone wizard, displays Cyrillic child-process errors in UTF-8 and lets the tray recover an already running sing-box without interrupting the listener.

Windows proxy diagnostics distinguish system settings, user and system proxy variables, and live sockets. Codex migration and rollback require separate confirmation. Confirming tray Exit restores the saved Windows proxy settings when LVA routing is active.

The setup and Portable ZIP include sing-box, Python and psutil. Check their SHA-256 against the attached manifest. The test suite covers staged installation and upgrade from the published v0.4.0-beta, exact proxy migration and rollback, and listener recovery. Clean interactive Windows 11 installation and authenticated desktop app acceptance for this build are pending.

- [Installation](https://github.com/vladice2-dotcom/LVA-Personal-Proxy/blob/v0.4.1-beta/README.md)
- [Инструкция на русском](https://github.com/vladice2-dotcom/LVA-Personal-Proxy/blob/v0.4.1-beta/README.ru.md)
- [Switching and rollback](https://github.com/vladice2-dotcom/LVA-Personal-Proxy/blob/v0.4.1-beta/docs/OPERATIONS.md)
