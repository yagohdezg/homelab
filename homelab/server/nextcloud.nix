{ config, lib, pkgs, ... }:

let 
    UID = toString config.users.users.server.uid;
    GID = toString config.users.groups.users.gid;
    dockerHome = "/etc/images";
    dockerCompose = "${dockerHome}/nextcloud-compose.yml";
in {
    networking.firewall.allowedTCPPorts = [ 8091 8092 ];
    
    environment.etc."images/nextcloud-compose.yml" = {
        source = ../images/nextcloud-compose.yml;
        mode = "640";
        user = "root";
        group = "containers";
    };

    systemd.services.nextcloud = {
        enable = true;
        description = "Nextcloud docker service";
        after = [ "podman.target" ];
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

    # Backblaze backup
    systemd.services.nextcloud-backup = {
        description = "Nextcloud Backup";
            serviceConfig = {
            Type = "oneshot";
            User = "server";
            ExecStart = "${pkgs.rclone}/bin/rclone sync /storage/nextcloud b2-nextcloud-crypt:/data --stats 1s --log-file /home/server/logs/nextcloud-backup.log --stats-log-level NOTICE"; 
        };
    };

    systemd.timers.nextcloud-backup-timer = {
        description = "Nextcloud Backup Timer";
        wantedBy = [ "timers.target" ];
        timerConfig = {
            OnCalendar = "daily";      # Run every day at 00:00:00
            Persistent = true;         # Run immediately if the system was off at 00:00
            Unit = "nextcloud-backup.service";
        };
    };
}