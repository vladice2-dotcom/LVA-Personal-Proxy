"""Enable Codex's system/PAC resolver only for an owner-initiated switch."""

import argparse
import ctypes
from ctypes import wintypes
import hashlib
import json
import os
from pathlib import Path
import re
import tempfile
import tomllib
import winreg


KEY = "respect_system_proxy"
TABLE = re.compile(r"^\s*\[features\]\s*(?:#.*)?$")
ASSIGNMENT = re.compile(r"^(\s*respect_system_proxy\s*=\s*)(true|false)([ \t]*(?:#.*)?)$")
USER_ENV = "Environment"
PROXY_NAMES = ("HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY")
KARING = re.compile(r"(?:http://)?127\.0\.0\.1:3067/?", re.I)


def current_setting(text):
    features = tomllib.loads(text).get("features", {})
    return features.get(KEY)


def enable_text(text):
    original = current_setting(text)
    if original is True:
        return text
    newline = "\r\n" if "\r\n" in text else "\n"
    lines = text.splitlines(keepends=True)
    start = next((index for index, line in enumerate(lines) if TABLE.fullmatch(line.rstrip("\r\n"))), None)
    if start is None:
        if original is not None or "features" in tomllib.loads(text):
            raise RuntimeError("The features table uses a TOML layout that needs manual editing")
        separator = "" if not text or text.endswith(("\r", "\n")) else newline
        edited = text + separator + "[features]" + newline + KEY + " = true" + newline
    elif original is None:
        if not lines[start].endswith(("\r", "\n")):
            lines[start] += newline
        lines.insert(start + 1, KEY + " = true" + newline)
        edited = "".join(lines)
    else:
        for index in range(start + 1, len(lines)):
            body = lines[index].rstrip("\r\n")
            if body.lstrip().startswith("["):
                break
            match = ASSIGNMENT.fullmatch(body)
            if match:
                lines[index] = match[1] + "true" + match[3] + lines[index][len(body):]
                break
        edited = "".join(lines)
    expected = tomllib.loads(text)
    expected.setdefault("features", {})[KEY] = True
    if tomllib.loads(edited) != expected:
        raise RuntimeError("Setting Codex PAC would change another TOML value")
    return edited


def replace_if_same(path, previous, content):
    descriptor, temporary_name = tempfile.mkstemp(prefix=".personal-proxy-", dir=path.parent)
    temporary = Path(temporary_name)
    try:
        with os.fdopen(descriptor, "wb") as file:
            file.write(content)
        if path.read_bytes() != previous:
            raise RuntimeError("Codex configuration changed during the switch")
        replace = ctypes.WinDLL("kernel32", use_last_error=True).ReplaceFileW
        replace.argtypes = (wintypes.LPCWSTR, wintypes.LPCWSTR, wintypes.LPCWSTR,
                            wintypes.DWORD, ctypes.c_void_p, ctypes.c_void_p)
        replace.restype = wintypes.BOOL
        if not replace(str(path), str(temporary), None, 0, None, None):
            raise ctypes.WinError(ctypes.get_last_error())
    finally:
        temporary.unlink(missing_ok=True)


def sha(content):
    return hashlib.sha256(content).hexdigest()


def enable(config, recovery):
    previous = config.read_bytes()
    edited = enable_text(previous.decode("utf-8")).encode("utf-8")
    if edited == previous:
        return
    backup = recovery.with_name(recovery.name + ".bak")
    with backup.open("xb") as file:
        file.write(previous)
    with recovery.open("x", encoding="utf-8") as file:
        json.dump({"before": sha(previous), "after": sha(edited), "config": str(config)}, file)
    replace_if_same(config, previous, edited)
    if current_setting(config.read_text(encoding="utf-8")) is not True:
        raise RuntimeError("Codex system/PAC feature did not read back")


def restore(config, recovery):
    if not recovery.exists():
        return
    record = json.loads(recovery.read_text(encoding="utf-8"))
    if record.get("config") != str(config):
        raise RuntimeError("The recovery belongs to a different Codex config")
    current = config.read_bytes()
    if sha(current) == record["before"]:
        return
    if sha(current) != record["after"]:
        raise RuntimeError("Codex config changed after the switch. Restore the proxy separately and review its feature flag.")
    previous = recovery.with_name(recovery.name + ".bak").read_bytes()
    if sha(previous) != record["before"]:
        raise RuntimeError("The saved Codex configuration hash does not match")
    replace_if_same(config, current, previous)


def registry_value(key, name):
    try:
        return list(winreg.QueryValueEx(key, name))
    except FileNotFoundError:
        return None


def notify_environment():
    send = ctypes.WinDLL("user32", use_last_error=True).SendMessageTimeoutW
    send.argtypes = (wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPCWSTR,
                     wintypes.UINT, wintypes.UINT, ctypes.POINTER(ctypes.c_size_t))
    send.restype = wintypes.LPARAM
    result = ctypes.c_size_t()
    send(0xFFFF, 0x001A, 0, "Environment", 0x0002, 500, ctypes.byref(result))


def karing_values(key):
    values = {}
    for name in PROXY_NAMES:
        entry = registry_value(key, name)
        if (entry and entry[1] in (winreg.REG_SZ, winreg.REG_EXPAND_SZ)
                and KARING.fullmatch(entry[0])):
            values[name] = entry
    return values


def prepare(config, recovery):
    env_recovery = recovery.with_suffix(".env.json")
    if recovery.exists() or env_recovery.exists():
        raise RuntimeError("Recovery already exists. Review or restore the previous migration first.")
    original = config.read_text(encoding="utf-8")
    enable_text(original)
    try:
        key = winreg.OpenKey(winreg.HKEY_CURRENT_USER, USER_ENV, 0,
                             winreg.KEY_QUERY_VALUE | winreg.KEY_SET_VALUE)
    except FileNotFoundError:
        enable(config, recovery)
        return
    with key:
        selected = karing_values(key)
        if selected:
            with env_recovery.open("x", encoding="utf-8") as file:
                json.dump(selected, file)
        enable(config, recovery)
        for name, entry in selected.items():
            if registry_value(key, name) != entry:
                raise RuntimeError("User proxy settings changed during preparation")
            winreg.DeleteValue(key, name)
    if selected:
        notify_environment()


def undo_preparation(config, recovery):
    env_recovery = recovery.with_suffix(".env.json")
    backup = recovery.with_name(recovery.name + ".bak")
    if not recovery.exists() and not env_recovery.exists():
        return
    if env_recovery.exists():
        selected = json.loads(env_recovery.read_text(encoding="utf-8"))
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, USER_ENV, 0,
                            winreg.KEY_QUERY_VALUE | winreg.KEY_SET_VALUE) as key:
            for name, entry in selected.items():
                if (name not in PROXY_NAMES or len(entry) != 2 or not isinstance(entry[0], str)
                        or entry[1] not in (winreg.REG_SZ, winreg.REG_EXPAND_SZ)
                        or not KARING.fullmatch(entry[0])):
                    raise RuntimeError("Unexpected environment recovery record")
                if registry_value(key, name) not in (None, entry):
                    raise RuntimeError("A user proxy value changed. Review it before restoring.")
            restore(config, recovery)
            for name, (value, kind) in selected.items():
                winreg.SetValueEx(key, name, 0, kind, value)
        notify_environment()
        env_recovery.unlink()
    else:
        restore(config, recovery)
    if recovery.exists():
        recovery.unlink()
        backup.unlink(missing_ok=True)


def config_path():
    return (Path(os.environ.get("CODEX_HOME") or Path.home() / ".codex") / "config.toml").resolve()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("prepare", "undo"))
    parser.add_argument("recovery", type=Path)
    args = parser.parse_args()
    (prepare if args.action == "prepare" else undo_preparation)(config_path(), args.recovery)


if __name__ == "__main__":
    main()
