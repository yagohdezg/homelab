{ config, lib, pkgs, macMiniHost, ... }:

{
    networking.firewall.allowedTCPPorts = [ 8091 8093 ];

    sops.secrets."nextcloud/onlyoffice_jwt" = {};
    sops.secrets."nextcloud/mysql_password" = {};
    sops.secrets."nextcloud/myqsl_root_password" = {};
    sops.secrets."nextcloud/admin_password" = {};
    sops.templates."nextcloud-compose.yml" = {
        content = builtins.replaceStrings
            [ 
                "@macMiniHost@"
                "@onlyofficeJwtSecret@"
                "@mysqlPassword@"
                "@mysqlRootPassword@"
                "@nextcloudAdminPassword@"
            ]
            [
                macMiniHost
                config.sops.placeholder."nextcloud/onlyoffice_jwt"
                config.sops.placeholder."nextcloud/mysql_password"
                config.sops.placeholder."nextcloud/myqsl_root_password"
                config.sops.placeholder."nextcloud/admin_password"
            ]
            (builtins.readFile ../images/nextcloud-compose.yml);
        
        mode = "0400";
        owner = "server";
    };
    
    systemd.services.nextcloud = {
        enable = true;
        description = "Nextcloud docker service";
        wants = [ "network-online.target" ];
        after = [ "podman.target" "network-online.target" ];
        path = with pkgs; [ podman podman-compose ];
        serviceConfig = {
            Type = "simple";
            User = "server";
            ExecStart = "${pkgs.podman}/bin/podman compose --project-name nextcloud -f ${config.sops.templates."nextcloud-compose.yml".path} up";
            ExecStop = "${pkgs.podman}/bin/podman compose --project-name nextcloud -f ${config.sops.templates."nextcloud-compose.yml".path} down";
            Restart = "on-failure";
        };
        wantedBy = [ "multi-user.target" ];
    };

    # Nextcloud backup
    systemd.services.nextcloud-backup = {
        wants = [ "network-online.target" ];
        after = [ "network-online.target" ];
        path = with pkgs; [ restic rclone ];
        description = "Nextcloud Backup";
            serviceConfig = {
                Type = "oneshot";
                User = "server";
                ExecStartPre = "${pkgs.coreutils}/bin/mkdir -p /home/server/logs";
                ExecStart = "${pkgs.restic}/bin/restic -r rclone:gdrive-nextcloud:/nextcloud backup /storage/nextcloud --read-concurrency 8 -vv --password-file /etc/nixos/secrets/restic-nextcloud";
                StandardOutput = "file:/home/server/logs/restic-backup.log";
                StandardError = "inherit";
            };
    };

    systemd.timers.nextcloud-backup = {
        description = "Nextcloud Backup Timer";
        wantedBy = [ "timers.target" ];
        timerConfig = {
            OnCalendar = "daily";      # Run every day at 00:00:00
            Persistent = true;         # Run immediately if the system was off at 00:00
            Unit = "nextcloud-backup.service";
        };
    };
}