{ config, lib, pkgs, ... }:

let 
    projectName = "home-assistant";
in {
    networking.firewall.allowedTCPPorts = (pkgs.lib.range 5001 5005);
    networking.firewall.allowedUDPPorts = [ 5003 ];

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

    sops.templates."${projectName}.yml" = {
        content = builtins.replaceStrings
            [ 
                "@configPath@"
                "@dataPath@"
                "@logsPath@"
                "@timezone@"
                "@frigateConf@"
                "@mosquittoConf@"
            ]
            [
                config.homelab.paths.config
                config.homelab.paths.data.hot
                config.homelab.paths.logs
                config.homelab.timezone
                config.etc."config/frigate.yml".path
                config.etc."config/mosquitto.conf".path
            ]
            (builtins.readFile "../images/${projectName}.yml");
        
        mode = "600";
        owner = "server";
    };

    systemd.services = import ../lib { inherit lib pkgs; }.mkPodmanComposeService {
        name = projectName;
        composeFile = config.sops.templates."${projectName}.yml".path;
    };
}