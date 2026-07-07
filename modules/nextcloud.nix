{ config, lib, pkgs, ... }:

let 
    cfg = config.homelab;
    projectName = lib.removeSuffix ".nix" (builtins.baseNameOf __curPos.file);
in {
    networking.firewall.allowedTCPPorts = [ 8091 8093 ];

    sops.secrets."${projectName}/onlyoffice_jwt" = {};
    sops.secrets."${projectName}/mysql_password" = {};
    sops.secrets."${projectName}/mysql_root_password" = {};
    sops.secrets."${projectName}/admin_password" = {};
    sops.templates."${projectName}.yml" = {
        content = builtins.replaceStrings
            [ 
                "@macMiniHost@"
                "@siteDns@"
                "@onlyofficeJwtSecret@"
                "@mysqlPassword@"
                "@mysqlRootPassword@"
                "@nextcloudAdminPassword@"
            ]
            [
                cfg.hosts.mac-mini.ip
                config.sops.placeholder."site/dns"
                config.sops.placeholder."${projectName}/onlyoffice_jwt"
                config.sops.placeholder."${projectName}/mysql_password"
                config.sops.placeholder."${projectName}/mysql_root_password"
                config.sops.placeholder."${projectName}/admin_password"
            ]
            (builtins.readFile ../images/${projectName}.yml);
        
        mode = "0400";
        owner = "server";
    };
    
    systemd.services.${projectName} = {
        enable = true;
        description = "${projectName} docker service";
        wants = [ "network-online.target" ];
        after = [ "podman.target" "network-online.target" ];
        path = with pkgs; [ podman podman-compose ];
        serviceConfig = {
            Type = "simple";
            User = "server";
            ExecStart = "podman compose --project-name ${projectName} -f ${config.sops.templates."${projectName}.yml".path} up";
            ExecStop = "podman compose --project-name ${projectName} -f ${config.sops.templates."${projectName}.yml".path} down";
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
                ExecStartPre = "${pkgs.coreutils}/bin/mkdir -p ${cfg.paths.logDir}";
                ExecStart = "${pkgs.restic}/bin/restic -r rclone:gdrive-nextcloud:/nextcloud backup ${cfg.paths.dataDir}/nextcloud --read-concurrency 8 -vv --password-file /etc/nixos/secrets/restic-nextcloud";
                StandardOutput = "file:${cfg.paths.logDir}/restic-backup.log";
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