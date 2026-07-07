{ config, lib, pkgs, ... }:

let 
    dockerCompose = "/etc/images/home-assistant.yml";
    projectName = lib.removeSuffix ".nix" (builtins.baseNameOf __curPos.file);
in {
    networking.firewall.allowedTCPPorts = [ 
        8123
        8971
        8554
        8555
        1883
    ];

    networking.firewall.allowedUDPPorts = [
        8555
    ];

    environment.etc."config/frigate.yml" = {
        source = ../config/frigate.yml;
        mode = "600";
        user = "server";
    };

    environment.etc."config/mosquitto.conf" = {
        source = ../config/mosquitto.conf;
        mode = "600";
        user = "server";
    };

    environment.etc."images/home-assistant.yml" = {
        source = ../images/home-assistant.yml;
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
            ExecStartPre = "-${pkgs.podman}/bin/podman compose --project-name ${projectName} -f ${dockerCompose} down";
            ExecStart = "${pkgs.podman}/bin/podman compose --project-name ${projectName} -f ${dockerCompose} up";
            ExecStop = "${pkgs.podman}/bin/podman compose --project-name ${projectName} -f ${dockerCompose} down";
            Restart = "on-failure";
            TimeoutStopSec = "60"; 
        };
        wantedBy = [ "multi-user.target" ];
    };
}