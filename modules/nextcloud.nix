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
            passwordFile = "/etc/nixos/secrets/restic-nextcloud";

            paths = [
                "${cfg.paths.config}/nextcloud"
                "${cfg.paths.data.hot}/nextcloud"
                "${cfg.paths.data.cold}/nextcloud"
            ];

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

            # The native module requires a timerConfig to automate the run
            timerConfig = {
                OnCalendar = "daily"; # Adjust to your preferred schedule
                Persistent = true;
            };
        };
    };
}