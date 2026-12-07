{ config, lib, pkgs, ... }:

let
    cfg = config.homelab;
in {
    sops.secrets."wireguard/server_private_key" = {};

    networking.hosts."${cfg.hosts.mac-mini.ip}" = [ "mac-mini" ];

    networking.wireguard.interfaces.wg-hub = {
        ips = [ "${cfg.wireguard.serverAddress}/32" ];
        privateKeyFile = config.sops.secrets."wireguard/server_private_key".path;
        peers = [{
            publicKey = "REPLACE_WITH_WIREGUARD_PUBLIC_KEY";
            endpoint = "mac-mini:51820";
            allowedIPs = [ cfg.wireguard.subnet ];
            persistentKeepalive = 25;
        }];
    };
}
