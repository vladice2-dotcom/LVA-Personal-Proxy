# Operations

Enter connection details in the setup using one of the [VPS connection methods](VPS.md). The deployment script is embedded in the EXE, together with the app-local runtime and transport.

## Switch from an existing proxy

1. Install LVA while the current connection is up. Setup adds the tray and optionally its logon task. In **Диагностика → Прокси Windows и Codex**, inspect current Windows proxy ownership, user and system variables and live app sockets. The report shows local port numbers and keeps proxy URLs and credentials private.
2. With Karing, release only **Системный прокси** in Karing. Keep the main Karing connection running until you have a working fallback and are ready to test. Enable LVA in the tray and wait for the green HTTPS indicator. Opening neutral HTTPS confirms the tunnel. Use a PAC test for a site outside the selected rules to confirm it uses DIRECT.
3. If this version of Codex supports its system-proxy feature, use **Диагностика → Подготовить Codex к системному прокси**. With confirmation, LVA saves the original Codex configuration and changes the single feature flag. It removes only the user's exact Karing endpoint values for HTTP_PROXY, HTTPS_PROXY and ALL_PROXY. Other user endpoints and all machine variables remain as configured. Fully quit and reopen Codex yourself to refresh its inherited environment. Check app-server and Electron separately during a request. Verify workspace settings and a streamed reply within the service's supported regions.
4. If you need to revert, use **Восстановление соединения → Аварийный возврат прежних настроек** to restore Windows proxy and managed Claude settings. Use **Вернуть настройки Codex и переменные Karing** separately if you applied the Codex preparation. LVA keeps its backup and reports a conflict if an involved setting has changed. Re-enable Karing's **Системный прокси** yourself if you previously released it. The LVA snapshot captures Windows after that release. Keep recovery files local.

## Exit or remove

Use **Выход** and confirm the Windows proxy restore when LVA has an active routing snapshot. The installed tray can close while sing-box stays running. An unexpected tray exit leaves the current route intact so a restarted tray can verify and adopt the live listener. In portable mode, confirmed exit also stops the managed sing-box process. Review Telegram Desktop's native SOCKS5 selection first, since Windows proxy restoration leaves that preference in Telegram. The source checkout includes `UNINSTALL.ps1` for removing autostart and the active registration. Keep local settings and keys for recovery.

Beta updates are manual. Turn off LVA routing and exit the old tray. Keep the prior verified installer and a local config backup. Start the new setup and select **Update**. The update preserves server, key path, routes and autostart choices. Installed and portable copies share the same loopback ports and should run separately. There is no automatic updater or independent release signing in this build.
