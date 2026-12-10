import json
import os
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, HTTPServer


PORT = int(os.environ.get("PORT", "9617"))
BIND = os.environ.get("BIND", "0.0.0.0")
PIHOLE_URL = os.environ.get("PIHOLE_URL", "http://127.0.0.1:3080").rstrip("/")
PASSWORD_FILE = os.environ.get("PIHOLE_PASSWORD_FILE", "")
TIMEOUT = float(os.environ.get("TIMEOUT", "5"))

cached_sid = None


def read_password() -> str:
    if not PASSWORD_FILE or not os.path.exists(PASSWORD_FILE):
        return ""
    with open(PASSWORD_FILE, "r", encoding="utf-8") as f:
        return f.read().strip()


def authenticate() -> str:
    global cached_sid
    password = read_password()
    if not password:
        return ""
    req = urllib.request.Request(
        f"{PIHOLE_URL}/api/auth",
        data=json.dumps({"password": password}).encode("utf-8"),
        headers={"Content-Type": "application/json", "Accept": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=TIMEOUT) as resp:
        data = json.loads(resp.read().decode("utf-8"))
    sid = data.get("session", {}).get("sid", "")
    cached_sid = sid
    return sid


def fetch_json(path: str) -> dict:
    global cached_sid
    headers = {"Accept": "application/json"}
    if cached_sid:
        headers["sid"] = cached_sid
    req = urllib.request.Request(f"{PIHOLE_URL}{path}", headers=headers, method="GET")
    try:
        with urllib.request.urlopen(req, timeout=TIMEOUT) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        if exc.code == 401:
            sid = authenticate()
            if sid:
                headers["sid"] = sid
                req2 = urllib.request.Request(f"{PIHOLE_URL}{path}", headers=headers, method="GET")
                with urllib.request.urlopen(req2, timeout=TIMEOUT) as resp2:
                    return json.loads(resp2.read().decode("utf-8"))
        raise


def render_metrics() -> str:
    try:
        summary = fetch_json("/api/stats/summary")
    except Exception:
        return "\n".join([
            "# HELP pihole_up Whether the Pi-hole v6 API scrape succeeded.",
            "# TYPE pihole_up gauge",
            "pihole_up 0",
        ]) + "\n"

    queries = summary.get("queries", {}) if isinstance(summary, dict) else {}
    clients = summary.get("clients", {}) if isinstance(summary, dict) else {}
    gravity = summary.get("gravity", {}) if isinstance(summary, dict) else {}

    metrics = [
        ("pihole_up", "Whether the Pi-hole v6 API scrape succeeded.", 1),
        ("pihole_queries_total", "Total DNS queries in the Pi-hole rolling window.", queries.get("total", 0)),
        ("pihole_queries_blocked", "Blocked DNS queries in the Pi-hole rolling window.", queries.get("blocked", 0)),
        ("pihole_queries_percent_blocked", "Percentage of DNS queries blocked.", queries.get("percent_blocked", 0)),
        ("pihole_queries_cached", "Cached DNS queries in the Pi-hole rolling window.", queries.get("cached", 0)),
        ("pihole_queries_forwarded", "Forwarded DNS queries in the Pi-hole rolling window.", queries.get("forwarded", 0)),
        ("pihole_queries_frequency", "Current Pi-hole DNS query frequency.", queries.get("frequency", 0)),
        ("pihole_clients_active", "Active DNS clients.", clients.get("active", 0)),
        ("pihole_clients_total", "Total known DNS clients.", clients.get("total", 0)),
        ("pihole_domains_being_blocked", "Number of domains in Pi-hole gravity blocklist.", gravity.get("domains_being_blocked", 0)),
        ("pihole_gravity_last_updated_seconds", "Unix timestamp of last Pi-hole gravity update.", gravity.get("last_updated", 0)),
    ]

    lines = []
    for name, help_text, value in metrics:
        if isinstance(value, (int, float)):
            lines.append(f"# HELP {name} {help_text}")
            lines.append(f"# TYPE {name} gauge")
            lines.append(f"{name} {value}")
    return "\n".join(lines) + "\n"


class MetricsHandler(BaseHTTPRequestHandler):
    def do_GET(self) -> None:
        if self.path not in ("/metrics", "/"):
            self.send_response(404)
            self.end_headers()
            return
        body = render_metrics().encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; version=0.0.4; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, format: str, *args) -> None:
        return


def main() -> None:
    server = HTTPServer((BIND, PORT), MetricsHandler)
    server.serve_forever()


if __name__ == "__main__":
    main()
