# Security

The LVA runtime binds to loopback. Any local process able to access loopback can use the listener while it is active. The server verifies the client key. sing-box verifies the server against the supplied Ed25519 host key.

Keep the SSH key under a per-user Windows ACL. For firewall isolation and server limits, use a dedicated SSH account and restrict reachable destination networks on the server. Review proxy and route ownership before changing existing Windows settings.

Report vulnerabilities privately through GitHub if private reporting is enabled, or contact the repository owner privately. Include a version and a minimal reproduction with dummy values. Keep live logs, credentials and settings snapshots outside the repository.
