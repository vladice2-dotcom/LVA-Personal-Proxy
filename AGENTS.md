# Agent instructions

- Read README, SECURITY and docs before installation. Work on a clean checkout and keep any working proxy active until the user can safely switch.
- Launch the local setup for server details. Never request SSH passwords, private keys, browser cookies, recovery files or tokens in chat.
- The server owner must provide the host key through a trusted channel. Never accept a newly observed network key automatically or change server forwarding rules without permission.
- Verify SHA-256, loopback listeners and the TLS probe. Check application's actual socket route and distinguish it from connectivity of the transport.
- Run Build.ps1, tests/verify.ps1 and tests/standalone.ps1 with the SHA-256-verified previous release ZIP. Inspect ZIP entries, executable resources and the outgoing Git changes before upload. Keep installed dependencies and live user data outside Git.
- Update CHANGELOG and docs/TESTING. Do not mark untested platforms or authenticated app flows as supported in practice.
