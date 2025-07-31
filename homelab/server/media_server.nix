{ config, lib, pkgs, ... }:

let 
    UID = toString config.users.users.server.uid;
    GID = toString config.users.groups.users.gid;
    dockerHome = "${config.users.users.server.home}/build";
    dockerCompose = "${dockerHome}/media-server-compose.yml";
in {
    networking.firewall.allowedTCPPorts = [ 
        8080 
        8096
        9117
        8989
        9898
        7878
    ];
    home-manager.users.server = {
        home.file."docker/qbittorrent.Dockerfile" = {
            source = ../docker/qbittorrent.Dockerfile;
        };
        home.file."docker/media-server-compose.yml" = {
            source = pkgs.replaceVars ../docker/media-server-compose.yml {
                "UID" = UID;
                "GID" = GID;
            };
        };
    };

    systemd.services.media-server = {
        enable = true;
        description = "Media server docker service";
        after = [ "docker.service" ];
        serviceConfig = {
            Type = "simple";
            ExecStart = "${pkgs.docker}/bin/docker compose --project-name mediaserver -f ${dockerCompose} up";
            ExecStop = "${pkgs.docker}/bin/docker compose --project-name mediaserver -f ${dockerCompose} down";
            Restart = "on-failure";
        };
        wantedBy = [ "multi-user.target" ];
    };
}