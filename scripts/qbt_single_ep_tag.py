import argparse
import logging
import re
import time

import requests

QB_URL = "http://localhost:8080"
QB_API_KEY = "@qbittorrentApiKey@"
TAG = "single-ep"

SINGLE_EPISODE_RE = re.compile(r"[Ss]\d{1,2}[. _-]?[Ee]\d{1,3}(?![-]?\d|[-. _]?[Ee]\d)")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--url", default=QB_URL, help="qBittorrent WebUI URL")
    parser.add_argument("--tag", default=TAG, help="tag to apply")
    parser.add_argument("--dry-run", action="store_true", help="list without tagging")
    args = parser.parse_args()

    logging.basicConfig(
        level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s"
    )
    log = logging.getLogger("qbt-single-ep")

    with requests.Session() as session:
        session.headers.update({
            "Referer": args.url,
            "Authorization": f"Bearer {QB_API_KEY}",
        })

        # qBittorrent runs as a separate (rootless) unit and may still be
        # starting when this hourly job fires (e.g. right after a rebuild), so
        # wait for it to accept connections instead of failing the run.
        torrents = None
        for attempt in range(1, 11):
            try:
                response = session.get(f"{args.url}/api/v2/torrents/info", timeout=10)
                response.raise_for_status()
                torrents = response.json()
                break
            except (requests.exceptions.ConnectionError, requests.exceptions.Timeout) as exc:
                if attempt == 10:
                    log.error("qBittorrent unreachable after %d attempts: %s", attempt, exc)
                    return 1
                log.warning("qBittorrent not ready (%d/10), retrying in 3s: %s", attempt, exc)
                time.sleep(3)

        hashes = [
            t["hash"]
            for t in torrents
            if args.tag not in t.get("tags", "").split(",")
            and SINGLE_EPISODE_RE.search(t["name"])
        ]

        if not hashes:
            log.info("no untagged single episodes found")
            return 0

        for h in hashes:
            name = next(t["name"] for t in torrents if t["hash"] == h)
            log.info("tagging %s -> %s", name, args.tag)

        if args.dry_run:
            log.info("dry-run: would tag %d torrent(s)", len(hashes))
            return 0

        added = session.post(
            f"{args.url}/api/v2/torrents/addTags",
            data={"hashes": "|".join(hashes), "tags": args.tag},
        )
        added.raise_for_status()

    log.info("tagged %d torrent(s)", len(hashes))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
