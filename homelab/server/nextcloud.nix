{ config, lib, pkgs, rpiHost, onlyofficeJwtSecret, ... }:

let 
    dockerCompose = "/etc/images/nextcloud-compose.yml";
in {
    networking.firewall.allowedTCPPorts = [ 8091 8092 8093 ];
    
    environment.etc."images/nextcloud-compose.yml" = {
        source = pkgs.replaceVars ../images/nextcloud-compose.yml {
            rpiHost = rpiHost;
            onlyofficeJwtSecret = onlyofficeJwtSecret;
        };
        mode = "640";
        user = "root";
        group = "containers";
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
            ExecStart = "${pkgs.podman}/bin/podman compose --project-name nextcloud -f ${dockerCompose} up";
            ExecStop = "${pkgs.podman}/bin/podman compose --project-name nextcloud -f ${dockerCompose} down";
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