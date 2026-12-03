# Architecture

Windows browser or client → system PAC or app-scoped config → mixed loopback listener → sing-box SSH → user-managed VPS → HTTPS destination. TLS remains between the app and its destination. A loopback Python helper serves PAC only. Its rules default unmatched domains to DIRECT. The tray restarts the local transport on failure and periodically verifies HTTPS and TLS.

The beta uses ports 29881 and 29885 and checks both before a clean installation. Existing proxy settings can prevent activation. No driver, forwarding daemon or new server service is installed.

```text
Telegram Web → Windows PAC → HTTP CONNECT ┐
                                          ├→ sing-box 127.0.0.1:29881 → existing SSH → Telegram TCP
Telegram Desktop / Store / Portable → SOCKS5┘
```

Telegram confirms the desktop SOCKS5 selection in its own UI. The tray switch changes the Telegram Web PAC route. The SSH outbound carries TCP, including the TLS-protected WebSocket connection, and has no UDP path.
