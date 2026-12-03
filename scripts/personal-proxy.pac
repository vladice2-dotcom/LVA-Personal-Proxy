function FindProxyForURL(url, host) {
    host = host.toLowerCase();
    var domains = ["chatgpt.com", "openai.com", "oaistatic.com", "oaiusercontent.com", "oaistatsig.com"];
    for (var index = 0; index < domains.length; index++) {
        var domain = domains[index];
        if (host === domain || dnsDomainIs(host, "." + domain)) {
            return "PROXY 127.0.0.1:29881";
        }
    }
    if (host === "challenges.cloudflare.com") return "PROXY 127.0.0.1:29881";
    return "DIRECT";
}
