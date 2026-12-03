"""Generate a destination-scoped PAC for Personal Proxy."""

import json
from pathlib import Path


DEFAULT = {"openai": True, "youtube": True, "antigravity": False, "claude": False}
DOMAINS = {
    "openai": ("chatgpt.com", "openai.com", "oaistatic.com", "oaiusercontent.com", "oaistatsig.com"),
    "youtube": ("youtube.com", "youtu.be", "googlevideo.com", "ytimg.com", "youtube-nocookie.com"),
    "antigravity": ("antigravity.google", "antigravity.googleapis.com"),
    "claude": ("anthropic.com", "claude.ai", "claude.com", "claude.app", "claudeusercontent.com", "claudemcpcontent.com"),
}
HOSTS = {
    "openai": ("challenges.cloudflare.com",),
    "youtube": ("youtubei.googleapis.com", "youtube.googleapis.com"),
    "antigravity": ("cloudcode-pa.googleapis.com", "daily-cloudcode-pa.googleapis.com"),
    "claude": (),
}


def load(path):
    if not path or not Path(path).exists():
        return DEFAULT.copy()
    routes = json.loads(Path(path).read_text(encoding="utf-8-sig"))
    if isinstance(routes, dict) and routes.keys() == DEFAULT.keys() - {"claude"}:
        routes["claude"] = False
    if not isinstance(routes, dict) or set(routes) != DEFAULT.keys() or not all(type(v) is bool for v in routes.values()):
        raise ValueError("Invalid Personal Proxy routes")
    return routes


def render(routes):
    domains = [d for name, enabled in routes.items() if enabled for d in DOMAINS[name]]
    exact = [h for name, enabled in routes.items() if enabled for h in HOSTS[name]]
    return f"""function FindProxyForURL(url, host) {{
    host = host.toLowerCase().replace(/\\.$/, "");
    var domains = {json.dumps(domains)};
    var exact = {json.dumps(exact)};
    for (var i = 0; i < exact.length; i++) {{
        if (host === exact[i]) return "PROXY 127.0.0.1:29881";
    }}
    for (var i = 0; i < domains.length; i++) {{
        if (host === domains[i] || dnsDomainIs(host, "." + domains[i])) return "PROXY 127.0.0.1:29881";
    }}
    return "DIRECT";
}}""".encode("ascii")
