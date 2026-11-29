import argparse
import ipaddress
import json
import logging
import os
import sys
from pathlib import Path

import requests

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s",
)
log = logging.getLogger("dns-update")

TIMEOUT = 10

def get_public_ipv4() -> str:
    sources = (
        ("https://1.1.1.1/cdn-cgi/trace", lambda text: dict(
            line.split("=", 1) for line in text.splitlines() if "=" in line
        ).get("ip", "")),
        ("https://api.ipify.org", lambda text: text.strip()),
    )
    last_err: Exception | None = None
    for url, extract in sources:
        try:
            resp = requests.get(url, timeout=TIMEOUT)
            resp.raise_for_status()
            candidate = extract(resp.text).strip()
            return str(ipaddress.IPv4Address(candidate))
        except Exception as exc:
            last_err = exc
            log.warning("Failed to fetch public IP from %s: %s", url, exc)
    raise RuntimeError(f"Could not determine public IPv4: {last_err}")

def parse_domain(site: str) -> tuple[str, str]:
    parts = site.split(".")
    if len(parts) <= 2:
        return site, "@"
    return ".".join(parts[-2:]), ".".join(parts[:-2])

def sync_records(sites: list[str], ip: str, ttl: int, token: str) -> None:
    session = requests.Session()
    session.headers.update({
        "Authorization": f"Bearer {token}",
        "Content-Type": "application/json",
    })

    zone_cache: dict[str, str] = {}

    for site in sites:
        root, name = parse_domain(site)
        if root not in zone_cache:
            r = session.get(
                "https://api.cloudflare.com/client/v4/zones",
                params={"name": root},
                timeout=TIMEOUT,
            )
            r.raise_for_status()
            results = r.json().get("result", [])
            if not results:
                raise RuntimeError(f"Cloudflare zone not found for {root}")
            zone_cache[root] = results[0]["id"]

        zone_id = zone_cache[root]
        r = session.get(
            f"https://api.cloudflare.com/client/v4/zones/{zone_id}/dns_records",
            params={"type": "A", "name": site},
            timeout=TIMEOUT,
        )
        r.raise_for_status()
        records = r.json().get("result", [])

        payload = {
            "type": "A",
            "name": name,
            "content": ip,
            "ttl": ttl,
            "proxied": False,
        }

        if not records:
            resp = session.post(
                f"https://api.cloudflare.com/client/v4/zones/{zone_id}/dns_records",
                json=payload,
                timeout=TIMEOUT,
            )
            resp.raise_for_status()
            log.info("Created A record %s -> %s", site, ip)
        elif records[0].get("content") != ip or records[0].get("ttl") != ttl:
            record_id = records[0]["id"]
            resp = session.put(
                f"https://api.cloudflare.com/client/v4/zones/{zone_id}/dns_records/{record_id}",
                json=payload,
                timeout=TIMEOUT,
            )
            resp.raise_for_status()
            log.info("Updated A record %s -> %s", site, ip)
        else:
            log.info("Record %s already points to %s", site, ip)

def main() -> int:
    parser = argparse.ArgumentParser(description="Cloudflare DDNS updater")
    parser.add_argument("--ttl", type=int, default=120)
    parser.add_argument("--state-file", type=Path, required=True)
    parser.add_argument("sites", nargs="+")
    args = parser.parse_args()

    token = os.environ.get("CLOUDFLARE_DNS_API_TOKEN", "").strip()
    if not token:
        log.error("CLOUDFLARE_DNS_API_TOKEN is not set")
        return 1

    sites = sorted(set(args.sites))
    ip = get_public_ipv4()

    prev = {}
    if args.state_file.exists():
        try:
            prev = json.loads(args.state_file.read_text())
        except Exception:
            prev = {}

    if prev.get("ip") == ip and prev.get("sites") == sites:
        return 0

    log.info("Syncing %d DNS record(s) to %s (was %s)", len(sites), ip, prev.get("ip"))
    sync_records(sites, ip, args.ttl, token)

    args.state_file.parent.mkdir(parents=True, exist_ok=True)
    tmp = args.state_file.with_suffix(".tmp")
    tmp.write_text(json.dumps({"ip": ip, "sites": sites}))
    tmp.replace(args.state_file)
    return 0

if __name__ == "__main__":
    sys.exit(main())
