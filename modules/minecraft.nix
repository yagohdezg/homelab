{ config, lib, pkgs, ... }:

let
    projectName = lib.removeSuffix ".nix" (builtins.baseNameOf __curPos.file);
    dockerCompose = "/etc/images/${projectName}.yml";
in {
    networking.firewall.allowedTCPPorts = (pkgs.lib.range 25565 25570);

    environment.etc."images/${projectName}.yml" = {
        source = "../images/${projectName}.yml";
        mode = "600";
        user = "server";
    };

    systemd.services."${projectName}" = {
        enable = true;
        description = "minecraft docker service";
        wants = [ "network-online.target" ];
        after = [ "podman.target" "network-online.target" ];
        path = with pkgs; [ podman podman-compose ];
        serviceConfig = {
            Type = "simple";
            User = "server";
            ExecStartPre = "-${pkgs.podman}/bin/podman compose --project-name ${projectName} -f ${dockerCompose} down";
            ExecStart = "${pkgs.podman}/bin/podman compose --project-name ${projectName} -f ${dockerCompose} up";
            ExecStop = "${pkgs.podman}/bin/podman compose --project-name ${projectName} -f ${dockerCompose} down";
            Restart = "no";
        };
    };
}
