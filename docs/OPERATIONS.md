# Operations

Enter connection details in the setup using one of the [VPS connection methods](VPS.md). The deployment script is embedded in the EXE, together with the app-local runtime and transport.

Use the tray recovery option to restore the prior Windows proxy and the managed Claude settings. Keep the initial recovery snapshot outside public artifacts. For Codex versions that support it, configure the official system-proxy feature in accordance with that version and verify the app-server route.

In portable mode, use **Exit** in the tray before moving or removing the executable and its `LVA-Data` directory. This restores the saved Windows settings. In the installed edition, use the tray recovery action first. The source checkout includes `UNINSTALL.ps1` for removing autostart and the active registration. Local config and logs remain for recovery. Preserve keys you use for other clients.

Beta updates are manual. Turn off LVA routing and exit the old tray. Keep the prior verified installer and a local config backup. Start the new setup and select **Update**. The update preserves server, key path, routes and autostart choices. Installed and portable copies share the same loopback ports and should run separately. There is no automatic updater or independent release signing in this build.
