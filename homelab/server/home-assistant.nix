{ config, lib, pkgs, ... }:

let 
    dockerCompose = "/etc/images/home-assistant.yml";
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

    systemd.services.home-assistant = {
        enable = true;
        description = "Home assitant docker service service";
        wants = [ "network-online.target" ];
        after = [ "podman.target" "network-online.target" ];
        path = with pkgs; [ podman podman-compose ];
        serviceConfig = {
            Type = "simple";
            User = "server";
            
            # The '-' ignores errors if the environment is already clean
            ExecStartPre = "-${pkgs.podman}/bin/podman compose --project-name home-assistant -f ${dockerCompose} down";
            ExecStart = "${pkgs.podman}/bin/podman compose --project-name home-assistant -f ${dockerCompose} up";
            ExecStop = "${pkgs.podman}/bin/podman compose --project-name home-assistant -f ${dockerCompose} down";
            Restart = "on-failure";
            TimeoutStopSec = "60"; 
        };
        wantedBy = [ "multi-user.target" ];
    };
}