"""Enable Codex's system/PAC resolver only for an owner-initiated switch."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import tempfile
import tomllib


KEY = "respect_system_proxy"
TABLE = re.compile(r"^\s*\[features\]\s*(?:#.*)?$")
ASSIGNMENT = re.compile(r"^(\s*respect_system_proxy\s*=\s*)(true|false)([ \t]*(?:#.*)?)$")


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
        temporary.replace(path)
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
        json.dump({"before": sha(previous), "after": sha(edited)}, file)
    replace_if_same(config, previous, edited)
    if current_setting(config.read_text(encoding="utf-8")) is not True:
        raise RuntimeError("Codex system/PAC feature did not read back")


def restore(config, recovery):
    if not recovery.exists():
        return
    record = json.loads(recovery.read_text(encoding="utf-8"))
    current = config.read_bytes()
    if sha(current) == record["before"]:
        return
    if sha(current) != record["after"]:
        raise RuntimeError("Codex config changed after the switch. Restore the proxy separately and review its feature flag.")
    previous = recovery.with_name(recovery.name + ".bak").read_bytes()
    if sha(previous) != record["before"]:
        raise RuntimeError("The saved Codex configuration hash does not match")
    replace_if_same(config, current, previous)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("enable", "restore"))
    parser.add_argument("recovery", type=Path)
    args = parser.parse_args()
    config = Path.home() / ".codex/config.toml"
    (enable if args.action == "enable" else restore)(config, args.recovery)


if __name__ == "__main__":
    main()
