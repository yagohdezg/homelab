{ config, lib, pkgs, ... }:

let 
    cfg = config.homelab;
    stack = cfg.stacks.home;
    projectName = "home-assistant";
in {
    networking.firewall.allowedTCPPorts = [ 5005 ];
    networking.firewall.interfaces."wg-hub".allowedTCPPorts = [ 5001 5002 5003 5004 ];
    networking.firewall.interfaces."wg-hub".allowedUDPPorts = [ 5003 ];

    sops.secrets."${projectName}/rtsp_password" = {};
    sops.templates."frigate.yml" = {
        content = builtins.replaceStrings
            [ "@rtspPassword@" ]
            [ config.sops.placeholder."${projectName}/rtsp_password" ]
            (builtins.readFile ../config/frigate.yml);
        mode = "0400";
        owner = stack.user;
    };

    sops.templates."mosquitto.conf" = {
        content = builtins.readFile ../config/mosquitto.conf;
        mode = "0400";
        owner = stack.user;
    };

    virtualisation.quadlet.enable = true;
    virtualisation.quadlet.networks.${projectName} = { uid = stack.uid; };

    virtualisation.quadlet.containers = {
        frigate = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "frigate";
                Network = [ "${projectName}.network" ];
                NetworkAlias = [ "frigate" ];
                Image = "ghcr.io/blakeblackshear/frigate:stable";
                Environment = { TZ = cfg.timezone; };
                AddDevice = [ "/dev/dri:/dev/dri" ];
                ShmSize = "128mb";
                # compose `tmpfs: /tmp/cache,size=1000000000`
                PodmanArgs = [ "--tmpfs" "/tmp/cache:size=1000000000" ];
                Volume = [
                    "${cfg.paths.config}/frigate:/config"
                    "${config.sops.templates."frigate.yml".path}:/config/config.yml:ro"
                    "${cfg.paths.data.hot}/frigate:/media/frigate"
                ];
                PublishPort = [
                    "5001:8971"
                    "5002:8554"
                    "5003:8555/tcp"
                    "5003:8555/udp"
                ];
            };
            serviceConfig.Restart = "always";
        };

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

        mqtt = {
            uid = stack.uid;
            containerConfig = {
                ContainerName = "mqtt";
                Network = [ "${projectName}.network" ];
                NetworkAlias = [ "mqtt" ];
                Image = "docker.io/library/eclipse-mosquitto:2";
                Volume = [
                    "${cfg.paths.config}/mosquitto:/mosquitto/config"
                    "${cfg.paths.data.hot}/mosquitto:/mosquitto/data"
                    "${cfg.paths.logs}/mosquitto:/mosquitto/log"
                    "${config.sops.templates."mosquitto.conf".path}:/mosquitto/config/mosquitto.conf:ro"
                ];
                PublishPort = [ "5005:1883" ];
            };
            serviceConfig.Restart = "always";
        };
    };
}