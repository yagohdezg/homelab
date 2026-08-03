{ config, lib, pkgs, ... }:

let
    projectName = "finance";
    podman = import ../lib { inherit lib pkgs; };
in {

    networking.firewall.allowedTCPPorts = [
        4000
        4001
    ];

    sops.secrets."sure/secret_key_base" = {};
    sops.secrets."sure/postgres_password" = {};
    sops.templates."${projectName}.yml" = {
        content = builtins.replaceStrings
            [
                "@sureSecretKeyBase@"
                "@surePostgresPassword@"
                "@dataDir@"
                "@cacheDir@"
            ]
            [
                config.sops.placeholder."sure/secret_key_base"
                config.sops.placeholder."sure/postgres_password"
                config.homelab.paths.data.hot
                config.homelab.paths.cache
            ]
            (builtins.readFile "../images/${projectName}.yml");

        mode = "0400";
        owner = "server";
    };

    systemd.services = podman.mkPodmanComposeService {
        name = projectName;
        composeFile = config.sops.templates."${projectName}.yml".path;
    };
}
