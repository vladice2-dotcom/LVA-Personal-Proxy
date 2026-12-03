# Prepare your VPS

Use a server you administer. Ask the owner for the live Ed25519 host key from a trusted server console, normally from the public file `/etc/ssh/ssh_host_ed25519_key.pub`. Have the owner run `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub` to obtain the independent fingerprint. Enter the full key and compare fingerprints in Setup.

Use a separate account with client-key authentication and local TCP forwarding. Enroll an individual device public key through your provider console or authorized SSH administrator. Keep the private key local. Use an account with no administrative role and enforce egress limits appropriate for a proxy, including blocking access to management, metadata, loopback and private networks. Review the server's effective SSH and firewall configuration with its administrator.

The beta setup accepts a pre-enrolled client key. Password login, automatic server changes and automatic key enrollment are outside this build.
