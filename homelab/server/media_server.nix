{ config, lib, pkgs, ... }:

let 
    UID = toString config.users.users.server.uid;
    GID = toString config.users.groups.users.gid;
    dockerHome = "/etc/docker";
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

    environment.etc."docker/qbittorrent.Dockerfile" = {
        source = ../docker/qbittorrent.Dockerfile;
    };

    environment.etc."docker/media-server-compose.yml" = {
        source = pkgs.replaceVars ../docker/media-server-compose.yml {
            "UID" = UID;
            "GID" = GID;
        };
        mode = "100";
    };

    systemd.services.media-server = {
        enable = true;
        description = "Media server docker service";
        after = [ "docker-prepare.service" ];
        serviceConfig = {
            Type = "simple";
            ExecStart = "${pkgs.docker}/bin/docker compose --project-name mediaserver -f ${dockerCompose} up";
            ExecStop = "${pkgs.docker}/bin/docker compose --project-name mediaserver -f ${dockerCompose} down";
            Restart = "on-failure";
        };
        wantedBy = [ "multi-user.target" ];
    };
}