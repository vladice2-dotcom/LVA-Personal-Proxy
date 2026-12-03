# Operations

The identity and server key should come from the owner. For scripted installation use `INSTALL.ps1 -Server vps.example.org -SshUser client -HostKey 'ssh-ed25519 …' -IdentityFile PATH`. Use the GUI to avoid placing connection details in shell history. Use the same values for repair.

Use the tray recovery option to restore the prior Windows proxy and the managed Claude settings. Keep the initial recovery snapshot outside public artifacts. For Codex versions that support it, configure the official system-proxy feature in accordance with that version and verify the app-server route.

Run `UNINSTALL.ps1` from the extracted portable ZIP for removal of autostart and the active registration. Local config and logs remain for recovery and can be removed separately after review. Preserve keys you use for other clients.

Beta updates are manual. Inspect the release in the trusted repository and verify both asset hashes and origin before replacing anything. Keep the prior verified installer/configuration for rollback. There is no automatic updater or independent release signing in this build.
