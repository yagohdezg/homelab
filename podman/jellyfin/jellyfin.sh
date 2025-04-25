/usr/bin/podman pod stop pod_jellyfin
/usr/bin/podman pod rm pod_jellyfin
/usr/bin/podman-compose -f "$(dirname $0)/jellyfin-compose.yml" -p jellyfin up -d
