# Changelog

## v0.4.2-beta

- Added a windowless logon and shortcut host with early logging and bounded tray restart.
- Made transport startup independent of the PowerShell hash cmdlet. Added per-profile PAC verification before activation and during health checks.
- Added user-task migration, external proxy status and exit handling, and aligned listener ownership checks during removal.
- Added packaged host, Windows entry point and prior release upgrade regression tests.

## v0.4.1-beta

- Fixed Windows PowerShell module discovery in Setup and UTF-8 output captured by the wizard.
- Added Windows proxy and Codex process diagnostics with redacted environment values. Added a separate, reversible Codex setup action for stale user-level Karing settings.
- Fixed tray recovery of an existing sing-box when Windows appends whitespace to its command line.
- Made tray exit restore the saved Windows proxy with confirmation when LVA routing is active.
- Added Windows regression checks for the packaged installer, migration, tray recovery and safe exit.

## v0.4.0-beta

- Added an opt-in Telegram Web route to the tray and setup.
- Added Telegram's native SOCKS5 confirmation link and desktop rollback instructions.
- Added split PAC tests for legacy settings, Telegram hosts and deceptive domain suffixes.

## v0.3.0-beta

- Added password-based SSH onboarding with explicit consent and automatic device key registration.
- Added existing-key verification and prepared server profile import with optional local key generation.
- Validate the Ed25519 host pin before authentication, then check key login and TCP forwarding before deployment.

## v0.2.0-beta

- Embedded Python, psutil and sing-box for a dependency-free user installation and portable launch.
- Added offline installation, upgrade with existing settings and a Start menu entry.
- Added a restricted-PATH installation test and a migration fixture built with the published v0.1.0-beta installer scripts.

## v0.1.0-beta

- Ported the sing-box SSH, PAC, tray and recovery flows into a separate per-user product.
- Added a bilingual Windows setup, pinned host keys, version-pinned sing-box retrieval and source/portable deployment.
- Added transport diagnostics and per-service switches, including the Claude Code user configuration.
- See the compatibility matrix for incomplete feature and platform checks.
