# LVA Personal Proxy v0.1.0-beta

This private draft contains the first separate Windows build. The unsigned installer opens a bilingual setup, accepts a pre-enrolled SSH key, displays the server fingerprint and installs the per-user tray. The portable ZIP uses the same scripts. Both assets have SHA-256 entries.

The transport and PAC reuse the validated Personal Proxy 2.0 design. Local configuration validation, PAC resolution, tray construction and the setup smoke check passed. The operating system's defense and TLS verification remain enabled.

Production rollout is pending. See [the test matrix](TESTING.md). Manual update and recovery are documented. Password enrollment, server switching in the UI, arbitrary domain profiles, dynamic port assignment and automated verified releases remain open.
