{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    projectName = "nextcloud";
in {
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = (pkgs.lib.range 3000 3001);

    sops.secrets."${projectName}/onlyoffice_jwt" = {};
    sops.secrets."${projectName}/mysql_password" = {};
    sops.secrets."${projectName}/mysql_root_password" = {};
    sops.secrets."${projectName}/admin_password" = {};

    # Restic repo password for the offsite backup (mirrors the immich job).
    sops.secrets."${projectName}/restic_password" = {
        owner = cfg.user;
        mode = "0400";
    };

    # The consistent DB dump written by backupPrepareCommand is owner-only
    # because it contains the whole database.
    systemd.tmpfiles.rules = [
        "d ${cfg.paths.data.hot}/nextcloud/dumps 0700 ${cfg.user} ${config.users.users.${cfg.user}.group} -"
    ];

    # All secret environment values are rendered into one env file that podman
    # reads via EnvironmentFile=. Nothing secret is embedded in the unit.
    sops.templates."${projectName}.env" = {
        content = builtins.replaceStrings
            [
                "@siteDns@"
                "@macMiniHost@"
                "@mysqlPassword@"
                "@mysqlRootPassword@"
                "@nextcloudAdminPassword@"
                "@onlyofficeJwtSecret@"
            ]
            [
                cfg.dns
                cfg.wireguard.macMiniAddress
                config.sops.placeholder."${projectName}/mysql_password"
                config.sops.placeholder."${projectName}/mysql_root_password"
                config.sops.placeholder."${projectName}/admin_password"
                config.sops.placeholder."${projectName}/onlyoffice_jwt"
            ]
            ''
                MYSQL_PASSWORD=@mysqlPassword@
                MYSQL_ROOT_PASSWORD=@mysqlRootPassword@
                NEXTCLOUD_ADMIN_PASSWORD=@nextcloudAdminPassword@
                NEXTCLOUD_TRUSTED_DOMAINS=nextcloud.@siteDns@
                OVERWRITEHOST=nextcloud.@siteDns@
                TRUSTED_PROXIES=@macMiniHost@
                ONLYOFFICE_JWT_SECRET=@onlyofficeJwtSecret@
                JWT_SECRET=@onlyofficeJwtSecret@
            '';

        mode = "0400";
        owner = "server";
    };

    virtualisation.quadlet.networks.${projectName} = {
        # must share the containers' scope (rootless), else the user generator
        # cannot resolve `nextcloud.network`
        uid = cfg.userUid;
    };

    virtualisation.quadlet.containers = {
        "${projectName}-db" = {
            uid = cfg.userUid;
            containerConfig = {
                ContainerName = "${projectName}-db";
                Network = [ "${projectName}.network" ];
                # keep the old compose service name resolvable: config.php uses "db"
                NetworkAlias = [ "db" ];
                Image = "docker.io/library/mariadb:11.7.2";
                Environment = {
                    MYSQL_DATABASE = "ncdb";
                    MYSQL_USER = "nextcloud";
                };
                EnvironmentFile = [ config.sops.templates."${projectName}.env".path ];
                Volume = [ "${cfg.paths.data.hot}/nextcloud/db:/var/lib/mysql" ];
            };
            serviceConfig.Restart = "always";
        };

        "${projectName}-redis" = {
            uid = cfg.userUid;
            containerConfig = {
                ContainerName = "${projectName}-redis";
                Network = [ "${projectName}.network" ];
                NetworkAlias = [ "redis" ];
                Image = "docker.io/library/redis:7-alpine";
            };
            serviceConfig.Restart = "always";
        };

        "${projectName}-onlyoffice" = {
            uid = cfg.userUid;
            containerConfig = {
                ContainerName = "${projectName}-onlyoffice";
                Network = [ "${projectName}.network" ];
                NetworkAlias = [ "onlyoffice" ];
                Image = "docker.io/onlyoffice/documentserver:9.4.0";
                Environment = {
                    JWT_ENABLED = "true";
                    ONLYOFFICE_HTTPS_HSTS_ENABLED = "false";
                };
                EnvironmentFile = [ config.sops.templates."${projectName}.env".path ];
                PublishPort = [ "3001:80" ];
                Volume = [ "${cfg.paths.data.hot}/onlyoffice/db:/var/lib/onlyoffice" ];
            };
            serviceConfig.Restart = "always";
        };

        "${projectName}" = {
            uid = cfg.userUid;
            containerConfig = {
                ContainerName = "${projectName}";
                Network = [ "${projectName}.network" ];
                Image = "docker.io/library/nextcloud:33.0.5";
                UserNS = "keep-id:uid=33,gid=33";
                Sysctl = [ "net.ipv4.ip_unprivileged_port_start=0" ];
                Environment = {
                    MYSQL_DATABASE = "ncdb";
                    MYSQL_HOST = "db";
                    NEXTCLOUD_ADMIN_USER = "admin";
                    NC_skeletondirectory = "";
                    OVERWRITEPROTOCOL = "https";
                };
                EnvironmentFile = [ config.sops.templates."${projectName}.env".path ];
                PublishPort = [ "3000:80" ];
                Volume = [
                    "${cfg.paths.data.cold}/nextcloud/data:/var/www/html/data"
                    "${cfg.paths.config}/nextcloud:/var/www/html"
                ];
            };
            unitConfig = {
                Requires = [ "${projectName}-db.service" "${projectName}-redis.service" ];
                After = [ "${projectName}-db.service" "${projectName}-redis.service" ];
            };
            serviceConfig.Restart = "always";
        };
    };

    # Nextcloud backup
    services.restic.backups = {
        nextcloud = {
            # Matches User = "server"
            user = "server";
            repository = "rclone:gdrive-nextcloud:/nextcloud";
            passwordFile = config.sops.secrets."${projectName}/restic_password".path;
            initialize = true;

            paths = [
                "${cfg.paths.config}/nextcloud"
                "${cfg.paths.data.hot}/nextcloud"
                "${cfg.paths.data.cold}/nextcloud"
            ];

            exclude = [
                "${cfg.paths.data.hot}/nextcloud/db"
            ];

            backupPrepareCommand = ''
                set -euo pipefail
                export XDG_RUNTIME_DIR=/run/user/${toString cfg.userUid}
                dumps=${cfg.paths.data.hot}/nextcloud/dumps
                install -d -m 700 "$dumps"
                MYSQL_PWD="$(sed -n 's/^MYSQL_PASSWORD=//p' ${config.sops.templates."${projectName}.env".path})"
                ${config.virtualisation.podman.package}/bin/podman exec -e MYSQL_PWD="$MYSQL_PWD" ${projectName}-db \
                    mariadb-dump --single-transaction --routines --triggers --databases ncdb --user nextcloud \
                    > "$dumps/nextcloud-db.sql"
            '';
            backupCleanupCommand = ''
                rm -f ${cfg.paths.data.hot}/nextcloud/dumps/nextcloud-db.sql
            '';

            # Translates your specific backup flags
            extraBackupArgs = [
                "--read-concurrency" "8"
                "-vv"
            ];

            # Snapshot retention: without this the repo would grow without bound.
            pruneOpts = [
                "--keep-daily ${toString cfg.backup.nextcloud.retention.daily}"
                "--keep-weekly ${toString cfg.backup.nextcloud.retention.weekly}"
                "--keep-monthly ${toString cfg.backup.nextcloud.retention.monthly}"
            ];

            checkOpts = [ "--with-cache" ];

            timerConfig = null;
        };
    };

    systemd.services."restic-verify-nextcloud" = {
        description = "Rotating payload verification of the nextcloud restic repository";
        environment = {
            HOME = toString config.users.users.${cfg.user}.home;
            RESTIC_REPOSITORY = config.services.restic.backups.${projectName}.repository;
            RESTIC_PASSWORD_FILE = toString config.services.restic.backups.${projectName}.passwordFile;
        };
        serviceConfig = {
            Type = "oneshot";
            User = cfg.user;
        };
        script = ''
            t=$(date -d "$(date +%Y-%m-01) +1 month -1 day" +%-d)
            n=$(date +%-d)
            exec ${pkgs.restic}/bin/restic check --with-cache \
                --read-data-subset="$n/$t" --limit-download 10000 --retry-lock 30m
        '';
    };

    systemd.services."restic-pipeline-nextcloud" = {
        description = "Nightly nextcloud restic pipeline: backup, then payload verify";
        serviceConfig = {
            Type = "oneshot";
        };
        script = ''
            rc=0
            ${config.systemd.package}/bin/systemctl start restic-backups-nextcloud.service || rc=$?
            ${config.systemd.package}/bin/systemctl start restic-verify-nextcloud.service || rc=$?
            exit "$rc"
        '';
    };

    systemd.timers."restic-pipeline-nextcloud" = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
            OnCalendar = "daily";
            Persistent = true;
        };
    };
}