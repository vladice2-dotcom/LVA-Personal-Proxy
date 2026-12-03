# LVA Personal Proxy v0.2.0-beta

The unsigned Win10/11 x64 setup bundles CPython, psutil and sing-box. It runs offline and needs no user-installed runtimes or development tools. The portable ZIP contains an EXE and uses an adjacent data folder. The installer can upgrade the previous version with its existing server and routes.

The transport and PAC design are retained. The restricted-PATH test starts both launchers, stages a fresh installation and an upgrade, and runs the tray smoke check, WinHTTP PAC lookup and diagnostics from the bundled runtime. See the [test matrix](https://github.com/vladice2-dotcom/LVA-Personal-Proxy/blob/v0.2.0-beta/docs/TESTING.md) for what still requires clean Windows or a live server.

Manual update and recovery are documented. The [license notices](https://github.com/vladice2-dotcom/LVA-Personal-Proxy/blob/v0.2.0-beta/THIRD_PARTY_NOTICES.md) link to the corresponding sing-box source. Clean Windows VM and live upgrade acceptance remain open.
