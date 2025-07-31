{ config, lib, pkgs, ... }:

let 
    UID = toString config.users.users.server.uid;
    GID = toString config.users.groups.users.gid;
    dockerHome = "${config.users.users.server.home}/build";
    dockerCompose = "${dockerHome}/nextcloud-compose.yml";
in {
    networking.firewall.allowedTCPPorts = [ 8091 ];
    home-manager.users.server.home.file."docker/nextcloud-compose.yml" = {
        source = ../docker/nextcloud-compose.yml;
    };

    systemd.services.nextcloud = {
        enable = true;
        description = "Nextcloud docker service";
        after = [ "docker.service" ];
        serviceConfig = {
            Type = "simple";
            ExecStart = "${pkgs.docker}/bin/docker compose --project-name nextcloud -f ${dockerCompose} up";
            ExecStop = "${pkgs.docker}/bin/docker compose --project-name nextcloud -f ${dockerCompose} down";
            Restart = "on-failure";
        };
        wantedBy = [ "multi-user.target" ];
    };
}