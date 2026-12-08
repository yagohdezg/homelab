{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    stack = cfg.stacks.cloud;
    projectName = "nextcloud";

    dumpsDir = "${cfg.paths.data.hot}/nextcloud-dumps";
in {
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = (pkgs.lib.range 3000 3001);

    sops.secrets."${projectName}/onlyoffice_jwt" = {};
    sops.secrets."${projectName}/mysql_password" = {};
    sops.secrets."${projectName}/mysql_root_password" = {};
    sops.secrets."${projectName}/admin_password" = {};

    sops.secrets."${projectName}/restic_password" = {
        owner = stack.user;
        mode = "0400";
    };

    sops.secrets."rclone/gdrive_nextcloud" = {};
    sops.templates."rclone-${stack.user}.conf" = {
        content = config.sops.placeholder."rclone/gdrive_nextcloud";
        mode = "0400";
        owner = stack.user;
    };

    systemd.tmpfiles.rules = [
        "d ${dumpsDir} 0700 ${stack.user} ${stack.user} -"
    ];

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
        owner = stack.user;
    };

    virtualisation.quadlet.networks.${projectName} = {
        uid = stack.uid;
    };

    virtualisation.quadlet.containers = {
        "${projectName}-db" = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "${projectName}-db";
                Network = [ "${projectName}.network" ];
                NetworkAlias = [ "db" ];
                Image = "docker.io/library/mariadb:11.8.10";
                Environment = {
                    MYSQL_DATABASE = "ncdb";
                    MYSQL_USER = "nextcloud";
                    MARIADB_AUTO_UPGRADE = "1";
                };
                EnvironmentFile = [ config.sops.templates."${projectName}.env".path ];
                Volume = [ "${cfg.paths.data.hot}/nextcloud/db:/var/lib/mysql" ];
            };
            serviceConfig.Restart = "always";
        };

        "${projectName}-redis" = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "${projectName}-redis";
                Network = [ "${projectName}.network" ];
                NetworkAlias = [ "redis" ];
                Image = "docker.io/library/redis:7-alpine";
            };
            serviceConfig.Restart = "always";
        };

        "${projectName}-onlyoffice" = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "${projectName}-onlyoffice";
                Network = [ "${projectName}.network" ];
                NetworkAlias = [ "onlyoffice" ];
                Image = "docker.io/onlyoffice/documentserver:9.4.0.1";
                Environment = {
                    JWT_ENABLED = "true";
                    WOPI_ENABLED = "true";
                    ONLYOFFICE_HTTPS_HSTS_ENABLED = "false";
                };
                EnvironmentFile = [ config.sops.templates."${projectName}.env".path ];
                PublishPort = [ "3001:80" ];
                Volume = [ "${cfg.paths.data.hot}/onlyoffice/db:/var/lib/onlyoffice" ];
            };
            serviceConfig.Restart = "always";
        };

        "${projectName}" = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "${projectName}";
                Network = [ "${projectName}.network" ];
                Image = "docker.io/library/nextcloud:34.0.6";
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

    services.restic.backups = {
        nextcloud = {
            user = stack.user;
            repository = "rclone:gdrive-nextcloud:/nextcloud";
            passwordFile = config.sops.secrets."${projectName}/restic_password".path;
            initialize = true;

            paths = [
                "${cfg.paths.config}/nextcloud"
                "${cfg.paths.data.hot}/nextcloud"
                "${cfg.paths.data.cold}/nextcloud"
                dumpsDir
            ];

            exclude = [
                "${cfg.paths.data.hot}/nextcloud/db"
            ];

            backupPrepareCommand = ''
                set -euo pipefail
                export XDG_RUNTIME_DIR=/run/user/${toString stack.uid}
                dumps=${dumpsDir}
                install -d -m 700 "$dumps"
                MYSQL_PWD="$(sed -n 's/^MYSQL_PASSWORD=//p' ${config.sops.templates."${projectName}.env".path})"
                ${config.virtualisation.podman.package}/bin/podman exec -e MYSQL_PWD="$MYSQL_PWD" ${projectName}-db \
                    mariadb-dump --single-transaction --routines --triggers --databases ncdb --user nextcloud \
                    > "$dumps/nextcloud-db.sql"
            '';
            backupCleanupCommand = ''
                rm -f ${dumpsDir}/nextcloud-db.sql
            '';

            extraBackupArgs = [
                "--read-concurrency" "8"
                "-vv"
            ];

            pruneOpts = [
                "--keep-daily ${toString cfg.backup.nextcloud.retention.daily}"
                "--keep-weekly ${toString cfg.backup.nextcloud.retention.weekly}"
                "--keep-monthly ${toString cfg.backup.nextcloud.retention.monthly}"
            ];

            checkOpts = [ "--with-cache" ];

            timerConfig = null;
        };
    };

    systemd.services."restic-backups-${projectName}".environment.RCLONE_CONFIG =
        config.sops.templates."rclone-${stack.user}.conf".path;

    systemd.services."restic-verify-nextcloud" = {
        description = "Rotating payload verification of the nextcloud restic repository";
        environment = {
            HOME = toString config.users.users.${stack.user}.home;
            RESTIC_REPOSITORY = config.services.restic.backups.${projectName}.repository;
            RESTIC_PASSWORD_FILE = toString config.services.restic.backups.${projectName}.passwordFile;
            RCLONE_CONFIG = config.sops.templates."rclone-${stack.user}.conf".path;
        };
        serviceConfig = {
            Type = "oneshot";
            User = stack.user;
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

    systemd.services."nextcloud-cron" = {
        description = "Nextcloud background cron job";
        serviceConfig = {
            Type = "oneshot";
            User = stack.user;
            WorkingDirectory = "/tmp";
            Environment = "XDG_RUNTIME_DIR=/run/user/${toString stack.uid}";
        };
        script = ''
            set -euo pipefail
            podman="${config.virtualisation.podman.package}/bin/podman"
            if ! "$podman" container exists ${projectName}; then
                echo "${projectName} container not running; skipping cron tick" >&2
                exit 0
            fi
            marker="/run/user/${toString stack.uid}/nextcloud-tuned"
            if [ ! -f "$marker" ]; then
                "$podman" exec -u www-data ${projectName} php occ background:cron
                "$podman" exec -u www-data ${projectName} php occ config:system:set memcache.distributed --value='\OC\Memcache\Redis'
                touch "$marker"
            fi
            exec "$podman" exec -u www-data ${projectName} php -f /var/www/html/cron.php
        '';
    };

    systemd.timers."nextcloud-cron" = {
        description = "Run Nextcloud background jobs every 5 minutes";
        wantedBy = [ "timers.target" ];
        timerConfig = {
            OnBootSec = "2min";
            OnUnitActiveSec = "5min";
        };
    };

    systemd.timers."restic-pipeline-nextcloud" = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
            OnCalendar = "*-*-* 00:30:00";
            Persistent = true;
        };
    };
}
