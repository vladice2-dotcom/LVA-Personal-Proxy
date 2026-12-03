"""Verify Windows PAC resolution, or serve this PAC temporarily for Desktop acceptance."""

import argparse
import base64
import ctypes
from ctypes import wintypes
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import re
from threading import Thread

from pac_routes import load, render

PAC = Path(__file__).with_name("personal-proxy.pac").read_bytes()


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if not re.fullmatch(r"/personal-proxy\.pac(?:\?v=[0-9a-f]{32})?", self.path):
            self.send_error(404)
            return
        try:
            data = render(load(self.server.routing_state)) if self.server.routing_state else PAC
        except (ValueError, OSError):
            self.send_error(503)
            return
        self.send_response(200)
        self.send_header("Content-Type", "application/x-ns-proxy-autoconfig")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)


class AutoProxyOptions(ctypes.Structure):
    _fields_ = [("flags", wintypes.DWORD), ("autoDetect", wintypes.DWORD), ("url", wintypes.LPCWSTR),
                ("reserved", ctypes.c_void_p), ("reservedFlags", wintypes.DWORD),
                ("autoLogon", wintypes.BOOL)]


class ProxyInfo(ctypes.Structure):
    _fields_ = [("accessType", wintypes.DWORD), ("proxy", ctypes.c_void_p), ("bypass", ctypes.c_void_p)]


def verify_windows(url, targets=("https://chatgpt.com/", "https://auth.openai.com/", "https://example.com/")):
    http = ctypes.WinDLL("winhttp", use_last_error=True)
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    http.WinHttpOpen.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.LPCWSTR, wintypes.LPCWSTR, wintypes.DWORD]
    http.WinHttpOpen.restype = wintypes.HANDLE
    http.WinHttpGetProxyForUrl.argtypes = [
        wintypes.HANDLE, wintypes.LPCWSTR, ctypes.POINTER(AutoProxyOptions), ctypes.POINTER(ProxyInfo)]
    http.WinHttpGetProxyForUrl.restype = wintypes.BOOL
    http.WinHttpCloseHandle.argtypes = [wintypes.HANDLE]
    kernel.GlobalFree.argtypes = [ctypes.c_void_p]
    kernel.GlobalFree.restype = ctypes.c_void_p
    session = http.WinHttpOpen("Personal Proxy PAC test", 1, None, None, 0)
    if not session:
        raise ctypes.WinError(ctypes.get_last_error())
    options = AutoProxyOptions(2, 0, url, None, 0, False)
    results = []
    try:
        for target in targets:
            result = ProxyInfo()
            if not http.WinHttpGetProxyForUrl(session, target, ctypes.byref(options), ctypes.byref(result)):
                return ctypes.get_last_error(), results
            try:
                results.append(ctypes.wstring_at(result.proxy) if result.proxy else "DIRECT")
            finally:
                for pointer in (result.proxy, result.bypass):
                    if pointer:
                        kernel.GlobalFree(pointer)
    finally:
        http.WinHttpCloseHandle(session)
    return 0, results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serve", action="store_true", help="Serve only the local test PAC on 29885")
    parser.add_argument("--managed", type=Path, help="Serve while the given switch state exists")
    parser.add_argument("--port", type=int)
    parser.add_argument("--routes", type=Path)
    args = parser.parse_args()
    with ThreadingHTTPServer(("127.0.0.1", args.port or (29885 if args.serve or args.managed else 0)), Handler) as server:
        server.routing_state = args.routes
        url = f"http://127.0.0.1:{server.server_port}/personal-proxy.pac"
        if args.managed:
            server.timeout = 1
            while args.managed.is_file():
                server.handle_request()
            return
        if args.serve:
            print(url, flush=True)
            server.serve_forever()
            return
        worker = Thread(target=server.serve_forever, daemon=True)
        worker.start()
        try:
            error, results = verify_windows(url)
            print("HTTP PAC", error, results, flush=True)
            assert error == 0 and results == ["127.0.0.1:29881", "127.0.0.1:29881", "DIRECT"]
            data_url = "data:application/x-ns-proxy-autoconfig;base64," + base64.b64encode(PAC).decode()
            print("data PAC", verify_windows(data_url))
        finally:
            server.shutdown()
            worker.join()


if __name__ == "__main__":
    main()
