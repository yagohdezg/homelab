{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    stack = cfg.stacks.home;
    projectName = "home-assistant";
in {
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = [ 5004 ];

    virtualisation.quadlet.enable = true;
    virtualisation.quadlet.networks.${projectName} = { uid = stack.uid; };

    virtualisation.quadlet.containers = {
        home-assistant = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "home-assistant";
                Network = [ "${projectName}.network" ];
                NetworkAlias = [ "home-assistant" ];
                Image = "ghcr.io/home-assistant/home-assistant:stable";
                Environment = { TZ = cfg.timezone; };
                Volume = [
                    "${cfg.paths.config}/home-assistant:/config"
                    "/run/dbus:/run/dbus:ro"
                ];
                PublishPort = [ "5004:8123" ];
            };
            serviceConfig.Restart = "always";
        };
    };
}
