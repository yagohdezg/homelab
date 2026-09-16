{ config, lib, pkgs, ... }:

let
    projectName = "mediaserver";
    podman = import ../lib { inherit lib pkgs; };
in {
    networking.firewall.allowedTCPPorts = (pkgs.lib.range 2000 2008);

    environment.etc."images/qbittorrent.Dockerfile" = {
        source = ../images/qbittorrent.Dockerfile;
        mode = "600";
        user = "server";
    };

    environment.etc."config/cross-seed.js" = {
        source = ../config/cross-seed.js;
        mode = "600";
        user = "server";
    };

    sops.templates."${projectName}.yml" = {
        content = builtins.replaceStrings
            [ 
                "@configPath@"
                "@cachePath@"
                "@dataPath@"
                "@timezone@"
                "@crossSeedConf@"
            ]
            [
                config.homelab.paths.config
                config.homelab.paths.cache
                "${config.homelab.paths.data.cold}/media"
                config.homelab.timezone
                config.etc."config/cross-seed.js".path
            ]
            (builtins.readFile "../images/${projectName}.yml");
        
        mode = "600";
        owner = "server";
    };

    systemd.services = podman.mkPodmanComposeService {
        name = projectName;
        composeFile = config.sops.templates."${projectName}.yml".path;
        # podman snapshots the nodes present in /dev/dri when it creates the
        # jellyfin container (directory --device). Wait for i915's render node
        # so the container always gets renderD128 for hardware transcoding.
        wants = [ "network-online.target" "dev-dri-renderD128.device" ];
        after = [ "dev-dri-renderD128.device" ];
    };
}