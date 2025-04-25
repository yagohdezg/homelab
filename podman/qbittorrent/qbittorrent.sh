/usr/bin/podman pod stop pod_nextcloud
/usr/bin/podman pod rm pod_nextcloud
/usr/bin/podman-compose -f "$(dirname $0)/nextcloud-compose.yml" -p nextcloud up -d
