# LVA Personal Proxy v0.3.0-beta

The unsigned Win10/11 x64 setup includes a connection wizard with password-based enrollment, existing-key login and prepared-server profile import. No local SSH client, Python or command-line tools need to be installed separately. A verified Ed25519 host public key or SHA-256 fingerprint is required.

The password flow asks for separate consent before adding one restricted public key to the remote SSH account, then reconnects by key. The login password is never persisted. Password enrollment requires an SSH server that already permits password authentication and a POSIX account with a writable standard authorized_keys file. Existing security policies remain effective.

The working sing-box and PAC architecture are retained. [Connection guide](https://github.com/vladice2-dotcom/LVA-Personal-Proxy/blob/v0.3.0-beta/docs/VPS.md) · [Test matrix](https://github.com/vladice2-dotcom/LVA-Personal-Proxy/blob/v0.3.0-beta/docs/TESTING.md) · [Third-party notices and corresponding source](https://github.com/vladice2-dotcom/LVA-Personal-Proxy/blob/v0.3.0-beta/THIRD_PARTY_NOTICES.md)
