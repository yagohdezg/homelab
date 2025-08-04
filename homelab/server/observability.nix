{ config, lib, pkgs, ... }:

let 
    UID = toString config.users.users.server.uid;
    GID = toString config.users.groups.users.gid;
    dockerHome = "/etc/docker";
    dockerCompose = "${dockerHome}/observability-compose.yml";
in {
    networking.firewall.allowedTCPPorts = [ 
        3000
        9090
    ];

    environment.etc."docker/prometheus.yml" = {
        source = ../docker/prometheus.yml;
    };

    environment.etc."docker/observability-compose.yml" = {
        source = pkgs.replaceVars ../docker/observability-compose.yml {
            "UID" = UID;
            "GID" = GID;
        };
        mode = "100";
    };

    systemd.services.observability = {
        enable = true;
        description = "Observability docker service";
        after = [ "docker.service" ];
        serviceConfig = {
            Type = "simple";
            ExecStart = "${pkgs.docker}/bin/docker compose --project-name observability -f ${dockerCompose} up";
            ExecStop = "${pkgs.docker}/bin/docker compose --project-name observability -f ${dockerCompose} down";
            Restart = "on-failure";
        };
        wantedBy = [ "multi-user.target" ];
    };
}