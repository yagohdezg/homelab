{ config, lib, pkgs, ... }:

let
    dockerCompose = "/etc/images/minecraft-compose.yml";
in {
    networking.firewall.allowedTCPPorts = (pkgs.lib.range 25565 25570);

    environment.etc."images/minecraft-compose.yml" = {
        source = ../images/minecraft-compose.yml;
        mode = "600";
        user = "server";
    };

    systemd.services.minecraft = {
        enable = true;
        description = "minecraft docker service";
        wants = [ "network-online.target" ];
        after = [ "podman.target" "network-online.target" ];
        path = with pkgs; [ podman podman-compose ];
        serviceConfig = {
            Type = "simple";
            User = "server";
            ExecStart = "${pkgs.podman}/bin/podman compose --pod-args '--userns keep-id' --project-name minecraft -f ${dockerCompose} up";
            ExecStop = "${pkgs.podman}/bin/podman compose --pod-args '--userns keep-id' --project-name minecraft -f ${dockerCompose} down";
            Restart = "no";
        };
    };
}
