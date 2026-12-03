"""Own only the Claude Code environment entries added by Personal Proxy."""

import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile


PROXY = "http://127.0.0.1:29881"
PROXY_KEYS = ("HTTP_PROXY", "HTTPS_PROXY", "NO_PROXY")
PROVIDER_KEYS = (
    "ANTHROPIC_BASE_URL", "CLAUDE_CODE_USE_BEDROCK", "CLAUDE_CODE_USE_VERTEX",
    "CLAUDE_CODE_USE_FOUNDRY", "CLAUDE_CODE_PROVIDER_MANAGED_BY_HOST",
)
LOCAL_HOSTS = ("localhost", "127.0.0.1", "::1")


def unique_fields(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("Duplicate JSON key")
        result[key] = value
    return result


def read_settings(path):
    raw = path.read_bytes() if path.exists() else None
    data = json.loads(raw.decode("utf-8-sig"), object_pairs_hook=unique_fields) if raw is not None else {}
    if not isinstance(data, dict) or not isinstance(data.get("env", {}), dict):
        raise ValueError("Expected a Claude settings object and an optional env object")
    return raw, data


def write_json(path, value):
    fd, temp = tempfile.mkstemp(dir=path.parent, prefix=path.name + ".", suffix=".tmp")
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as out:
            json.dump(value, out, ensure_ascii=False, indent=2)
            out.write("\n")
        os.replace(temp, path)
    finally:
        Path(temp).unlink(missing_ok=True)


def active_provider(environment):
    return any(str(environment.get(key, "")).lower() not in ("", "0", "false") for key in PROVIDER_KEYS)


def enable(path, receipt):
    raw, settings = read_settings(path)
    env = settings.get("env", {})
    folded = {key.upper(): value for key, value in env.items()}
    if active_provider(folded) or active_provider(os.environ):
        raise ValueError("A custom Claude provider is configured; its network settings were preserved")
    if any(key.upper() in PROXY_KEYS and key not in PROXY_KEYS for key in env):
        raise ValueError("Existing lowercase Claude proxy keys require explicit review")
    if any(source.get(key) not in (None, "", PROXY) for source in (env, os.environ) for key in PROXY_KEYS[:2]):
        raise ValueError("An existing Claude proxy was preserved")
    if os.environ.get("ALL_PROXY"):
        raise ValueError("An inherited ALL_PROXY setting was preserved")
    if receipt.exists():
        state = json.loads(receipt.read_text(encoding="utf-8"))
        if state["path"] != str(path):
            raise ValueError("Restore the former Claude configuration directory before enabling a new one")
        before, applied = state["before"], state["applied"]
        if any(env.get(key) not in (before.get(key), value) for key, value in applied.items()):
            raise ValueError("Claude proxy settings were edited after activation")
    else:
        before = {key: env[key] for key in PROXY_KEYS if key in env}
        no_proxy = env.get("NO_PROXY", os.environ.get("NO_PROXY", ""))
        if not isinstance(no_proxy, str):
            raise ValueError("Expected a string in Claude NO_PROXY")
        exclusions = [item.strip() for item in no_proxy.split(",") if item.strip()]
        applied = {"HTTP_PROXY": PROXY, "HTTPS_PROXY": PROXY,
                   "NO_PROXY": ",".join(dict.fromkeys([*exclusions, *LOCAL_HOSTS]))}
        state = {"path": str(path), "existed": raw is not None, "had_env": "env" in settings,
                 "before": before, "applied": applied}
    path.parent.mkdir(parents=True, exist_ok=True)
    if (path.read_bytes() if path.exists() else None) != raw:
        raise ValueError("Claude settings changed during activation; retry after they are saved")
    if not receipt.exists():
        write_json(receipt, state)
    if any(env.get(key) != value for key, value in applied.items()):
        settings.setdefault("env", {}).update(applied)
        write_json(path, settings)


def restore(receipt):
    if not receipt.exists():
        return
    state = json.loads(receipt.read_text(encoding="utf-8"))
    path = Path(state["path"])
    raw, settings = read_settings(path)
    env = settings.get("env", {})
    changed = False
    for key, value in state["applied"].items():
        if env.get(key) != value:
            continue
        if key in state["before"]:
            env[key] = state["before"][key]
        else:
            del env[key]
        changed = True
    if changed:
        if not env and not state["had_env"]:
            settings.pop("env", None)
        if path.read_bytes() != raw:
            raise ValueError("Claude settings changed during restore; retry")
        if not settings and not state["existed"]:
            path.unlink()
        else:
            write_json(path, settings)
    receipt.unlink()


def probe():
    curl = Path(os.environ["WINDIR"]) / "System32" / "curl.exe"
    for host in ("api.anthropic.com", "claude.ai", "platform.claude.com"):
        with tempfile.TemporaryFile() as output:
            command = [str(curl), "-q", "--noproxy", "none.invalid", "--silent", "--max-time", "3",
                       "--head", "--proxy", PROXY, "--output", "NUL",
                       "--write-out", "%{http_connect} %{ssl_verify_result} %{http_code}", f"https://{host}/"]
            result = subprocess.run(command, stdout=output, creationflags=subprocess.CREATE_NO_WINDOW, check=False)
            output.seek(0)
            print(f"{host} {result.returncode} {output.read().decode('ascii').strip()}")


def processes():
    import psutil

    active = {}
    for process in psutil.process_iter(["name"]):
        name = process.info["name"] or ""
        if name.lower() not in ("claude.exe", "claude-code.exe", "node.exe", "bun.exe"):
            continue
        try:
            if name.lower() in ("node.exe", "bun.exe") and not any(
                "claude-code" in part.lower() for part in process.cmdline()[:3]
            ):
                continue
            active[process.pid] = process
            active.update((child.pid, child) for child in process.children(recursive=True))
        except (psutil.NoSuchProcess, psutil.AccessDenied):
            continue
    rows = []
    for pid, process in sorted(active.items()):
        try:
            name = process.name()
            remote = [socket.raddr for socket in process.net_connections("tcp")
                      if socket.raddr and socket.status == psutil.CONN_ESTABLISHED]
            rows.append({"pid": pid, "name": name, "readable": True,
                         "proxy": sum(r.ip == "127.0.0.1" and r.port == 29881 for r in remote),
                         "tls": sum(r.port == 443 for r in remote)})
        except (psutil.NoSuchProcess, psutil.AccessDenied):
            rows.append({"pid": pid, "name": "Claude", "readable": False})
    print(json.dumps(rows, ensure_ascii=True))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("enable", "restore", "probe", "processes"))
    parser.add_argument("receipt", type=Path, nargs="?")
    args = parser.parse_args()
    if args.action == "probe":
        probe()
        return
    if args.action == "processes":
        processes()
        return
    if args.receipt is None:
        parser.error("This action requires a restore receipt path")
    config = Path(os.environ.get("CLAUDE_CONFIG_DIR") or Path.home() / ".claude")
    try:
        if args.action == "enable":
            enable((config / "settings.json").resolve(), args.receipt)
        else:
            restore(args.receipt)
    except (ValueError, OSError) as exc:
        # Do not log settings data, cookies, or provider URLs.
        parser.exit(1, f"Claude proxy settings: {type(exc).__name__}\n")


if __name__ == "__main__":
    main()
