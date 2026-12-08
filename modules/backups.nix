{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    dumpsDir = "/var/lib/restic-apps-dumps";
    podman = "${config.virtualisation.podman.package}/bin/podman";
    runuser = "${pkgs.util-linux}/bin/runuser";
    envBin = "${pkgs.coreutils}/bin/env";

    pgDump = stack: container: user: outName: ''
        ${runuser} -u ${stack.user} -- ${envBin} XDG_RUNTIME_DIR=/run/user/${toString stack.uid} \
            ${podman} exec ${container} pg_dumpall --clean --if-exists --username=${user} \
            > "${dumpsDir}/${outName}.sql"
    '';
in {
    sops.templates."rclone-root.conf" = {
        content = config.sops.placeholder."rclone/gdrive_nextcloud";
        mode = "0400";
        owner = "root";
    };

    systemd.tmpfiles.rules = [
        "d ${dumpsDir} 0700 root root -"
    ];

    services.restic.backups.apps = {
        user = "root";
        repository = "rclone:gdrive-nextcloud:/homelab-apps";
        passwordFile = config.sops.secrets."nextcloud/restic_password".path;
        initialize = true;

        paths = [
            dumpsDir
            "${cfg.paths.data.hot}/finance"
            "${cfg.paths.data.hot}/cv/uploads"
            "${cfg.paths.data.hot}/food/media"
            "${cfg.paths.data.hot}/romm/assets"
            "${cfg.paths.data.hot}/romm/config"
            "${cfg.paths.data.hot}/open-webui"
            "${cfg.paths.data.hot}/opencloud"
            "${cfg.paths.data.cold}/opencloud"
            "${cfg.paths.data.hot}/grafana"
            "${cfg.paths.config}/home-assistant"
            "${cfg.paths.config}/frigate"
            "${cfg.paths.config}/radarr"
            "${cfg.paths.config}/sonarr"
            "${cfg.paths.config}/sonarr-anime"
            "${cfg.paths.config}/prowlarr"
            "${cfg.paths.config}/bazarr"
            "${cfg.paths.config}/jellyseerr"
            "${cfg.paths.config}/cross-seed"
            "${cfg.paths.config}/qbittorrent"
            "${cfg.paths.config}/jellyfin/config"
            "${cfg.paths.config}/jellyfin/data"
        ];

        exclude = [
            "${cfg.paths.data.hot}/open-webui/webui.db*"
            "${cfg.paths.data.hot}/grafana/grafana.db*"
            "${cfg.paths.config}/home-assistant/home-assistant_v2.db*"
            "**/logs/**"
            "**/Backups/**"
            "**/MediaCover/**"
        ];

        backupPrepareCommand = ''
            set -euo pipefail
            cd /tmp
            install -d -m 700 "${dumpsDir}"
            ${pgDump cfg.stacks.finance "finance-db" "sure_user" "finance-db"}
            ${pgDump cfg.stacks.cv "cv-db" "cv" "cv-db"}
            ${pgDump cfg.stacks.food "food-db" "tandoor" "food-db"}
            ${runuser} -u ${cfg.stacks.romm.user} -- ${envBin} XDG_RUNTIME_DIR=/run/user/${toString cfg.stacks.romm.uid} \
                ${podman} exec romm-db sh -c 'mariadb-dump -u root -p"$MARIADB_ROOT_PASSWORD" --single-transaction romm' \
                > "${dumpsDir}/romm-db.sql"
            if [ -f "${cfg.paths.data.hot}/open-webui/webui.db" ]; then
                ${pkgs.sqlite}/bin/sqlite3 "${cfg.paths.data.hot}/open-webui/webui.db" \
                    ".backup '${dumpsDir}/open-webui.db'"
            fi
            if [ -f "${cfg.paths.data.hot}/grafana/grafana.db" ]; then
                ${pkgs.sqlite}/bin/sqlite3 "${cfg.paths.data.hot}/grafana/grafana.db" \
                    ".backup '${dumpsDir}/grafana.db'"
            fi
            if [ -f "${cfg.paths.config}/home-assistant/home-assistant_v2.db" ]; then
                ${pkgs.sqlite}/bin/sqlite3 "${cfg.paths.config}/home-assistant/home-assistant_v2.db" \
                    ".backup '${dumpsDir}/home-assistant_v2.db'"
            fi
        '';

        backupCleanupCommand = ''
            rm -rf "${dumpsDir:?}"/*
        '';

        pruneOpts = [
            "--keep-daily ${toString cfg.backup.apps.retention.daily}"
            "--keep-weekly ${toString cfg.backup.apps.retention.weekly}"
            "--keep-monthly ${toString cfg.backup.apps.retention.monthly}"
        ];

        checkOpts = [ "--with-cache" ];

        timerConfig = {
            OnCalendar = "*-*-* 04:30:00";
            Persistent = true;
        };
    };

    systemd.services."restic-backups-apps".environment.RCLONE_CONFIG =
        config.sops.templates."rclone-root.conf".path;
}
