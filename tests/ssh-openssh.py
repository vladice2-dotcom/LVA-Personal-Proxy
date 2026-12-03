"""Exercise the setup helper against a dedicated loopback OpenSSH instance.

Run on an expendable Linux CI worker with sudo and OpenSSH installed.
"""

import base64
import hashlib
import json
from pathlib import Path
import secrets
import socket
import subprocess
import sys
import tempfile
import time


def command(*args, **kwargs):
    return subprocess.run(args, check=True, text=True, capture_output=True, **kwargs)


def test(helper):
    user = "lvaci" + secrets.token_hex(4)
    password = secrets.token_urlsafe(27)
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        root.chmod(0o755)
        home = root / "home"
        command("sudo", "useradd", "-m", "-d", str(home), "-s", "/bin/sh", user)
        daemon = None
        try:
            command("sudo", "chpasswd", input=f"{user}:{password}\n")
            host = root / "host"
            command("ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", str(host))
            trusted = " ".join(host.with_suffix(".pub").read_text().split()[:2])
            pin = "SHA256:" + base64.b64encode(hashlib.sha256(base64.b64decode(trusted.split()[1])).digest()).decode().rstrip("=")
            wrong = "SHA256:" + base64.b64encode(bytes(32)).decode().rstrip("=")
            with socket.socket() as reserve:
                reserve.bind(("127.0.0.1", 0))
                port = reserve.getsockname()[1]
            config = root / "sshd.conf"
            config.write_text(f"""Port {port}
ListenAddress 127.0.0.1
HostKey {host}
PidFile {root / 'sshd.pid'}
AuthorizedKeysFile .ssh/authorized_keys
StrictModes yes
PasswordAuthentication yes
KbdInteractiveAuthentication no
PubkeyAuthentication yes
PermitRootLogin no
AllowUsers {user}
AllowTcpForwarding local
PermitOpen example.com:443
UsePAM no
""")
            before_config = config.read_bytes()
            command("sudo", "install", "-d", "-m", "755", "/run/sshd")
            daemon = subprocess.Popen(
                ["sudo", "/usr/sbin/sshd", "-D", "-e", "-f", str(config)],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            )
            for attempt in range(50):
                try:
                    with socket.create_connection(("127.0.0.1", port), timeout=.2):
                        break
                except OSError:
                    if daemon.poll() is not None or attempt == 49:
                        raise RuntimeError("Loopback OpenSSH did not start")
                    time.sleep(.1)

            old_key = root / "old-key"
            command("ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", str(old_key))
            auth = home / ".ssh/authorized_keys"
            command("sudo", "-u", user, "mkdir", "-m", "700", str(auth.parent))
            command("sudo", "install", "-m", "600", "-o", user, str(old_key.with_suffix(".pub")), str(auth))
            original = command("sudo", "cat", str(auth)).stdout
            key = root / "new-device"
            common = {"Server": "127.0.0.1", "Port": port, "User": user, "Trust": pin, "Identity": str(key)}

            def invoke(**kwargs):
                reply = command(helper, input=json.dumps(common | kwargs)).stdout
                assert password not in reply
                return json.loads(reply)

            assert invoke(Mode="enroll", Approved=False, Password=password)["status"] == "consent"
            assert invoke(Mode="enroll", Approved=True, Password=password, Trust=wrong)["status"] == "host_key"
            assert invoke(Mode="enroll", Approved=True, Password="wrong-" + password)["status"] == "auth"
            assert not key.exists() and command("sudo", "cat", str(auth)).stdout == original
            assert invoke(Mode="verify", Identity=str(old_key), Trust=trusted)["status"] == "ok"
            enrolled = invoke(Mode="enroll", Approved=True, Password=password)
            assert enrolled == {"status": "ok", "hostKey": trusted}, enrolled
            assert invoke(Mode="verify", Trust=trusted)["status"] == "ok"
            managed = command("sudo", "cat", str(auth)).stdout
            assert managed.startswith(original)
            added = [line for line in managed[len(original):].splitlines() if line]
            assert len(added) == 1 and added[0].startswith('restrict,port-forwarding,command="/bin/false" ssh-ed25519 ')
            assert key.with_suffix(".pub").read_text().strip() in added[0]
            assert command("sudo", "stat", "-c", "%a", str(auth)).stdout.strip() == "600"
            assert config.read_bytes() == before_config
            prepared = root / "prepared-device"
            piped = "\ufeff" + json.dumps({"Mode": "generate", "Identity": str(prepared)})
            assert json.loads(command(helper, input=piped).stdout)["status"] == "ok"
            assert invoke(Mode="verify", Identity=str(prepared))["status"] == "auth"
            profile_key = '\nrestrict,port-forwarding,command="/bin/false" ' + prepared.with_suffix(".pub").read_text()
            command("sudo", "-u", user, "tee", "-a", str(auth), input=profile_key)
            assert invoke(Mode="verify", Identity=str(prepared))["status"] == "ok"
            for file in (config, key, prepared):
                assert password.encode() not in file.read_bytes()
            print("PASS: OpenSSH enrollment, existing and prepared keys, wrong pin/password, consent and preserved sshd policy")
        finally:
            if daemon is not None and daemon.poll() is None:
                pid = root / "sshd.pid"
                if pid.exists():
                    command("sudo", "kill", "-TERM", pid.read_text().strip())
                daemon.wait(timeout=10)
            command("sudo", "userdel", "-r", user)


if __name__ == "__main__":
    test(sys.argv[1])
