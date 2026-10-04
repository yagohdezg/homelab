# This file is a sops template (see modules/site.nix): @cloudfareApiKey@ and the
# @dns*@ values come from config.homelab.services.dnsUpdate.
import sys
import json
import time
import logging
import requests
import argparse
from typing import List
from pathlib import Path


LOG_PATH = Path.home().joinpath("dns_updater")


def get_logger(log_file_path: Path):
    log_file_path.parent.mkdir(parents=True, exist_ok=True)

    logger = logging.getLogger(__name__)
    logger.setLevel(logging.DEBUG)

    file_handler = logging.FileHandler(log_file_path)
    file_handler.setLevel(logging.DEBUG)

    console_handler = logging.StreamHandler()
    console_handler.setLevel(logging.DEBUG)

    formatter = logging.Formatter('%(asctime)s - %(name)s - %(levelname)s - %(message)s')
    file_handler.setFormatter(formatter)
    console_handler.setFormatter(formatter)

    logger.addHandler(file_handler)
    logger.addHandler(console_handler)

    return logger


class DNSUpdater:
    def __init__(self, sites: List[str]) -> None:
        self.sites = sites
        self.logger = get_logger(LOG_PATH.joinpath(f"dns.log"))
        self.fails = 0

    def _parse_domain(self, site: str) -> tuple:
        parts = site.split(".")
        if len(parts) <= 2:
            return site, "@"
        else:
            return ".".join(parts[-2:]), ".".join(parts[:-2])

    def _get_dns_record_id(self, zone_id: str, site: str, headers: dict) -> str | None:
        records = requests.get(
            f"https://api.cloudflare.com/client/v4/zones/{zone_id}/dns_records?type=A&name={site}",
            headers=headers).json()["result"]

        if records:
            return records[0]["id"]
        return None

    def _create_dns_record(self, zone_id: str, site: str, headers: dict, ip: str) -> bool:
        parts = site.split(".")
        name = ".".join(parts[:-2]) if len(parts) > 2 else "@"

        response = requests.post(
            f"https://api.cloudflare.com/client/v4/zones/{zone_id}/dns_records",
            headers=headers,
            data=json.dumps({
                "type": "A",
                "name": name,
                "content": ip,
                "ttl": @dnsTtl@,
                "proxied": False
            })
        )
        self.logger.info(f"Record created for {site}: {response.status_code}\n{response.text}")
        return response.ok

    def update_dns(self, site: str) -> bool:
        try:
            headers = {
                "Authorization": "Bearer @cloudfareApiKey@",
                "Content-Type": "application/json"
            }

            root, name = self._parse_domain(site)
            self.logger.info(f"Updating DNS for {site} (root: {root}, name: {name})")

            zone_id = requests.get(
                f"https://api.cloudflare.com/client/v4/zones?name={root}",
                headers=headers).json()["result"][0]["id"]

            ip = requests.get("https://ifconfig.me").text
            record_id = self._get_dns_record_id(zone_id, site, headers)

            if record_id is None:
                self.logger.info(f"No A record found for {site}, creating one")
                return self._create_dns_record(zone_id, site, headers, ip)

            response = requests.put(
                f"https://api.cloudflare.com/client/v4/zones/{zone_id}/dns_records/{record_id}",
                headers=headers,
                data=json.dumps({
                    "type": "A",
                    "name": name,
                    "content": ip,
                    "ttl": @dnsTtl@,
                    "proxied": False
                })
            )

            self.logger.info(f"Record updated: {response.status_code}\n{response.text}")
            return True

        except Exception as e:
            self.logger.info(f"Failed to update record for {site}: {e}")
            return False

    def is_site_up(self, site: str):
        try:
            r = requests.get(f"https://{site}", timeout=10)
            self.logger.info(f"{site} is up")
            return True

        except Exception:
            self.logger.info(f"{site} is not up")
            return False

    def run(self):
        self.logger.info("Beggining DNS update")
        while True:
            for site in self.sites:
                if not self.is_site_up(site):
                    if self.fails > @dnsRetries@:
                        time.sleep(@dnsFailSleep@)
                        self.fails = 0

                    # The backoff above is dead unless failures are counted.
                    self.fails += 1
                    self.update_dns(site)
                else:
                    self.fails = 0

                time.sleep(1)
            time.sleep(@dnsInterval@)


parser = argparse.ArgumentParser(description="DNS Updater Script")
parser.add_argument("sites", nargs="+", help="List of sites to update DNS for")
args = parser.parse_args()

DNSUpdater(args.sites).run()
