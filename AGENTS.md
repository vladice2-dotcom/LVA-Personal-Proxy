# Agent instructions

- Read README, SECURITY and docs before installation. Work on a clean checkout and keep any working proxy active until the user can safely switch.
- Launch the local setup for server details. Never request SSH passwords, private keys, browser cookies, recovery files or tokens in chat.
- The server owner must provide the host key through a trusted channel. Never accept a newly observed network key automatically or change server forwarding rules without permission.
- Verify SHA-256, loopback listeners and the TLS probe. Check application's actual socket route and distinguish it from connectivity of the transport.
- Run tests/verify.ps1 and smoke-test the built installer with --smoke. Inspect ZIP entries, executable resources and all Git objects before upload. Delete nothing on the active installation.
- Update CHANGELOG and docs/TESTING. Do not mark untested platforms or authenticated app flows as supported in practice.
