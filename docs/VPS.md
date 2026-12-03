# Prepare your VPS

Use a server you administer. Ask the owner for the Ed25519 host public key or its SHA-256 fingerprint from a trusted server console. The public file is normally `/etc/ssh/ssh_host_ed25519_key.pub`. The console command `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub` prints the fingerprint. Compare it with the one displayed in Setup. An unverified address or a key displayed by the network itself is insufficient.

Use a dedicated non-administrative SSH account. It needs public-key authentication and local TCP forwarding. Enforce server-side egress constraints for the proxy, including blocking access to management, metadata, loopback and private networks. Review the server's effective SSH and firewall rules with its administrator.

## Three setup methods

| Method | What to provide |
|---|---|
| Password and device key | VPS address, SSH username, verified host key or fingerprint, and an account password. When you confirm, the wizard connects, checks TCP forwarding and adds one device public key to the account's `~/.ssh/authorized_keys`. It then reconnects using the new key and checks forwarding again. Use this method only if the server administrator already permits password authentication and the account can run a POSIX shell and write that file. |
| Existing SSH key | Address, SSH username, verified host key or fingerprint, and an enrolled private key without a passphrase. The wizard uses the file at its existing path and checks key login and TCP forwarding. |
| Prepared server | Load the administrator's [public JSON profile](server-profile.example.json). Choose your enrolled key, or click **Create key**, send the copied public key to the administrator and continue after enrollment. Verify the profile's public key or fingerprint through an independent trusted channel. |

The check opens a TCP channel to `example.com:443` without sending HTTP requests. It does not change `sshd_config`, account passwords, server access policy or firewall rules. Newly registered keys carry `restrict,port-forwarding,command="/bin/false"`. Server-wide forwarding restrictions still apply. The private key is stored under the Windows user's Local AppData, in a folder restricted by NTFS ACL. In portable mode keys created by the wizard stay on the original PC. The SSH password is passed in memory and is never saved or included in command-line arguments.

If you see a key-registration error, ask the administrator to confirm whether the public key was added before retrying. The generated private key is retained when a remote write may already have occurred. To revoke access, have the administrator remove that specific public-key line.
