{ config, lib, pkgs, ... }:

let 
    dockerCompose = "/etc/images/mediaserver-compose.yml";
    projectName = lib.removeSuffix ".nix" (builtins.baseNameOf __curPos.file);
in {
    networking.firewall.allowedTCPPorts = [ 
        8080 
        8096
        9117
        8989
        9898
        7878
        9191
        7476
        5055
        2468
        6767
    ];

    environment.etc."images/qbittorrent.Dockerfile" = {
        source = ../images/qbittorrent.Dockerfile;
        mode = "600";
        user = "server";
    };

    environment.etc."images/mediaserver-compose.yml" = {
        source = ../images/mediaserver.yml;
        mode = "600";
        user = "server";
    };

    environment.etc."config/cross-seed.js" = {
        source = ../config/cross-seed.js;
        mode = "600";
        user = "server";
    };

    systemd.services."${projectName}" = {
        enable = true;
        description = "${projectName} docker compose service";
        wants = [ "network-online.target" ];
        after = [ "podman.target" "network-online.target" ];
        path = with pkgs; [ podman podman-compose ];
        serviceConfig = {
            Type = "simple";
            User = "server";
            
            # The '-' ignores errors if the environment is already clean
            ExecStartPre = "-${pkgs.podman}/bin/podman compose --pod-args '--userns keep-id' --project-name ${projectName} -f ${dockerCompose} down";
            ExecStart = "${pkgs.podman}/bin/podman compose --pod-args '--userns keep-id' --project-name ${projectName} -f ${dockerCompose} up";
            ExecStop = "${pkgs.podman}/bin/podman compose --pod-args '--userns keep-id' --project-name ${projectName} -f ${dockerCompose} down";
            Restart = "on-failure";
            TimeoutStopSec = "60"; 
        };
        wantedBy = [ "multi-user.target" ];
    };
}