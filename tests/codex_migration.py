import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import winreg

from check_codex_environment import proxy_summary
from codex_pac_feature import enable_text, prepare, undo_preparation


class MigrationTest(unittest.TestCase):
    def test_confirmed_changes_and_rollback(self):
        original = b'model = "example"\r\n[features]\r\nother_flag = true\r\n[projects."folder"]\r\ntrust_level = "trusted"\r\n'
        values = {
            "HTTP_PROXY": ("http://127.0.0.1:3067", winreg.REG_SZ),
            "HTTPS_PROXY": ("http://127.0.0.1:3067/", winreg.REG_EXPAND_SZ),
            "ALL_PROXY": ("http://someone:token@127.0.0.1:3067", winreg.REG_SZ),
            "NO_PROXY": ("localhost", winreg.REG_SZ),
        }
        before = values.copy()

        def query(_, name):
            if name not in values:
                raise FileNotFoundError(name)
            return values[name]

        with tempfile.TemporaryDirectory() as root:
            config = Path(root) / "config.toml"
            config.write_bytes(original)
            recovery = Path(root) / "recovery.json"
            with (patch("winreg.OpenKey"),
                  patch("winreg.QueryValueEx", side_effect=query),
                  patch("winreg.DeleteValue", side_effect=lambda _, name: values.pop(name)),
                  patch("winreg.SetValueEx", side_effect=lambda _, name, _reserved, kind, value:
                        values.update({name: (value, kind)})),
                  patch("codex_pac_feature.notify_environment") as notify):
                prepare(config, recovery)
                self.assertEqual(config.read_bytes(), original.replace(
                    b"[features]\r\n", b"[features]\r\nrespect_system_proxy = true\r\n"))
                self.assertEqual(values, {name: before[name] for name in ("ALL_PROXY", "NO_PROXY")})
                record = json.loads(recovery.with_suffix(".env.json").read_text())
                self.assertNotIn("ALL_PROXY", record)
                with self.assertRaises(RuntimeError):
                    prepare(config, recovery)
                values["HTTP_PROXY"] = ("http://alternate.example:8080", winreg.REG_SZ)
                with self.assertRaises(RuntimeError):
                    undo_preparation(config, recovery)
                del values["HTTP_PROXY"]
                edited = config.read_bytes()
                config.write_bytes(edited + b"# owner edit\n")
                with self.assertRaises(RuntimeError):
                    undo_preparation(config, recovery)
                self.assertNotIn("HTTPS_PROXY", values)
                config.write_bytes(edited)
                undo_preparation(config, recovery)
                self.assertEqual(values, before)
                self.assertEqual(config.read_bytes(), original)
                self.assertEqual(notify.call_count, 2)

    def test_toml_and_redaction_boundaries(self):
        self.assertEqual(enable_text("[features]\nrespect_system_proxy = false # keep note\n"),
                         "[features]\nrespect_system_proxy = true # keep note\n")
        self.assertEqual(enable_text('model = "x"'),
                         'model = "x"\n[features]\nrespect_system_proxy = true\n')
        with self.assertRaises(RuntimeError):
            enable_text("features = { respect_system_proxy = false }\n")
        proxy = proxy_summary({"HTTP_PROXY": "http://someone:token@127.0.0.1:3067",
                               "HTTPS_PROXY": "http://127.0.0.1:invalid"})
        self.assertEqual(proxy["HTTP_PROXY"], {"loopback": True, "port": 3067, "parsed": True})
        self.assertFalse(proxy["HTTPS_PROXY"]["parsed"])
        self.assertNotIn("token", json.dumps(proxy))


if __name__ == "__main__":
    unittest.main()
