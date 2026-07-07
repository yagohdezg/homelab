{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
    dockerCompose = config.sops.templates."sure-compose.yml".path;
in {

    networking.firewall.allowedTCPPorts = [
        15432
    ];

    networking.firewall.extraCommands = ''
        iptables -I nixos-fw -s ${cfg.hosts.mac-mini.ip} -p tcp --dport 3002 -j ACCEPT
    '';

    sops.secrets."sure/secret_key_base" = {};
    sops.secrets."sure/postgres_password" = {};
    sops.templates."sure-compose.yml" = {
        content = builtins.replaceStrings
            [
                "@sureSecretKeyBase@"
                "@surePostgresPassword@"
            ]
            [
                config.sops.placeholder."sure/secret_key_base"
                config.sops.placeholder."sure/postgres_password"
            ]
            (builtins.readFile ../images/finance.yml);

        mode = "0400";
        owner = "server";
    };

    systemd.services.sure = {
        enable = true;
        description = "Sure personal finance docker service";
        wants = [ "network-online.target" ];
        after = [ "podman.target" "network-online.target" ];
        path = with pkgs; [ podman podman-compose ];
        serviceConfig = {
            Type = "simple";
            User = "server";

            ExecStartPre = "-${pkgs.podman}/bin/podman compose --pod-args '--userns keep-id' --project-name sure -f ${dockerCompose} down";
            ExecStart = "${pkgs.podman}/bin/podman compose --pod-args '--userns keep-id' --project-name sure -f ${dockerCompose} up";
            ExecStop = "${pkgs.podman}/bin/podman compose --pod-args '--userns keep-id' --project-name sure -f ${dockerCompose} down";
            Restart = "on-failure";
            TimeoutStopSec = "60";
        };
        wantedBy = [ "multi-user.target" ];
    };
}
