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
}