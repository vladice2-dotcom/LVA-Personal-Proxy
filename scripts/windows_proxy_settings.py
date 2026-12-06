"""Snapshot and restore the current user's default Windows proxy settings."""

import argparse
import base64
import ctypes
from ctypes import wintypes
import json
from pathlib import Path
import re
import winreg

from pac_server import verify_windows
from pac_routes import load


ROOT = r"Software\Microsoft\Windows\CurrentVersion\Internet Settings"
ENTRIES = {
    ROOT: ("ProxyEnable", "ProxyServer", "ProxyOverride", "AutoConfigURL", "AutoDetect"),
    ROOT + r"\Connections": ("DefaultConnectionSettings", "SavedLegacySettings"),
}
PAC_URL = "http://127.0.0.1:29885/personal-proxy.pac"


class OptionValue(ctypes.Union):
    _fields_ = [("number", wintypes.DWORD), ("text", wintypes.LPWSTR), ("time", wintypes.FILETIME)]


class Option(ctypes.Structure):
    _fields_ = [("id", wintypes.DWORD), ("value", OptionValue)]


class OptionList(ctypes.Structure):
    _fields_ = [("size", wintypes.DWORD), ("connection", wintypes.LPWSTR),
                ("count", wintypes.DWORD), ("error", wintypes.DWORD),
                ("options", ctypes.POINTER(Option))]


def snapshot():
    settings = {}
    for path, names in ENTRIES.items():
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, path) as key:
            for name in names:
                try:
                    value, kind = winreg.QueryValueEx(key, name)
                    if kind == winreg.REG_BINARY:
                        value = base64.b64encode(value).decode("ascii")
                    settings[name] = [kind, value]
                except FileNotFoundError:
                    settings[name] = None
    return settings


def set_option(handle, option, argument, length):
    wininet = ctypes.WinDLL("wininet", use_last_error=True)
    method = wininet.InternetSetOptionW
    method.argtypes = [wintypes.HANDLE, wintypes.DWORD, ctypes.c_void_p, wintypes.DWORD]
    method.restype = wintypes.BOOL
    if not method(handle, option, argument, length):
        raise ctypes.WinError(ctypes.get_last_error())


def notify():
    for option in (95, 37):
        set_option(None, option, None, 0)


def restore(settings):
    for path, names in ENTRIES.items():
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, path, 0, winreg.KEY_SET_VALUE) as key:
            for name in names:
                entry = settings[name]
                if entry is None:
                    try:
                        winreg.DeleteValue(key, name)
                    except FileNotFoundError:
                        pass
                else:
                    kind, value = entry
                    if kind == winreg.REG_BINARY:
                        value = base64.b64decode(value, validate=True)
                    winreg.SetValueEx(key, name, 0, kind, value)
    notify()
    if snapshot() != settings:
        raise RuntimeError("Proxy snapshot did not read back after restore")


def check_routes(url, routes):
    if not re.fullmatch(r"http://127\.0\.0\.1:29885/personal-proxy\.pac(?:\?v=[0-9a-f]{32})?", url):
        raise RuntimeError("Unexpected PAC URL")
    profiles = load(routes)
    hosts = {"openai": "chatgpt.com", "youtube": "www.youtube.com", "claude": "claude.ai",
             "antigravity": "antigravity.google", "telegram": "web.telegram.org"}
    targets = ["https://" + host + "/" for host in hosts.values()] + ["https://example.com/"]
    expected = ["127.0.0.1:29881" if profiles[name] else "DIRECT" for name in hosts] + ["DIRECT"]
    error, selected = verify_windows(url, targets)
    if error or selected != expected:
        raise RuntimeError(f"Local PAC selection differs from the selected profiles (WinHTTP {error})")


def activate(url=PAC_URL, routes=None):
    flags = 1
    if url:
        flags |= 4
        check_routes(url, routes)
    options = (Option * 2)(Option(1, OptionValue(number=flags)), Option(4, OptionValue(text=url)))
    entries = OptionList(ctypes.sizeof(OptionList), None, len(options), 0, options)
    set_option(None, 75, ctypes.byref(entries), ctypes.sizeof(entries))
    notify()
    values = snapshot()
    applied_flags = int.from_bytes(base64.b64decode(values["DefaultConnectionSettings"][1])[8:12], "little")
    if (url and values["AutoConfigURL"] != [winreg.REG_SZ, url]) or applied_flags & 0xF != flags:
        raise RuntimeError("Windows did not retain the requested proxy settings")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("save", "check", "activate", "direct", "restore", "verify-routes"))
    parser.add_argument("value", nargs="?")
    parser.add_argument("routes", nargs="?", type=Path)
    args = parser.parse_args()
    if args.action == "save":
        with Path(args.value).open("x", encoding="utf-8") as file:
            json.dump(snapshot(), file)
    elif args.action == "check":
        assert snapshot() == json.loads(Path(args.value).read_text(encoding="utf-8"))
    elif args.action == "restore":
        restore(json.loads(Path(args.value).read_text(encoding="utf-8")))
    elif args.action == "direct":
        activate("")
    elif args.action == "verify-routes":
        check_routes(args.value, args.routes)
    else:
        activate(args.value or PAC_URL, args.routes)


if __name__ == "__main__":
    main()
