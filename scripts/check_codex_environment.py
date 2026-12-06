"""Check live Windows process environments without reading credentials into output."""

import argparse
from datetime import datetime, timezone
import ipaddress
import json
import os
from pathlib import Path
import re
from urllib.parse import urlsplit
import subprocess
import tempfile
import time
import winreg

import psutil
from codex_pac_feature import config_path, current_setting


KEYS = ("HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "WS_PROXY", "WSS_PROXY", "NO_PROXY")
PROXY_PORTS = {3067, 18881, 18791, 28881, 29881}


def is_loopback(host):
    if host.lower().rstrip(".") == "localhost":
        return True
    try:
        address = ipaddress.ip_address(host)
    except ValueError:
        return False
    return (getattr(address, "ipv4_mapped", None) or address).is_loopback


def proxy_summary(variables):
    summary = {}
    for key in KEYS:
        if not (value := variables.get(key, "").strip()):
            continue
        if key == "NO_PROXY":
            summary[key] = {"set": True, "wildcard": any(item.strip() == "*" for item in value.split(","))}
            continue
        try:
            url = urlsplit(value if "://" in value else f"//{value}")
            host, port = url.hostname, url.port
        except ValueError:
            host, port = None, None
        summary[key] = {"loopback": bool(host and is_loopback(host)),
                        "port": port, "parsed": bool(host)}
    return summary


def desktop_role(process, parents, include_shell):
    name = (process.info["name"] or "").lower()
    path = (process.info["exe"] or "").lower()
    if name == "chatgpt.exe" and ("\\windowsapps\\openai.codex_" in path or
                                  "\\windowsapps\\openai.chatgpt" in path):
        helper = next((arg.removeprefix("--type=") for arg in process.cmdline()
                       if arg.startswith("--type=")), "")
        return helper if helper in {"utility", "renderer", "gpu-process", "crashpad-handler"} else (
            "desktop-main" if not helper else "desktop-helper")
    if name == "codex.exe" and "app-server" in process.cmdline():
        parent = parents.get(process.info["ppid"])
        seen = {process.pid}
        while parent and parent.pid not in seen:
            if (parent.info["create_time"] is None or process.info["create_time"] is None
                    or parent.info["create_time"] > process.info["create_time"]):
                break
            seen.add(parent.pid)
            executable = (parent.info["exe"] or "").lower()
            if "\\windowsapps\\openai." in executable and executable.endswith("\\chatgpt.exe"):
                return "desktop-app-server"
            parent = parents.get(parent.info["ppid"])
    if include_shell and name in {"explorer.exe", "runtimebroker.exe", "karing.exe", "karingservice.exe"}:
        return "launch-context"
    if include_shell and name.startswith("proxybridge") and "\\proxybridge\\" in path:
        return "proxybridge"
    if include_shell and name == "pythonw.exe" and any(
            Path(arg).name.lower() == "connect_service.py" for arg in process.cmdline()):
        return "connect-adapter"
    return None


def desktop_snapshot(include_shell):
    processes = {p.pid: p for p in psutil.process_iter(
        ["name", "exe", "ppid", "create_time"])}
    rows = []
    for process in processes.values():
        name = (process.info["name"] or "").lower()
        try:
            role = desktop_role(process, processes, include_shell)
            if not role and name == "chatgpt.exe" and not process.info["exe"]:
                role = "unverified"
        except psutil.NoSuchProcess:
            continue
        except psutil.AccessDenied:
            role = "unverified"
        if not role:
            continue
        row = {"name": process.info["name"], "pid": process.pid,
               "parentPid": process.info["ppid"], "role": role}
        if process.info["create_time"] is not None:
            row["createdAt"] = datetime.fromtimestamp(
                process.info["create_time"], timezone.utc).isoformat()
        try:
            variables = {key.upper(): value for key, value in process.environ().items()}
            proxy = proxy_summary(variables)
            row.update(environmentStatus="read", proxyVariables=proxy,
                       environmentPorts=sorted({value["port"] for value in proxy.values()
                                                if value.get("loopback") and value.get("port")}))
        except psutil.AccessDenied:
            row.update(environmentStatus="access-denied", environmentPorts=[])
        except psutil.NoSuchProcess:
            continue
        try:
            sockets = process.net_connections(kind="tcp")
            row["connectedProxyPorts"] = sorted({
                socket.raddr.port for socket in sockets
                if socket.raddr and socket.status == psutil.CONN_ESTABLISHED
                and socket.raddr.port in PROXY_PORTS and is_loopback(socket.raddr.ip)
            })
            row["directTlsSocketCount"] = sum(
                bool(sock.raddr and sock.raddr.port == 443 and not is_loopback(sock.raddr.ip)
                     and sock.status in (psutil.CONN_ESTABLISHED, psutil.CONN_SYN_SENT))
                for sock in sockets
            )
            row["connectionsStatus"] = "read"
        except psutil.AccessDenied:
            row.update(connectionsStatus="access-denied", connectedProxyPorts=[], directTlsSocketCount=None)
        except psutil.NoSuchProcess:
            continue
        rows.append(row)
    return rows


def windows_proxy_snapshot():
    import ctypes
    from ctypes import wintypes

    class ProxyConfig(ctypes.Structure):
        _fields_ = [("auto_detect", wintypes.BOOL), ("pac", ctypes.c_void_p),
                    ("proxy", ctypes.c_void_p), ("bypass", ctypes.c_void_p)]

    query = ctypes.WinDLL("winhttp", use_last_error=True).WinHttpGetIEProxyConfigForCurrentUser
    query.argtypes = [ctypes.POINTER(ProxyConfig)]
    query.restype = wintypes.BOOL
    free = ctypes.WinDLL("kernel32").GlobalFree
    free.argtypes = [ctypes.c_void_p]
    free.restype = ctypes.c_void_p
    config = ProxyConfig()
    if not query(ctypes.byref(config)):
        return {"error": ctypes.get_last_error()}
    try:
        proxy_text = ctypes.wstring_at(config.proxy) if config.proxy else ""
        endpoints = [re.sub(r"^(?:https?|socks|ftp)=", "", entry.strip(), flags=re.I)
                     for entry in proxy_text.split(";")]
        return {"autoDetect": bool(config.auto_detect), "pacPresent": bool(config.pac),
                "proxyPresent": bool(proxy_text),
                "proxyContains3067": any(
                    rule.get("loopback") and rule.get("port") == 3067
                    for endpoint in endpoints
                    for rule in proxy_summary({"HTTP_PROXY": endpoint}).values())}
    finally:
        for pointer in (config.pac, config.proxy, config.bypass):
            if pointer:
                free(pointer)


def registry_proxy_values(root, path):
    variables = {}
    with winreg.OpenKey(root, path) as key:
        for name in KEYS[:3]:
            try:
                value, kind = winreg.QueryValueEx(key, name)
            except FileNotFoundError:
                continue
            if kind in (winreg.REG_SZ, winreg.REG_EXPAND_SZ):
                variables[name] = os.path.expandvars(value) if kind == winreg.REG_EXPAND_SZ else value
    return proxy_summary(variables)


def proxy_overview():
    result = {"windows": windows_proxy_snapshot(), "environment": {}}
    for label, root, path in (
        ("user", winreg.HKEY_CURRENT_USER, "Environment"),
        ("machine", winreg.HKEY_LOCAL_MACHINE, r"SYSTEM\CurrentControlSet\Control\Session Manager\Environment"),
    ):
        try:
            result["environment"][label] = {"status": "read", "variables": registry_proxy_values(root, path)}
        except FileNotFoundError:
            result["environment"][label] = {"status": "read", "variables": {}}
        except OSError:
            result["environment"][label] = {"status": "unavailable", "variables": {}}
    result["processes"] = desktop_snapshot(include_shell=True)
    try:
        result["codexSystemProxy"] = current_setting(config_path().read_text(encoding="utf-8"))
    except (OSError, ValueError, AttributeError):
        result["codexSystemProxy"] = "unavailable"
    return result


def verify(process, fields):
    values = {key.upper(): value for key, value in process.environ().items()}
    if any(values.get(key) != fields.get(key) for key in KEYS):
        mismatch = [key for key in KEYS if values.get(key) != fields.get(key)]
        raise RuntimeError(f"{process.name()} PID {process.pid}: mismatch in {', '.join(mismatch)}")
    print(f"{process.name()} PID {process.pid}: proxy environment matches", flush=True)


def probe(app_server, expected):
    verify(psutil.Process(), expected)
    temporary = tempfile.TemporaryDirectory(prefix="codex-connect-env-")
    temp = temporary.name
    try:
        # Leave the isolated server idle. Do not initialize a session or request a model.
        child_env = {
            key: value for key, value in os.environ.items()
            if not key.upper().startswith(("CODEX_", "OPENAI_", "CHATGPT_"))
        }
        child_env["CODEX_HOME"] = str(Path(temp))
        with subprocess.Popen(
            [app_server, "app-server"],
            cwd=Path(app_server).parent,
            env=child_env,
            stdin=subprocess.PIPE,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        ) as process:
            try:
                time.sleep(0.5)
                if process.poll() is not None:
                    raise RuntimeError("The isolated app-server exited before inspection.")
                verify(psutil.Process(process.pid), expected)
            finally:
                process.stdin.close()
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.terminate()
                    process.wait(timeout=5)

    finally:
        # Windows can briefly retain a file handle after the server exits.
        for attempt in range(20):
            try:
                temporary.cleanup()
                break
            except PermissionError:
                if attempt == 19:
                    raise
                time.sleep(0.15)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--proxy-url", default="")
    target = parser.add_mutually_exclusive_group(required=True)
    target.add_argument("--probe", metavar="APP_SERVER")
    target.add_argument("--pids", nargs="+", type=int)
    target.add_argument("--report-desktop", action="store_true")
    target.add_argument("--windows-proxy", action="store_true")
    target.add_argument("--proxy-overview", action="store_true")
    parser.add_argument("--include-shell", action="store_true")
    args = parser.parse_args()
    if args.report_desktop:
        print(json.dumps(desktop_snapshot(args.include_shell)))
        return
    if args.windows_proxy:
        print(json.dumps(windows_proxy_snapshot()))
        return
    if args.proxy_overview:
        print(json.dumps(proxy_overview()))
        return
    expected = {}
    if args.proxy_url:
        expected.update(dict.fromkeys(KEYS[:-1], args.proxy_url))
    expected["NO_PROXY"] = "localhost,127.0.0.1,::1" if args.proxy_url else "*"
    if args.probe:
        probe(args.probe, expected)
    else:
        for pid in args.pids:
            verify(psutil.Process(pid), expected)


if __name__ == "__main__":
    main()
