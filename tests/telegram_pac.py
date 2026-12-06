"""Verify the split Telegram rules using the bundled runtime and WinHTTP."""

import json
from pathlib import Path
import tempfile
import threading

from http.server import ThreadingHTTPServer

from pac_server import Handler, verify_windows
from pac_routes import load
from windows_proxy_settings import check_routes, PAC_URL
from unittest.mock import patch


URLS = (
    "https://web.telegram.org/k/",
    "https://kws1.web.telegram.org/apiws",
    "https://zws2.web.telegram.org/apiws",
    "https://t.me/",
    "https://telegram.me/",
    "https://telegram.dog/",
    "https://web.telegram.org.example.com/",
    "https://nottelegram.org/",
    "https://chatgpt.com/",
    "https://www.youtube.com/",
    "https://claude.ai/",
    "https://example.com/",
)
PROXY = "127.0.0.1:29881"


with tempfile.TemporaryDirectory() as folder, ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
    state = Path(folder) / "routes.json"
    server.routing_state = state
    thread = threading.Thread(target=server.serve_forever)
    thread.start()
    try:
        original = {"openai": True, "youtube": False, "antigravity": False, "claude": True}
        for index, flags in enumerate((original, original | {"telegram": True}, original | {"telegram": False})):
            state.write_text(json.dumps(flags), encoding="utf-8")
            toggled = bool(flags.get("telegram"))
            assert load(state)["telegram"] == toggled
            url = f"http://127.0.0.1:{server.server_port}/personal-proxy.pac?v={index:032x}"
            error, routes = verify_windows(url, URLS)
            expected = [PROXY if toggled else "DIRECT"] * 6 + ["DIRECT", "DIRECT", PROXY, "DIRECT", PROXY, "DIRECT"]
            assert error == 0 and routes == expected, (error, routes)
            with patch("windows_proxy_settings.verify_windows", return_value=(0, ["DIRECT"] * 6)):
                try:
                    check_routes(PAC_URL, state)
                except RuntimeError:
                    pass
                else:
                    raise AssertionError("all-DIRECT PAC passed for enabled routes")
    finally:
        server.shutdown()
        thread.join()
print("PASS: Telegram selection, backward-compatible routes and suffix boundaries")
