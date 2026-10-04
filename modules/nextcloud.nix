{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    stack = cfg.stacks.cloud;
    projectName = "nextcloud";

    # tmpfiles silently skips paths whose parent has another owner, so the DB
    # dump lives under the server-owned ${data.hot} root, not inside nextcloud/.
    dumpsDir = "${cfg.paths.data.hot}/nextcloud-dumps";
in {
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = (pkgs.lib.range 3000 3001);

    sops.secrets."${projectName}/onlyoffice_jwt" = {};
    sops.secrets."${projectName}/mysql_password" = {};
    sops.secrets."${projectName}/mysql_root_password" = {};
    sops.secrets."${projectName}/admin_password" = {};

    # Restic repo password for the offsite backup (mirrors the immich job).
    sops.secrets."${projectName}/restic_password" = {
        owner = stack.user;
        mode = "0400";
    };

    # rclone remote for the offsite gdrive repository. sops-nix sets one owner
    # per rendered file, so render a per-domain copy; restic points
    # RCLONE_CONFIG at it because rclone defaults to $HOME/.config/rclone,
    # which moved with the service-user migration.
    sops.secrets."rclone/gdrive_nextcloud" = {};
    sops.templates."rclone-${stack.user}.conf" = {
        content = config.sops.placeholder."rclone/gdrive_nextcloud";
        mode = "0400";
        owner = stack.user;
    };

    # The consistent DB dump written by backupPrepareCommand is owner-only
    # because it contains the whole database.
    systemd.tmpfiles.rules = [
        "d ${dumpsDir} 0700 ${stack.user} ${stack.user} -"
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
        owner = stack.user;
    };

    virtualisation.quadlet.networks.${projectName} = {
        # must share the containers' scope (rootless), else the user generator
        # cannot resolve `nextcloud.network`
        uid = stack.uid;
    };

    virtualisation.quadlet.containers = {
        "${projectName}-db" = {
            uid = stack.uid;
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
            uid = stack.uid;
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
            # Matches User = the stack user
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

    # rclone defaults to $HOME/.config/rclone/rclone.conf; the service-user
    # migration moved the home, so point both units at the rendered config.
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

    systemd.timers."restic-pipeline-nextcloud" = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
            OnCalendar = "daily";
            Persistent = true;
        };
    };
}